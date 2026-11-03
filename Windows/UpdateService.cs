using System.Diagnostics;
using System.Net.Http;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;

namespace OpenWall.Windows;
internal sealed class UpdateService(string dataRoot, Action<Action> dispatch) : IDisposable {
    public static string CurrentVersion => typeof(UpdateService).Assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion.Split('+')[0] ?? "2.0.0";
    private readonly UpdateCadence cadence = new();
    private System.Threading.Timer? refreshTimer;
    private bool automaticStarted, hasChecked;
    private readonly HttpClient client = new() { Timeout = TimeSpan.FromMinutes(10) };
    private readonly CancellationTokenSource lifetime = new();
    private ReleaseManifest? release;
    private string? downloaded;
    private string ArchitectureName => RuntimeInformation.OSArchitecture == System.Runtime.InteropServices.Architecture.Arm64 ? "arm64" : "x64";
    private string Staging => Path.Combine(dataRoot, "Updates");
    public string Status { get; private set; } = "Updates refresh automatically every 5 hours and when you reconnect.";
    public bool Busy { get; private set; }
    public double Progress { get; private set; }
    public object Snapshot => new { status = Status, busy = Busy, progress = Progress, available = release is not null && downloaded is null, readyToInstall = downloaded is not null, availableVersion = release?.Version,
        buttonTitle = Busy ? Progress > 0 ? "Downloading…" : "Checking…" : downloaded is not null ? "Downloaded" : release is not null ? "Update Available" : hasChecked ? "Up to date" : "Updates" };
    public void Start() {
        if (automaticStarted) return;
        automaticStarted = true;
        _ = RestoreThenCheck();
    }
    private async Task RestoreThenCheck() {
        Busy = true;
        try {
            var saved = Path.Combine(Staging, "downloaded-release.json");
            if (File.Exists(saved)) {
                var manifest = JsonSerializer.Deserialize<ReleaseManifest>(await File.ReadAllTextAsync(saved), UpdatePolicy.Json);
                if (manifest is not null && UpdatePolicy.IsNewer(manifest.Version, CurrentVersion)) {
                    var asset = UpdatePolicy.Validate(manifest, "windows", ArchitectureName);
                    var path = Path.Combine(Staging, asset.Name);
                    await UpdatePolicy.Verify(path, asset, lifetime.Token);
                    release = manifest; downloaded = path; Status = $"OpenWall {manifest.Version} is downloaded. Restart to install.";
                }
            }
        } catch (Exception) { /* Corrupt staged downloads are never offered for installation. */ }
        finally { Busy = false; Changed?.Invoke(); }
        if (lifetime.IsCancellationRequested) return;
        global::Windows.Networking.Connectivity.NetworkInformation.NetworkStatusChanged += NetworkChanged;
        NetworkChanged(null);
    }
    private void NetworkChanged(object? sender) => dispatch(() => {
        bool online = global::Windows.Networking.Connectivity.NetworkInformation.GetInternetConnectionProfile()?.GetNetworkConnectivityLevel()
            == global::Windows.Networking.Connectivity.NetworkConnectivityLevel.InternetAccess;
        bool check = cadence.ConnectivityChanged(online);
        if (!online) { refreshTimer?.Dispose(); refreshTimer = null; }
        if (check) _ = Check(true);
    });
    private void ScheduleNextCheck() {
        refreshTimer?.Dispose(); refreshTimer = null;
        cadence.Completed(DateTimeOffset.UtcNow);
        if (cadence.Online) refreshTimer = new(_ => dispatch(() => { _ = Check(true); }), null, UpdateCadence.Interval, Timeout.InfiniteTimeSpan);
    }
    public Action? Changed { get; set; }
    public static void PrepareForLaunch(string root) {
        Directory.CreateDirectory(root);
        var marker = Path.Combine(root, "app-version.txt");
        try {
            if (!File.Exists(marker) || File.ReadAllText(marker) != CurrentVersion) { if (UpdatePolicy.ClearCaches(root)) File.WriteAllText(marker, CurrentVersion); }
            File.WriteAllText(Path.Combine(root, "launched-version.txt"), CurrentVersion);
            var staging = Path.Combine(root, "Updates");
            if (Directory.Exists(staging) && Directory.GetLastWriteTimeUtc(staging) < DateTime.UtcNow.AddDays(-1)) Directory.Delete(staging, true);
        } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
    public async Task Check(bool silent = false) {
        if (Busy) return;
        var priorStatus = Status;
        Busy = true; Progress = 0; if (!silent) Status = "Checking for updates…"; Changed?.Invoke();
        try {
            using var deadline = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token); deadline.CancelAfter(TimeSpan.FromSeconds(30));
            using var request = new HttpRequestMessage(HttpMethod.Get, UpdatePolicy.ManifestUrl);
            request.Headers.UserAgent.ParseAdd("OpenWall/" + CurrentVersion);
            request.Headers.CacheControl = new() { NoCache = true };
            using var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, deadline.Token);
            response.EnsureSuccessStatusCode();
            var content = await response.Content.ReadAsStringAsync(deadline.Token);
            if (content.Length > 1_048_576) throw new InvalidDataException("The update information is too large.");
            var manifest = JsonSerializer.Deserialize<ReleaseManifest>(content, UpdatePolicy.Json) ?? throw new InvalidDataException("The update information is empty.");
            _ = UpdatePolicy.Validate(manifest, "windows", ArchitectureName);
            hasChecked = true;
            if (UpdatePolicy.IsNewer(manifest.Version, CurrentVersion)) {
                if (release is not null && UpdatePolicy.IsNewer(release.Version, manifest.Version)) { Status = priorStatus; return; }
                if (release?.Version != manifest.Version) {
                    if (downloaded is not null) { try { File.Delete(downloaded); } catch (IOException) { } }
                    downloaded = null;
                }
                release = manifest;
                Status = downloaded is not null ? $"OpenWall {manifest.Version} is downloaded. Restart to install."
                    : $"OpenWall {manifest.Version} is available. Would you like to download it?";
            } else if (downloaded is null) { release = null; Status = $"You’re up to date. OpenWall {CurrentVersion}."; }
            else Status = priorStatus;
        } catch (Exception error) { Status = silent || error is HttpRequestException or OperationCanceledException ? priorStatus : "Could not verify update information. Try again later."; }
        finally { Busy = false; ScheduleNextCheck(); Changed?.Invoke(); }
    }
    public async Task Download() {
        if (Busy || release is null) return;
        Busy = true; Progress = 0; Status = $"Downloading OpenWall {release.Version}…"; Changed?.Invoke();
        try {
            var asset = UpdatePolicy.Validate(release, "windows", ArchitectureName);
            if (Directory.Exists(Staging)) Directory.Delete(Staging, true);
            Directory.CreateDirectory(Staging);
            var path = Path.Combine(Staging, asset.Name);
            using var response = await client.GetAsync(asset.Url, HttpCompletionOption.ResponseHeadersRead, lifetime.Token);
            response.EnsureSuccessStatusCode();
            await using (var input = await response.Content.ReadAsStreamAsync(lifetime.Token))
            await using (var output = File.Create(path)) {
                var buffer = new byte[128 * 1024]; long total = 0; int count; long lastReport = 0;
                while ((count = await input.ReadAsync(buffer, lifetime.Token)) > 0) {
                    total += count;
                    if (total > asset.Size) throw new InvalidDataException("The download exceeds the release’s expected size.");
                    await output.WriteAsync(buffer.AsMemory(0, count), lifetime.Token);
                    Progress = (double)total / asset.Size;
                    if (Environment.TickCount64 - lastReport > 250) { lastReport = Environment.TickCount64; Changed?.Invoke(); }
                }
            }
            await UpdatePolicy.Verify(path, asset, lifetime.Token);
            await File.WriteAllTextAsync(Path.Combine(Staging, "downloaded-release.json"), JsonSerializer.Serialize(release, UpdatePolicy.Json), lifetime.Token);
            downloaded = path; Progress = 1; Status = $"OpenWall {release.Version} is ready. Restart to install; your imported videos and playlists stay in place.";
        } catch (Exception error) {
            downloaded = null; Status = error is HttpRequestException or OperationCanceledException ? $"OpenWall {release.Version} is available. Download it when you’re back online." : "Download failed: " + error.Message;
            try { if (Directory.Exists(Staging)) Directory.Delete(Staging, true); } catch (IOException) { }
        } finally { Busy = false; Changed?.Invoke(); }
        if (downloaded is not null) await Check(true); else ScheduleNextCheck();
    }
    public async Task<bool> Install() {
        if (Busy || downloaded is null || release is null) return false;
        var destination = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "OpenWall");
        if (!Path.GetFullPath(AppContext.BaseDirectory).TrimEnd(Path.DirectorySeparatorChar).Equals(destination, StringComparison.OrdinalIgnoreCase)) {
            Status = "Install OpenWall using its Setup.exe first to enable managed in-app updates."; Changed?.Invoke(); return false;
        }
        Busy = true; Status = "Preparing to restart and install…"; Changed?.Invoke();
        try {
            var asset = UpdatePolicy.Validate(release, "windows", ArchitectureName);
            await UpdatePolicy.Verify(downloaded, asset, lifetime.Token);
            var body = File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "Assets", "install-update.ps1"));
            static string Quote(string value) => "'" + value.Replace("'", "''") + "'";
            var header = $"$OldPid={Environment.ProcessId};$Installer={Quote(downloaded)};$InstallDir={Quote(destination)};$DataRoot={Quote(dataRoot)};$ExpectedVersion={Quote(release.Version)};$ExpectedSha={Quote(asset.Sha256)};$ExpectedSize={asset.Size};\n";
            var start = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe")) { UseShellExecute = false, CreateNoWindow = true };
            foreach (var arg in new[] { "-NoProfile", "-NonInteractive", "-EncodedCommand", Convert.ToBase64String(Encoding.Unicode.GetBytes(header + body)) }) start.ArgumentList.Add(arg);
            _ = Process.Start(start) ?? throw new InvalidOperationException("The update helper could not start.");
            return true;
        } catch (Exception error) { Busy = false; Status = "Could not install: " + error.Message; Changed?.Invoke(); return false; }
    }
    public void Dispose() { refreshTimer?.Dispose(); if (automaticStarted) global::Windows.Networking.Connectivity.NetworkInformation.NetworkStatusChanged -= NetworkChanged; lifetime.Cancel(); lifetime.Dispose(); client.Dispose(); }
}

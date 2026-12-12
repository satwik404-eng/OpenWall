using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using Microsoft.Win32;
using System.Diagnostics;
using System.Text.Json;

namespace OpenWall.Windows;

internal sealed class LibraryWindow : Form {
    private readonly string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OpenWall");
    private readonly WebView2 browser = new() { Dock = DockStyle.Fill, DefaultBackgroundColor = Color.FromArgb(16, 19, 22) };
    private readonly UpdateService updater;
    private readonly NotifyIcon tray = new();
    private readonly System.Windows.Forms.Timer timer = new() { Interval = 2000 };
    private readonly SemaphoreSlim gate = new(1, 1);
    private readonly Dictionary<string, WallpaperWindow> desktops = [];
    private readonly PlaylistModel model;
    private readonly ThumbnailCache thumbnails;
    private readonly VideoQualityCache qualityCache;
    private readonly Dictionary<string, CancellationTokenSource> qualityJobs = [];
    private CoreWebView2Environment? environment;
    private bool quitting, sleeping, locked, ready, importing;
    private string target = "all";
    private string? folderIssue;
    private long nextFolderScan;
    private bool folderScanning;
    private readonly Dictionary<string, string> failedFolderImports = new(StringComparer.OrdinalIgnoreCase);
    private bool onBattery, fullScreen;
    private string Media => Path.Combine(root, "Media");
    private string[] Connected => Screen.AllScreens.Select(s => s.DeviceName).ToArray();
    private string[] Targets => Connected.Where(id => target == "all" || target == id).ToArray();

    public LibraryWindow() {
        Text = "OpenWall " + UpdateService.CurrentVersion;
        UpdateService.PrepareForLaunch(root);
        updater = new(root, action => { if (!quitting && !IsDisposed && IsHandleCreated) BeginInvoke(action); }) { Changed = SendState };
        Size = new(1180, 850); MinimumSize = new(940, 720);
        StartPosition = FormStartPosition.CenterScreen;
        Icon = Icon.ExtractAssociatedIcon(Environment.ProcessPath!) ?? SystemIcons.Application;
        Directory.CreateDirectory(Media);
        model = new(Path.Combine(root, "library.json"));
        thumbnails = new(Path.Combine(root, "Thumbnails"));
        qualityCache = new(Path.Combine(root, "VideoQuality"));
        qualityCache.CleanUnfinished();
        try { thumbnails.Prune(model.State.Videos.Select(w => w.Id)); } catch (IOException) { } catch (UnauthorizedAccessException) { }
        Controls.Add(browser);
        var menu = new ContextMenuStrip();
        menu.Items.Add("Open OpenWall", null, (_, _) => { Show(); WindowState = FormWindowState.Normal; Activate(); });
        menu.Items.Add("Pause / Resume", null, async (_, _) => await Command("pause"));
        menu.Items.Add("Next in playlist", null, async (_, _) => await Command("next"));
        menu.Items.Add("Stop wallpapers", null, async (_, _) => await Command("stop"));
        menu.Items.Add("Quit OpenWall", null, (_, _) => Quit());
        tray.Icon = Icon; tray.Text = "OpenWall"; tray.ContextMenuStrip = menu; tray.Visible = true;
        tray.DoubleClick += (_, _) => { Show(); Activate(); };
        Shown += async (_, _) => await Initialize();
        FormClosing += (_, e) => { if (!quitting && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); } };
        timer.Tick += async (_, _) => await Poll();
        SystemEvents.PowerModeChanged += PowerChanged;
        SystemEvents.DisplaySettingsChanged += DisplaysChanged;
        SystemEvents.SessionSwitch += SessionChanged;
    }

    private async Task Initialize() {
        try {
            environment = await CoreWebView2Environment.CreateAsync(null, Path.Combine(root, "Browser"),
                new CoreWebView2EnvironmentOptions("--autoplay-policy=no-user-gesture-required --disable-background-networking"));
            await WebSurface.Configure(browser, environment, Media);
            browser.CoreWebView2.WebMessageReceived += async (_, e) => {
                try {
                    using var document = JsonDocument.Parse(e.WebMessageAsJson);
                    var message = document.RootElement;
                    if (message.TryGetProperty("command", out var command)) {
                        if (command.GetString() == "thumbnail") SaveThumbnail(message);
                        else if (command.GetString() == "thumbnailInvalid") {
                            var id = message.GetProperty("id").GetString();
                            if (id is not null && model.State.Videos.Any(w => w.Id == id)) { thumbnails.Remove(id); SendState(); }
                        }
                        else await Command(command.GetString()!, message);
                    }
                } catch (Exception error) { Report(error, "Reading library message"); }
            };
            browser.Source = new Uri("https://app.openwall.local/index.html");
            UpdatePause();
            // The page ready command restores playback under the command gate.
            // Starting another restore here can create duplicate WebView controllers.
            timer.Start(); updater.Start();
            if (model.LoadError is not null) Notice(model.LoadError);
        } catch (WebView2RuntimeNotFoundException) {
            ShowRuntimeHelp();
        } catch (Exception error) { Report(error, "Starting OpenWall"); }
    }

    private void ShowRuntimeHelp() {
        browser.Visible = false;
        var label = new Label { Dock = DockStyle.Top, Height = 110, Padding = new(25), Text = "OpenWall needs Microsoft Edge WebView2 Runtime. Install the Evergreen Runtime from Microsoft, then reopen OpenWall.", ForeColor = Color.White, BackColor = Color.FromArgb(16,19,22) };
        var button = new Button { Dock = DockStyle.Top, Height = 45, Text = "Open Microsoft WebView2 download page" };
        button.Click += (_, _) => Process.Start(new ProcessStartInfo("https://developer.microsoft.com/microsoft-edge/webview2/") { UseShellExecute = true });
        Controls.Add(button); Controls.Add(label);
    }

    private void Notice(string text) {
        if (ready && browser.CoreWebView2 is not null) browser.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new { notice = text }));
        else MessageBox.Show(this, text, "OpenWall", MessageBoxButtons.OK, MessageBoxIcon.Information);
    }
    private void Report(Exception error, string operation) {
        var details = operation + Environment.NewLine + error;
        try { File.WriteAllText(Path.Combine(root, "last-error.txt"), details[..Math.Min(details.Length, 8192)]); } catch (IOException) { } catch (UnauthorizedAccessException) { }
        Notice(operation + ": " + error.Message);
    }

    private string Status => model.State.Assignments.Count == 0 ? "Ready when you are"
        : model.State.ManualPause ? "Paused by you" : locked ? "Session locked" : sleeping ? "Display asleep"
        : model.State.PauseOnBattery && onBattery ? "Paused on battery"
        : model.State.PauseInFullScreen && fullScreen ? "Paused in full screen" : "Wallpaper is live";

    private void UpdatePause() {
        onBattery = SystemInformation.PowerStatus.PowerLineStatus == PowerLineStatus.Offline;
        fullScreen = model.State.PauseInFullScreen && NativeDesktop.FullScreenActive();
        model.SetPaused(model.State.ManualPause || sleeping || locked || (model.State.PauseOnBattery && onBattery)
            || (model.State.PauseInFullScreen && fullScreen), Connected);
    }

    private void SendState() {
        if (!ready || browser.CoreWebView2 is null) return;
        model.Checkpoint(); model.Anchor(Connected);
        browser.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new {
            state = model.State, wallpapers = model.Wallpapers.Select(w => new {
                w.Id, w.Name, w.Filename, w.Photo, w.PixelWidth, w.PixelHeight, qualityBusy = qualityJobs.ContainsKey(w.Id), thumbnail = thumbnails.Name(w.Id), thumbnailRevision = thumbnails.Revision(w.Id)
            }), target, status = Status,
            paused = model.Paused, importing, folderIssue, suggestedFolder = FolderMedia.SuggestedFolder, version = UpdateService.CurrentVersion, update = updater.Snapshot,
            sentAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
            displays = Screen.AllScreens.Select((s, i) => new { id = s.DeviceName, name = "Display " + (i + 1) + (s.Primary ? " · Main" : "") })
        }, PlaylistModel.Json));
    }

    private void SaveThumbnail(JsonElement data) {
        if (!data.TryGetProperty("id", out var idValue) || !data.TryGetProperty("jpeg", out var jpegValue)) return;
        var id = idValue.GetString();
        if (id is null || !model.State.Videos.Any(w => w.Id == id)) return;
        try {
            if (thumbnails.Store(id, jpegValue.GetString() ?? "")) SendState();
        } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }

    private string? CurrentQualityName(Wallpaper? item) => item is null ? null : qualityCache.CachedName(item, model.State.VideoQuality.GetValueOrDefault(item.Id));
    private HashSet<string> ProtectedQualityFiles() => model.State.VideoQuality
        .Where(p => p.Value > 0 && Guid.TryParse(p.Key, out _)).Select(p => VideoQualityPolicy.CopyName(p.Key, p.Value))
        .Concat(desktops.Values.Select(w => w.QualityFilename).OfType<string>()).ToHashSet();
    private async Task RefreshVideoDimensions() {
        foreach (var item in model.State.Videos.Where(item => item.IsVideo).ToArray()) {
            try {
                var updated = await VideoQualityCache.Probe(item, Media);
                int index = model.State.Videos.FindIndex(w => w.Id == item.Id);
                if (index >= 0) model.State.Videos[index] = updated;
            } catch { /* Unsupported/missing metadata leaves Original quality available. */ }
        }
        if (quitting) return;
        await gate.WaitAsync();
        try { if (quitting) return; model.Save(); SendState(); await Restore(); }
        catch (Exception error) { Report(error, "Reading video dimensions"); }
        finally { gate.Release(); }
    }
    private void QueueQuality(Wallpaper item) {
        int height = model.State.VideoQuality.GetValueOrDefault(item.Id);
        if (quitting || qualityJobs.ContainsKey(item.Id) || !VideoQualityPolicy.NeedsCopy(item, height) || CurrentQualityName(item) is not null) return;
        var cancellation = new CancellationTokenSource(); qualityJobs[item.Id] = cancellation;
        SendState(); _ = PrepareQuality(item, height, cancellation);
    }
    private async Task PrepareQuality(Wallpaper item, int height, CancellationTokenSource cancellation) {
        string? failure = null;
        try { await qualityCache.Prepare(item, height, Media, ProtectedQualityFiles, cancellation.Token); }
        catch (OperationCanceledException) { }
        catch (Exception error) { failure = "Could not prepare " + height + "p: " + error.Message; }
        try {
            if (quitting || cancellation.IsCancellationRequested || qualityJobs.GetValueOrDefault(item.Id) != cancellation) return;
            await gate.WaitAsync();
            try {
                if (quitting || cancellation.IsCancellationRequested || qualityJobs.GetValueOrDefault(item.Id) != cancellation) return;
                qualityJobs.Remove(item.Id);
                if (failure is not null) { model.State.VideoQuality[item.Id] = 0; Notice(failure + " Original quality is available."); }
                model.Save(); await Restore(); SendState();
            } finally { gate.Release(); }
        } catch (Exception error) { if (!quitting) Report(error, "Applying video quality"); }
        finally { cancellation.Dispose(); }
    }

    private async Task Command(string command, JsonElement data = default) {
        if (command == "checkUpdate") { await updater.Check(); return; }
        if (command == "downloadUpdate") { await updater.Download(); return; }
        if (command == "installUpdate") { if (await updater.Install()) Quit(); return; }
        if (!await gate.WaitAsync(0)) return;
        try {
            string Arg(string name) => data.ValueKind == JsonValueKind.Object && data.TryGetProperty(name, out var property) ? property.ToString() : "";
            model.Checkpoint();
            switch (command) {
            case "ready":
                ready = true; _ = RefreshVideoDimensions(); _ = RestorePhotoThumbnails(); _ = ScanFolder();
                break;
            case "import": ChooseMedia(); break;
            case "defaultFolder": SetFolder(FolderMedia.SuggestedFolder, create: true); break;
            case "chooseFolder": ChooseFolder(); break;
            case "refreshFolder": _ = ScanFolder(retry: true); break;
            case "apply": model.Apply(Arg("id"), Targets); break;
            case "add": model.Add(Arg("id")); break;
            case "addAll": foreach (var item in model.Wallpapers) model.Add(item.Id); break;
            case "duration": model.SetDuration(Arg("id"), int.Parse(Arg("seconds"))); break;
            case "move": model.Move(Arg("id"), int.Parse(Arg("direction"))); break;
            case "removeEntry": model.RemoveEntry(Arg("id")); break;
            case "start":
                if (model.State.Playlist.FirstOrDefault() is { } first) model.Apply(first.WallpaperId, Targets);
                break;
            case "stopPlaylist": foreach (var screen in Targets) model.State.Playback.Remove(screen); break;
            case "previous": foreach (var screen in Targets) model.Previous(screen); break;
            case "shuffle": model.SetShuffle(!model.State.ShuffleEnabled); break;
            case "next": foreach (var screen in Targets) model.Next(screen); break;
            case "pause": model.State.ManualPause = !model.State.ManualPause; break;
            case "stop": model.State.Playback.Clear(); model.State.Assignments.Clear(); break;
            case "battery": model.State.PauseOnBattery = Arg("value") == "true"; break;
            case "fullscreen": model.State.PauseInFullScreen = Arg("value") == "true"; break;
            case "motionFPS":
                if (int.TryParse(Arg("value"), out var fps) && VideoQualityPolicy.FrameRates.Contains(fps)) model.State.MotionFPS = fps;
                break;
            case "videoQuality":
                var qualityItem = model.State.Videos.FirstOrDefault(w => w.Id == Arg("id"));
                if (qualityItem?.IsVideo == true && int.TryParse(Arg("value"), out var height) && VideoQualityPolicy.Options(qualityItem.PixelWidth, qualityItem.PixelHeight).Contains(height)) {
                    if (qualityJobs.Remove(qualityItem.Id, out var previousJob)) previousJob.Cancel();
                    model.State.VideoQuality[qualityItem.Id] = height; QueueQuality(qualityItem);
                }
                break;
            case "speed":
                var speed = double.Parse(Arg("value"), System.Globalization.CultureInfo.InvariantCulture);
                if (new[] { 0.5, 1, 1.5, 2 }.Contains(speed)) model.State.Speed = speed;
                break;
            case "target": if (Arg("id") == "all" || Connected.Contains(Arg("id"))) target = Arg("id"); break;
            case "removeVideo": RemoveVideo(Arg("id")); break;
            case "installSaver": ScreenSaver.Install(); break;
            case "saverSettings": ScreenSaver.Settings(); break;
            case "lockImage": await SetLockImage(); break;
            case "quit": Quit(); return;
            }
            UpdatePause();
            await Restore();
        } catch (Exception error) { Report(error, "Updating wallpaper"); }
        finally {
            // A desktop/codec failure must not hide the library or prevent previews.
            if (!quitting) {
                try { model.Save(); SendState(); } catch (Exception error) { Report(error, "Saving library"); }
            }
            gate.Release();
        }
    }

    private async Task RestorePhotoThumbnails() {
        bool changed = false;
        foreach (var photo in model.State.Videos.Where(item => item.Photo && item.Filename is not null).ToArray()) {
            if (quitting) return;
            if (photo.Filename != Path.GetFileName(photo.Filename) || thumbnails.Name(photo.Id) is not null) continue;
            try {
                await Task.Run(() => FolderMedia.RestorePreview(Path.Combine(Media, photo.Filename!), thumbnails, photo.Id));
                if (!model.State.Videos.Any(item => item.Id == photo.Id)) thumbnails.Remove(photo.Id);
                else changed = true;
            } catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException or System.Runtime.InteropServices.ExternalException) { }
        }
        if (changed && !quitting) SendState();
    }

    private void ChooseFolder() {
        if (folderScanning) return;
        using var picker = new FolderBrowserDialog {
            Description = "Choose your wallpaper folder",
            UseDescriptionForTitle = true,
            SelectedPath = model.State.MediaFolder ?? FolderMedia.SuggestedFolder
        };
        if (picker.ShowDialog(this) == DialogResult.OK) SetFolder(picker.SelectedPath);
    }

    private void SetFolder(string path, bool create = false) {
        if (folderScanning) return;
        var previous = model.State.MediaFolder;
        try {
            if (create) Directory.CreateDirectory(path);
            var folder = FolderMedia.CheckFolder(path, root);
            _ = Directory.EnumerateFileSystemEntries(folder).FirstOrDefault();
            model.State.MediaFolder = folder;
            model.Save();
            failedFolderImports.Clear();
            _ = ScanFolder();
        } catch (Exception error) when (error is IOException or UnauthorizedAccessException) {
            model.State.MediaFolder = previous;
            folderIssue = "Could not use the wallpaper folder: " + error.Message;
            SendState();
        }
    }

    private void ChooseMedia() {
        if (folderScanning || model.State.MediaFolder is not { } folder) return;
        using var picker = new System.Windows.Forms.OpenFileDialog {
            Title = "Import photo and video wallpapers", Multiselect = true, Filter = FolderMedia.PickerFilter,
            InitialDirectory = folder
        };
        if (picker.ShowDialog(this) == DialogResult.OK) _ = ScanFolder(selected: picker.FileNames);
    }

    private async Task ScanFolder(bool retry = false, string[]? selected = null) {
        if (folderScanning || quitting || model.State.MediaFolder is not { } directory) return;
        if (retry) failedFolderImports.Clear();
        folderScanning = true;
        var originalIssue = folderIssue;
        var errors = new List<string>();
        bool changed = false;
        if (selected is not null) { importing = true; SendState(); }
        try {
            var items = await Task.Run(() => FolderMedia.List(FolderMedia.CheckFolder(directory, root)));
            folderIssue = null;
            var queue = new List<FolderMedia>();
            var requested = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var path in selected ?? []) {
                try {
                    var item = await Task.Run(() => FolderMedia.Stage(path, directory));
                    if (requested.Add(item.Path)) queue.Add(item);
                } catch (Exception error) when (error is IOException or UnauthorizedAccessException) {
                    errors.Add(Path.GetFileName(path) + ": " + error.Message);
                }
            }
            queue.AddRange(items.Where(item => !requested.Contains(item.Path)));
            foreach (var source in queue) {
                if (quitting) break;
                if (model.State.FolderImports.GetValueOrDefault(source.Path) == source.Stamp) continue;
                bool manual = requested.Contains(source.Path);
                if (!manual && (failedFolderImports.GetValueOrDefault(source.Path) == source.Stamp ||
                    DateTime.UtcNow - File.GetLastWriteTimeUtc(source.Path) < TimeSpan.FromSeconds(2))) continue;
                var id = Guid.NewGuid().ToString("N");
                var filename = id + (source.IsPhoto ? ".jpg" : Path.GetExtension(source.Path).ToLowerInvariant());
                var destination = Path.Combine(Media, filename);
                try {
                    var item = new Wallpaper(id, Path.GetFileNameWithoutExtension(source.Path), filename, Photo: source.IsPhoto);
                    if (source.IsPhoto) await Task.Run(() => source.SavePhoto(destination, thumbnails, id));
                    else {
                        await Task.Run(() => File.Copy(source.Path, destination));
                        try { item = await VideoQualityCache.Probe(item, Media); } catch { /* WebView2 may still play this codec. */ }
                    }
                    if (quitting || FolderMedia.Read(source.Path)?.Stamp != source.Stamp)
                        throw new IOException("The file changed during import. OpenWall will retry when it settles.");
                    var previous = model.State.FolderImports.GetValueOrDefault(source.Path);
                    model.State.Videos.Add(item);
                    model.State.FolderImports[source.Path] = source.Stamp;
                    try { model.Save(); }
                    catch {
                        model.State.Videos.Remove(item);
                        if (previous is null) model.State.FolderImports.Remove(source.Path);
                        else model.State.FolderImports[source.Path] = previous;
                        throw;
                    }
                    failedFolderImports.Remove(source.Path);
                    changed = true;
                } catch (Exception error) {
                    try { File.Delete(destination); thumbnails.Remove(id); }
                    catch (Exception cleanup) when (cleanup is IOException or UnauthorizedAccessException) { }
                    failedFolderImports[source.Path] = source.Stamp;
                    if (manual || retry) errors.Add(Path.GetFileName(source.Path) + ": " + error.Message);
                }
            }
        } catch (Exception error) when (error is IOException or UnauthorizedAccessException) {
            folderIssue = "Wallpaper folder unavailable. Check that it is connected, or choose another folder.";
            if (selected is not null || retry) errors.Add(error.Message);
        } finally {
            importing = false;
            folderScanning = false;
            nextFolderScan = Environment.TickCount64 + 10_000;
            if (!quitting) {
                if (changed || originalIssue != folderIssue || selected is not null || retry) SendState();
                if (errors.Count > 0) Notice(string.Join(Environment.NewLine, errors));
            }
        }
    }

    private async Task SetLockImage() {
        var form = Targets.Select(id => desktops.GetValueOrDefault(id)).FirstOrDefault(f => f is not null);
        if (form is null) { Notice("Click a wallpaper first, then choose Use current wallpaper as lock-screen image."); return; }
        var cache = Path.Combine(root, "LockScreen"); Directory.CreateDirectory(cache);
        var path = Path.Combine(cache, Guid.NewGuid().ToString("N") + ".png");
        await form.CaptureImage(path);
        var file = await global::Windows.Storage.StorageFile.GetFileFromPathAsync(path);
        await global::Windows.System.UserProfile.LockScreen.SetImageFileAsync(file);
        foreach (var old in Directory.GetFiles(cache, "*.png").Where(f => f != path)) File.Delete(old);
        Notice("Lock-screen image updated from your current wallpaper. Windows uses a still image on its sign-in screen.");
    }

    private void RemoveVideo(string id) {
        var item = model.State.Videos.FirstOrDefault(w => w.Id == id);
        if (item?.Filename is null) return;
        foreach (var entry in model.State.Playlist.Where(e => e.WallpaperId == id).ToArray()) model.RemoveEntry(entry.Id);
        foreach (var screen in model.State.Assignments.Where(p => p.Value == id).Select(p => p.Key).ToArray()) {
            model.State.Assignments.Remove(screen); model.State.Playback.Remove(screen);
        }
        if (qualityJobs.Remove(id, out var job)) job.Cancel();
        model.State.VideoQuality.Remove(id); qualityCache.Remove(id);
        model.State.Videos.Remove(item);
        thumbnails.Remove(id);
        File.Delete(Path.Combine(Media, item.Filename));
    }

    private async Task Restore() {
        if (environment is null) return;
        var screens = Screen.AllScreens.ToDictionary(s => s.DeviceName);
        foreach (var id in desktops.Keys.ToArray()) {
            if (!screens.ContainsKey(id) || !model.State.Assignments.ContainsKey(id)
                || desktops[id].WallpaperId != model.State.Assignments[id]
                || desktops[id].QualityFilename != CurrentQualityName(model.Wallpapers.FirstOrDefault(w => w.Id == model.State.Assignments[id]))
                || !NativeDesktop.DesktopHostAlive(desktops[id])) {
                desktops[id].Dispose(); desktops.Remove(id);
            }
        }
        foreach (var (screenId, id) in model.State.Assignments) {
            if (!screens.TryGetValue(screenId, out var screen)) continue;
            if (!desktops.TryGetValue(screenId, out var form)) {
                var item = model.Wallpapers.FirstOrDefault(w => w.Id == id);
                if (item is null) continue;
                if (item.Filename is not null && !File.Exists(Path.Combine(Media, item.Filename))) continue;
                form = new(item);
                try { await form.Initialize(environment, Media, screen, model.Paused, model.State.Speed, model.State.MotionFPS, CurrentQualityName(item), Notice); desktops[screenId] = form; }
                catch { form.Dispose(); throw; }
            }
            await form.SetPlayback(model.Paused, model.State.Speed, model.State.MotionFPS);
            var video = model.State.Videos.FirstOrDefault(w => w.Id == id);
            if (video is not null) QueueQuality(video);
        }
    }

    private async Task Poll() {
        if (quitting || !ready || !await gate.WaitAsync(0)) return;
        if (Environment.TickCount64 >= nextFolderScan) _ = ScanFolder();
        try {
            var previousStatus = Status;
            UpdatePause();
            bool advanced = model.Tick(Connected);
            await Restore();
            if (advanced) model.Save();
            if (advanced || previousStatus != Status) SendState();
        } catch (Exception error) { timer.Stop(); Report(error, "Refreshing wallpaper"); }
        finally { gate.Release(); }
    }
    private void PowerChanged(object sender, PowerModeChangedEventArgs e) {
        if (quitting || !IsHandleCreated) return;
        BeginInvoke(async () => { sleeping = e.Mode == PowerModes.Suspend; await Poll(); });
    }
    private void SessionChanged(object sender, SessionSwitchEventArgs e) {
        if (!quitting && IsHandleCreated) BeginInvoke(async () => {
            if (e.Reason == SessionSwitchReason.SessionLock) locked = true;
            if (e.Reason == SessionSwitchReason.SessionUnlock) locked = false;
            await Poll();
        });
    }
    private void DisplaysChanged(object? sender, EventArgs e) {
        if (!quitting && IsHandleCreated) BeginInvoke(async () => { foreach (var form in desktops.Values) form.Dispose(); desktops.Clear(); await Poll(); SendState(); });
    }
    private void Quit() {
        quitting = true; foreach (var job in qualityJobs.Values) job.Cancel(); qualityJobs.Clear(); timer.Stop(); model.Checkpoint(); model.Save();
        foreach (var form in desktops.Values) form.Dispose(); desktops.Clear();
        SystemEvents.PowerModeChanged -= PowerChanged;
        SystemEvents.DisplaySettingsChanged -= DisplaysChanged;
        SystemEvents.SessionSwitch -= SessionChanged;
        tray.Visible = false; tray.Dispose();
        Application.Exit();
    }
    protected override void Dispose(bool disposing) {
        if (disposing) { updater.Dispose(); timer.Dispose(); tray.Dispose(); browser.Dispose(); }
        base.Dispose(disposing);
    }
}

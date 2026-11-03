using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace OpenWall.Windows;
public record ReleaseAsset(string Name, string Platform, string Arch, string Url, string Sha256, long Size);
public record ReleaseManifest(string Version, string? Notes, List<ReleaseAsset> Assets);
public static class UpdatePolicy {
    public const string ManifestUrl = "https://github.com/satwik404-eng/OpenWall/releases/latest/download/update-manifest.json";
    public static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    public static readonly string[] DisposableCaches = ["Browser", "ScreenSaverBrowser", "VideoQuality", "Thumbnails"];
    public static bool ValidVersion(string value) => Regex.IsMatch(value, @"^\d+\.\d+\.\d+$", RegexOptions.CultureInvariant) && Version.TryParse(value, out _);
    public static bool IsNewer(string candidate, string installed) => ValidVersion(candidate) && ValidVersion(installed) && Version.Parse(candidate) > Version.Parse(installed);
    public static ReleaseAsset Validate(ReleaseManifest manifest, string platform, string arch) {
        if (!ValidVersion(manifest.Version)) throw new InvalidDataException("The release version is invalid.");
        var matches = manifest.Assets.Where(a => a.Platform == platform && a.Arch == arch).ToArray();
        if (matches.Length != 1) throw new InvalidDataException("This release has no compatible installer for this computer.");
        var asset = matches[0];
        var name = platform == "macos" ? $"OpenWall-macOS-{arch}.dmg" : $"OpenWall-Windows-{arch}-Setup.exe";
        var expected = $"https://github.com/satwik404-eng/OpenWall/releases/download/v{manifest.Version}/{name}";
        if (asset.Name != name || asset.Url != expected || asset.Size <= 1024 || asset.Size > 2_147_483_648 || !Regex.IsMatch(asset.Sha256, "^[a-fA-F0-9]{64}$"))
            throw new InvalidDataException("The installer information could not be verified.");
        return asset;
    }
    public static async Task Verify(string path, ReleaseAsset asset, CancellationToken cancellation = default) {
        await using var file = File.OpenRead(path);
        if (file.Length != asset.Size) throw new InvalidDataException("The download is incomplete. Your current app is unchanged.");
        var hash = await SHA256.HashDataAsync(file, cancellation);
        if (!Convert.ToHexString(hash).Equals(asset.Sha256, StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("The installer checksum does not match. Your current app is unchanged.");
    }
    public static bool ClearCaches(string root) {
        bool complete = true;
        foreach (var name in DisposableCaches) {
            var path = Path.Combine(root, name);
            if (Directory.Exists(path) && (File.GetAttributes(path) & FileAttributes.ReparsePoint) == 0) {
                try { Directory.Delete(path, true); } catch (IOException) { complete = false; } catch (UnauthorizedAccessException) { complete = false; }
            }
        }
        return complete;
    }
}

public sealed class UpdateCadence {
    public static readonly TimeSpan Interval = TimeSpan.FromHours(5);
    public bool Online { get; private set; }
    public DateTimeOffset? NextCheckAt { get; private set; }
    public bool ConnectivityChanged(bool available) {
        bool reconnected = available && !Online;
        Online = available;
        if (!available) NextCheckAt = null;
        return reconnected;
    }
    public void Completed(DateTimeOffset now) { NextCheckAt = Online ? now + Interval : null; }
    public bool Due(DateTimeOffset now) => Online && NextCheckAt is not null && now >= NextCheckAt;
}

using System.Drawing.Drawing2D;
using System.Drawing.Imaging;

namespace OpenWall.Windows;

internal sealed record FolderMedia(string Path, string Stamp) {
    public const string PickerFilter = "Photos and videos|*.jpg;*.jpeg;*.png;*.bmp;*.tif;*.tiff;*.mp4;*.webm;*.m4v;*.mov;*.avi;*.wmv;*.mpg;*.mpeg;*.mkv";
    private static readonly HashSet<string> PhotoExtensions = new(StringComparer.OrdinalIgnoreCase) {
        ".jpg", ".jpeg", ".png", ".bmp", ".tif", ".tiff"
    };
    private static readonly HashSet<string> VideoExtensions = new(StringComparer.OrdinalIgnoreCase) {
        ".mp4", ".webm", ".m4v", ".mov", ".avi", ".wmv", ".mpg", ".mpeg", ".mkv"
    };

    public static string SuggestedFolder {
        get {
            var pictures = Environment.GetFolderPath(Environment.SpecialFolder.MyPictures, Environment.SpecialFolderOption.DoNotVerify);
            if (string.IsNullOrEmpty(pictures))
                pictures = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Pictures");
            return System.IO.Path.Combine(pictures, "OpenWall");
        }
    }

    public bool IsPhoto => PhotoExtensions.Contains(System.IO.Path.GetExtension(Path));

    public static FolderMedia? Read(string path) {
        var file = new FileInfo(path);
        if (file.Name.StartsWith('.') || (!PhotoExtensions.Contains(file.Extension) && !VideoExtensions.Contains(file.Extension))) return null;
        if (!file.Exists || (file.Attributes & (FileAttributes.Directory | FileAttributes.ReparsePoint | FileAttributes.Hidden)) != 0 || file.Length == 0) return null;
        return new(path, $"{file.Length}:{file.LastWriteTimeUtc.Ticks}");
    }

    public static string CheckFolder(string path, string libraryRoot) {
        var directory = new DirectoryInfo(path);
        var resolved = (DirectoryInfo?)directory.ResolveLinkTarget(true) ?? directory;
        var fullPath = System.IO.Path.TrimEndingDirectorySeparator(resolved.FullName);
        var relative = System.IO.Path.GetRelativePath(libraryRoot, fullPath);
        if (relative == "." || (!System.IO.Path.IsPathRooted(relative) && relative != ".." &&
            !relative.StartsWith(".." + System.IO.Path.DirectorySeparatorChar, StringComparison.Ordinal))) {
            throw new IOException("Choose a folder outside OpenWall’s internal library.");
        }
        if (!resolved.Exists) throw new DirectoryNotFoundException("The wallpaper folder is unavailable.");
        return fullPath;
    }

    public static FolderMedia[] List(string folder) =>
        Directory.EnumerateFiles(folder).Order(StringComparer.OrdinalIgnoreCase)
            .Select(Read).OfType<FolderMedia>().ToArray();

    public static FolderMedia Stage(string source, string folder) {
        var input = Read(source) ?? throw new IOException("Choose a supported photo or video.");
        var file = new FileInfo(source);
        if (string.Equals(file.DirectoryName, folder, StringComparison.OrdinalIgnoreCase)) return input;
        var temporary = System.IO.Path.Combine(folder, ".openwall-" + Guid.NewGuid().ToString("N"));
        try {
            File.Copy(source, temporary);
            File.SetAttributes(temporary, FileAttributes.Normal);
            for (int number = 1; number <= 1000; number++) {
                var name = System.IO.Path.GetFileNameWithoutExtension(source) + (number == 1 ? "" : $" ({number})");
                var destination = System.IO.Path.Combine(folder, name + file.Extension);
                try { File.Move(temporary, destination); }
                catch (IOException) when (File.Exists(destination) || Directory.Exists(destination)) { continue; }
                return Read(destination) ?? throw new IOException("Could not read the copied file.");
            }
            throw new IOException("Could not save a unique file in the wallpaper folder.");
        } finally { File.Delete(temporary); }
    }

    public void SavePhoto(string destination, ThumbnailCache thumbnails, string id) {
        using var stream = File.OpenRead(Path);
        using var image = Image.FromStream(stream, true, true);
        if ((long)image.Width * image.Height > 100_000_000)
            throw new IOException("Choose a photo that is 100 megapixels or smaller.");
        if (image.PropertyIdList.Contains(0x0112) && image.GetPropertyItem(0x0112)?.Value is { Length: >= 2 } orientation) {
            image.RotateFlip(BitConverter.ToUInt16(orientation) switch {
                2 => RotateFlipType.RotateNoneFlipX,
                3 => RotateFlipType.Rotate180FlipNone,
                4 => RotateFlipType.Rotate180FlipX,
                5 => RotateFlipType.Rotate90FlipX,
                6 => RotateFlipType.Rotate90FlipNone,
                7 => RotateFlipType.Rotate270FlipX,
                8 => RotateFlipType.Rotate270FlipNone,
                _ => RotateFlipType.RotateNoneFlipNone
            });
        }
        using var wallpaper = Resize(image, 5120);
        wallpaper.Save(destination, ImageFormat.Jpeg);
        SavePreview(wallpaper, thumbnails, id);
    }

    public static void RestorePreview(string path, ThumbnailCache thumbnails, string id) {
        using var image = Image.FromFile(path);
        SavePreview(image, thumbnails, id);
    }

    private static void SavePreview(Image image, ThumbnailCache thumbnails, string id) {
        using var preview = Resize(image, 480);
        using var data = new MemoryStream();
        preview.Save(data, ImageFormat.Jpeg);
        if (!thumbnails.Store(id, Convert.ToBase64String(data.ToArray())))
            throw new IOException("Could not save the photo preview.");
    }

    private static Bitmap Resize(Image image, int maxSize) {
        var scale = Math.Min(1, maxSize / (double)Math.Max(image.Width, image.Height));
        var resized = new Bitmap(Math.Max(1, (int)Math.Round(image.Width * scale)),
            Math.Max(1, (int)Math.Round(image.Height * scale)), PixelFormat.Format24bppRgb);
        using var graphics = Graphics.FromImage(resized);
        graphics.Clear(Color.Black);
        graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
        graphics.DrawImage(image, 0, 0, resized.Width, resized.Height);
        return resized;
    }
}

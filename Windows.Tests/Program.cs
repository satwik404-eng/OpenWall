using OpenWall.Windows;
var temp = Path.Combine(Path.GetTempPath(), "openwall-tests-" + Guid.NewGuid());
double clock = 0;
var file = Path.Combine(temp, "library.json");
var m = new PlaylistModel(file, () => clock);
void Check(bool test, string message) { if (!test) throw new Exception(message); Console.WriteLine("PASS " + message); }
Check(VideoQualityPolicy.Options(3840,2160).SequenceEqual(new[] {1080,1440,2160}), "4K offers 1080p, 1440p and 4K");
Check(VideoQualityPolicy.Options(2560,1440).SequenceEqual(new[] {1080,1440}), "1440p offers 1080p and 1440p without upscaling");
Check(VideoQualityPolicy.Options(2160,3840).SequenceEqual(new[] {1080,1440,2160}), "Portrait resolution choices preserve orientation");
Check(VideoQualityPolicy.Options(1280,720).SequenceEqual(new[] {0}), "Low resolution sources keep Original quality");
foreach(var fps in new[] {24,60,120}) { m.State.MotionFPS=fps; m.Save(); Check(new PlaylistModel(file).State.MotionFPS==fps, "Frame rate " + fps + " persists"); }
var qualityId=Guid.NewGuid().ToString("N"); m.State.Videos.Add(new(qualityId,"fixture","fixture.mp4",3840,2160)); m.State.VideoQuality[qualityId]=1440; m.Save();
Check(new PlaylistModel(file).State.VideoQuality[qualityId]==1440,"Per-video quality persists");
m.State.MotionFPS=999; m.Save(); Check(new PlaylistModel(file).State.MotionFPS==60,"Invalid frame rate resets safely");
m.State.Videos.RemoveAll(v => v.Id == qualityId); m.State.VideoQuality.Remove(qualityId); m.State.MotionFPS=60; m.Save();
var mediaStateFile = Path.Combine(temp, "media-library.json");
Directory.CreateDirectory(temp);
File.WriteAllText(mediaStateFile, """{"videos":[{"id":"video","name":"Existing video","filename":"old.mov"}]}""");
var mediaModel = new PlaylistModel(mediaStateFile);
Check(mediaModel.State.MediaFolder is null && mediaModel.State.Videos.Single().IsVideo, "Existing videos load before folder setup");
mediaModel.State.MediaFolder = Path.Combine(temp, "Wallpaper folder");
mediaModel.State.FolderImports.Add(Path.Combine(mediaModel.State.MediaFolder, "Mountain.png"), "fixture-stamp");
var photo = new Wallpaper("photo", "Mountain", "mountain.jpg", 3840, 2160, Photo: true);
mediaModel.State.Videos.Add(photo);
mediaModel.Add(photo.Id); mediaModel.Apply(photo.Id, ["screen"]); mediaModel.Save();
var mediaReload = new PlaylistModel(mediaStateFile);
Check(mediaReload.State.MediaFolder == mediaModel.State.MediaFolder && mediaReload.State.FolderImports.Count == 1
    && mediaReload.State.Videos.Last().Photo && mediaReload.State.Assignments["screen"] == photo.Id
    && !VideoQualityPolicy.NeedsCopy(photo, 1080), "Folder, photo, and photo playlist assignment persist without video-quality conversion");
string[] screens = ["main", "other"];
Check(PlaylistModel.Durations.SequenceEqual(new[] { 86400,21600,10800,3600,1800,300,0 }), "All seven requested durations");
Check(m.Wallpapers.Count() == 89 && m.Wallpapers.Select(w => w.Id).Distinct().Count() == 89, "89 unique original motion wallpapers");
m.Add("aurora"); m.Add("dusk"); m.Add("aurora");
Check(m.State.Playlist.Count == 2, "Playlist prevents duplicates");
var a = m.State.Playlist[0].Id; var b = m.State.Playlist[1].Id;
m.SetDuration(a, 300); m.SetDuration(b, 0); m.Apply("aurora", screens); m.Anchor(screens);
Check(m.State.Assignments.Values.All(id => id == "aurora"), "Click applies immediately to both displays");
clock = 100; m.SetPaused(true, screens); clock = 900; m.Tick(screens);
Check(m.State.Playback["main"].Remaining == 200, "Pause freezes countdown");
m.SetPaused(false, screens); clock = 1101; m.Tick(screens);
Check(m.State.Assignments["main"] == "dusk" && m.State.Playback["main"].Remaining == null, "Expiry advances to Forever");
clock = 999999; m.Tick(screens); Check(m.State.Assignments["main"] == "dusk", "Forever never advances automatically");
m.Next("main"); Check(m.State.Assignments["main"] == "aurora", "Next wraps in order");
m.Move(b, -1); Check(m.State.Playlist[0].Id == b, "Reordering updates playlist");
m.Apply("ember", ["main"]); Check(!m.State.Playback.ContainsKey("main") && m.State.Playback.ContainsKey("other"), "Click outside playlist stops rotation only on target display");
m.RemoveEntry(b); Check(m.State.Assignments["other"] == "aurora", "Removing active entry advances to next");
m.Apply("aurora", ["main"]); m.Anchor(screens); clock += 15; m.Checkpoint(); m.Save();
var saved = new PlaylistModel(file); Check(saved.State.Playback["main"].Remaining == 285, "Remaining time persists");
m.SetDuration(a, 0); Check(m.State.Playback["main"].Remaining == null, "Duration changes affect active playback");
try { m.SetDuration(a, 123); throw new Exception("Invalid duration accepted"); } catch (InvalidOperationException) { Console.WriteLine("PASS Invalid durations rejected"); }
var display = new ScreenRect(0, 0, 1920, 1080);
bool Full(ScreenRect rect, string cls = "VideoPlayer", bool own = false, bool visible = true,
    bool minimized = false, bool cloaked = false, bool caption = false, ScreenRect? monitor = null)
    => FullScreenPolicy.ShouldPause(rect, monitor ?? display, cls, own, visible, minimized, cloaked, caption);
Check(!Full(new(200, 100, 1200, 800)), "Ordinary window keeps wallpaper playing");
Check(!Full(new(0, 30, 1920, 1040), caption: true), "Maximized client with visible taskbar keeps playing");
Check(!Full(display, caption: true), "Captioned maximized window with auto-hidden taskbar keeps playing");
Check(!Full(display, own: true), "OpenWall's own display-sized window cannot pause itself");
foreach (var cls in new[] { "Progman", "WorkerW", "SHELLDLL_DefView", "Shell_TrayWnd", "Shell_SecondaryTrayWnd" })
    Check(!Full(display, cls), "Desktop/shell window is ignored: " + cls);
Check(!Full(display, visible: false) && !Full(display, minimized: true) && !Full(display, cloaked: true), "Hidden, minimized and other-desktop windows are ignored");
Check(Full(display), "Borderless full-screen video/game pauses playback");
Check(Full(new(1, 1, 1919, 1079)), "Two-pixel full-screen tolerance");
Check(!Full(new(0, 0, 1920, 1040)), "Borderless work-area window is not full screen");
Check(Full(new(-1920, -1080, 0, 0), monitor: new(-1920, -1080, 0, 0)), "Full screen works on a display above and left of main");
Check(!Full(new(0, 0, 0, 0)) && !Full(display, monitor: new(0, 0, 0, 0)), "Invalid rectangles do not pause");
var cacheRoot = Path.Combine(temp, "Thumbnails");
var cache = new ThumbnailCache(cacheRoot);
var videoId = Guid.NewGuid().ToString("N");
var staleId = Guid.NewGuid().ToString("N");
var jpegEnvelope = Convert.ToBase64String(new byte[] { 0xff, 0xd8, 1, 2, 3, 0xff, 0xd9 });
Check(cache.Store(videoId, jpegEnvelope) && cache.Name(videoId) == videoId + ".jpg", "Thumbnail cache writes an imported video's JPEG payload");
Check(new ThumbnailCache(cacheRoot).Name(videoId) is not null, "Thumbnail cache survives restart without re-decoding");
File.WriteAllText(Path.Combine(cacheRoot, videoId + ".jpg"), "damaged cached preview");
Check(cache.Name(videoId) is null, "Damaged existing previews are marked for regeneration");
cache.Store(videoId, jpegEnvelope);
Check(!cache.Store("../outside", jpegEnvelope) && !cache.Store(videoId, "invalid")
    && !cache.Store(videoId, Convert.ToBase64String(new byte[ThumbnailCache.MaxBytes + 1])), "Malformed, oversized and unsafe thumbnail writes rejected");
cache.Store(staleId, jpegEnvelope);
File.WriteAllText(Path.Combine(cacheRoot, staleId + ".jpg.tmp"), "unfinished");
cache.Prune([videoId]);
Check(Directory.GetFiles(cacheRoot).Length == 1 && cache.Name(videoId) is not null, "Cache prunes obsolete previews and interrupted writes");
cache.Remove(videoId);
Check(cache.Name(videoId) is null, "Removing a video removes its preview");
Directory.Delete(temp, true);
Console.WriteLine("All Windows playlist, fullscreen and thumbnail-cache checks passed.");

// The updater operates on only disposable caches, never the durable library.
var updateRoot = Path.Combine(temp, "update-policy");
Directory.CreateDirectory(Path.Combine(updateRoot, "Media"));
byte[] retainedMedia = Enumerable.Repeat((byte)87, 4096).ToArray();
var importedPath = Path.Combine(updateRoot, "Media", "fixture.mp4");
File.WriteAllBytes(importedPath, retainedMedia);
var retainedLibrary = "{\"videos\":[\"fixture.mp4\"],\"playlist\":[\"saved\"]}";
File.WriteAllText(Path.Combine(updateRoot, "library.json"), retainedLibrary);
foreach (var name in UpdatePolicy.DisposableCaches) { Directory.CreateDirectory(Path.Combine(updateRoot, name)); File.WriteAllText(Path.Combine(updateRoot,name,"old-cache"), "old"); }
UpdatePolicy.ClearCaches(updateRoot);
Check(File.ReadAllBytes(importedPath).SequenceEqual(retainedMedia), "Update cleanup preserves imported video bytes and path");
Check(File.ReadAllText(Path.Combine(updateRoot,"library.json")) == retainedLibrary, "Update cleanup preserves library and playlists");
Check(UpdatePolicy.DisposableCaches.All(name => !Directory.Exists(Path.Combine(updateRoot,name))), "Only obsolete disposable caches are removed");
Check(UpdatePolicy.IsNewer("2.10.0", "2.9.0") && !UpdatePolicy.IsNewer("2.0.0", "2.0.0") && !UpdatePolicy.IsNewer("1.4.0", "2.0.0"), "Numeric version comparison prevents repeat updates and downgrades");
var digest = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(retainedMedia)).ToLowerInvariant();
var installerPath = Path.Combine(updateRoot, "fixture.exe"); File.WriteAllBytes(installerPath, retainedMedia);
var updateAsset = new ReleaseAsset("OpenWall-Windows-x64-Setup.exe", "windows", "x64", "https://github.com/satwik404-eng/OpenWall/releases/download/v2.0.0/OpenWall-Windows-x64-Setup.exe", digest, retainedMedia.Length);
_ = UpdatePolicy.Validate(new("2.0.0", null, [updateAsset]), "windows", "x64");
await UpdatePolicy.Verify(installerPath, updateAsset);
foreach (var wrong in new[] { updateAsset.Url.Replace("https://", "http://"), updateAsset.Url+"?redirect=evil", updateAsset.Url.Replace("satwik404-eng","other"), "file:///tmp/evil.exe" }) {
    bool rejected = false; try { _ = UpdatePolicy.Validate(new("2.0.0",null,[updateAsset with {Url=wrong}]), "windows","x64"); } catch (InvalidDataException) { rejected=true; }
    Check(rejected,"Untrusted installer URL rejected");
}
File.WriteAllBytes(installerPath, Enumerable.Repeat((byte)88, 4096).ToArray());
bool corruptRejected=false;try { await UpdatePolicy.Verify(installerPath,updateAsset); } catch(InvalidDataException) { corruptRejected=true; }
Check(corruptRejected,"Corrupt installer cannot be installed");
var cadence = new UpdateCadence(); var origin=DateTimeOffset.UnixEpoch;
Check(!cadence.ConnectivityChanged(false),"Offline launch does not check");
Check(cadence.ConnectivityChanged(true) && !cadence.ConnectivityChanged(true),"Reconnect checks exactly once");
cadence.Completed(origin);
Check(!cadence.Due(origin.AddHours(5).AddSeconds(-1)) && cadence.Due(origin.AddHours(5)),"Five-hour check boundary is exact");
cadence.Completed(origin.AddMinutes(10));
Check(cadence.NextCheckAt == origin.AddMinutes(310),"Post-download check resets the five-hour cycle");
cadence.ConnectivityChanged(false);
Check(cadence.NextCheckAt is null && !cadence.Due(origin.AddDays(9)),"Offline cancels future checks");
Check(cadence.ConnectivityChanged(true),"Return online triggers one refresh");
var playbackOrder = new PlaybackOrder(); string[] orderIds=["a","b","c","d","e"];var nowId="a";var seen=new HashSet<string>{nowId};
for(int i=1;i<orderIds.Length;i++){var nextId=playbackOrder.Next(nowId,orderIds,true)!;Check(nextId!=nowId,"Shuffle avoids immediate repetition");seen.Add(nextId);nowId=nextId;}
Check(seen.Count==orderIds.Length,"Shuffle covers the collection without repetition");
var beforeNext=nowId;var afterNext=playbackOrder.Next(nowId,orderIds,true)!;
Check(playbackOrder.Previous(afterNext,orderIds)==beforeNext,"Previous returns to actual playback history");
Check(playbackOrder.Next(beforeNext,orderIds,true)==afterNext,"Next retraces forward history");
m.SetShuffle(true);m.Save();Check(new PlaylistModel(file).State.ShuffleEnabled,"Shuffle persists through restart");
Console.WriteLine("All update, five-hour cadence, integrity and media-preservation checks passed.");

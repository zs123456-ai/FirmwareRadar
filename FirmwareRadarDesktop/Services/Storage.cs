using System.IO;
using System.Text.Json;

namespace FirmwareRadar;

public static class Storage
{
    public static string Root { get; } = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "FirmwareRadar");

    public static string CacheDir => EnsureDirectory("cache");
    public static string DownloadsDir => EnsureDirectory("downloads");

    public static string StatePath => Path.Combine(Root, "state.json");

    private static string EnsureDirectory(string name)
    {
        var path = Path.Combine(Root, name);
        Directory.CreateDirectory(path);
        return path;
    }

    public static AppState LoadState()
    {
        try
        {
            if (!File.Exists(StatePath)) return new AppState();
            var json = File.ReadAllText(StatePath);
            return JsonSerializer.Deserialize<AppState>(json) ?? new AppState();
        }
        catch
        {
            return new AppState();
        }
    }

    public static void SaveState(AppState state)
    {
        try
        {
            Directory.CreateDirectory(Root);
            var json = JsonSerializer.Serialize(state, new JsonSerializerOptions { WriteIndented = true });
            File.WriteAllText(StatePath, json);
        }
        catch
        {
            // 状态保存失败不应影响主流程。
        }
    }

    public static string CachePath(string name) => Path.Combine(CacheDir, name);
}

public sealed class AppState
{
    public List<WatchedDevice> Watched { get; set; } = [];
    public List<SigningEvent> Events { get; set; } = [];
    public bool MonitorOta { get; set; }
    public int RefreshMinutes { get; set; } = 30;
}

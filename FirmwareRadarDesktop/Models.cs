using System.Text.Json.Serialization;

namespace FirmwareRadar;

public enum FirmwareKind
{
    Ipsw,
    Ota
}

public sealed class Firmware
{
    [JsonPropertyName("identifier")] public string Identifier { get; set; } = "";
    [JsonPropertyName("version")] public string Version { get; set; } = "";
    [JsonPropertyName("buildid")] public string BuildId { get; set; } = "";
    [JsonPropertyName("sha1sum")] public string? Sha1 { get; set; }
    [JsonPropertyName("md5sum")] public string? Md5 { get; set; }
    [JsonPropertyName("sha256sum")] public string? Sha256 { get; set; }
    [JsonPropertyName("filesize")] public long? FileSize { get; set; }
    [JsonPropertyName("url")] public string Url { get; set; } = "";
    [JsonPropertyName("releasedate")] public DateTime? ReleaseDate { get; set; }
    [JsonPropertyName("uploaddate")] public DateTime? UploadDate { get; set; }
    [JsonPropertyName("signed")] public bool Signed { get; set; }
    [JsonPropertyName("prerequisitebuildid")] public string? PrerequisiteBuildId { get; set; }
    [JsonPropertyName("prerequisiteversion")] public string? PrerequisiteVersion { get; set; }
    [JsonPropertyName("releasetype")] public string? ReleaseType { get; set; }
    [JsonPropertyName("marketingversion")] public string? MarketingVersion { get; set; }

    [JsonIgnore] public FirmwareKind Kind { get; set; }

    [JsonIgnore]
    public string DisplayVersion =>
        !string.IsNullOrWhiteSpace(MarketingVersion) ? MarketingVersion!
        : Version.StartsWith("9.9.") ? string.Join('.', Version.Split('.').Skip(2))
        : Version;

    [JsonIgnore]
    public string SignedText => Signed ? "开放签名" : "停止签名";

    [JsonIgnore]
    public string SizeText => FileSize is long size ? FormatSize(size) : "未知";

    [JsonIgnore]
    public string ReleaseText => ReleaseDate?.ToLocalTime().ToString("yyyy-MM-dd") ?? "—";

    [JsonIgnore]
    public string ShortSha256 => string.IsNullOrEmpty(Sha256) ? "—" : Sha256[..Math.Min(16, Sha256.Length)] + "…";

    public static string FormatSize(long bytes)
    {
        string[] units = ["B", "KB", "MB", "GB", "TB"];
        double value = bytes;
        int unit = 0;
        while (value >= 1024 && unit < units.Length - 1)
        {
            value /= 1024;
            unit++;
        }
        return $"{value:0.#} {units[unit]}";
    }
}

public sealed class Device
{
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("identifier")] public string Identifier { get; set; } = "";
    [JsonPropertyName("boardconfig")] public string? BoardConfig { get; set; }
    [JsonPropertyName("platform")] public string? Platform { get; set; }
    [JsonPropertyName("cpid")] public int? Cpid { get; set; }
    [JsonPropertyName("bdid")] public int? Bdid { get; set; }
    [JsonPropertyName("firmwares")] public List<Firmware>? Firmwares { get; set; }

    [JsonIgnore] public List<FirmwareKind> Sources { get; set; } = [];
    [JsonIgnore] public bool IsWatched { get; set; }
    [JsonIgnore] public string SourceText => Sources.Count == 2 ? "IPSW · OTA" : Sources.Count == 1 ? Sources[0].ToString().ToUpperInvariant() : "—";

    [JsonIgnore]
    public DeviceCategory Category => DeviceCategoryExtensions.FromIdentifier(Identifier);
}

public enum DeviceCategory
{
    All,
    IPhone,
    IPad,
    Watch,
    Tv,
    HomePod,
    Vision,
    Mac,
    AirPods,
    IPod,
    Other
}

public static class DeviceCategoryExtensions
{
    public static DeviceCategory FromIdentifier(string identifier)
    {
        var value = identifier.ToLowerInvariant();
        if (value.StartsWith("iphone")) return DeviceCategory.IPhone;
        if (value.StartsWith("ipad")) return DeviceCategory.IPad;
        if (value.StartsWith("watch")) return DeviceCategory.Watch;
        if (value.StartsWith("appletv")) return DeviceCategory.Tv;
        if (value.StartsWith("audioaccessory") || value.StartsWith("homeaccessory")) return DeviceCategory.HomePod;
        if (value.StartsWith("realitydevice")) return DeviceCategory.Vision;
        if (value.StartsWith("mac") || value.StartsWith("imac") || value.StartsWith("virtualmac")) return DeviceCategory.Mac;
        if (value.StartsWith("airpod")) return DeviceCategory.AirPods;
        if (value.StartsWith("ipod")) return DeviceCategory.IPod;
        return DeviceCategory.Other;
    }

    public static string Title(this DeviceCategory category) => category switch
    {
        DeviceCategory.All => "全部",
        DeviceCategory.IPhone => "iPhone",
        DeviceCategory.IPad => "iPad",
        DeviceCategory.Watch => "Apple Watch",
        DeviceCategory.Tv => "Apple TV",
        DeviceCategory.HomePod => "HomePod",
        DeviceCategory.Vision => "Vision",
        DeviceCategory.Mac => "Mac",
        DeviceCategory.AirPods => "AirPods",
        DeviceCategory.IPod => "iPod",
        _ => "其他"
    };
}

public sealed class WatchedDevice
{
    public string Identifier { get; set; } = "";
    public string Name { get; set; } = "";
    public DateTime AddedAt { get; set; }
    public DateTime? LastChecked { get; set; }
    public Dictionary<string, bool> States { get; set; } = [];

    public string LastCheckedText => LastChecked is null ? "等待首次检查" : LastChecked.Value.ToLocalTime().ToString("MM-dd HH:mm");
}

public sealed class SigningEvent
{
    public string DeviceIdentifier { get; set; } = "";
    public string DeviceName { get; set; } = "";
    public string Kind { get; set; } = "opened";
    public string Version { get; set; } = "";
    public string Build { get; set; } = "";
    public DateTime Date { get; set; }

    public string KindText => Kind switch
    {
        "opened" => "重新开放签名",
        "closed" => "停止签名",
        _ => "发现新签名版本"
    };

    public string Summary => $"{DeviceName} · {Version} ({Build})";
    public string DateText => Date.ToLocalTime().ToString("MM-dd HH:mm");
}

public sealed class DownloadItem : System.ComponentModel.INotifyPropertyChanged
{
    private double _percent;
    private string _state = "等待";
    private string _speed = "";

    public string Id { get; init; } = Guid.NewGuid().ToString("N");
    public string DeviceName { get; init; } = "";
    public string Version { get; init; } = "";
    public string Build { get; init; } = "";
    public string Url { get; init; } = "";
    public string FileName { get; init; } = "";
    public string? ExpectedSha256 { get; init; }
    public long TotalBytes { get; set; }

    public double Percent
    {
        get => _percent;
        set { _percent = value; Raise(nameof(Percent)); Raise(nameof(PercentText)); }
    }

    public string PercentText => $"{Percent:0.0}%";

    public string State
    {
        get => _state;
        set { _state = value; Raise(nameof(State)); }
    }

    public string Speed
    {
        get => _speed;
        set { _speed = value; Raise(nameof(Speed)); }
    }

    public string Title => $"{DeviceName} · {Version} ({Build})";

    public event System.ComponentModel.PropertyChangedEventHandler? PropertyChanged;

    private void Raise(string name) => PropertyChanged?.Invoke(this, new System.ComponentModel.PropertyChangedEventArgs(name));
}

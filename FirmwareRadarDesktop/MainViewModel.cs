using System.Collections.ObjectModel;
using System.ComponentModel;
using System.IO;
using System.Net.NetworkInformation;
using System.Runtime.CompilerServices;
using System.Text;

namespace FirmwareRadar;

public sealed class CategoryFilter
{
    public DeviceCategory Value { get; init; }
    public string Title { get; init; } = "";
}

public sealed class MainViewModel : INotifyPropertyChanged
{
    private readonly ApiClient _api = new();
    private readonly AppState _state;
    private readonly Dictionary<string, CancellationTokenSource> _running = [];
    private readonly SynchronizationContext? _uiContext = SynchronizationContext.Current;

    private string _search = "";
    private CategoryFilter? _selectedCategory;
    private bool _signedOnly;
    private Device? _selectedDevice;
    private bool _isBusy;
    private string _status = "准备就绪";
    private bool _isOnline = true;
    private string _networkTitle = "正在检测网络";
    private MachineProfile _machine = MachineReader.Read();
    private bool _monitorOta;
    private int _refreshMinutes = 30;

    public MainViewModel()
    {
        _state = Storage.LoadState();
        _monitorOta = _state.MonitorOta;
        _refreshMinutes = _state.RefreshMinutes <= 0 ? 30 : _state.RefreshMinutes;

        Categories.Add(new CategoryFilter { Value = DeviceCategory.All, Title = "全部设备" });
        foreach (var category in Enum.GetValues<DeviceCategory>().Where(c => c != DeviceCategory.All))
        {
            Categories.Add(new CategoryFilter { Value = category, Title = category.Title() });
        }
        _selectedCategory = Categories[0];

        foreach (var item in _state.Watched) Watched.Add(item);
        foreach (var item in _state.Events.Take(300)) Events.Add(item);

        // 网络状态回调来自线程池，必须切回 UI 线程再更新绑定。
        NetworkChange.NetworkAvailabilityChanged += (_, _) => _uiContext?.Post(_ => RefreshMachine(), null);
    }

    public ObservableCollection<Device> Devices { get; } = [];
    public ObservableCollection<Firmware> SelectedFirmwares { get; } = [];
    public ObservableCollection<WatchedDevice> Watched { get; } = [];
    public ObservableCollection<SigningEvent> Events { get; } = [];
    public ObservableCollection<DownloadItem> Downloads { get; } = [];
    public ObservableCollection<CategoryFilter> Categories { get; } = [];

    public List<Device> Catalog { get; private set; } = [];
    public Dictionary<string, Device> Details { get; } = [];

    public string SearchText
    {
        get => _search;
        set { _search = value; Raise(); ApplyFilter(); }
    }

    public CategoryFilter? SelectedCategory
    {
        get => _selectedCategory;
        set { if (value is null) return; _selectedCategory = value; Raise(); ApplyFilter(); }
    }

    public bool SignedOnly
    {
        get => _signedOnly;
        set { _signedOnly = value; Raise(); ApplyFilter(); }
    }

    public Device? SelectedDevice
    {
        get => _selectedDevice;
        set { _selectedDevice = value; Raise(); }
    }

    public bool IsBusy
    {
        get => _isBusy;
        set { _isBusy = value; Raise(); }
    }

    public string Status
    {
        get => _status;
        set { _status = value; Raise(); }
    }

    public bool IsOnline
    {
        get => _isOnline;
        private set { _isOnline = value; Raise(); }
    }

    public string NetworkTitle
    {
        get => _networkTitle;
        private set { _networkTitle = value; Raise(); }
    }

    public MachineProfile Machine
    {
        get => _machine;
        private set { _machine = value; Raise(); }
    }

    public bool MonitorOta
    {
        get => _monitorOta;
        set { _monitorOta = value; Raise(); Persist(); }
    }

    public int RefreshMinutes
    {
        get => _refreshMinutes;
        set { _refreshMinutes = value; Raise(); Persist(); }
    }

    public int RefreshIndex
    {
        get => _refreshMinutes switch { 60 => 1, 180 => 2, 360 => 3, _ => 0 };
        set
        {
            RefreshMinutes = value switch { 1 => 60, 2 => 180, 3 => 360, _ => 30 };
            Raise();
        }
    }

    public string DataDirectory => Storage.Root;

    public int WatchedCount => Watched.Count;
    public int EventCount => Events.Count;
    public int DeviceCount => Catalog.Count;

    public async Task InitializeAsync()
    {
        RefreshMachine();
        await LoadCatalogAsync(force: true).ConfigureAwait(true);
    }

    public void RefreshMachine()
    {
        var status = MachineReader.ReadNetwork();
        IsOnline = status.IsOnline;
        NetworkTitle = status.Title;
        Machine = MachineReader.Read();
    }

    public async Task LoadCatalogAsync(bool force = false)
    {
        if (IsBusy) return;
        IsBusy = true;
        Status = "正在获取设备目录…";
        try
        {
            var ipswTask = _api.GetDevicesAsync(FirmwareKind.Ipsw, CancellationToken.None);
            var otaTask = _api.GetDevicesAsync(FirmwareKind.Ota, CancellationToken.None);
            try
            {
                await Task.WhenAll(ipswTask, otaTask).ConfigureAwait(true);
            }
            catch
            {
                // 单个目录失败时仍使用另一个目录的数据。
            }

            var merged = new Dictionary<string, Device>(StringComparer.OrdinalIgnoreCase);
            Merge(merged, ipswTask.IsCompletedSuccessfully ? ipswTask.Result : [], FirmwareKind.Ipsw);
            Merge(merged, otaTask.IsCompletedSuccessfully ? otaTask.Result : [], FirmwareKind.Ota);

            if (merged.Count == 0)
            {
                Status = "无法连接固件数据服务，请检查网络后重试。";
                return;
            }

            Catalog = merged.Values
                .OrderByDescending(d => d.IsWatched)
                .ThenBy(d => d.Category)
                .ThenBy(d => d.Name, StringComparer.CurrentCulture)
                .ToList();
            SyncWatchedFlags();
            ApplyFilter();
            Status = $"已载入 {Catalog.Count} 台设备 · {DateTime.Now:HH:mm:ss}";
        }
        catch (Exception ex)
        {
            Status = ex.Message;
        }
        finally
        {
            IsBusy = false;
            Raise(nameof(DeviceCount));
        }
    }

    private static void Merge(Dictionary<string, Device> target, List<Device> source, FirmwareKind kind)
    {
        foreach (var device in source)
        {
            if (target.TryGetValue(device.Identifier, out var existing))
            {
                if (!existing.Sources.Contains(kind)) existing.Sources.Add(kind);
            }
            else
            {
                device.Sources = [kind];
                target[device.Identifier] = device;
            }
        }
    }

    private void ApplyFilter()
    {
        IEnumerable<Device> query = Catalog;
        var category = SelectedCategory?.Value ?? DeviceCategory.All;
        if (category != DeviceCategory.All)
        {
            query = query.Where(d => d.Category == category);
        }
        if (!string.IsNullOrWhiteSpace(SearchText))
        {
            var keyword = SearchText.Trim();
            query = query.Where(d =>
                d.Name.Contains(keyword, StringComparison.CurrentCultureIgnoreCase)
                || d.Identifier.Contains(keyword, StringComparison.OrdinalIgnoreCase));
        }
        if (SignedOnly)
        {
            query = query.Where(d => d.Firmwares?.Any(f => f.Signed) == true);
        }

        Devices.Clear();
        foreach (var device in query) Devices.Add(device);
    }

    public async Task SelectDeviceAsync(Device device)
    {
        SelectedDevice = device;
        SelectedFirmwares.Clear();
        if (Details.TryGetValue(device.Identifier, out var cached))
        {
            FillFirmwares(cached);
        }

        IsBusy = true;
        Status = $"正在读取 {device.Name} 的固件列表…";
        try
        {
            var detail = await _api.GetDeviceAsync(device.Identifier, FirmwareKind.Ipsw, CancellationToken.None).ConfigureAwait(true);
            detail.Sources = device.Sources;
            Details[device.Identifier] = detail;
            FillFirmwares(detail);
            Status = $"{detail.Name} · 共 {detail.Firmwares?.Count ?? 0} 个固件";
        }
        catch (Exception ex)
        {
            Status = Details.ContainsKey(device.Identifier) ? "网络不可用，已显示缓存数据。" : ex.Message;
        }
        finally
        {
            IsBusy = false;
        }
    }

    private void FillFirmwares(Device detail)
    {
        SelectedFirmwares.Clear();
        var list = detail.Firmwares ?? [];
        foreach (var firmware in list
                     .OrderByDescending(f => f.Signed)
                     .ThenByDescending(f => VersionSortKey(f.DisplayVersion))
                     .ThenByDescending(f => f.ReleaseDate ?? DateTime.MinValue))
        {
            firmware.Identifier = detail.Identifier;
            firmware.Kind = FirmwareKind.Ipsw;
            SelectedFirmwares.Add(firmware);
        }
    }

    private static double VersionSortKey(string version)
    {
        var parts = version.Split('.');
        double key = 0;
        for (var i = 0; i < Math.Min(3, parts.Length); i++)
        {
            if (int.TryParse(parts[i], out var value))
            {
                key += value * Math.Pow(1000, 2 - i);
            }
        }
        return key;
    }

    public async Task ToggleWatchAsync(Device device)
    {
        var existing = Watched.FirstOrDefault(w => w.Identifier == device.Identifier);
        if (existing is not null)
        {
            Watched.Remove(existing);
            device.IsWatched = false;
            Status = $"{device.Name} 已移出监控。";
            Persist();
            RaiseWatchCounts();
            ApplyFilter();
            return;
        }

        var states = new Dictionary<string, bool>();
        try
        {
            var detail = Details.TryGetValue(device.Identifier, out var cached)
                ? cached
                : await _api.GetDeviceAsync(device.Identifier, FirmwareKind.Ipsw, CancellationToken.None).ConfigureAwait(true);
            states = CollectStates(detail.Firmwares ?? [], FirmwareKind.Ipsw, states);
        }
        catch (Exception ex)
        {
            Status = $"建立签名基线失败：{ex.Message}";
            return;
        }

        Watched.Add(new WatchedDevice
        {
            Identifier = device.Identifier,
            Name = device.Name,
            AddedAt = DateTime.Now,
            LastChecked = null,
            States = states
        });
        device.IsWatched = true;
        Status = $"{device.Name} 已加入监控，首次检查只建立基线。";
        Persist();
        RaiseWatchCounts();
        ApplyFilter();
    }

    public async Task CheckWatchedAsync()
    {
        if (Watched.Count == 0)
        {
            Status = "监控列表为空，请先收藏设备。";
            return;
        }
        IsBusy = true;
        var changed = 0;
        var failed = 0;
        try
        {
            foreach (var watched in Watched.ToList())
            {
                Status = $"正在检查 {watched.Name}…";
                try
                {
                    FirmwareKind[] kinds = MonitorOta
                        ? [FirmwareKind.Ipsw, FirmwareKind.Ota]
                        : [FirmwareKind.Ipsw];
                    var newEvents = new List<SigningEvent>();
                    var states = new Dictionary<string, bool>(watched.States);

                    foreach (var kind in kinds)
                    {
                        var detail = await _api.GetDeviceAsync(watched.Identifier, kind, CancellationToken.None).ConfigureAwait(true);
                        var previous = watched.States
                            .Where(pair => pair.Key.StartsWith(kind.ToString(), StringComparison.Ordinal))
                            .ToDictionary(pair => pair.Key, pair => pair.Value);

                        if (previous.Count > 0)
                        {
                            foreach (var firmware in detail.Firmwares ?? [])
                            {
                                var key = StateKey(firmware, kind);
                                if (previous.TryGetValue(key, out var oldSigned))
                                {
                                    if (oldSigned != firmware.Signed)
                                    {
                                        newEvents.Add(ToEvent(watched, firmware, firmware.Signed ? "opened" : "closed"));
                                    }
                                }
                                else if (firmware.Signed)
                                {
                                    newEvents.Add(ToEvent(watched, firmware, "newRelease"));
                                }
                            }
                            states = states.Where(pair => !pair.Key.StartsWith(kind.ToString(), StringComparison.Ordinal))
                                .ToDictionary(pair => pair.Key, pair => pair.Value);
                        }
                        states = CollectStates(detail.Firmwares ?? [], kind, states);
                    }

                    watched.States = states;
                    watched.LastChecked = DateTime.Now;
                    foreach (var item in newEvents) Events.Insert(0, item);
                    changed += newEvents.Count;
                }
                catch
                {
                    failed++;
                }
            }

            while (Events.Count > 300) Events.RemoveAt(Events.Count - 1);
            Persist();
            RaiseWatchCounts();
            RefreshWatchedCollection();
            Status = changed > 0
                ? $"检查完成，发现 {changed} 条签名变化。"
                : failed > 0 ? $"检查完成，{failed} 台设备未获取成功。" : "检查完成，没有签名变化。";
        }
        finally
        {
            IsBusy = false;
        }
    }

    private static Dictionary<string, bool> CollectStates(IEnumerable<Firmware> firmwares, FirmwareKind kind, Dictionary<string, bool> states)
    {
        foreach (var firmware in firmwares)
        {
            states[StateKey(firmware, kind)] = firmware.Signed;
        }
        return states;
    }

    private static string StateKey(Firmware firmware, FirmwareKind kind) =>
        $"{kind}|{firmware.BuildId}|{firmware.Url}";

    private static SigningEvent ToEvent(WatchedDevice watched, Firmware firmware, string kind) => new()
    {
        DeviceIdentifier = watched.Identifier,
        DeviceName = watched.Name,
        Kind = kind,
        Version = firmware.DisplayVersion,
        Build = firmware.BuildId,
        Date = DateTime.Now
    };

    public async Task StartDownloadAsync(Firmware firmware)
    {
        if (Downloads.Any(d => d.Url == firmware.Url && d.State is not ("失败" or "已暂停")))
        {
            Status = "该固件已在下载列表中。";
            return;
        }
        var name = $"{(string.IsNullOrEmpty(firmware.Identifier) ? "firmware" : firmware.Identifier)}-{firmware.DisplayVersion}-{firmware.BuildId}.{(firmware.Url.EndsWith(".ota", StringComparison.OrdinalIgnoreCase) ? "ota" : "ipsw")}";
        var item = new DownloadItem
        {
            DeviceName = SelectedDevice?.Name ?? firmware.Identifier,
            Version = firmware.DisplayVersion,
            Build = firmware.BuildId,
            Url = firmware.Url,
            FileName = name,
            ExpectedSha256 = firmware.Sha256,
            TotalBytes = firmware.FileSize ?? 0
        };
        Downloads.Insert(0, item);
        await RunDownloadAsync(item).ConfigureAwait(true);
    }

    private async Task RunDownloadAsync(DownloadItem item)
    {
        var cts = new CancellationTokenSource();
        _running[item.Id] = cts;
        item.State = "下载中";
        try
        {
            var progress = new Progress<DownloadProgress>(p =>
            {
                if (p.Total > 0)
                {
                    item.TotalBytes = p.Total;
                    item.Percent = Math.Min(100, p.Received * 100.0 / p.Total);
                }
                item.Speed = p.BytesPerSecond > 1
                    ? $"{Firmware.FormatSize((long)p.BytesPerSecond)}/s"
                    : "";
            });

            var path = await DownloadService.DownloadAsync(item.Url, item.FileName, progress, cts.Token).ConfigureAwait(true);
            item.Percent = 100;
            item.Speed = "";
            item.State = "已完成";

            if (!string.IsNullOrWhiteSpace(item.ExpectedSha256))
            {
                item.State = "校验中";
                var actual = await DownloadService.ComputeSha256Async(path, CancellationToken.None).ConfigureAwait(true);
                item.State = string.Equals(actual, item.ExpectedSha256, StringComparison.OrdinalIgnoreCase)
                    ? "校验通过"
                    : "校验不匹配";
            }
            Status = $"{item.FileName} 下载完成：{path}";
        }
        catch (OperationCanceledException)
        {
            item.State = "已暂停";
        }
        catch (Exception ex)
        {
            item.State = "失败";
            Status = $"下载失败：{ex.Message}";
        }
        finally
        {
            _running.Remove(item.Id);
        }
    }

    public void PauseDownload(DownloadItem item)
    {
        if (_running.TryGetValue(item.Id, out var cts))
        {
            item.State = "暂停中";
            cts.Cancel();
        }
    }

    public Task ResumeDownloadAsync(DownloadItem item) => RunDownloadAsync(item);

    public void RemoveDownload(DownloadItem item)
    {
        PauseDownload(item);
        Downloads.Remove(item);
    }

    public void ClearEvents()
    {
        Events.Clear();
        Persist();
        RaiseWatchCounts();
        Status = "变化记录已清空。";
    }

    public string BuildCsv()
    {
        var builder = new StringBuilder();
        builder.AppendLine("设备,设备标识,版本,Build,签名状态,发布日期,文件大小,SHA-256,下载地址");
        foreach (var firmware in SelectedFirmwares)
        {
            var values = new[]
            {
                SelectedDevice?.Name ?? firmware.Identifier,
                firmware.Identifier,
                firmware.DisplayVersion,
                firmware.BuildId,
                firmware.SignedText,
                firmware.ReleaseText,
                firmware.SizeText,
                firmware.Sha256 ?? "",
                firmware.Url
            };
            builder.AppendLine(string.Join(',', values.Select(Escape)));
        }
        return builder.ToString();
    }

    public string BuildJson()
    {
        var payload = new
        {
            exportedAt = DateTime.Now,
            device = SelectedDevice?.Name,
            identifier = SelectedDevice?.Identifier,
            firmwares = SelectedFirmwares.Select(f => new
            {
                f.DisplayVersion,
                f.BuildId,
                f.Signed,
                f.ReleaseDate,
                f.FileSize,
                f.Sha256,
                f.Url
            })
        };
        return System.Text.Json.JsonSerializer.Serialize(payload, new System.Text.Json.JsonSerializerOptions { WriteIndented = true });
    }

    private static string Escape(string value)
    {
        var safe = value.Length > 0 && "=+-@".Contains(value[0]) ? "'" + value : value;
        return "\"" + safe.Replace("\"", "\"\"") + "\"";
    }

    public void OpenDataDirectory()
    {
        Directory.CreateDirectory(Storage.Root);
        System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
        {
            FileName = Storage.Root,
            UseShellExecute = true
        });
    }

    public void OpenDownloadDirectory()
    {
        Directory.CreateDirectory(Storage.DownloadsDir);
        System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
        {
            FileName = Storage.DownloadsDir,
            UseShellExecute = true
        });
    }

    private void RefreshWatchedCollection()
    {
        var snapshot = Watched.ToList();
        Watched.Clear();
        foreach (var item in snapshot) Watched.Add(item);
    }

    private void SyncWatchedFlags()
    {
        var ids = Watched.Select(w => w.Identifier).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var device in Catalog)
        {
            device.IsWatched = ids.Contains(device.Identifier);
        }
    }

    private void Persist()
    {
        _state.Watched = Watched.ToList();
        _state.Events = Events.ToList();
        _state.MonitorOta = MonitorOta;
        _state.RefreshMinutes = RefreshMinutes;
        Storage.SaveState(_state);
    }

    private void RaiseWatchCounts()
    {
        Raise(nameof(WatchedCount));
        Raise(nameof(EventCount));
    }

    public event PropertyChangedEventHandler? PropertyChanged;

    private void Raise([CallerMemberName] string? name = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
}

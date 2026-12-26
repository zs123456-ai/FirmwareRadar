using System.IO;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;

namespace FirmwareRadar;

public partial class MainWindow : Window
{
    private readonly MainViewModel _vm = new();

    public MainWindow()
    {
        InitializeComponent();
        DataContext = _vm;
        Loaded += OnLoaded;
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        await _vm.InitializeAsync();
    }

    private async void DeviceList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (DeviceList.SelectedItem is Device device)
        {
            await _vm.SelectDeviceAsync(device);
        }
    }

    private async void Refresh_Click(object sender, RoutedEventArgs e)
    {
        await _vm.LoadCatalogAsync(force: true);
    }

    private async void Check_Click(object sender, RoutedEventArgs e)
    {
        await _vm.CheckWatchedAsync();
    }

    private async void Watch_Click(object sender, RoutedEventArgs e)
    {
        if (_vm.SelectedDevice is Device device)
        {
            await _vm.ToggleWatchAsync(device);
        }
        else
        {
            _vm.Status = "请先在左侧选择一台设备。";
        }
    }

    private async void Download_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as Button)?.Tag is Firmware firmware)
        {
            await _vm.StartDownloadAsync(firmware);
        }
    }

    private void CopyLink_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as Button)?.Tag is not Firmware firmware) return;
        try
        {
            Clipboard.SetText(firmware.Url);
            _vm.Status = "下载链接已复制到剪贴板。";
        }
        catch
        {
            _vm.Status = "剪贴板被其他程序占用，请稍后重试。";
        }
    }

    private void Pause_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as Button)?.Tag is DownloadItem item)
        {
            _vm.PauseDownload(item);
        }
    }

    private async void Resume_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as Button)?.Tag is DownloadItem item)
        {
            await _vm.ResumeDownloadAsync(item);
        }
    }

    private void RemoveDownload_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as Button)?.Tag is DownloadItem item)
        {
            _vm.RemoveDownload(item);
        }
    }

    private void OpenDownloads_Click(object sender, RoutedEventArgs e) => _vm.OpenDownloadDirectory();

    private void OpenData_Click(object sender, RoutedEventArgs e) => _vm.OpenDataDirectory();

    private void RefreshMachine_Click(object sender, RoutedEventArgs e) => _vm.RefreshMachine();

    private void ClearEvents_Click(object sender, RoutedEventArgs e) => _vm.ClearEvents();

    private void ExportCsv_Click(object sender, RoutedEventArgs e)
    {
        if (_vm.SelectedDevice is null)
        {
            _vm.Status = "请先选择设备再导出。";
            return;
        }
        var dialog = new SaveFileDialog
        {
            FileName = $"{_vm.SelectedDevice.Identifier}-firmwares.csv",
            Filter = "CSV 文件 (*.csv)|*.csv",
            Title = "导出固件列表"
        };
        if (dialog.ShowDialog(this) != true) return;
        try
        {
            File.WriteAllText(dialog.FileName, _vm.BuildCsv(), new System.Text.UTF8Encoding(true));
            _vm.Status = $"已导出：{dialog.FileName}";
        }
        catch (Exception ex)
        {
            _vm.Status = $"导出失败：{ex.Message}";
        }
    }

    private void ExportJson_Click(object sender, RoutedEventArgs e)
    {
        if (_vm.SelectedDevice is null)
        {
            _vm.Status = "请先选择设备再导出。";
            return;
        }
        var dialog = new SaveFileDialog
        {
            FileName = $"{_vm.SelectedDevice.Identifier}-firmwares.json",
            Filter = "JSON 文件 (*.json)|*.json",
            Title = "导出固件列表"
        };
        if (dialog.ShowDialog(this) != true) return;
        try
        {
            File.WriteAllText(dialog.FileName, _vm.BuildJson(), new System.Text.UTF8Encoding(false));
            _vm.Status = $"已导出：{dialog.FileName}";
        }
        catch (Exception ex)
        {
            _vm.Status = $"导出失败：{ex.Message}";
        }
    }
}

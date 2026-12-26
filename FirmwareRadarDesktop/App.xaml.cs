using System.IO;
using System.Windows;
using System.Windows.Threading;

namespace FirmwareRadar;

public partial class App : Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        DispatcherUnhandledException += OnDispatcherUnhandledException;
        AppDomain.CurrentDomain.UnhandledException += (_, args) =>
            WriteLog("AppDomain", args.ExceptionObject as Exception);
    }

    private void OnDispatcherUnhandledException(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        WriteLog("Dispatcher", e.Exception);
        MessageBox.Show(
            $"应用遇到异常，详情已写入日志：\n{LogPath}\n\n{e.Exception.Message}",
            "固件雷达",
            MessageBoxButton.OK,
            MessageBoxImage.Warning);
        e.Handled = true;
    }

    private static string LogPath => Path.Combine(Storage.Root, "error.log");

    private static void WriteLog(string source, Exception? error)
    {
        if (error is null) return;
        try
        {
            Directory.CreateDirectory(Storage.Root);
            File.AppendAllText(
                LogPath,
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {source}{Environment.NewLine}{error}{Environment.NewLine}{Environment.NewLine}");
        }
        catch
        {
            // 日志写入失败时忽略，避免影响主流程。
        }
    }
}

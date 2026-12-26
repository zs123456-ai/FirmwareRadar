using System.IO;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace FirmwareRadar;

public sealed class MachineProfile
{
    public string OsName { get; init; } = "";
    public string OsVersion { get; init; } = "";
    public string OsBuild { get; init; } = "";
    public string CpuName { get; init; } = "";
    public int CpuCores { get; init; }
    public ulong TotalMemoryBytes { get; init; }
    public long DiskTotalBytes { get; init; }
    public long DiskFreeBytes { get; init; }
    public string MachineName { get; init; } = "";
    public string Architecture { get; init; } = "";

    public string MemoryText => Firmware.FormatSize((long)TotalMemoryBytes);
    public string DiskText => $"{Firmware.FormatSize(DiskFreeBytes)} 可用 / {Firmware.FormatSize(DiskTotalBytes)}";
    public string DiskUsedText => DiskTotalBytes > 0
        ? $"已用 {Math.Round((DiskTotalBytes - DiskFreeBytes) * 100.0 / DiskTotalBytes)}%"
        : "未知";

    public double DiskUsedPercent => DiskTotalBytes > 0
        ? Math.Clamp((DiskTotalBytes - DiskFreeBytes) * 100.0 / DiskTotalBytes, 0, 100)
        : 0;
}

public sealed class NetworkStatus
{
    public bool IsOnline { get; init; }
    public string InterfaceName { get; init; } = "";
    public string Detail { get; init; } = "";

    public string Title => IsOnline ? $"已连接 · {InterfaceName}" : "网络不可用";
}

public static class MachineReader
{
    public static MachineProfile Read()
    {
        var os = ReadOs();
        var drive = new DriveInfo(Path.GetPathRoot(Environment.SystemDirectory) ?? "C:\\");
        return new MachineProfile
        {
            OsName = os.Name,
            OsVersion = os.Version,
            OsBuild = os.Build,
            CpuName = ReadCpuName(),
            CpuCores = Environment.ProcessorCount,
            TotalMemoryBytes = ReadTotalMemory(),
            DiskTotalBytes = drive.IsReady ? drive.TotalSize : 0,
            DiskFreeBytes = drive.IsReady ? drive.AvailableFreeSpace : 0,
            MachineName = Environment.MachineName,
            Architecture = RuntimeInformation.OSArchitecture.ToString()
        };
    }

    public static NetworkStatus ReadNetwork()
    {
        if (!NetworkInterface.GetIsNetworkAvailable())
        {
            return new NetworkStatus { IsOnline = false, Detail = "未检测到可用链路" };
        }

        var candidates = NetworkInterface.GetAllNetworkInterfaces()
            .Where(n => n.OperationalStatus == OperationalStatus.Up
                        && n.NetworkInterfaceType != NetworkInterfaceType.Loopback)
            .OrderByDescending(n => n.NetworkInterfaceType == NetworkInterfaceType.Ethernet)
            .ThenByDescending(n => n.NetworkInterfaceType == NetworkInterfaceType.Wireless80211)
            .ToList();

        var current = candidates.FirstOrDefault();
        if (current is null)
        {
            return new NetworkStatus { IsOnline = false, Detail = "未检测到可用链路" };
        }

        var name = current.NetworkInterfaceType switch
        {
            NetworkInterfaceType.Wireless80211 => "Wi-Fi",
            NetworkInterfaceType.Ethernet => "有线网络",
            _ => current.NetworkInterfaceType.ToString()
        };

        return new NetworkStatus
        {
            IsOnline = true,
            InterfaceName = name,
            Detail = $"{current.Name} · {current.Description}"
        };
    }

    private static (string Name, string Version, string Build) ReadOs()
    {
        var name = "Windows";
        var build = Environment.OSVersion.Version.Build.ToString();
        string version = Environment.OSVersion.Version.ToString(3);
        try
        {
            using var key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion");
            if (key is not null)
            {
                var product = key.GetValue("ProductName") as string;
                var display = key.GetValue("DisplayVersion") as string;
                var currentBuild = key.GetValue("CurrentBuildNumber") as string;
                if (!string.IsNullOrWhiteSpace(product)) name = product!;
                if (!string.IsNullOrWhiteSpace(display)) version = display!;
                if (!string.IsNullOrWhiteSpace(currentBuild)) build = currentBuild!;
            }
        }
        catch
        {
            // 读取注册表失败时回退到系统 API 结果。
        }
        return (name, version, build);
    }

    private static string ReadCpuName()
    {
        try
        {
            using var key = Registry.LocalMachine.OpenSubKey(@"HARDWARE\DESCRIPTION\System\CentralProcessor\0");
            return (key?.GetValue("ProcessorNameString") as string)?.Trim() ?? "未知处理器";
        }
        catch
        {
            return "未知处理器";
        }
    }

    private static ulong ReadTotalMemory()
    {
        var status = new MemoryStatusEx();
        return GlobalMemoryStatusEx(status) ? status.ullTotalPhys : 0;
    }

    [StructLayout(LayoutKind.Sequential)]
    private sealed class MemoryStatusEx
    {
        public uint dwLength = (uint)Marshal.SizeOf(typeof(MemoryStatusEx));
        public uint dwMemoryLoad;
        public ulong ullTotalPhys;
        public ulong ullAvailPhys;
        public ulong ullTotalPageFile;
        public ulong ullAvailPageFile;
        public ulong ullTotalVirtual;
        public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GlobalMemoryStatusEx([In, Out] MemoryStatusEx lpBuffer);
}

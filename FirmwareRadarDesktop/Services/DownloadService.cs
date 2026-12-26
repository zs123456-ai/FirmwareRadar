using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;

namespace FirmwareRadar;

public sealed class DownloadProgress
{
    public long Received { get; init; }
    public long Total { get; init; }
    public double BytesPerSecond { get; init; }
}

public static class DownloadService
{
    private static readonly HttpClient Http = CreateClient();

    private static HttpClient CreateClient()
    {
        var handler = new SocketsHttpHandler
        {
            AutomaticDecompression = DecompressionMethods.All,
            PooledConnectionLifetime = TimeSpan.FromMinutes(10)
        };
        var client = new HttpClient(handler) { Timeout = Timeout.InfiniteTimeSpan };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("FirmwareRadar/1.0 (Windows)");
        return client;
    }

    /// <summary>支持断点续传的下载，返回最终文件路径。</summary>
    public static async Task<string> DownloadAsync(
        string url,
        string fileName,
        IProgress<DownloadProgress> progress,
        CancellationToken token)
    {
        Directory.CreateDirectory(Storage.DownloadsDir);
        var target = Path.Combine(Storage.DownloadsDir, fileName);
        var part = target + ".part";

        long existing = File.Exists(part) ? new FileInfo(part).Length : 0;
        using var request = new HttpRequestMessage(HttpMethod.Get, url);
        if (existing > 0)
        {
            request.Headers.Range = new RangeHeaderValue(existing, null);
        }

        using var response = await Http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, token).ConfigureAwait(false);
        response.EnsureSuccessStatusCode();

        var resumed = response.StatusCode == HttpStatusCode.PartialContent;
        if (existing > 0 && !resumed)
        {
            existing = 0;
        }

        var contentLength = response.Content.Headers.ContentLength ?? 0;
        var total = contentLength + existing;

        using var source = await response.Content.ReadAsStreamAsync(token).ConfigureAwait(false);
        using var destination = new FileStream(
            part,
            existing > 0 ? FileMode.Append : FileMode.Create,
            FileAccess.Write,
            FileShare.None,
            1 << 16,
            useAsync: true);

        var buffer = new byte[1 << 16];
        long received = existing;
        var started = DateTime.UtcNow;
        var startBytes = received;

        while (true)
        {
            var read = await source.ReadAsync(buffer, token).ConfigureAwait(false);
            if (read <= 0) break;
            await destination.WriteAsync(buffer.AsMemory(0, read), token).ConfigureAwait(false);
            received += read;

            var elapsed = (DateTime.UtcNow - started).TotalSeconds;
            var speed = elapsed > 0.5 ? (received - startBytes) / elapsed : 0;
            progress.Report(new DownloadProgress { Received = received, Total = total, BytesPerSecond = speed });
        }

        destination.Close();

        if (total > 0 && received < total)
        {
            throw new IOException($"下载未完成，已收到 {received} / {total} 字节。");
        }

        if (File.Exists(target)) File.Delete(target);
        File.Move(part, target);
        return target;
    }

    public static async Task<string> ComputeSha256Async(string path, CancellationToken token)
    {
        await using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, useAsync: true);
        using var hasher = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var buffer = new byte[1 << 20];
        while (true)
        {
            var read = await stream.ReadAsync(buffer, token).ConfigureAwait(false);
            if (read <= 0) break;
            hasher.AppendData(buffer, 0, read);
        }
        return Convert.ToHexString(hasher.GetHashAndReset()).ToLowerInvariant();
    }
}

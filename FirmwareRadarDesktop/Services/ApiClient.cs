using System.Net;
using System.Net.Http;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace FirmwareRadar;

public sealed class ApiClient
{
    private const string BaseUrl = "https://api.ipsw.me/v4";

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
    };

    private static readonly HttpClient Http = CreateHttpClient();

    private static HttpClient CreateHttpClient()
    {
        var handler = new SocketsHttpHandler
        {
            PooledConnectionLifetime = TimeSpan.FromMinutes(5),
            AutomaticDecompression = DecompressionMethods.All
        };
        var client = new HttpClient(handler)
        {
            Timeout = TimeSpan.FromSeconds(30)
        };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("FirmwareRadar/1.0 (Windows)");
        return client;
    }

    public async Task<List<Device>> GetDevicesAsync(FirmwareKind kind, CancellationToken token)
    {
        var path = $"devices?type={(kind == FirmwareKind.Ipsw ? "ipsw" : "ota")}";
        return await GetAsync<List<Device>>(path, token).ConfigureAwait(false);
    }

    public async Task<Device> GetDeviceAsync(string identifier, FirmwareKind kind, CancellationToken token)
    {
        var escaped = Uri.EscapeDataString(identifier);
        var path = $"device/{escaped}?type={(kind == FirmwareKind.Ipsw ? "ipsw" : "ota")}";
        return await GetAsync<Device>(path, token).ConfigureAwait(false);
    }

    private static async Task<T> GetAsync<T>(string path, CancellationToken token)
    {
        var url = $"{BaseUrl}/{path}";
        Exception? last = null;

        for (var attempt = 1; attempt <= 3; attempt++)
        {
            token.ThrowIfCancellationRequested();
            try
            {
                using var response = await Http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, token).ConfigureAwait(false);
                if ((int)response.StatusCode == 429 || (int)response.StatusCode >= 500)
                {
                    last = new ApiException($"数据服务暂时不可用（HTTP {(int)response.StatusCode}）。");
                    await DelayAsync(attempt, token).ConfigureAwait(false);
                    continue;
                }
                if (!response.IsSuccessStatusCode)
                {
                    throw new ApiException($"数据服务返回错误（HTTP {(int)response.StatusCode}）。");
                }
                var payload = await response.Content.ReadFromJsonAsync<T>(JsonOptions, token).ConfigureAwait(false);
                return payload ?? throw new ApiException("服务器返回了空数据。");
            }
            catch (OperationCanceledException)
            {
                throw;
            }
            catch (HttpRequestException ex)
            {
                last = ex;
                await DelayAsync(attempt, token).ConfigureAwait(false);
            }
            catch (JsonException ex)
            {
                last = new ApiException("固件数据格式无法解析，请稍后重试。", ex);
                break;
            }
        }

        throw last ?? new ApiException("无法连接固件数据服务，请检查网络。");
    }

    private static Task DelayAsync(int attempt, CancellationToken token)
    {
        var seconds = Math.Min(4, 0.5 * Math.Pow(2, attempt - 1));
        return Task.Delay(TimeSpan.FromSeconds(seconds), token);
    }
}

public sealed class ApiException : Exception
{
    public ApiException(string message) : base(message) { }
    public ApiException(string message, Exception inner) : base(message, inner) { }
}

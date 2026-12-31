using System.Globalization;
using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using INetwork.Models;

namespace INetwork.Services;

public sealed class TendaRouterAdapter : IDisposable
{
    private readonly CookieContainer _cookies = new();
    private readonly HttpClient _http;
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNameCaseInsensitive = true
    };

    public string Host { get; private set; }
    private string? _password;

    public TendaRouterAdapter(string host = AppConfig.DefaultRouterHost, string? password = null)
    {
        Host = host;
        _password = password;

        var handler = new HttpClientHandler
        {
            CookieContainer = _cookies,
            UseCookies = true,
            AllowAutoRedirect = false
        };

        _http = new HttpClient(handler)
        {
            Timeout = TimeSpan.FromSeconds(6)
        };
    }

    public void Configure(string host, string? password)
    {
        Host = host.Trim();
        _password = password;
    }

    public async Task<RouterStatusSnapshot> FetchStatusAsync(CancellationToken ct = default)
    {
        var json = await GetModulesAsync("/goform/getStatus", "internetStatus,deviceStatistics", ct);
        var payload = JsonSerializer.Deserialize<TendaStatusResponse>(json, JsonOptions)
            ?? throw new InvalidOperationException("Invalid response from router.");

        var stats = payload.DeviceStastics;
        var wanStatus = payload.InternetStatus?.WanConnectStatus ?? string.Empty;
        var hasInternet = wanStatus.Length >= 3 && wanStatus[2] == '1';

        _ = int.TryParse(stats?.StatusOnlineNumber, NumberStyles.Integer, CultureInfo.InvariantCulture, out var onlineCount);
        _ = int.TryParse(stats?.StatusBlackNum, NumberStyles.Integer, CultureInfo.InvariantCulture, out var blockedCount);
        _ = double.TryParse(stats?.StatusDownSpeed, NumberStyles.Float, CultureInfo.InvariantCulture, out var downSpeed);
        _ = double.TryParse(stats?.StatusUpSpeed, NumberStyles.Float, CultureInfo.InvariantCulture, out var upSpeed);

        var overview = new RouterOverview(
            OnlineCount: onlineCount,
            BlockedCount: blockedCount,
            TotalDownloadKBps: downSpeed,
            TotalUploadKBps: upSpeed,
            IsConnected: true,
            HasInternet: hasInternet);

        return new RouterStatusSnapshot(overview, DateTimeOffset.Now);
    }

    private async Task<string> GetModulesAsync(string path, string modules, CancellationToken ct, bool allowAuthRetry = true)
    {
        var random = Random.Shared.NextDouble().ToString("0.################", CultureInfo.InvariantCulture);
        var uri = new Uri($"http://{Host}{path}?random={random}&modules={modules}");

        using var response = await _http.GetAsync(uri, ct);

        if (response.StatusCode is HttpStatusCode.Found or HttpStatusCode.Redirect or HttpStatusCode.Unauthorized)
        {
            if (allowAuthRetry && !string.IsNullOrEmpty(_password))
            {
                await LoginAsync(ct);
                return await GetModulesAsync(path, modules, ct, allowAuthRetry: false);
            }
            throw new RouterAuthRequiredException();
        }

        response.EnsureSuccessStatusCode();
        var body = (await response.Content.ReadAsStringAsync(ct)).Trim();

        if (body.StartsWith('<'))
        {
            if (allowAuthRetry && !string.IsNullOrEmpty(_password))
            {
                await LoginAsync(ct);
                return await GetModulesAsync(path, modules, ct, allowAuthRetry: false);
            }
            throw new RouterAuthRequiredException();
        }

        return body;
    }

    private async Task LoginAsync(CancellationToken ct)
    {
        var encoded = Convert.ToBase64String(Encoding.UTF8.GetBytes(_password ?? string.Empty));
        var content = new StringContent($"password={Uri.EscapeDataString(encoded)}", Encoding.UTF8, "application/x-www-form-urlencoded");
        using var response = await _http.PostAsync(new Uri($"http://{Host}/login/Auth"), content, ct);
        if ((int)response.StatusCode >= 400)
        {
            throw new RouterAuthRequiredException();
        }
    }

    public void Dispose()
    {
        _http.Dispose();
    }

    private sealed class TendaStatusResponse
    {
        [JsonPropertyName("internetStatus")]
        public TendaInternetStatus? InternetStatus { get; set; }

        // Intentional Tenda GoAhead-Webs firmware JSON typo ("deviceStastics", missing "i")
        [JsonPropertyName("deviceStastics")]
        public TendaDeviceStatistics? DeviceStastics { get; set; }
    }

    private sealed class TendaInternetStatus
    {
        [JsonPropertyName("wanConnectStatus")]
        public string? WanConnectStatus { get; set; }
    }

    private sealed class TendaDeviceStatistics
    {
        [JsonPropertyName("statusOnlineNumber")]
        public string? StatusOnlineNumber { get; set; }

        [JsonPropertyName("statusBlackNum")]
        public string? StatusBlackNum { get; set; }

        [JsonPropertyName("statusDownSpeed")]
        public string? StatusDownSpeed { get; set; }

        [JsonPropertyName("statusUpSpeed")]
        public string? StatusUpSpeed { get; set; }
    }
}

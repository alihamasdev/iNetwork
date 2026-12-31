using System.ComponentModel;
using System.Runtime.CompilerServices;
using INetwork.Models;
using Microsoft.UI.Dispatching;

namespace INetwork.Services;

public sealed class NetworkStore : INotifyPropertyChanged, IDisposable
{
    private readonly TendaRouterAdapter _adapter = new();
    private readonly DispatcherQueue _dispatcher;
    private readonly AppSettingsData _settings;
    private readonly List<LiveSpeedPoint> _speedHistory = [];
    private CancellationTokenSource? _pollingCts;
    private string? _adminPassword;

    public event PropertyChangedEventHandler? PropertyChanged;
    public event EventHandler? SpeedHistoryUpdated;

    public NetworkStore(DispatcherQueue dispatcher)
    {
        _dispatcher = dispatcher;
        _settings = SettingsStore.Load();
        RouterHost = GatewayDiscoveryService.DetectDefaultGateway() ?? AppConfig.DefaultRouterHost;
        _adapter.Configure(RouterHost, _adminPassword);
    }

    private string _routerHost = AppConfig.DefaultRouterHost;
    public string RouterHost
    {
        get => _routerHost;
        private set => SetField(ref _routerHost, value);
    }

    private RouterOverview _overview = RouterOverview.Empty;
    public RouterOverview Overview
    {
        get => _overview;
        private set => SetField(ref _overview, value);
    }

    private string? _connectionError;
    public string? ConnectionError
    {
        get => _connectionError;
        private set => SetField(ref _connectionError, value);
    }

    private bool _requiresAdminPassword;
    public bool RequiresAdminPassword
    {
        get => _requiresAdminPassword;
        set => SetField(ref _requiresAdminPassword, value);
    }

    private bool _isRefreshing;
    public bool IsRefreshing
    {
        get => _isRefreshing;
        private set => SetField(ref _isRefreshing, value);
    }

    public IReadOnlyList<LiveSpeedPoint> LiveSpeedHistory => _speedHistory;

    public SpeedUnit SpeedUnit
    {
        get => _settings.SpeedUnit;
        set
        {
            if (_settings.SpeedUnit == value) return;
            _settings.SpeedUnit = value;
            SettingsStore.Save(_settings);
            OnPropertyChanged();
            SpeedHistoryUpdated?.Invoke(this, EventArgs.Empty);
        }
    }

    public double PollingIntervalSeconds
    {
        get => _settings.PollingIntervalSeconds;
        set
        {
            var clamped = Math.Clamp(value, 1.0, 5.0);
            if (Math.Abs(_settings.PollingIntervalSeconds - clamped) < 0.01) return;
            _settings.PollingIntervalSeconds = clamped;
            SettingsStore.Save(_settings);
            OnPropertyChanged();
            RestartPolling();
        }
    }

    public void StartPolling()
    {
        RestartPolling();
    }

    public void StopPolling()
    {
        _pollingCts?.Cancel();
        _pollingCts?.Dispose();
        _pollingCts = null;
    }

    public void SetAdminPassword(string password)
    {
        _adminPassword = password;
        RequiresAdminPassword = false;
        _adapter.Configure(RouterHost, _adminPassword);
        _ = RefreshNowAsync();
    }

    public async Task RefreshNowAsync()
    {
        var detected = GatewayDiscoveryService.DetectDefaultGateway();
        if (!string.IsNullOrWhiteSpace(detected) && detected != RouterHost)
        {
            RouterHost = detected;
            _adapter.Configure(RouterHost, _adminPassword);
            _speedHistory.Clear();
        }

        IsRefreshing = true;
        try
        {
            var snapshot = await _adapter.FetchStatusAsync();
            Overview = snapshot.Overview;
            ConnectionError = null;
            RequiresAdminPassword = false;

            _speedHistory.Add(new LiveSpeedPoint(
                snapshot.FetchedAt,
                snapshot.Overview.TotalDownloadKBps,
                snapshot.Overview.TotalUploadKBps));

            if (_speedHistory.Count > AppConfig.MaxLiveChartPoints)
            {
                _speedHistory.RemoveAt(0);
            }

            SpeedHistoryUpdated?.Invoke(this, EventArgs.Empty);
        }
        catch (RouterAuthRequiredException)
        {
            RequiresAdminPassword = true;
            ConnectionError = null;
        }
        catch (Exception ex) when (ex is not OperationCanceledException)
        {
            Overview = RouterOverview.Empty;
            ConnectionError = $"Cannot reach your router at {RouterHost}";
        }
        finally
        {
            IsRefreshing = false;
        }
    }

    private void RestartPolling()
    {
        StopPolling();
        var cts = new CancellationTokenSource();
        _pollingCts = cts;
        _ = RunPollingLoopAsync(cts.Token);
    }

    private async Task RunPollingLoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            await RefreshNowAsync();
            try
            {
                await Task.Delay(TimeSpan.FromSeconds(PollingIntervalSeconds), ct);
            }
            catch (OperationCanceledException)
            {
                break;
            }
        }
    }

    private void SetField<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return;
        field = value;
        OnPropertyChanged(name);
    }

    private void OnPropertyChanged([CallerMemberName] string? name = null)
    {
        if (_dispatcher.HasThreadAccess)
        {
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
        }
        else
        {
            _dispatcher.TryEnqueue(() => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name)));
        }
    }

    public void Dispose()
    {
        StopPolling();
        _adapter.Dispose();
    }
}

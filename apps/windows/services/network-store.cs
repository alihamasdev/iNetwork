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
    private readonly Dictionary<string, KnownDevice> _knownByMac = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, LiveDevice> _liveByMac = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, (int Down, int Up)> _pendingLimitOverrides = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, StaticIPReservation> _staticIPByMac = new(StringComparer.OrdinalIgnoreCase);

    private CancellationTokenSource? _pollingCts;
    private string? _adminPassword;
    private bool _pollQosLive;

    public event PropertyChangedEventHandler? PropertyChanged;
    public event EventHandler? SpeedHistoryUpdated;
    public event EventHandler? DevicesUpdated;
    public event EventHandler? StaticIPsUpdated;

    public TendaRouterAdapter Adapter => _adapter;
    public DhcpPoolConfig DhcpPool { get; private set; } = DhcpPoolConfig.Default;
    public IReadOnlyDictionary<string, StaticIPReservation> StaticIPByMac => _staticIPByMac;

    public NetworkStore(DispatcherQueue dispatcher)
    {
        _dispatcher = dispatcher;
        _settings = SettingsStore.Load();

        foreach (var known in DeviceStore.Load())
        {
            if (!string.IsNullOrEmpty(known.MacAddress))
            {
                _knownByMac[known.MacAddress] = known;
            }
        }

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

    public IReadOnlyList<LiveSpeedPoint> LiveSpeedHistory => _speedHistory;
    public IReadOnlyDictionary<string, LiveDevice> LiveDevicesByMac => _liveByMac;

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
            DevicesUpdated?.Invoke(this, EventArgs.Empty);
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

    public bool ShowStaticIPPin
    {
        get => _settings.ShowStaticIPPin;
        set
        {
            if (_settings.ShowStaticIPPin == value) return;
            _settings.ShowStaticIPPin = value;
            SettingsStore.Save(_settings);
            OnPropertyChanged();
            DevicesUpdated?.Invoke(this, EventArgs.Empty);
        }
    }

    public async Task RefreshStaticIPsAsync()
    {
        try
        {
            var (list, pool) = await _adapter.FetchStaticIPsAsync();
            DhcpPool = pool;
            _staticIPByMac.Clear();
            foreach (var r in list)
            {
                _staticIPByMac[r.MacAddress] = r;
            }
            StaticIPsUpdated?.Invoke(this, EventArgs.Empty);
            DevicesUpdated?.Invoke(this, EventArgs.Empty);
        }
        catch { }
    }

    public async Task AddOrUpdateStaticIPAsync(string macAddress, string ipAddress, string remark)
    {
        var mac = NetworkFormatting.NormalizeMAC(macAddress);
        var next = _staticIPByMac.Values
            .Where(r => !r.MacAddress.Equals(mac, StringComparison.OrdinalIgnoreCase))
            .ToList();
        next.Add(new StaticIPReservation(ipAddress, mac, remark));
        await _adapter.SaveStaticIPsAsync(next);
        await RefreshStaticIPsAsync();
    }

    public async Task RemoveStaticIPAsync(string macAddress)
    {
        var mac = NetworkFormatting.NormalizeMAC(macAddress);
        var next = _staticIPByMac.Values
            .Where(r => !r.MacAddress.Equals(mac, StringComparison.OrdinalIgnoreCase))
            .ToList();
        await _adapter.SaveStaticIPsAsync(next);
        await RefreshStaticIPsAsync();
    }

    public void SetActiveRoute(string routeTag)
    {
        var wantsQos = routeTag is "devices" or "saved";
        if (_pollQosLive == wantsQos) return;
        _pollQosLive = wantsQos;
        if (wantsQos)
        {
            _ = RefreshQosAsync();
        }
    }

    public List<MergedDevice> GetMergedDevices()
    {
        return _knownByMac.Values
            .Select(k => new MergedDevice(k, _liveByMac.TryGetValue(k.MacAddress, out var live) ? live : null))
            .ToList();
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
    }

    public async Task RefreshQosAsync()
    {
        try
        {
            var snapshot = await _adapter.FetchQosAsync();
            ReconcileQosSnapshot(snapshot);
            DevicesUpdated?.Invoke(this, EventArgs.Empty);
        }
        catch (RouterAuthRequiredException)
        {
            RequiresAdminPassword = true;
        }
        catch
        {
            // Keep last known devices on transient poll failure.
        }
    }

    public async Task QuickSetLimitAsync(KnownDevice device, int downloadKBps, int uploadKBps)
    {
        var mac = device.MacAddress;
        var prevDown = device.SavedDownloadLimitKBps;
        var prevUp = device.SavedUploadLimitKBps;

        // Optimistic UI update
        _pendingLimitOverrides[mac] = (downloadKBps, uploadKBps);
        device.SavedDownloadLimitKBps = downloadKBps;
        device.SavedUploadLimitKBps = uploadKBps;
        if (_liveByMac.TryGetValue(mac, out var existingLive))
        {
            _liveByMac[mac] = existingLive with
            {
                DownloadLimitKBps = downloadKBps,
                UploadLimitKBps = uploadKBps
            };
        }
        DeviceStore.Save(_knownByMac.Values);
        DevicesUpdated?.Invoke(this, EventArgs.Empty);

        try
        {
            await _adapter.ApplyDevicePolicyAsync(new DevicePolicyUpdate(
                MacAddress: mac,
                CustomName: device.CustomName ?? string.Empty,
                DownloadLimitKBps: downloadKBps,
                UploadLimitKBps: uploadKBps,
                IsBlocked: device.IsBlocked));
        }
        catch
        {
            // Rollback on failure
            device.SavedDownloadLimitKBps = prevDown;
            device.SavedUploadLimitKBps = prevUp;
            if (_liveByMac.TryGetValue(mac, out var live))
            {
                _liveByMac[mac] = live with { DownloadLimitKBps = prevDown, UploadLimitKBps = prevUp };
            }
            DeviceStore.Save(_knownByMac.Values);
            DevicesUpdated?.Invoke(this, EventArgs.Empty);
            throw;
        }
        finally
        {
            _pendingLimitOverrides.Remove(mac);
        }
    }

    public async Task QuickToggleBlockAsync(KnownDevice device)
    {
        var targetBlocked = !device.IsBlocked;
        await _adapter.ApplyDevicePolicyAsync(new DevicePolicyUpdate(
            MacAddress: device.MacAddress,
            CustomName: device.CustomName ?? string.Empty,
            DownloadLimitKBps: device.SavedDownloadLimitKBps,
            UploadLimitKBps: device.SavedUploadLimitKBps,
            IsBlocked: targetBlocked));

        device.IsBlocked = targetBlocked;
        DeviceStore.Save(_knownByMac.Values);
        await RefreshQosAsync();
    }

    public async Task UpdateDeviceDetailsAsync(
        KnownDevice device,
        string? customName,
        string deviceModel,
        DeviceCategory category,
        bool isTrusted,
        int downloadLimitKBps,
        int uploadLimitKBps)
    {
        var cleanName = string.IsNullOrWhiteSpace(customName) ? null : customName.Trim();
        var cleanModel = (deviceModel ?? string.Empty).Trim();

        await _adapter.ApplyDevicePolicyAsync(new DevicePolicyUpdate(
            MacAddress: device.MacAddress,
            CustomName: cleanName ?? string.Empty,
            DownloadLimitKBps: downloadLimitKBps,
            UploadLimitKBps: uploadLimitKBps,
            IsBlocked: device.IsBlocked));

        device.CustomName = cleanName;
        device.DeviceModel = cleanModel;
        device.Category = category;
        device.IsTrusted = isTrusted;
        device.SavedDownloadLimitKBps = downloadLimitKBps;
        device.SavedUploadLimitKBps = uploadLimitKBps;

        if (_liveByMac.TryGetValue(device.MacAddress, out var live))
        {
            _liveByMac[device.MacAddress] = live with
            {
                DownloadLimitKBps = downloadLimitKBps,
                UploadLimitKBps = uploadLimitKBps
            };
        }

        DeviceStore.Save(_knownByMac.Values);
        DevicesUpdated?.Invoke(this, EventArgs.Empty);
    }

    public void DeleteDevice(KnownDevice device)
    {
        _knownByMac.Remove(device.MacAddress);
        DeviceStore.Save(_knownByMac.Values);
        DevicesUpdated?.Invoke(this, EventArgs.Empty);
    }

    private void ReconcileQosSnapshot(RouterQosSnapshot snapshot)
    {
        var dirty = false;
        var nextLive = new Dictionary<string, LiveDevice>(StringComparer.OrdinalIgnoreCase);
        var activeIPs = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

        foreach (var live in snapshot.OnlineDevices)
        {
            var effectiveLive = live;
            if (_pendingLimitOverrides.TryGetValue(live.MacAddress, out var ov))
            {
                effectiveLive = live with { DownloadLimitKBps = ov.Down, UploadLimitKBps = ov.Up };
            }
            nextLive[live.MacAddress] = effectiveLive;
            if (!string.IsNullOrEmpty(live.IpAddress))
            {
                activeIPs[live.IpAddress] = live.MacAddress;
            }

            if (!_knownByMac.TryGetValue(live.MacAddress, out var known))
            {
                var vendor = OuiVendorService.Shared.LookupVendor(live.MacAddress);
                var model = OuiVendorService.Shared.InferModel(live.RouterHostname, vendor, live.IsThisDevice);
                var category = OuiVendorService.Shared.GuessCategory(live.RouterHostname, vendor, live.IsThisDevice);
                known = new KnownDevice
                {
                    MacAddress = live.MacAddress,
                    CustomName = string.IsNullOrWhiteSpace(live.RouterRemark) ? null : live.RouterRemark.Trim(),
                    LastRouterHostname = live.RouterHostname,
                    LastIPAddress = live.IpAddress,
                    VendorName = vendor,
                    Category = category,
                    DeviceModel = model,
                    IsTrusted = live.IsThisDevice,
                    SavedDownloadLimitKBps = effectiveLive.DownloadLimitKBps,
                    SavedUploadLimitKBps = effectiveLive.UploadLimitKBps,
                    IsBlocked = false,
                    FirstSeenAt = snapshot.FetchedAt,
                    LastSeenAt = snapshot.FetchedAt
                };
                _knownByMac[live.MacAddress] = known;
                dirty = true;
            }
            else
            {
                if (known.LastIPAddress != live.IpAddress) { known.LastIPAddress = live.IpAddress; dirty = true; }
                if (known.LastRouterHostname != live.RouterHostname) { known.LastRouterHostname = live.RouterHostname; dirty = true; }
                if (known.IsBlocked) { known.IsBlocked = false; dirty = true; }
                known.LastSeenAt = snapshot.FetchedAt;
            }
        }

        var blockedMacs = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var blocked in snapshot.BlockedDevices)
        {
            blockedMacs.Add(blocked.MacAddress);
            nextLive[blocked.MacAddress] = blocked;

            if (!_knownByMac.TryGetValue(blocked.MacAddress, out var known))
            {
                var vendor = OuiVendorService.Shared.LookupVendor(blocked.MacAddress);
                var model = OuiVendorService.Shared.InferModel(blocked.RouterHostname, vendor, false);
                var category = OuiVendorService.Shared.GuessCategory(blocked.RouterHostname, vendor, false);
                known = new KnownDevice
                {
                    MacAddress = blocked.MacAddress,
                    CustomName = string.IsNullOrWhiteSpace(blocked.RouterRemark) ? null : blocked.RouterRemark.Trim(),
                    LastRouterHostname = blocked.RouterHostname,
                    LastIPAddress = blocked.IpAddress,
                    VendorName = vendor,
                    Category = category,
                    DeviceModel = model,
                    IsTrusted = false,
                    IsBlocked = true,
                    FirstSeenAt = snapshot.FetchedAt,
                    LastSeenAt = snapshot.FetchedAt
                };
                _knownByMac[blocked.MacAddress] = known;
                dirty = true;
            }
            else if (!known.IsBlocked)
            {
                known.IsBlocked = true;
                dirty = true;
            }
        }

        // Sync unblocked devices & clear stale duplicate IPs on offline devices
        foreach (var known in _knownByMac.Values)
        {
            if (known.IsBlocked && !blockedMacs.Contains(known.MacAddress))
            {
                known.IsBlocked = false;
                dirty = true;
            }
            if (!nextLive.ContainsKey(known.MacAddress) &&
                !string.IsNullOrEmpty(known.LastIPAddress) &&
                activeIPs.TryGetValue(known.LastIPAddress, out var ownerMac) &&
                ownerMac != known.MacAddress)
            {
                known.LastIPAddress = string.Empty;
                dirty = true;
            }
        }

        _liveByMac.Clear();
        foreach (var kv in nextLive)
        {
            _liveByMac[kv.Key] = kv.Value;
        }

        if (dirty)
        {
            DeviceStore.Save(_knownByMac.Values);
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
        // Initial QoS + Static IP seed so Devices, Saved Devices, and Static IP pins have instant data
        _ = RefreshQosAsync();
        _ = RefreshStaticIPsAsync();

        while (!ct.IsCancellationRequested)
        {
            await RefreshNowAsync();
            if (_pollQosLive)
            {
                await RefreshQosAsync();
            }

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

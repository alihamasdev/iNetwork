using System.ComponentModel;
using System.Diagnostics;
using System.Net.NetworkInformation;
using System.Runtime.CompilerServices;
using INetwork.Models;
using Microsoft.UI.Dispatching;

namespace INetwork.Services;

public sealed class NetworkStore : INotifyPropertyChanged, IDisposable
{
    private readonly TendaRouterAdapter _adapter = new();
    private readonly TendaRouterAdapter _repeaterAdapter = new("tendawifi.com");
    private readonly DispatcherQueue _dispatcher;
    private readonly AppSettingsData _settings;
    private readonly List<LiveSpeedPoint> _speedHistory = [];
    private readonly Dictionary<string, KnownDevice> _knownByMac = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, LiveDevice> _liveByMac = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, (int Down, int Up)> _pendingLimitOverrides = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, StaticIPReservation> _staticIPByMac = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, DateTimeOffset> _lastAutoRestoreAttempt = new(StringComparer.OrdinalIgnoreCase);

    private CancellationTokenSource? _statusPollingCts;
    private CancellationTokenSource? _qosPollingCts;
    private string? _adminPassword;
    private bool _isWindowOpen = true;
    private bool _pollQosLive;
    private bool _hasSeededInitialData;
    private bool _hasCompletedInitialPoll;
    private bool _hasVerifiedLoginPasswordState;
    private bool _hasLoadedRelayMode;
    private WifiRelayMode _wifiRelayMode = WifiRelayMode.Disabled;
    private bool _isBridgedRepeaterActive;
    private string? _currentGatewayMac;
    private bool _isCurrentGatewayVerifiedSupported;
    private int _consecutiveFailureCount;
    private Uri? _didAutoOpenQuickSetupUri;
    private bool _disposed;

    public event PropertyChangedEventHandler? PropertyChanged;
    public event EventHandler? SpeedHistoryUpdated;
    public event EventHandler? DevicesUpdated;
    public event EventHandler? StaticIPsUpdated;
    public event EventHandler<KnownDevice>? UnknownDeviceDetected;

    public TendaRouterAdapter Adapter => _adapter;
    public TendaRouterAdapter LocalDeviceAdapter => IsBridgedRepeaterActive ? _repeaterAdapter : _adapter;
    public DeviceUsageMonitor UsageMonitor { get; }
    public DhcpPoolConfig DhcpPool { get; private set; } = DhcpPoolConfig.Default;
    public IReadOnlyDictionary<string, StaticIPReservation> StaticIPByMac => _staticIPByMac;

    public NetworkStore(DispatcherQueue dispatcher)
    {
        _dispatcher = dispatcher;
        UsageMonitor = new DeviceUsageMonitor(dispatcher);
        _settings = SettingsStore.Load();
        LaunchAtLoginService.RegisterDefaultOnFirstLaunchIfNeeded(_settings);
        _openAtLogin = LaunchAtLoginService.IsEnabled;
        BackgroundMonitorService.SyncInBackground(_settings.NotifyOnUnknownDevice);

        foreach (var known in DeviceStore.Load())
        {
            if (!string.IsNullOrEmpty(known.MacAddress))
            {
                _knownByMac[known.MacAddress] = known;
            }
        }

        var detectedGateway = GatewayDiscoveryService.DetectDefaultGateway();
        RouterHost = detectedGateway ?? AppConfig.DefaultRouterHost;
        _adminPassword = CredentialStore.LoadPassword(RouterHost);
        _adapter.Configure(RouterHost, _adminPassword);

        if (!string.IsNullOrWhiteSpace(detectedGateway))
        {
            _currentGatewayMac = RouterFingerprintService.LookupGatewayMAC(RouterHost);
            ApplyCachedCompatibility(RouterHost, _currentGatewayMac);
        }
        else
        {
            Compatibility = RouterCompatibility.Offline;
        }

        NetworkChange.NetworkAddressChanged += OnNetworkChanged;
        NetworkChange.NetworkAvailabilityChanged += OnNetworkAvailabilityChanged;
    }

    private RouterCompatibility _compatibility = RouterCompatibility.SupportedTenda;
    public RouterCompatibility Compatibility
    {
        get => _compatibility;
        private set
        {
            if (Equals(_compatibility, value)) return;
            _compatibility = value;
            OnPropertyChanged();
        }
    }

    private bool _isCheckingCompatibility;
    public bool IsCheckingCompatibility
    {
        get => _isCheckingCompatibility;
        private set => SetField(ref _isCheckingCompatibility, value);
    }

    public WifiRelayMode WifiRelayMode
    {
        get => _wifiRelayMode;
        private set => SetField(ref _wifiRelayMode, value);
    }

    public bool IsBridgedRepeaterActive
    {
        get => _isBridgedRepeaterActive;
        private set => SetField(ref _isBridgedRepeaterActive, value);
    }

    public string? ParentGatewayIP
    {
        get
        {
            var detected = GatewayDiscoveryService.DetectDefaultGateway();
            if (string.IsNullOrWhiteSpace(detected) || detected.Equals(RouterHost, StringComparison.OrdinalIgnoreCase))
            {
                return null;
            }
            return detected;
        }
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

    private Uri? _quickSetupUri;
    public Uri? QuickSetupUri
    {
        get => _quickSetupUri;
        set => SetField(ref _quickSetupUri, value);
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
            StartPolling();
        }
    }

    private bool _openAtLogin;
    public bool OpenAtLogin
    {
        get => _openAtLogin;
        set
        {
            if (_openAtLogin == value) return;
            LaunchAtLoginService.TrySetEnabled(value);
            var actual = LaunchAtLoginService.IsEnabled;
            SetField(ref _openAtLogin, actual);
        }
    }

    public void SyncLaunchAtLoginStatus()
    {
        var actual = LaunchAtLoginService.IsEnabled;
        SetField(ref _openAtLogin, actual, nameof(OpenAtLogin));
    }

    public bool NotifyOnUnknownDevice
    {
        get => _settings.NotifyOnUnknownDevice;
        set
        {
            if (_settings.NotifyOnUnknownDevice == value) return;
            _settings.NotifyOnUnknownDevice = value;
            SettingsStore.Save(_settings);
            OnPropertyChanged();
            BackgroundMonitorService.SyncInBackground(value);
            StartQosPolling();
        }
    }

    public int BackgroundPollingIntervalSeconds
    {
        get => _settings.BackgroundPollingIntervalSeconds;
        set
        {
            var normalized = SettingsStore.NormalizeBackgroundInterval(value);
            if (_settings.BackgroundPollingIntervalSeconds == normalized) return;
            _settings.BackgroundPollingIntervalSeconds = normalized;
            SettingsStore.Save(_settings);
            OnPropertyChanged();
            StartQosPolling();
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
            var activeGateway = _currentGatewayMac ?? RouterFingerprintService.LookupGatewayMAC(RouterHost);
            if (_currentGatewayMac is null && activeGateway is not null)
            {
                _currentGatewayMac = activeGateway;
            }
            var dirty = false;
            foreach (var r in list)
            {
                _staticIPByMac[r.MacAddress] = r;
                if (_knownByMac.TryGetValue(r.MacAddress, out var known) && known.AddGatewayMac(activeGateway))
                {
                    dirty = true;
                }
            }
            if (dirty)
            {
                DeviceStore.Save(_knownByMac.Values);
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

    public void SetWindowOpen(bool open)
    {
        if (_isWindowOpen == open) return;
        _isWindowOpen = open;
        if (!open)
        {
            UsageMonitor.Stop();
        }
        StartPolling();
    }

    public void SetActiveRoute(string routeTag)
    {
        var wantsQos = routeTag is "devices" or "saved";
        if (_pollQosLive == wantsQos) return;
        _pollQosLive = wantsQos;
        // Only switch the QoS polling loop when entering or leaving Devices routes;
        // Status polling continues uninterrupted across all pages.
        StartQosPolling();
    }

    public List<MergedDevice> GetMergedDevices()
    {
        var activeGateway = _currentGatewayMac;
        var source = string.IsNullOrWhiteSpace(activeGateway)
            ? _knownByMac.Values
            : _knownByMac.Values.Where(k => k.BelongsToGateway(activeGateway) || _liveByMac.ContainsKey(k.MacAddress));

        return source
            .Select(k => new MergedDevice(k, _liveByMac.TryGetValue(k.MacAddress, out var live) ? live : null))
            .ToList();
    }

    public void StartPolling()
    {
        if (Compatibility.Kind != RouterCompatibilityKind.SupportedTenda)
        {
            StopPolling();
            return;
        }

        if (!_hasSeededInitialData)
        {
            _hasSeededInitialData = true;
            // One-shot initial seed so Devices, Saved Devices, and Static IP pins have instant data
            if (!_pollQosLive)
            {
                _ = RefreshQosAsync();
            }
            _ = RefreshStaticIPsAsync();
        }

        if (!_hasLoadedRelayMode)
        {
            _ = RefreshWifiRelayModeIfNeededAsync();
        }

        StartStatusPolling();
        StartQosPolling();
    }

    public async Task RefreshWifiRelayModeIfNeededAsync()
    {
        if (Compatibility.Kind != RouterCompatibilityKind.SupportedTenda) return;
        try
        {
            var info = await _adapter.FetchManagementInfoAsync();
            var primaryMode = WifiRelayModeExtensions.FromRaw(info.WifiRelayType);
            if (primaryMode == WifiRelayMode.Disabled)
            {
                var repeaterPwd = CredentialStore.LoadPassword("tendawifi.com");
                _repeaterAdapter.Configure("tendawifi.com", repeaterPwd);
                try
                {
                    var repeaterInfo = await _repeaterAdapter.FetchManagementInfoAsync();
                    var repeaterMode = WifiRelayModeExtensions.FromRaw(repeaterInfo.WifiRelayType);
                    if (repeaterMode is WifiRelayMode.UniversalRepeater or WifiRelayMode.Ap)
                    {
                        WifiRelayMode = repeaterMode;
                        IsBridgedRepeaterActive = true;
                        _hasLoadedRelayMode = true;
                        return;
                    }
                }
                catch { }
                WifiRelayMode = WifiRelayMode.Disabled;
                IsBridgedRepeaterActive = false;
            }
            else
            {
                WifiRelayMode = primaryMode;
                IsBridgedRepeaterActive = false;
            }
            _hasLoadedRelayMode = true;
        }
        catch { }
    }

    public void StopPolling()
    {
        _statusPollingCts?.Cancel();
        _statusPollingCts?.Dispose();
        _statusPollingCts = null;

        _qosPollingCts?.Cancel();
        _qosPollingCts?.Dispose();
        _qosPollingCts = null;
    }

    public void SetAdminPassword(string password)
    {
        _adminPassword = password;
        CredentialStore.SavePassword(RouterHost, password);
        RequiresAdminPassword = false;
        _adapter.Configure(RouterHost, _adminPassword);
        _ = RefreshNowAsync();
    }

    public async Task RecheckCompatibilityAsync()
    {
        if (IsCheckingCompatibility) return;
        IsCheckingCompatibility = true;
        try
        {
            var detected = GatewayDiscoveryService.DetectDefaultGateway();
            if (string.IsNullOrWhiteSpace(detected))
            {
                Compatibility = RouterCompatibility.Offline;
                StopPolling();
                return;
            }

            RouterHost = detected;
            _adminPassword = CredentialStore.LoadPassword(detected);
            _adapter.Configure(detected, _adminPassword);

            // Try the real Tenda status endpoint first so an already-supported router recovers directly.
            try
            {
                var snapshot = await _adapter.FetchStatusAsync();
                var mac = RouterFingerprintService.LookupGatewayMAC(detected);
                _currentGatewayMac = mac;
                _isCurrentGatewayVerifiedSupported = true;
                _consecutiveFailureCount = 0;
                Compatibility = RouterCompatibility.SupportedTenda;
                ConnectionError = null;
                if (mac is not null)
                {
                    RouterCompatibilityCache.Save(RouterCompatibility.SupportedTenda, mac);
                }
                ApplyStatusSnapshot(snapshot);
                StartPolling();
                return;
            }
            catch (RouterAuthRequiredException)
            {
                Compatibility = RouterCompatibility.SupportedTenda;
                RequiresAdminPassword = true;
                ConnectionError = null;
                return;
            }
            catch
            {
                // Fall through to full fingerprinting.
            }

            var result = await RouterFingerprintService.DetectAsync(detected);
            _currentGatewayMac = RouterFingerprintService.LookupGatewayMAC(detected);
            _isCurrentGatewayVerifiedSupported = result.Kind == RouterCompatibilityKind.SupportedTenda;
            Compatibility = result;
            if (result.Kind == RouterCompatibilityKind.SupportedTenda)
            {
                ConnectionError = null;
                await RefreshNowAsync();
                StartPolling();
            }
            else
            {
                StopPolling();
            }
        }
        finally
        {
            IsCheckingCompatibility = false;
        }
    }

    public async Task RefreshNowAsync()
    {
        SyncDetectedGateway();
        if (Compatibility.Kind != RouterCompatibilityKind.SupportedTenda) return;

        try
        {
            var snapshot = await _adapter.FetchStatusAsync();
            MarkConnectedIfNeeded();
            ApplyStatusSnapshot(snapshot);
        }
        catch (Exception ex) when (ex is not OperationCanceledException)
        {
            await HandleRouterErrorAsync(ex);
        }
    }

    public async Task RefreshQosAsync()
    {
        SyncDetectedGateway();
        if (Compatibility.Kind != RouterCompatibilityKind.SupportedTenda) return;

        try
        {
            var snapshot = await _adapter.FetchQosAsync();
            MarkConnectedIfNeeded();
            ReconcileQosSnapshot(snapshot);
            DevicesUpdated?.Invoke(this, EventArgs.Empty);
        }
        catch (Exception ex) when (ex is not OperationCanceledException)
        {
            await HandleRouterErrorAsync(ex);
        }
    }

    private void ApplyStatusSnapshot(RouterStatusSnapshot snapshot)
    {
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

    private void MarkConnectedIfNeeded()
    {
        _consecutiveFailureCount = 0;
        QuickSetupUri = null;
        _didAutoOpenQuickSetupUri = null;
        ConnectionError = null;
        RequiresAdminPassword = false;
        Compatibility = RouterCompatibility.SupportedTenda;

        if (!_isCurrentGatewayVerifiedSupported)
        {
            _isCurrentGatewayVerifiedSupported = true;
            var mac = _currentGatewayMac ?? RouterFingerprintService.LookupGatewayMAC(RouterHost);
            if (mac is not null)
            {
                _currentGatewayMac = mac;
                RouterCompatibilityCache.Save(RouterCompatibility.SupportedTenda, mac);
            }
        }
        else if (_currentGatewayMac is null)
        {
            var mac = RouterFingerprintService.LookupGatewayMAC(RouterHost);
            if (mac is not null)
            {
                _currentGatewayMac = mac;
                RouterCompatibilityCache.Save(RouterCompatibility.SupportedTenda, mac);
            }
        }

        if (!_hasVerifiedLoginPasswordState)
        {
            _hasVerifiedLoginPasswordState = true;
            _ = ClearStalePasswordIfRemovedAsync();
        }
    }

    private async Task ClearStalePasswordIfRemovedAsync()
    {
        var host = RouterHost;
        if (CredentialStore.LoadPassword(host) is null) return;

        try
        {
            var hasPwd = await _adapter.FetchHasLoginPasswordAsync();
            if (!hasPwd && RouterHost == host)
            {
                CredentialStore.DeletePassword(host);
                _adminPassword = null;
                _adapter.Configure(host, null);
            }
        }
        catch
        {
            // Ignore transient check failure.
        }
    }

    private async Task HandleRouterErrorAsync(Exception ex)
    {
        if (ex is OperationCanceledException) return;

        if (ex is RouterQuickSetupRequiredException quickSetup)
        {
            Compatibility = RouterCompatibility.SupportedTenda;
            RequiresAdminPassword = false;
            ConnectionError = null;
            QuickSetupUri = quickSetup.SetupUri;
            if (_didAutoOpenQuickSetupUri != quickSetup.SetupUri)
            {
                _didAutoOpenQuickSetupUri = quickSetup.SetupUri;
                try
                {
                    Process.Start(new ProcessStartInfo(quickSetup.SetupUri.AbsoluteUri) { UseShellExecute = true });
                }
                catch { }
            }
            return;
        }

        if (ex is RouterAuthRequiredException)
        {
            Compatibility = RouterCompatibility.SupportedTenda;
            RequiresAdminPassword = true;
            ConnectionError = null;
            return;
        }

        _consecutiveFailureCount++;

        // If this gateway MAC is already verified as a supported Tenda, never flip to
        // "Unsupported Router" on transient hiccups — only check if the network actually changed.
        if (_isCurrentGatewayVerifiedSupported)
        {
            var detectedIP = GatewayDiscoveryService.DetectDefaultGateway();
            if (string.IsNullOrWhiteSpace(detectedIP))
            {
                Compatibility = RouterCompatibility.Offline;
                Overview = RouterOverview.Empty;
                StopPolling();
                return;
            }

            var detectedMAC = RouterFingerprintService.LookupGatewayMAC(detectedIP);
            if (detectedIP != RouterHost ||
                (detectedMAC is not null && _currentGatewayMac is not null && !detectedMAC.Equals(_currentGatewayMac, StringComparison.OrdinalIgnoreCase)))
            {
                SyncDetectedGateway();
                return;
            }

            // Silently tolerate 1-2 dropped packets; show a soft reconnecting message on 3+.
            if (_consecutiveFailureCount >= 3)
            {
                Overview = RouterOverview.Empty;
                ConnectionError = $"Cannot reach router at {RouterHost}. Retrying…";
            }
            return;
        }

        // Unverified gateway: require 2 consecutive failures before fingerprinting so a single
        // startup hiccup never causes a false "Unsupported Router" screen.
        if (_consecutiveFailureCount < 2) return;

        var ip = GatewayDiscoveryService.DetectDefaultGateway();
        var fingerprinted = await RouterFingerprintService.DetectAsync(ip);
        Compatibility = fingerprinted;
        if (fingerprinted.Kind != RouterCompatibilityKind.SupportedTenda)
        {
            Overview = RouterOverview.Empty;
            StopPolling();
        }
        ConnectionError = $"Cannot reach your router at {RouterHost}";
    }

    private void OnNetworkChanged(object? sender, EventArgs e)
    {
        if (_disposed) return;
        _dispatcher.TryEnqueue(SyncDetectedGateway);
    }

    private void OnNetworkAvailabilityChanged(object? sender, NetworkAvailabilityEventArgs e)
    {
        if (_disposed) return;
        _dispatcher.TryEnqueue(SyncDetectedGateway);
    }

    private void SyncDetectedGateway()
    {
        if (_disposed) return;

        var detected = GatewayDiscoveryService.DetectDefaultGateway();
        if (string.IsNullOrWhiteSpace(detected))
        {
            if (Compatibility.Kind != RouterCompatibilityKind.Offline)
            {
                Compatibility = RouterCompatibility.Offline;
                _currentGatewayMac = null;
                _isCurrentGatewayVerifiedSupported = false;
                _consecutiveFailureCount = 0;
                Overview = RouterOverview.Empty;
                _liveByMac.Clear();
                _staticIPByMac.Clear();
                _speedHistory.Clear();
                ConnectionError = null;
                StopPolling();
                DevicesUpdated?.Invoke(this, EventArgs.Empty);
                StaticIPsUpdated?.Invoke(this, EventArgs.Empty);
                SpeedHistoryUpdated?.Invoke(this, EventArgs.Empty);
            }
            return;
        }

        var detectedMac = RouterFingerprintService.LookupGatewayMAC(detected);
        if (_currentGatewayMac is null && detectedMac is not null)
        {
            _currentGatewayMac = detectedMac;
        }

        var hostChanged = !detected.Equals(RouterHost, StringComparison.OrdinalIgnoreCase);
        var macChanged = detectedMac is not null && _currentGatewayMac is not null &&
            !detectedMac.Equals(_currentGatewayMac, StringComparison.OrdinalIgnoreCase);
        var recoveredFromOffline = Compatibility.Kind == RouterCompatibilityKind.Offline;

        if (!hostChanged && !macChanged && !recoveredFromOffline) return;

        RouterHost = detected;
        _currentGatewayMac = detectedMac;
        _hasCompletedInitialPoll = false;
        _hasVerifiedLoginPasswordState = false;
        _hasSeededInitialData = false;
        _lastAutoRestoreAttempt.Clear();
        _liveByMac.Clear();
        _staticIPByMac.Clear();
        _speedHistory.Clear();
        Overview = RouterOverview.Empty;
        ConnectionError = null;
        RequiresAdminPassword = false;
        QuickSetupUri = null;
        _didAutoOpenQuickSetupUri = null;

        _adminPassword = CredentialStore.LoadPassword(detected);
        _adapter.Configure(detected, _adminPassword);
        _hasLoadedRelayMode = false;
        WifiRelayMode = WifiRelayMode.Disabled;
        IsBridgedRepeaterActive = false;

        ApplyCachedCompatibility(detected, detectedMac);

        DevicesUpdated?.Invoke(this, EventArgs.Empty);
        StaticIPsUpdated?.Invoke(this, EventArgs.Empty);
        SpeedHistoryUpdated?.Invoke(this, EventArgs.Empty);

        if (Compatibility.Kind == RouterCompatibilityKind.SupportedTenda)
        {
            StartPolling();
        }
        else
        {
            StopPolling();
        }
    }

    private void ApplyCachedCompatibility(string host, string? gatewayMac)
    {
        _consecutiveFailureCount = 0;
        if (string.IsNullOrEmpty(gatewayMac))
        {
            _isCurrentGatewayVerifiedSupported = false;
            Compatibility = RouterCompatibility.SupportedTenda;
            return;
        }

        var cached = RouterCompatibilityCache.Load(gatewayMac);
        if (cached is null)
        {
            _isCurrentGatewayVerifiedSupported = false;
            Compatibility = RouterCompatibility.SupportedTenda;
            return;
        }

        if (cached.Kind == RouterCompatibilityKind.SupportedTenda)
        {
            _isCurrentGatewayVerifiedSupported = true;
            Compatibility = RouterCompatibility.SupportedTenda;
        }
        else
        {
            _isCurrentGatewayVerifiedSupported = false;
            Compatibility = RouterCompatibilityCache.ToCompatibility(cached, host);
            _ = QuietRecheckUnsupportedAsync(host, gatewayMac);
        }
    }

    private async Task QuietRecheckUnsupportedAsync(string host, string mac)
    {
        try
        {
            var snapshot = await _adapter.FetchStatusAsync();
            if (_disposed || !RouterHost.Equals(host, StringComparison.OrdinalIgnoreCase)) return;

            RouterCompatibilityCache.Save(RouterCompatibility.SupportedTenda, mac);
            _currentGatewayMac = mac;
            _isCurrentGatewayVerifiedSupported = true;
            _consecutiveFailureCount = 0;
            Compatibility = RouterCompatibility.SupportedTenda;
            ConnectionError = null;
            ApplyStatusSnapshot(snapshot);
            StartPolling();
        }
        catch
        {
            // Still unsupported; remain quiet.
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
        if (!string.IsNullOrWhiteSpace(_currentGatewayMac))
        {
            device.RemoveGatewayMac(_currentGatewayMac);
            if (device.RouterGatewayMacs.Count == 0)
            {
                _knownByMac.Remove(device.MacAddress);
            }
        }
        else
        {
            _knownByMac.Remove(device.MacAddress);
        }
        DeviceStore.Save(_knownByMac.Values);
        DevicesUpdated?.Invoke(this, EventArgs.Empty);
    }

    private void ReconcileQosSnapshot(RouterQosSnapshot snapshot)
    {
        var activeGatewayMac = _currentGatewayMac ?? RouterFingerprintService.LookupGatewayMAC(RouterHost);
        if (_currentGatewayMac is null && activeGatewayMac is not null)
        {
            _currentGatewayMac = activeGatewayMac;
        }

        // Mirror macOS baseline rule: on a brand-new router with no saved devices yet,
        // silently record already-connected devices without flooding notifications.
        var scopedKnownCount = string.IsNullOrWhiteSpace(activeGatewayMac)
            ? _knownByMac.Count
            : _knownByMac.Values.Count(k => k.BelongsToGateway(activeGatewayMac));
        var shouldNotifyNewDevices = _hasCompletedInitialPoll || scopedKnownCount > 0;
        var newlyDiscoveredUntrusted = new List<KnownDevice>();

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
                known.AddGatewayMac(activeGatewayMac);
                _knownByMac[live.MacAddress] = known;
                dirty = true;

                if (shouldNotifyNewDevices && !known.IsTrusted)
                {
                    newlyDiscoveredUntrusted.Add(known);
                }
            }
            else
            {
                if (known.AddGatewayMac(activeGatewayMac)) { dirty = true; }
                if (known.LastIPAddress != live.IpAddress) { known.LastIPAddress = live.IpAddress; dirty = true; }
                if (known.LastRouterHostname != live.RouterHostname) { known.LastRouterHostname = live.RouterHostname; dirty = true; }
                if (known.IsBlocked) { known.IsBlocked = false; dirty = true; }
                known.LastSeenAt = snapshot.FetchedAt;

                // Auto-restore saved alias and speed limits if Tenda forgets them
                if (!live.IsBlocked)
                {
                    CheckAndAutoRestore(known, live);
                }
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
                known.AddGatewayMac(activeGatewayMac);
                _knownByMac[blocked.MacAddress] = known;
                dirty = true;
            }
            else
            {
                if (known.AddGatewayMac(activeGatewayMac)) { dirty = true; }
                if (!known.IsBlocked)
                {
                    known.IsBlocked = true;
                    dirty = true;
                }
            }
        }

        // Sync unblocked devices & clear stale duplicate IPs only for devices belonging to this router
        foreach (var known in _knownByMac.Values)
        {
            if (!string.IsNullOrWhiteSpace(activeGatewayMac) && !known.BelongsToGateway(activeGatewayMac))
            {
                continue;
            }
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

        _hasCompletedInitialPoll = true;

        if (dirty)
        {
            DeviceStore.Save(_knownByMac.Values);
        }

        foreach (var device in newlyDiscoveredUntrusted)
        {
            if (NotifyOnUnknownDevice)
            {
                NotificationService.NotifyNewDevice(device.DisplayName, device.LastIPAddress, device.MacAddress);
            }
            UnknownDeviceDetected?.Invoke(this, device);
        }
    }

    /// <summary>
    /// Automatically re-applies saved custom alias and speed limits when Tenda forgets them
    /// (e.g. after a router reboot or DHCP lease churn), rate-limited to 30s per MAC.
    /// </summary>
    private void CheckAndAutoRestore(KnownDevice known, LiveDevice live)
    {
        var mac = known.MacAddress;
        if (_pendingLimitOverrides.ContainsKey(mac)) return;
        if (_lastAutoRestoreAttempt.TryGetValue(mac, out var lastAttempt) &&
            (DateTimeOffset.UtcNow - lastAttempt).TotalSeconds < 30)
        {
            return;
        }

        var savedName = known.CustomName?.Trim() ?? string.Empty;
        var currentRemark = live.RouterRemark?.Trim() ?? string.Empty;
        var needsNameRestore = !string.IsNullOrEmpty(savedName) && !string.Equals(currentRemark, savedName, StringComparison.Ordinal);

        var needsLimitRestore =
            (known.SavedDownloadLimitKBps > 0 && live.DownloadLimitKBps != known.SavedDownloadLimitKBps) ||
            (known.SavedUploadLimitKBps > 0 && live.UploadLimitKBps != known.SavedUploadLimitKBps);

        if (!needsNameRestore && !needsLimitRestore) return;

        _lastAutoRestoreAttempt[mac] = DateTimeOffset.UtcNow;
        var update = new DevicePolicyUpdate(
            MacAddress: mac,
            CustomName: savedName,
            DownloadLimitKBps: known.SavedDownloadLimitKBps,
            UploadLimitKBps: known.SavedUploadLimitKBps,
            IsBlocked: known.IsBlocked);

        _ = Task.Run(async () =>
        {
            try
            {
                await _adapter.ApplyDevicePolicyAsync(update);
            }
            catch
            {
                // Silent retry after next 30s cooldown window; local saved values stay intact.
            }
        });
    }

    /// <summary>
    /// Live Refresh for /goform/getStatus: runs whenever the window is open (not minimized).
    /// Pauses automatically when minimized or closed, and resumes immediately on restore.
    /// </summary>
    private void StartStatusPolling()
    {
        _statusPollingCts?.Cancel();
        _statusPollingCts?.Dispose();
        _statusPollingCts = null;

        if (!_isWindowOpen || Compatibility.Kind != RouterCompatibilityKind.SupportedTenda) return;

        var cts = new CancellationTokenSource();
        _statusPollingCts = cts;
        _ = RunStatusPollingLoopAsync(cts.Token);
    }

    private async Task RunStatusPollingLoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested && _isWindowOpen && Compatibility.Kind == RouterCompatibilityKind.SupportedTenda)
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

    /// <summary>
    /// Dual-rate polling loop for /goform/getQos:
    /// - Live Refresh rate (1-5s) ONLY when the window is open (not minimized) AND on Devices / Saved Devices.
    /// - Background Check rate (60-210s) on all other pages or when minimized, if New Device Alerts is ON.
    /// - Idle (0 requests) when not on Devices/Saved Devices and New Device Alerts is OFF.
    /// </summary>
    private void StartQosPolling()
    {
        _qosPollingCts?.Cancel();
        _qosPollingCts?.Dispose();
        _qosPollingCts = null;

        if (Compatibility.Kind != RouterCompatibilityKind.SupportedTenda) return;

        var shouldLiveQosPoll = _isWindowOpen && _pollQosLive;
        var shouldBackgroundQosPoll = !shouldLiveQosPoll && NotifyOnUnknownDevice;
        if (!shouldLiveQosPoll && !shouldBackgroundQosPoll) return;

        var cts = new CancellationTokenSource();
        _qosPollingCts = cts;
        _ = RunQosPollingLoopAsync(cts.Token);
    }

    private async Task RunQosPollingLoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested && Compatibility.Kind == RouterCompatibilityKind.SupportedTenda)
        {
            var shouldLiveQosPoll = _isWindowOpen && _pollQosLive;
            var shouldBackgroundQosPoll = !shouldLiveQosPoll && NotifyOnUnknownDevice;

            if (shouldLiveQosPoll)
            {
                await RefreshQosAsync();

                try
                {
                    await Task.Delay(TimeSpan.FromSeconds(PollingIntervalSeconds), ct);
                }
                catch (OperationCanceledException)
                {
                    break;
                }
            }
            else if (shouldBackgroundQosPoll)
            {
                try
                {
                    await Task.Delay(TimeSpan.FromSeconds(BackgroundPollingIntervalSeconds), ct);
                }
                catch (OperationCanceledException)
                {
                    break;
                }

                if (!ct.IsCancellationRequested && NotifyOnUnknownDevice && Compatibility.Kind == RouterCompatibilityKind.SupportedTenda)
                {
                    await RefreshQosAsync();
                }
            }
            else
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
        if (_disposed) return;
        _disposed = true;
        NetworkChange.NetworkAddressChanged -= OnNetworkChanged;
        NetworkChange.NetworkAvailabilityChanged -= OnNetworkAvailabilityChanged;
        UsageMonitor.Dispose();
        StopPolling();
        _adapter.Dispose();
    }
}

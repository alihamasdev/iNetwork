using INetwork.Models;
using INetwork.Services;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;

namespace INetwork;

public static class Program
{
    public const string GuiInstanceMutexName = AppConfig.GuiInstanceMutexName;
    private const string ActivateEventName = AppConfig.ActivateEventName;

    public static bool IsGuiRunning()
    {
        if (Mutex.TryOpenExisting(GuiInstanceMutexName, out var existing))
        {
            existing.Dispose();
            return true;
        }
        return false;
    }

    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            // Headless one-shot check invoked by Windows Task Scheduler ("iNetwork Background Monitor").
            // Intercepted BEFORE WinUI / XAML initializes so there is zero window, zero taskbar flash, and 0 MB RAM between checks.
            if (args.Any(a => a.Equals("--background-check", StringComparison.OrdinalIgnoreCase)))
            {
                RunHeadlessBackgroundCheckAsync().GetAwaiter().GetResult();
                return 0;
            }

            // Headless elevated ETW bandwidth helper invoked on-demand by the Current Usage page.
            var usageIdx = Array.FindIndex(args, a => a.Equals("--usage-helper", StringComparison.OrdinalIgnoreCase));
            if (usageIdx >= 0 && usageIdx + 2 < args.Length && int.TryParse(args[usageIdx + 2], out var parentPid))
            {
                UsageEtwHelper.Run(args[usageIdx + 1], parentPid);
                return 0;
            }

            // On-demand Manual Windows Service (`iNetworkUsageHelper`) registered by the installer
            // for UAC-free Current Usage monitoring.
            if (args.Any(a => a.Equals("--usage-service", StringComparison.OrdinalIgnoreCase)))
            {
                UsageServiceHost.RunAsWindowsService();
                return 0;
            }

            using var guiMutex = new Mutex(initiallyOwned: true, name: GuiInstanceMutexName, out var createdNew);
            if (!createdNew)
            {
                if (EventWaitHandle.TryOpenExisting(ActivateEventName, out var existingEvent))
                {
                    using (existingEvent)
                    {
                        existingEvent.Set();
                    }
                }
                return 0;
            }

            using var activateEvent = new EventWaitHandle(false, EventResetMode.AutoReset, ActivateEventName);
            using var listenerCts = new CancellationTokenSource();
            var listenerThread = new Thread(() =>
            {
                var handles = new WaitHandle[] { activateEvent, listenerCts.Token.WaitHandle };
                while (WaitHandle.WaitAny(handles) == 0)
                {
                    App.BringToFront();
                }
            })
            {
                IsBackground = true,
                Name = "iNetwork.SingleInstanceListener"
            };
            listenerThread.Start();

            WinRT.ComWrappersSupport.InitializeComWrappers();

            Application.Start(p =>
            {
                var context = new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread());
                SynchronizationContext.SetSynchronizationContext(context);
                _ = new App();
            });

            listenerCts.Cancel();
            return 0;
        }
        catch (Exception ex)
        {
            App.WriteCrashLog(ex.ToString());
            return 1;
        }
    }

    private static async Task RunHeadlessBackgroundCheckAsync()
    {
        // If the main GUI app is already running, let it handle polling & alerts and exit immediately.
        if (IsGuiRunning()) return;

        var settings = SettingsStore.Load();
        if (!settings.NotifyOnUnknownDevice) return;

        // Respect the user's configured Background Check interval (60s..210s).
        var configuredInterval = SettingsStore.NormalizeBackgroundInterval(settings.BackgroundPollingIntervalSeconds);
        var now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        if (settings.LastBackgroundCheckUnixSeconds > 0 &&
            (now - settings.LastBackgroundCheckUnixSeconds) < (configuredInterval - 2))
        {
            return;
        }

        settings.LastBackgroundCheckUnixSeconds = now;
        SettingsStore.Save(settings);

        var gateway = GatewayDiscoveryService.DetectDefaultGateway();
        if (string.IsNullOrWhiteSpace(gateway)) return;

        // Skip unsupported / hotspot gateways cached by MAC to avoid unnecessary HTTP probes.
        var gatewayMac = RouterFingerprintService.LookupGatewayMAC(gateway);
        if (gatewayMac is not null)
        {
            var cached = RouterCompatibilityCache.Load(gatewayMac);
            if (cached is not null && cached.Kind != RouterCompatibilityKind.SupportedTenda)
            {
                return;
            }
        }

        var savedPassword = CredentialStore.LoadPassword(gateway);
        using var adapter = new TendaRouterAdapter();
        adapter.Configure(gateway, savedPassword);

        RouterQosSnapshot snapshot;
        try
        {
            snapshot = await adapter.FetchQosAsync();
        }
        catch
        {
            return;
        }

        var existing = DeviceStore.Load();
        var scopedCount = string.IsNullOrWhiteSpace(gatewayMac)
            ? existing.Count
            : existing.Count(d => d.BelongsToGateway(gatewayMac));
        var shouldNotify = scopedCount > 0;
        var byMac = existing.ToDictionary(d => d.MacAddress, StringComparer.OrdinalIgnoreCase);
        var dirty = false;
        var sentNotification = false;

        foreach (var live in snapshot.OnlineDevices)
        {
            if (byMac.TryGetValue(live.MacAddress, out var existingDev))
            {
                if (existingDev.AddGatewayMac(gatewayMac))
                {
                    dirty = true;
                }
                continue;
            }

            var vendor = OuiVendorService.Shared.LookupVendor(live.MacAddress);
            var model = OuiVendorService.Shared.InferModel(live.RouterHostname, vendor, live.IsThisDevice);
            var category = OuiVendorService.Shared.GuessCategory(live.RouterHostname, vendor, live.IsThisDevice);

            var newDevice = new KnownDevice
            {
                MacAddress = live.MacAddress,
                CustomName = string.IsNullOrWhiteSpace(live.RouterRemark) ? null : live.RouterRemark.Trim(),
                LastRouterHostname = live.RouterHostname,
                LastIPAddress = live.IpAddress,
                VendorName = vendor,
                Category = category,
                DeviceModel = model,
                IsTrusted = live.IsThisDevice,
                SavedDownloadLimitKBps = live.DownloadLimitKBps,
                SavedUploadLimitKBps = live.UploadLimitKBps,
                IsBlocked = live.IsBlocked,
                FirstSeenAt = snapshot.FetchedAt,
                LastSeenAt = snapshot.FetchedAt
            };
            newDevice.AddGatewayMac(gatewayMac);

            existing.Add(newDevice);
            byMac[newDevice.MacAddress] = newDevice;
            dirty = true;

            if (shouldNotify && !newDevice.IsTrusted)
            {
                if (NotificationService.NotifyNewDevice(newDevice.DisplayName, live.IpAddress, live.MacAddress))
                {
                    sentNotification = true;
                }
            }
        }

        if (dirty)
        {
            DeviceStore.Save(existing);
        }

        // Brief pause so Windows Notification Platform finishes handing off the toast before exit.
        if (sentNotification)
        {
            await Task.Delay(350);
            NotificationService.Unregister();
        }
    }
}

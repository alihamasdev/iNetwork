using Microsoft.Windows.AppNotifications;
using Microsoft.Windows.AppNotifications.Builder;

namespace INetwork.Services;

/// <summary>
/// Sends native Windows 11 Toast notifications via Windows App SDK AppNotificationManager
/// (supported in unpackaged WinUI 3 apps) for both in-app and headless background alerts.
/// </summary>
public static class NotificationService
{
    private static bool _isRegistered;
    private static Action? _onOpenDevices;

    public static void Register(Action? onOpenDevices = null)
    {
        if (onOpenDevices is not null)
        {
            _onOpenDevices = onOpenDevices;
        }

        if (_isRegistered) return;
        try
        {
            var manager = AppNotificationManager.Default;
            if (_onOpenDevices is not null)
            {
                manager.NotificationInvoked += OnNotificationInvoked;
            }
            manager.Register();
            _isRegistered = true;
        }
        catch
        {
            // Registration can fail in non-interactive sessions; ignore gracefully.
        }
    }

    public static void Unregister()
    {
        if (!_isRegistered) return;
        try
        {
            AppNotificationManager.Default.NotificationInvoked -= OnNotificationInvoked;
            AppNotificationManager.Default.Unregister();
        }
        catch { }
        _isRegistered = false;
    }

    public static bool NotifyNewDevice(string name, string ip, string mac)
    {
        try
        {
            if (!_isRegistered)
            {
                Register();
            }

            var displayName = string.IsNullOrWhiteSpace(name) ? mac : name.Trim();
            var displayIp = string.IsNullOrWhiteSpace(ip) ? "unknown IP" : ip.Trim();

            var builder = new AppNotificationBuilder()
                .AddArgument("action", "openDevices")
                .AddArgument("mac", mac)
                .AddText("New Device Joined Your Wi-Fi")
                .AddText($"{displayName} connected at {displayIp} ({mac})");

            var notification = builder.BuildNotification();
            AppNotificationManager.Default.Show(notification);
            return true;
        }
        catch
        {
            return false;
        }
    }

    private static void OnNotificationInvoked(AppNotificationManager sender, AppNotificationActivatedEventArgs args)
    {
        _onOpenDevices?.Invoke();
    }
}

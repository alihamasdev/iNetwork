using System.ComponentModel;
using INetwork.Models;
using INetwork.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using Windows.UI;

namespace INetwork.Views;

public sealed partial class StatusPage : Page
{
    private NetworkStore? _store;

    private static readonly SolidColorBrush HealthyBrush = new(Color.FromArgb(255, 46, 204, 113));
    private static readonly SolidColorBrush HealthyFillBrush = new(Color.FromArgb(36, 46, 204, 113));
    private static readonly SolidColorBrush HealthyLineBrush = new(Color.FromArgb(120, 46, 204, 113));

    private static readonly SolidColorBrush ErrorBrush = new(Color.FromArgb(255, 255, 95, 87));
    private static readonly SolidColorBrush ErrorFillBrush = new(Color.FromArgb(36, 255, 95, 87));
    private static readonly SolidColorBrush ErrorLineBrush = new(Color.FromArgb(120, 255, 95, 87));

    public StatusPage()
    {
        InitializeComponent();
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        if (e.Parameter is NetworkStore store)
        {
            _store = store;
            _store.PropertyChanged += Store_PropertyChanged;
            _store.SpeedHistoryUpdated += Store_SpeedHistoryUpdated;
            SyncUI();
        }
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        if (_store is not null)
        {
            _store.PropertyChanged -= Store_PropertyChanged;
            _store.SpeedHistoryUpdated -= Store_SpeedHistoryUpdated;
        }
    }

    private void Store_PropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        SyncUI();
    }

    private void Store_SpeedHistoryUpdated(object? sender, EventArgs e)
    {
        if (_store is null) return;
        SpeedChart.UpdateData(_store.LiveSpeedHistory, _store.SpeedUnit);
    }

    private void SyncUI()
    {
        if (_store is null) return;

        var overview = _store.Overview;
        var routerReachable = overview.IsConnected && _store.ConnectionError is null;
        var internetReachable = routerReachable && overview.HasInternet;

        // Error InfoBar
        if (!string.IsNullOrEmpty(_store.ConnectionError))
        {
            ErrorInfoBar.Message = _store.ConnectionError;
            ErrorInfoBar.IsOpen = true;
        }
        else
        {
            ErrorInfoBar.IsOpen = false;
        }

        // Router node & connector
        var routerBrush = routerReachable ? HealthyBrush : ErrorBrush;
        RouterCircle.Background = routerReachable ? HealthyFillBrush : ErrorFillBrush;
        RouterArcOuter.Stroke = routerBrush;
        RouterArcInner.Stroke = routerBrush;
        RouterBox.Stroke = routerBrush;
        RouterLed1.Fill = routerBrush;
        RouterLed2.Fill = routerBrush;
        RouterLed3.Fill = routerBrush;
        RouterLineLeft.Background = routerReachable ? HealthyLineBrush : ErrorLineBrush;
        RouterLineRight.Background = routerReachable ? HealthyLineBrush : ErrorLineBrush;
        RouterCheckBadge.Background = routerBrush;
        RouterCheckIcon.Glyph = routerReachable ? "\uE73E" : "\uE711";

        // Internet node & connector
        InternetCircle.Background = internetReachable ? HealthyFillBrush : ErrorFillBrush;
        InternetIcon.Foreground = internetReachable ? HealthyBrush : ErrorBrush;
        InternetLineLeft.Background = internetReachable ? HealthyLineBrush : ErrorLineBrush;
        InternetLineRight.Background = internetReachable ? HealthyLineBrush : ErrorLineBrush;
        InternetCheckBadge.Background = internetReachable ? HealthyBrush : ErrorBrush;
        InternetCheckIcon.Glyph = internetReachable ? "\uE73E" : "\uE711";

        // Status text
        if (!routerReachable)
        {
            ConnectionStatusText.Text = $"Cannot reach your router at {_store.RouterHost}";
            ConnectionStatusText.Foreground = ErrorBrush;
        }
        else if (!internetReachable)
        {
            ConnectionStatusText.Text = "Router is reachable, but internet connection is down";
            ConnectionStatusText.Foreground = ErrorBrush;
        }
        else
        {
            ConnectionStatusText.Text = "You can access the internet";
            ConnectionStatusText.Foreground = HealthyBrush;
        }

        // Metrics
        AttachedDevicesValue.Text = overview.OnlineCount.ToString();
        DownloadSpeedValue.Text = NetworkFormatting.FormatSpeed(overview.TotalDownloadKBps, _store.SpeedUnit);
        UploadSpeedValue.Text = NetworkFormatting.FormatSpeed(overview.TotalUploadKBps, _store.SpeedUnit);

        SpeedChart.UpdateData(_store.LiveSpeedHistory, _store.SpeedUnit);
    }

    private async void RetryButton_Click(object sender, RoutedEventArgs e)
    {
        if (_store is not null)
        {
            await _store.RefreshNowAsync();
        }
    }
}

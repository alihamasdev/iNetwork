using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using INetwork.Models;
using INetwork.Services;
using INetwork.Views;
using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Animation;
using Microsoft.UI.Xaml.Navigation;
using Windows.Graphics;

namespace INetwork;

public sealed partial class MainWindow : Window
{
    public static IntPtr WindowHandle { get; private set; }
    private readonly NetworkStore _store;
    private bool _isShowingPasswordDialog;
    private bool _isShowingQuickSetupDialog;

    public MainWindow()
    {
        InitializeComponent();
        WindowHandle = WinRT.Interop.WindowNative.GetWindowHandle(this);

        _store = new NetworkStore(DispatcherQueue);
        _store.PropertyChanged += Store_PropertyChanged;

        ExtendsContentIntoTitleBar = true;
        SetTitleBar(AppTitleBar);
        Title = AppConfig.AppDisplayName;
        AppTitleText.Text = AppConfig.AppDisplayName;

        var iconPath = Path.Combine(AppContext.BaseDirectory, "assets", AppConfig.IconFileName);
        if (File.Exists(iconPath))
        {
            AppWindow.SetIcon(iconPath);
        }

        // Exact Windows 11 Settings backdrop material (Mica Base)
        SystemBackdrop = new MicaBackdrop { Kind = MicaKind.Base };

        ConfigureInitialWindowSize();

        NavView.SelectedItem = NavView.MenuItems[0];
        ContentFrame.Navigate(typeof(StatusPage), _store);
        UpdateCompatibilityOverlay();

        AppWindow.Changed += AppWindow_Changed;
        Activated += MainWindow_Activated;
        Closed += (_, _) =>
        {
            AppWindow.Changed -= AppWindow_Changed;
            Activated -= MainWindow_Activated;
            NotificationService.Unregister();
            _store.Dispose();
        };
        _store.StartPolling();
    }

    private void MainWindow_Activated(object sender, WindowActivatedEventArgs args)
    {
        if (args.WindowActivationState != WindowActivationState.Deactivated)
        {
            _store.SyncLaunchAtLoginStatus();
        }
    }

    public void BringToFront()
    {
        DispatcherQueue.TryEnqueue(() =>
        {
            if (AppWindow.Presenter is OverlappedPresenter presenter &&
                presenter.State == OverlappedPresenterState.Minimized)
            {
                presenter.Restore();
            }

            Activate();
            if (WindowHandle != IntPtr.Zero)
            {
                SetForegroundWindow(WindowHandle);
            }
        });
    }

    public void BringToFrontAndOpenDevices()
    {
        DispatcherQueue.TryEnqueue(() =>
        {
            if (AppWindow.Presenter is OverlappedPresenter presenter &&
                presenter.State == OverlappedPresenterState.Minimized)
            {
                presenter.Restore();
            }

            if (ContentFrame.CurrentSourcePageType != typeof(DevicesPage))
            {
                ContentFrame.Navigate(typeof(DevicesPage), _store);
            }

            Activate();
            if (WindowHandle != IntPtr.Zero)
            {
                SetForegroundWindow(WindowHandle);
            }
        });
    }

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    private void AppWindow_Changed(AppWindow sender, AppWindowChangedEventArgs args)
    {
        if (!args.DidPresenterChange && !args.DidVisibilityChange && !args.DidSizeChange) return;

        var isMinimized = sender.Presenter is OverlappedPresenter presenter
            && presenter.State == OverlappedPresenterState.Minimized;
        var isVisible = sender.IsVisible && !isMinimized;
        _store.SetWindowOpen(isVisible);
    }

    private void ConfigureInitialWindowSize()
    {
        var displayArea = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary);
        var workArea = displayArea.WorkArea;

        var targetWidth = Math.Min(1200, Math.Max(820, workArea.Width - 64));
        var targetHeight = Math.Min(760, Math.Max(560, workArea.Height - 64));

        AppWindow.Resize(new SizeInt32(targetWidth, targetHeight));

        var x = workArea.X + (workArea.Width - targetWidth) / 2;
        var y = workArea.Y + (workArea.Height - targetHeight) / 2;
        AppWindow.Move(new PointInt32(x, y));
    }

    private void NavView_DisplayModeChanged(NavigationView sender, NavigationViewDisplayModeChangedEventArgs args)
    {
        // In Minimal mode, both Back and Hamburger buttons sit on the left (~96px).
        // In Expanded mode, only Back sits on the left (~56px), matching Windows 11 Settings.
        var isMinimal = args.DisplayMode == NavigationViewDisplayMode.Minimal;
        NavView.IsPaneToggleButtonVisible = isMinimal;
        NavView.IsPaneOpen = !isMinimal;
        AppTitleBar.Margin = new Thickness(isMinimal ? 96 : 52, 0, 0, 0);
        AppTitleText.Margin = new Thickness(4, 0, 0, 0);
    }

    private void NavView_BackRequested(NavigationView sender, NavigationViewBackRequestedEventArgs args)
    {
        if (ContentFrame.CanGoBack)
        {
            ContentFrame.GoBack();
        }
    }

    private void ContentFrame_Navigated(object sender, NavigationEventArgs e)
    {
        NavView.IsBackEnabled = ContentFrame.CanGoBack;

        if (e.SourcePageType == typeof(SettingsPage))
        {
            NavView.SelectedItem = NavView.FooterMenuItems[0];
            _store.SetActiveRoute("settings");
        }
        else if (e.SourcePageType == typeof(DevicesPage))
        {
            NavView.SelectedItem = DevicesNavItem;
            _store.SetActiveRoute("devices");
        }
        else if (e.SourcePageType == typeof(CurrentUsagePage))
        {
            NavView.SelectedItem = CurrentUsageNavItem;
            _store.SetActiveRoute("usage");
        }
        else if (e.SourcePageType == typeof(SavedDevicesPage))
        {
            NavView.SelectedItem = DevicesNavItem;
            _store.SetActiveRoute("saved");
        }
        else if (e.SourcePageType == typeof(StaticIPPage))
        {
            NavView.SelectedItem = StaticIPNavItem;
            _store.SetActiveRoute("staticip");
        }
        else if (e.SourcePageType == typeof(PortForwardingPage))
        {
            NavView.SelectedItem = PortForwardingNavItem;
            _store.SetActiveRoute("portfwd");
        }
        else if (e.SourcePageType == typeof(WirelessPage))
        {
            NavView.SelectedItem = WirelessNavItem;
            _store.SetActiveRoute("wireless");
        }
        else if (e.SourcePageType == typeof(InternetPage))
        {
            NavView.SelectedItem = InternetNavItem;
            _store.SetActiveRoute("internet");
        }
        else if (e.SourcePageType == typeof(AdministrationPage))
        {
            NavView.SelectedItem = AdministrationNavItem;
            _store.SetActiveRoute("admin");
        }
        else if (e.SourcePageType == typeof(StatusPage))
        {
            NavView.SelectedItem = StatusNavItem;
            _store.SetActiveRoute("status");
        }

        UpdateCompatibilityOverlay();
    }

    private void NavView_ItemInvoked(NavigationView sender, NavigationViewItemInvokedEventArgs args)
    {
        if (args.InvokedItemContainer?.Tag is string tag && tag == "devices")
        {
            if (ContentFrame.CurrentSourcePageType == typeof(SavedDevicesPage))
            {
                ContentFrame.Navigate(
                    typeof(DevicesPage),
                    _store,
                    new SlideNavigationTransitionInfo { Effect = SlideNavigationTransitionEffect.FromLeft });
            }
        }
    }

    private void NavView_SelectionChanged(NavigationView sender, NavigationViewSelectionChangedEventArgs args)
    {
        if (args.SelectedItemContainer?.Tag is not string tag) return;

        Type? target = tag switch
        {
            "status" => typeof(StatusPage),
            "devices" => typeof(DevicesPage),
            "usage" => typeof(CurrentUsagePage),
            "staticip" => typeof(StaticIPPage),
            "portfwd" => typeof(PortForwardingPage),
            "wireless" => typeof(WirelessPage),
            "internet" => typeof(InternetPage),
            "admin" => typeof(AdministrationPage),
            "settings" => typeof(SettingsPage),
            _ => null
        };

        if (target is not null && ContentFrame.CurrentSourcePageType != target)
        {
            ContentFrame.Navigate(target, _store);
        }
    }

    private void Store_PropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(NetworkStore.Overview))
        {
            var count = _store.Overview.OnlineCount;
            DevicesCountBadge.Value = count;
            DevicesCountBadge.Visibility = count > 0 ? Visibility.Visible : Visibility.Collapsed;
        }
        else if (e.PropertyName == nameof(NetworkStore.RequiresAdminPassword) && _store.RequiresAdminPassword)
        {
            _ = ShowAdminPasswordDialogAsync();
        }
        else if (e.PropertyName == nameof(NetworkStore.QuickSetupUri) && _store.QuickSetupUri is not null)
        {
            _ = ShowQuickSetupDialogAsync(_store.QuickSetupUri);
        }
        else if (e.PropertyName is nameof(NetworkStore.Compatibility) or nameof(NetworkStore.IsCheckingCompatibility) or nameof(NetworkStore.WifiRelayMode) or nameof(NetworkStore.IsBridgedRepeaterActive))
        {
            UpdateCompatibilityOverlay();
        }
    }

    private bool _isShowingRelayUnsupported;

    private void UpdateCompatibilityOverlay()
    {
        var currentPage = ContentFrame.CurrentSourcePageType;
        var isRepeaterMode = _store.WifiRelayMode != WifiRelayMode.Disabled;
        InternetNavItem.Visibility = isRepeaterMode ? Visibility.Collapsed : Visibility.Visible;
        if (isRepeaterMode && currentPage == typeof(InternetPage))
        {
            ContentFrame.Navigate(typeof(StatusPage), _store);
            return;
        }

        var isSettingsOrUsage = currentPage == typeof(SettingsPage)
            || currentPage == typeof(CurrentUsagePage);
        var compat = _store.Compatibility;
        var showRouterUnsupported = !isSettingsOrUsage && compat.Kind != RouterCompatibilityKind.SupportedTenda;
        var showRelayUnsupported = !showRouterUnsupported
            && !isSettingsOrUsage
            && !_store.IsBridgedRepeaterActive
            && !_store.WifiRelayMode.SupportsPage(currentPage);
        var showOverlay = showRouterUnsupported || showRelayUnsupported;

        _isShowingRelayUnsupported = showRelayUnsupported;
        UnsupportedRouterOverlay.Visibility = showOverlay ? Visibility.Visible : Visibility.Collapsed;
        ContentFrame.Visibility = showOverlay ? Visibility.Collapsed : Visibility.Visible;

        if (!showOverlay) return;

        if (showRelayUnsupported)
        {
            var mode = _store.WifiRelayMode;
            var feature = WifiRelayModeExtensions.FeatureNameForPage(currentPage);
            UnsupportedIcon.Glyph = "\uE701";
            UnsupportedTitleText.Text = $"Not Available in {mode.DisplayName()}";
            UnsupportedDetailText.Text = mode.UnsupportedMessage(feature);
            UnsupportedRetrySpinner.IsActive = false;
            UnsupportedRetrySpinner.Visibility = Visibility.Collapsed;

            var parentIp = _store.ParentGatewayIP;
            if (!string.IsNullOrEmpty(parentIp))
            {
                UnsupportedRetryLabel.Text = $"Connect to Parent Router ({parentIp})";
                UnsupportedRetryButton.IsEnabled = true;
                UnsupportedRetryButton.Visibility = Visibility.Visible;
            }
            else
            {
                UnsupportedRetryButton.Visibility = Visibility.Collapsed;
            }
            return;
        }

        UnsupportedIcon.Glyph = compat.Kind switch
        {
            RouterCompatibilityKind.MobileHotspot => "\uE704",
            RouterCompatibilityKind.Offline => "\uF384",
            _ => "\uE701"
        };

        UnsupportedTitleText.Text = compat.Kind switch
        {
            RouterCompatibilityKind.MobileHotspot => "Mobile Hotspot Detected",
            RouterCompatibilityKind.Offline => "No Network Connection",
            RouterCompatibilityKind.UnsupportedRouter => compat.IsTendaModel
                ? "Unsupported Tenda Model"
                : "Unsupported Router",
            _ => "Connected"
        };

        UnsupportedDetailText.Text = compat.Kind switch
        {
            RouterCompatibilityKind.MobileHotspot =>
                $"You're connected via a mobile hotspot ({compat.GatewayIP}). Router controls and bandwidth management aren't available on cellular hotspots.",
            RouterCompatibilityKind.Offline =>
                "Connect your PC to your Tenda Wi-Fi network to view live speeds and manage devices.",
            RouterCompatibilityKind.UnsupportedRouter => FormatUnsupportedRouterDetail(compat),
            _ => string.Empty
        };

        var busy = _store.IsCheckingCompatibility;
        UnsupportedRetryLabel.Text = "Check Again";
        UnsupportedRetryButton.Visibility = Visibility.Visible;
        UnsupportedRetryButton.IsEnabled = !busy;
        UnsupportedRetrySpinner.IsActive = busy;
        UnsupportedRetrySpinner.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
    }

    private static string FormatUnsupportedRouterDetail(RouterCompatibility compat)
    {
        string routerDesc;
        if (!string.IsNullOrEmpty(compat.Brand) && !string.IsNullOrEmpty(compat.Model))
        {
            routerDesc = $"a {compat.Brand} ({compat.Model}) router";
        }
        else if (!string.IsNullOrEmpty(compat.Brand))
        {
            routerDesc = $"a {compat.Brand} router";
        }
        else if (!string.IsNullOrEmpty(compat.Model))
        {
            routerDesc = $"a {compat.Model} router";
        }
        else
        {
            routerDesc = "an unrecognized router";
        }

        if (compat.IsTendaModel)
        {
            return $"You're connected to {routerDesc} at {compat.GatewayIP}, which doesn't expose Tenda's local web management API. iNetwork supports Tenda F3, N-series, and AC-series routers.";
        }

        return $"You're connected to {routerDesc} at {compat.GatewayIP}. iNetwork currently supports Tenda F3, N-series, and AC-series routers.";
    }

    private async void UnsupportedRetryButton_Click(object sender, RoutedEventArgs e)
    {
        await _store.RecheckCompatibilityAsync();
    }

    private async Task ShowQuickSetupDialogAsync(Uri setupUri)
    {
        if (_isShowingQuickSetupDialog || _isShowingPasswordDialog || Content.XamlRoot is null) return;
        _isShowingQuickSetupDialog = true;

        try
        {
            var dialog = new ContentDialog
            {
                XamlRoot = Content.XamlRoot,
                Title = "Router Setup Required",
                Content = new TextBlock
                {
                    Text = $"Your router at {_store.RouterHost} hasn't finished initial setup. We opened Quick Setup in your browser—complete it there, then come back to iNetwork.",
                    TextWrapping = TextWrapping.Wrap,
                    MaxWidth = 380
                },
                PrimaryButtonText = "Retry",
                SecondaryButtonText = "Open Setup Page",
                CloseButtonText = "Quit",
                DefaultButton = ContentDialogButton.Primary
            };

            var result = await dialog.ShowAsync();
            if (result == ContentDialogResult.Primary)
            {
                _store.QuickSetupUri = null;
                _ = _store.RefreshNowAsync();
            }
            else if (result == ContentDialogResult.Secondary)
            {
                try
                {
                    Process.Start(new ProcessStartInfo(setupUri.AbsoluteUri) { UseShellExecute = true });
                }
                catch { }
                _store.QuickSetupUri = null;
                _ = _store.RefreshNowAsync();
            }
            else
            {
                Application.Current.Exit();
            }
        }
        finally
        {
            _isShowingQuickSetupDialog = false;
        }
    }

    private async Task ShowAdminPasswordDialogAsync()
    {
        if (_isShowingPasswordDialog || Content.XamlRoot is null) return;
        _isShowingPasswordDialog = true;

        try
        {
            var passwordBox = new PasswordBox
            {
                PlaceholderText = "Admin Password",
                Width = 320
            };

            var panel = new StackPanel { Spacing = 10 };
            panel.Children.Add(new TextBlock
            {
                Text = $"Enter the admin password for {_store.RouterHost}.",
                TextWrapping = TextWrapping.Wrap
            });
            panel.Children.Add(passwordBox);

            var dialog = new ContentDialog
            {
                XamlRoot = Content.XamlRoot,
                Title = "Router Password Required",
                Content = panel,
                PrimaryButtonText = "Connect",
                CloseButtonText = "Quit",
                DefaultButton = ContentDialogButton.Primary
            };

            var result = await dialog.ShowAsync();
            if (result == ContentDialogResult.Primary && !string.IsNullOrEmpty(passwordBox.Password))
            {
                _store.SetAdminPassword(passwordBox.Password);
            }
            else
            {
                Application.Current.Exit();
            }
        }
        finally
        {
            _isShowingPasswordDialog = false;
        }
    }
}

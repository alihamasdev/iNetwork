using System.ComponentModel;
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

    public MainWindow()
    {
        InitializeComponent();
        WindowHandle = WinRT.Interop.WindowNative.GetWindowHandle(this);

        _store = new NetworkStore(DispatcherQueue);
        _store.PropertyChanged += Store_PropertyChanged;

        ExtendsContentIntoTitleBar = true;
        SetTitleBar(AppTitleBar);

        var iconPath = Path.Combine(AppContext.BaseDirectory, "assets", "app-icon.ico");
        if (File.Exists(iconPath))
        {
            AppWindow.SetIcon(iconPath);
        }

        // Exact Windows 11 Settings backdrop material (Mica Base)
        SystemBackdrop = new MicaBackdrop { Kind = MicaKind.Base };

        ConfigureInitialWindowSize();

        NavView.SelectedItem = NavView.MenuItems[0];
        ContentFrame.Navigate(typeof(StatusPage), _store);

        Closed += (_, _) => _store.Dispose();
        _store.StartPolling();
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
        else if (e.SourcePageType == typeof(RemoteAccessPage))
        {
            NavView.SelectedItem = RemoteAccessNavItem;
            _store.SetActiveRoute("remote");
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
            "staticip" => typeof(StaticIPPage),
            "portfwd" => typeof(PortForwardingPage),
            "remote" => typeof(RemoteAccessPage),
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

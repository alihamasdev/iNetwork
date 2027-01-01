using INetwork.Controls;
using INetwork.Models;
using INetwork.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Animation;
using Microsoft.UI.Xaml.Navigation;
using Microsoft.UI.Xaml.Shapes;
using Windows.ApplicationModel.DataTransfer;
using Windows.UI;

namespace INetwork.Views;

public sealed partial class SavedDevicesPage : Page
{
    private enum SortColumn { Device, IpAddress, MacAddress, DownloadLimit, UploadLimit }

    private NetworkStore? _store;
    private SortColumn _sortColumn = SortColumn.IpAddress;
    private bool _sortAscending = true;
    private string _searchText = string.Empty;

    private readonly Dictionary<string, (Ellipse Dot, TextBlock IpText, TextBlock NameText)> _rowHandles = new(StringComparer.OrdinalIgnoreCase);
    private List<string> _lastOrder = [];
    private SpeedUnit _lastRenderedUnit = SpeedUnit.Mixed;
    private bool _lastShowPin = true;

    private static readonly SolidColorBrush PinActiveBrush = new(Color.FromArgb(255, 140, 158, 255));
    private static readonly SolidColorBrush PinPendingBrush = new(Color.FromArgb(255, 255, 149, 0));
    private static readonly SolidColorBrush PinOfflineBrush = new(Color.FromArgb(255, 130, 130, 130));

    private static readonly SolidColorBrush OnlineDotBrush = new(Color.FromArgb(255, 46, 204, 113));
    private static readonly SolidColorBrush BlockedDotBrush = new(Color.FromArgb(255, 255, 95, 87));
    private static readonly SolidColorBrush OfflineDotBrush = new(Color.FromArgb(255, 130, 130, 130));
    private static readonly SolidColorBrush ThisPcIconBrush = new(Color.FromArgb(255, 10, 132, 255));
    private static readonly SolidColorBrush ThisPcBgBrush = new(Color.FromArgb(40, 10, 132, 255));

    public SavedDevicesPage()
    {
        InitializeComponent();
        HeaderBreadcrumb.ItemsSource = new[] { "Devices", "Saved Devices" };
        BuildHeaderColumns();
        Loaded += (_, _) => FocusSink.Focus(FocusState.Programmatic);
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        if (e.Parameter is NetworkStore store)
        {
            _store = store;
            _store.DevicesUpdated += Store_DevicesUpdated;
            RenderList(forceRebuild: true);
        }
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        if (_store is not null)
        {
            _store.DevicesUpdated -= Store_DevicesUpdated;
        }
    }

    private void HeaderBreadcrumb_ItemClicked(BreadcrumbBar sender, BreadcrumbBarItemClickedEventArgs args)
    {
        if (args.Index == 0 && _store is not null)
        {
            if (Frame.CanGoBack)
            {
                Frame.GoBack();
            }
            else
            {
                Frame.Navigate(
                    typeof(DevicesPage),
                    _store,
                    new SlideNavigationTransitionInfo { Effect = SlideNavigationTransitionEffect.FromLeft });
            }
        }
    }

    private void Background_PointerPressed(object sender, PointerRoutedEventArgs e)
    {
        if (e.OriginalSource is DependencyObject src && !IsDescendantOf(src, SearchBox))
        {
            FocusSink.Focus(FocusState.Programmatic);
        }
    }

    private static bool IsDescendantOf(DependencyObject child, DependencyObject parent)
    {
        var current = child;
        while (current is not null)
        {
            if (current == parent) return true;
            current = VisualTreeHelper.GetParent(current);
        }
        return false;
    }

    private void Store_DevicesUpdated(object? sender, EventArgs e)
    {
        DispatcherQueue.TryEnqueue(() => RenderList(forceRebuild: false));
    }

    private void SearchBox_TextChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        _searchText = sender.Text ?? string.Empty;
        RenderList(forceRebuild: true);
    }

    private void BuildHeaderColumns()
    {
        HeaderGrid.Children.Clear();
        AddSortHeader("Device", SortColumn.Device, 0, HorizontalAlignment.Left);
        AddSortHeader("IP Address", SortColumn.IpAddress, 1, HorizontalAlignment.Center);
        AddSortHeader("MAC Address", SortColumn.MacAddress, 2, HorizontalAlignment.Center);
        AddSortHeader("Download Limit", SortColumn.DownloadLimit, 3, HorizontalAlignment.Center);
        AddSortHeader("Upload Limit", SortColumn.UploadLimit, 4, HorizontalAlignment.Center);
    }

    private void AddSortHeader(string title, SortColumn col, int colIndex, HorizontalAlignment align)
    {
        var isActive = _sortColumn == col;
        var content = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4, HorizontalAlignment = align };
        content.Children.Add(new TextBlock
        {
            Text = title,
            FontSize = 12,
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
        });
        if (isActive)
        {
            content.Children.Add(new FontIcon
            {
                Glyph = _sortAscending ? "\uE70E" : "\uE70D",
                FontSize = 9,
                VerticalAlignment = VerticalAlignment.Center,
                Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
            });
        }

        var groupName = $"SavedSort_{col}";
        var flyout = new MenuFlyout();
        var asc = new RadioMenuFlyoutItem { Text = "Ascending Order", GroupName = groupName, IsChecked = isActive && _sortAscending };
        asc.Click += (_, _) => { _sortColumn = col; _sortAscending = true; BuildHeaderColumns(); RenderList(forceRebuild: true); };
        var desc = new RadioMenuFlyoutItem { Text = "Descending Order", GroupName = groupName, IsChecked = isActive && !_sortAscending };
        desc.Click += (_, _) => { _sortColumn = col; _sortAscending = false; BuildHeaderColumns(); RenderList(forceRebuild: true); };
        flyout.Items.Add(asc);
        flyout.Items.Add(desc);
        flyout.Opening += (_, _) =>
        {
            asc.IsChecked = _sortColumn == col && _sortAscending;
            desc.IsChecked = _sortColumn == col && !_sortAscending;
        };

        var btn = new Button
        {
            Content = content,
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            BorderThickness = new Thickness(0),
            Padding = new Thickness(4, 2, 4, 2),
            HorizontalAlignment = align,
            Flyout = flyout
        };
        Grid.SetColumn(btn, colIndex);
        HeaderGrid.Children.Add(btn);
    }

    private void RenderList(bool forceRebuild)
    {
        if (_store is null) return;
        var devices = FilterAndSort(_store.GetMergedDevices());

        if (devices.Count == 0)
        {
            EmptyPanel.Visibility = Visibility.Visible;
            TablePanel.Visibility = Visibility.Collapsed;
            EmptyText.Text = string.IsNullOrWhiteSpace(_searchText)
                ? "No saved devices"
                : $"No saved devices match \"{_searchText.Trim()}\"";
            _lastOrder.Clear();
            _rowHandles.Clear();
            return;
        }

        EmptyPanel.Visibility = Visibility.Collapsed;
        TablePanel.Visibility = Visibility.Visible;

        var currentOrder = devices.Select(d => d.MacAddress).ToList();
        var structureChanged = forceRebuild || _lastRenderedUnit != _store.SpeedUnit || _lastShowPin != _store.ShowStaticIPPin || !currentOrder.SequenceEqual(_lastOrder);

        if (!structureChanged)
        {
            // Update dots, IPs, and names in-place so BandwidthLimitSelect buttons never flicker or close on live polls
            foreach (var dev in devices)
            {
                if (_rowHandles.TryGetValue(dev.MacAddress, out var handle))
                {
                    handle.Dot.Fill = dev.IsBlocked ? BlockedDotBrush : (dev.IsOnline ? OnlineDotBrush : OfflineDotBrush);
                    handle.IpText.Text = dev.IsOnline && !string.IsNullOrEmpty(dev.IpAddress) ? dev.IpAddress : "—";
                    handle.NameText.Text = dev.DisplayName;
                }
            }
            return;
        }

        RowsPanel.Children.Clear();
        _rowHandles.Clear();

        for (var i = 0; i < devices.Count; i++)
        {
            RowsPanel.Children.Add(BuildRow(devices[i]));
            if (i < devices.Count - 1)
            {
                RowsPanel.Children.Add(new Border
                {
                    Height = 1,
                    Background = (Brush)Application.Current.Resources["DividerStrokeColorDefaultBrush"]
                });
            }
        }
        _lastOrder = currentOrder;
        _lastRenderedUnit = _store.SpeedUnit;
        _lastShowPin = _store.ShowStaticIPPin;
    }

    private Grid BuildRow(MergedDevice dev)
    {
        var grid = new Grid { Padding = new Thickness(16, 10, 16, 10), ColumnSpacing = 8 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 160 });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(124) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(148) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(114) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(114) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(36) });

        // Col 0: Icon + Status Dot + Name + Model
        var statusDot = new Ellipse
        {
            Width = 9,
            Height = 9,
            Fill = dev.IsBlocked ? BlockedDotBrush : (dev.IsOnline ? OnlineDotBrush : OfflineDotBrush),
            HorizontalAlignment = HorizontalAlignment.Right,
            VerticalAlignment = VerticalAlignment.Bottom
        };

        var iconHolder = new Grid { Width = 36, Height = 36 };
        iconHolder.Children.Add(new Border
        {
            Width = 34,
            Height = 34,
            CornerRadius = new CornerRadius(8),
            Background = dev.IsThisDevice ? ThisPcBgBrush : (Brush)Application.Current.Resources["SubtleFillColorSecondaryBrush"],
            Child = new FontIcon
            {
                Glyph = dev.Known.Category.Glyph(),
                FontSize = 15,
                Foreground = dev.IsThisDevice ? ThisPcIconBrush : (Brush)Application.Current.Resources["TextFillColorPrimaryBrush"]
            }
        });
        iconHolder.Children.Add(statusDot);

        var nameText = new TextBlock
        {
            Text = dev.DisplayName,
            FontSize = 13,
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            TextTrimming = TextTrimming.CharacterEllipsis
        };

        var textStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 1 };
        textStack.Children.Add(nameText);
        if (!string.IsNullOrWhiteSpace(dev.Known.DeviceModel))
        {
            textStack.Children.Add(new TextBlock
            {
                Text = dev.Known.DeviceModel,
                FontSize = 11.5,
                Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
                TextTrimming = TextTrimming.CharacterEllipsis
            });
        }

        var devContent = new Grid
        {
            ColumnSpacing = 10,
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            Padding = new Thickness(4, 2, 4, 2),
            HorizontalAlignment = HorizontalAlignment.Stretch
        };
        devContent.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        devContent.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        Grid.SetColumn(iconHolder, 0);
        Grid.SetColumn(textStack, 1);
        devContent.Children.Add(iconHolder);
        devContent.Children.Add(textStack);
        devContent.Tapped += async (_, _) =>
        {
            if (_store is not null)
            {
                await EditDeviceDialog.ShowAsync(XamlRoot, _store, dev.Known);
                RenderList(forceRebuild: true);
            }
        };
        Grid.SetColumn(devContent, 0);
        grid.Children.Add(devContent);

        // Col 1: IP Address (with optional Static IP pin icon)
        var hasStatic = _store!.StaticIPByMac.TryGetValue(dev.MacAddress, out var staticRes);
        var ipVal = dev.IsOnline && !string.IsNullOrEmpty(dev.IpAddress)
            ? dev.IpAddress
            : (hasStatic ? staticRes!.IpAddress : "—");
        var (ipBtn, ipText) = MakeCopyButton(ipVal,
            showPin: _store.ShowStaticIPPin && hasStatic,
            pinBrush: !hasStatic ? null : (dev.IsOnline
                ? (string.Equals(dev.IpAddress, staticRes!.IpAddress, StringComparison.OrdinalIgnoreCase) ? PinActiveBrush : PinPendingBrush)
                : PinOfflineBrush));
        Grid.SetColumn(ipBtn, 1);
        grid.Children.Add(ipBtn);

        // Col 2: MAC Address
        var (macBtn, _) = MakeCopyButton(dev.MacAddress);
        Grid.SetColumn(macBtn, 2);
        grid.Children.Add(macBtn);

        // Col 3: Download Limit
        var downLimit = new BandwidthLimitSelect { VerticalAlignment = VerticalAlignment.Center };
        downLimit.Configure(dev.ActiveDownloadLimitKBps, _store!.SpeedUnit, dimWhenUnlimited: true);
        downLimit.LimitSelected += async (_, newDown) =>
        {
            try { await _store.QuickSetLimitAsync(dev.Known, newDown, dev.Known.SavedUploadLimitKBps); }
            catch { RenderList(forceRebuild: true); }
        };
        Grid.SetColumn(downLimit, 3);
        grid.Children.Add(downLimit);

        // Col 4: Upload Limit
        var upLimit = new BandwidthLimitSelect { VerticalAlignment = VerticalAlignment.Center };
        upLimit.Configure(dev.ActiveUploadLimitKBps, _store.SpeedUnit, dimWhenUnlimited: true);
        upLimit.LimitSelected += async (_, newUp) =>
        {
            try { await _store.QuickSetLimitAsync(dev.Known, dev.Known.SavedDownloadLimitKBps, newUp); }
            catch { RenderList(forceRebuild: true); }
        };
        Grid.SetColumn(upLimit, 4);
        grid.Children.Add(upLimit);

        // Col 5: Actions (...)
        var menu = new MenuFlyout();
        var editItem = new MenuFlyoutItem { Text = "Edit Device…", Icon = new FontIcon { Glyph = "\uE70F" } };
        editItem.Click += async (_, _) =>
        {
            await EditDeviceDialog.ShowAsync(XamlRoot, _store, dev.Known);
            RenderList(forceRebuild: true);
        };
        menu.Items.Add(editItem);

        if (!dev.IsThisDevice)
        {
            var blockItem = new MenuFlyoutItem
            {
                Text = dev.IsBlocked ? "Unblock Internet Access" : "Block Internet Access",
                Icon = new FontIcon { Glyph = dev.IsBlocked ? "\uE73E" : "\uF140" }
            };
            blockItem.Click += async (_, _) =>
            {
                if (dev.IsBlocked)
                {
                    await _store.QuickToggleBlockAsync(dev.Known);
                    RenderList(forceRebuild: true);
                }
                else
                {
                    await ConfirmBlockAsync(dev.Known);
                }
            };
            menu.Items.Add(blockItem);
        }

        menu.Items.Add(new MenuFlyoutSeparator());
        var forgetItem = new MenuFlyoutItem { Text = "Forget Device", Icon = new FontIcon { Glyph = "\uE74D" } };
        forgetItem.Click += async (_, _) => await ConfirmForgetAsync(dev.Known);
        menu.Items.Add(forgetItem);

        var moreBtn = new Button
        {
            Content = new FontIcon { Glyph = "\uE712", FontSize = 14 },
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            BorderThickness = new Thickness(0),
            Width = 32,
            Height = 32,
            Padding = new Thickness(0),
            VerticalAlignment = VerticalAlignment.Center,
            Flyout = menu
        };
        Grid.SetColumn(moreBtn, 5);
        grid.Children.Add(moreBtn);

        _rowHandles[dev.MacAddress] = (statusDot, ipText, nameText);
        return grid;
    }

    private static (Button Btn, TextBlock Label) MakeCopyButton(string text, bool showPin = false, Brush? pinBrush = null)
    {
        var label = new TextBlock
        {
            Text = text,
            FontSize = 12,
            Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
        };
        var content = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 5, VerticalAlignment = VerticalAlignment.Center };
        if (showPin)
        {
            content.Children.Add(new FontIcon { Glyph = "\uE718", FontSize = 11, Foreground = pinBrush ?? PinActiveBrush, VerticalAlignment = VerticalAlignment.Center });
        }
        content.Children.Add(label);
        var btn = new Button
        {
            Content = content,
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            BorderThickness = new Thickness(0),
            Padding = new Thickness(6, 4, 6, 4),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        };
        if (text != "—")
        {
            ToolTipService.SetToolTip(btn, "Click to copy");
            btn.Click += (_, _) =>
            {
                var pkg = new DataPackage();
                pkg.SetText(label.Text);
                Clipboard.SetContent(pkg);
            };
        }
        return (btn, label);
    }

    private async Task ConfirmBlockAsync(KnownDevice device)
    {
        if (_store is null) return;
        var dlg = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = $"Block \"{device.DisplayName}\"?",
            Content = "This device will lose internet access until you unblock it.",
            PrimaryButtonText = "Block",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary
        };
        if (await dlg.ShowAsync() == ContentDialogResult.Primary)
        {
            await _store.QuickToggleBlockAsync(device);
            RenderList(forceRebuild: true);
        }
    }

    private async Task ConfirmForgetAsync(KnownDevice device)
    {
        if (_store is null) return;
        var dlg = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = $"Forget \"{device.DisplayName}\"?",
            Content = $"This removes the saved record for {device.MacAddress} from iNetwork.",
            PrimaryButtonText = "Forget",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary
        };
        if (await dlg.ShowAsync() == ContentDialogResult.Primary)
        {
            _store.DeleteDevice(device);
            RenderList(forceRebuild: true);
        }
    }

    private List<MergedDevice> FilterAndSort(List<MergedDevice> list)
    {
        var q = _searchText.Trim().ToLowerInvariant();
        IEnumerable<MergedDevice> filtered = string.IsNullOrEmpty(q)
            ? list
            : list.Where(d =>
                d.DisplayName.ToLowerInvariant().Contains(q) ||
                d.Known.DeviceModel.ToLowerInvariant().Contains(q) ||
                (d.IsOnline && d.IpAddress.ToLowerInvariant().Contains(q)) ||
                d.MacAddress.ToLowerInvariant().Contains(q) ||
                (d.Known.VendorName?.ToLowerInvariant().Contains(q) ?? false));

        var result = filtered.ToList();
        result.Sort((a, b) =>
        {
            int cmp = _sortColumn switch
            {
                SortColumn.Device => string.Compare(a.DisplayName, b.DisplayName, StringComparison.OrdinalIgnoreCase),
                SortColumn.IpAddress => NetworkFormatting.CompareIPStrings(a.IsOnline ? a.IpAddress : string.Empty, b.IsOnline ? b.IpAddress : string.Empty),
                SortColumn.MacAddress => string.Compare(a.MacAddress, b.MacAddress, StringComparison.OrdinalIgnoreCase),
                SortColumn.DownloadLimit => LimitSortKey(a.ActiveDownloadLimitKBps).CompareTo(LimitSortKey(b.ActiveDownloadLimitKBps)),
                SortColumn.UploadLimit => LimitSortKey(a.ActiveUploadLimitKBps).CompareTo(LimitSortKey(b.ActiveUploadLimitKBps)),
                _ => 0
            };
            if (cmp != 0) return _sortAscending ? cmp : -cmp;
            return string.Compare(a.DisplayName, b.DisplayName, StringComparison.OrdinalIgnoreCase);
        });
        return result;
    }

    private static int LimitSortKey(int kbps) => (kbps <= 0 || kbps >= AppConfig.TendaUnlimitedKBps) ? int.MaxValue : kbps;
}

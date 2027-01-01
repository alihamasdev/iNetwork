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

public sealed partial class DevicesPage : Page
{
    private enum SortColumn { Device, IpAddress, Download, Upload, DownloadLimit, UploadLimit }

    private NetworkStore? _store;
    private SortColumn _sortColumn = SortColumn.IpAddress;
    private bool _sortAscending = true;
    private string _searchText = string.Empty;

    // Live row handles keyed by MAC so 1-2s polls update speeds in-place without closing open dropdowns/inputs
    private readonly Dictionary<string, (TextBlock DownText, TextBlock UpText, TextBlock IpText, TextBlock NameText, TextBlock ModelText)> _rowHandles = new(StringComparer.OrdinalIgnoreCase);
    private List<string> _lastConnectedOrder = [];
    private List<string> _lastBlockedOrder = [];
    private SpeedUnit _lastRenderedUnit = SpeedUnit.Mixed;
    private bool _lastShowPin = true;

    private static readonly SolidColorBrush PinActiveBrush = new(Color.FromArgb(255, 140, 158, 255));
    private static readonly SolidColorBrush PinPendingBrush = new(Color.FromArgb(255, 255, 149, 0));

    private static readonly SolidColorBrush DownloadBrush = new(Color.FromArgb(255, 46, 204, 113));
    private static readonly SolidColorBrush UploadBrush = new(Color.FromArgb(255, 255, 149, 0));
    private static readonly SolidColorBrush ThisPcIconBrush = new(Color.FromArgb(255, 10, 132, 255));
    private static readonly SolidColorBrush ThisPcBgBrush = new(Color.FromArgb(40, 10, 132, 255));

    public DevicesPage()
    {
        InitializeComponent();
        BuildHeaderColumns();
        Loaded += (_, _) => FocusSink.Focus(FocusState.Programmatic);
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

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        if (e.Parameter is NetworkStore store)
        {
            _store = store;
            _store.DevicesUpdated += Store_DevicesUpdated;
            _ = _store.RefreshQosAsync();
            RenderLists(forceRebuild: true);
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

    private void Store_DevicesUpdated(object? sender, EventArgs e)
    {
        DispatcherQueue.TryEnqueue(() => RenderLists(forceRebuild: false));
    }

    private void SearchBox_TextChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        _searchText = sender.Text ?? string.Empty;
        RenderLists(forceRebuild: true);
    }

    private void SavedDevicesButton_Click(object sender, RoutedEventArgs e)
    {
        if (_store is not null)
        {
            Frame.Navigate(
                typeof(SavedDevicesPage),
                _store,
                new SlideNavigationTransitionInfo { Effect = SlideNavigationTransitionEffect.FromRight });
        }
    }

    private void BuildHeaderColumns()
    {
        ConnectedHeaderGrid.Children.Clear();
        AddSortHeader("Device", SortColumn.Device, 0, HorizontalAlignment.Left);
        AddSortHeader("IP Address", SortColumn.IpAddress, 1, HorizontalAlignment.Center);
        AddSortHeader("Download", SortColumn.Download, 2, HorizontalAlignment.Center);
        AddSortHeader("Upload", SortColumn.Upload, 3, HorizontalAlignment.Center);
        AddSortHeader("Download Limit", SortColumn.DownloadLimit, 4, HorizontalAlignment.Center);
        AddSortHeader("Upload Limit", SortColumn.UploadLimit, 5, HorizontalAlignment.Center);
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

        var groupName = $"DevSort_{col}";
        var flyout = new MenuFlyout();
        var ascItem = new RadioMenuFlyoutItem { Text = "Ascending Order", GroupName = groupName, IsChecked = isActive && _sortAscending };
        ascItem.Click += (_, _) => { _sortColumn = col; _sortAscending = true; BuildHeaderColumns(); RenderLists(forceRebuild: true); };
        var descItem = new RadioMenuFlyoutItem { Text = "Descending Order", GroupName = groupName, IsChecked = isActive && !_sortAscending };
        descItem.Click += (_, _) => { _sortColumn = col; _sortAscending = false; BuildHeaderColumns(); RenderLists(forceRebuild: true); };
        flyout.Items.Add(ascItem);
        flyout.Items.Add(descItem);
        flyout.Opening += (_, _) =>
        {
            ascItem.IsChecked = _sortColumn == col && _sortAscending;
            descItem.IsChecked = _sortColumn == col && !_sortAscending;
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
        ConnectedHeaderGrid.Children.Add(btn);
    }

    private void RenderLists(bool forceRebuild)
    {
        if (_store is null) return;

        var all = FilterAndSort(_store.GetMergedDevices());
        var connected = all.Where(d => d.IsOnline).ToList();
        var blocked = all.Where(d => d.IsBlocked).ToList();

        ConnectedCountText.Text = connected.Count.ToString();
        BlockedCountText.Text = $"{blocked.Count} / 10";

        // Connected section
        if (connected.Count == 0)
        {
            ConnectedEmptyPanel.Visibility = Visibility.Visible;
            ConnectedTablePanel.Visibility = Visibility.Collapsed;
            ConnectedEmptyText.Text = string.IsNullOrWhiteSpace(_searchText)
                ? "No connected devices"
                : $"No connected devices match \"{_searchText.Trim()}\"";
            _lastConnectedOrder.Clear();
            _rowHandles.Clear();
        }
        else
        {
            ConnectedEmptyPanel.Visibility = Visibility.Collapsed;
            ConnectedTablePanel.Visibility = Visibility.Visible;

            var currentOrder = connected.Select(d => d.MacAddress).ToList();
            var unitChanged = _lastRenderedUnit != _store.SpeedUnit;
            var pinChanged = _lastShowPin != _store.ShowStaticIPPin;
            var structureChanged = forceRebuild || unitChanged || pinChanged || !currentOrder.SequenceEqual(_lastConnectedOrder);

            if (!structureChanged)
            {
                // Update speeds/IPs/names in-place without disrupting any open menu or manual input
                foreach (var dev in connected)
                {
                    if (_rowHandles.TryGetValue(dev.MacAddress, out var handle))
                    {
                        handle.DownText.Text = NetworkFormatting.FormatSpeed(dev.DownloadSpeedKBps, _store.SpeedUnit);
                        handle.UpText.Text = NetworkFormatting.FormatSpeed(dev.UploadSpeedKBps, _store.SpeedUnit);
                        handle.IpText.Text = string.IsNullOrEmpty(dev.IpAddress) ? "—" : dev.IpAddress;
                        handle.NameText.Text = dev.DisplayName;
                        handle.ModelText.Text = dev.Known.DeviceModel;
                        handle.ModelText.Visibility = string.IsNullOrWhiteSpace(dev.Known.DeviceModel) ? Visibility.Collapsed : Visibility.Visible;
                    }
                }
            }
            else
            {
                ConnectedRowsPanel.Children.Clear();
                _rowHandles.Clear();
                for (var i = 0; i < connected.Count; i++)
                {
                    ConnectedRowsPanel.Children.Add(BuildConnectedRow(connected[i]));
                    if (i < connected.Count - 1)
                    {
                        ConnectedRowsPanel.Children.Add(new Border
                        {
                            Height = 1,
                            Background = (Brush)Application.Current.Resources["DividerStrokeColorDefaultBrush"]
                        });
                    }
                }
                _lastConnectedOrder = currentOrder;
                _lastRenderedUnit = _store.SpeedUnit;
                _lastShowPin = _store.ShowStaticIPPin;
            }
        }

        // Blocked section
        var currentBlockedOrder = blocked.Select(d => d.MacAddress).ToList();
        if (blocked.Count == 0)
        {
            BlockedEmptyPanel.Visibility = Visibility.Visible;
            BlockedRowsPanel.Visibility = Visibility.Collapsed;
            _lastBlockedOrder.Clear();
        }
        else if (forceRebuild || !currentBlockedOrder.SequenceEqual(_lastBlockedOrder))
        {
            BlockedEmptyPanel.Visibility = Visibility.Collapsed;
            BlockedRowsPanel.Visibility = Visibility.Visible;
            BlockedRowsPanel.Children.Clear();
            for (var i = 0; i < blocked.Count; i++)
            {
                BlockedRowsPanel.Children.Add(BuildBlockedRow(blocked[i]));
                if (i < blocked.Count - 1)
                {
                    BlockedRowsPanel.Children.Add(new Border
                    {
                        Height = 1,
                        Background = (Brush)Application.Current.Resources["DividerStrokeColorDefaultBrush"]
                    });
                }
            }
            _lastBlockedOrder = currentBlockedOrder;
        }
    }

    private Grid BuildConnectedRow(MergedDevice dev)
    {
        var grid = new Grid { Padding = new Thickness(16, 10, 16, 10), ColumnSpacing = 8 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 160 });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(128) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(84) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(84) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(116) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(116) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(36) });

        // Col 0: Clickable Device Info -> Edit Device dialog
        var iconBox = new Border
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
        };
        if (dev.IsThisDevice) ToolTipService.SetToolTip(iconBox, "This PC");

        var nameText = new TextBlock
        {
            Text = dev.DisplayName,
            FontSize = 13,
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            TextTrimming = TextTrimming.CharacterEllipsis
        };

        var titleRow = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        titleRow.Children.Add(nameText);
        if (dev.Known.IsTrusted)
        {
            var badge = CreateTrustedSealBadge();
            ToolTipService.SetToolTip(badge, "Trusted Device");
            titleRow.Children.Add(badge);
        }

        var modelText = new TextBlock
        {
            Text = dev.Known.DeviceModel,
            FontSize = 11.5,
            Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
            TextTrimming = TextTrimming.CharacterEllipsis,
            Visibility = string.IsNullOrWhiteSpace(dev.Known.DeviceModel) ? Visibility.Collapsed : Visibility.Visible
        };

        var textStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 1 };
        textStack.Children.Add(titleRow);
        textStack.Children.Add(modelText);

        var devContent = new Grid
        {
            ColumnSpacing = 10,
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            Padding = new Thickness(4, 2, 4, 2),
            HorizontalAlignment = HorizontalAlignment.Stretch
        };
        devContent.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        devContent.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        Grid.SetColumn(iconBox, 0);
        Grid.SetColumn(textStack, 1);
        devContent.Children.Add(iconBox);
        devContent.Children.Add(textStack);
        devContent.Tapped += async (_, _) =>
        {
            if (_store is not null)
            {
                await EditDeviceDialog.ShowAsync(XamlRoot, _store, dev.Known);
                RenderLists(forceRebuild: true);
            }
        };
        Grid.SetColumn(devContent, 0);
        grid.Children.Add(devContent);

        // Col 1: IP Address (click to copy + optional Static IP pin icon)
        var ipText = new TextBlock
        {
            Text = string.IsNullOrEmpty(dev.IpAddress) ? "—" : dev.IpAddress,
            FontSize = 12.5,
            VerticalAlignment = VerticalAlignment.Center
        };
        var ipStack = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 5, VerticalAlignment = VerticalAlignment.Center };
        if (_store!.ShowStaticIPPin && _store.StaticIPByMac.TryGetValue(dev.MacAddress, out var staticRes))
        {
            var isActiveMatch = string.Equals(dev.IpAddress, staticRes.IpAddress, StringComparison.OrdinalIgnoreCase);
            var pinIcon = new FontIcon
            {
                Glyph = "\uE718",
                FontSize = 11,
                Foreground = isActiveMatch ? PinActiveBrush : PinPendingBrush,
                VerticalAlignment = VerticalAlignment.Center
            };
            ToolTipService.SetToolTip(pinIcon, isActiveMatch ? $"Static IP: {staticRes.IpAddress}" : $"Reserved: {staticRes.IpAddress} (Pending reconnect)");
            ipStack.Children.Add(pinIcon);
        }
        ipStack.Children.Add(ipText);

        var ipBtn = new Button
        {
            Content = ipStack,
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            BorderThickness = new Thickness(0),
            Padding = new Thickness(6, 4, 6, 4),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        };
        ToolTipService.SetToolTip(ipBtn, "Click to copy IP");
        ipBtn.Click += (_, _) => CopyToClipboard(ipText.Text);
        Grid.SetColumn(ipBtn, 1);
        grid.Children.Add(ipBtn);

        // Col 2: Download Speed
        var downText = new TextBlock
        {
            Text = NetworkFormatting.FormatSpeed(dev.DownloadSpeedKBps, _store!.SpeedUnit),
            FontSize = 12.5,
            Foreground = DownloadBrush,
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        };
        Grid.SetColumn(downText, 2);
        grid.Children.Add(downText);

        // Col 3: Upload Speed
        var upText = new TextBlock
        {
            Text = NetworkFormatting.FormatSpeed(dev.UploadSpeedKBps, _store.SpeedUnit),
            FontSize = 12.5,
            Foreground = UploadBrush,
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        };
        Grid.SetColumn(upText, 3);
        grid.Children.Add(upText);

        // Col 4: Download Limit
        var downLimit = new BandwidthLimitSelect { VerticalAlignment = VerticalAlignment.Center };
        downLimit.Configure(dev.ActiveDownloadLimitKBps, _store.SpeedUnit, dimWhenUnlimited: true);
        downLimit.LimitSelected += async (_, newDown) =>
        {
            try { await _store.QuickSetLimitAsync(dev.Known, newDown, dev.Known.SavedUploadLimitKBps); }
            catch { RenderLists(forceRebuild: true); }
        };
        Grid.SetColumn(downLimit, 4);
        grid.Children.Add(downLimit);

        // Col 5: Upload Limit
        var upLimit = new BandwidthLimitSelect { VerticalAlignment = VerticalAlignment.Center };
        upLimit.Configure(dev.ActiveUploadLimitKBps, _store.SpeedUnit, dimWhenUnlimited: true);
        upLimit.LimitSelected += async (_, newUp) =>
        {
            try { await _store.QuickSetLimitAsync(dev.Known, dev.Known.SavedDownloadLimitKBps, newUp); }
            catch { RenderLists(forceRebuild: true); }
        };
        Grid.SetColumn(upLimit, 5);
        grid.Children.Add(upLimit);

        // Col 6: Actions menu (...)
        var menu = new MenuFlyout();
        var editItem = new MenuFlyoutItem { Text = "Edit Device…", Icon = new FontIcon { Glyph = "\uE70F" } };
        editItem.Click += async (_, _) =>
        {
            await EditDeviceDialog.ShowAsync(XamlRoot, _store, dev.Known);
            RenderLists(forceRebuild: true);
        };
        menu.Items.Add(editItem);

        if (!dev.IsThisDevice)
        {
            var blockItem = new MenuFlyoutItem { Text = "Block Internet Access", Icon = new FontIcon { Glyph = "\uF140" } };
            blockItem.Click += async (_, _) => await ConfirmAndBlockAsync(dev.Known);
            menu.Items.Add(blockItem);
        }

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
        Grid.SetColumn(moreBtn, 6);
        grid.Children.Add(moreBtn);

        _rowHandles[dev.MacAddress] = (downText, upText, ipText, nameText, modelText);
        return grid;
    }

    private Grid BuildBlockedRow(MergedDevice dev)
    {
        var grid = new Grid { Padding = new Thickness(16, 10, 16, 10), ColumnSpacing = 12 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 180 });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(160) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        // Col 0: Clickable Device (icon + name + model, no hover background)
        var iconBox = new Border
        {
            Width = 34,
            Height = 34,
            CornerRadius = new CornerRadius(8),
            Background = (Brush)Application.Current.Resources["SubtleFillColorSecondaryBrush"],
            Child = new FontIcon { Glyph = dev.Known.Category.Glyph(), FontSize = 15 }
        };

        var info = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 1 };
        info.Children.Add(new TextBlock
        {
            Text = dev.DisplayName,
            FontSize = 13,
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            TextTrimming = TextTrimming.CharacterEllipsis
        });
        if (!string.IsNullOrWhiteSpace(dev.Known.DeviceModel))
        {
            info.Children.Add(new TextBlock
            {
                Text = dev.Known.DeviceModel,
                FontSize = 11.5,
                Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
                TextTrimming = TextTrimming.CharacterEllipsis
            });
        }

        var devCell = new Grid
        {
            ColumnSpacing = 10,
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            Padding = new Thickness(4, 2, 4, 2)
        };
        devCell.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        devCell.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        Grid.SetColumn(iconBox, 0);
        Grid.SetColumn(info, 1);
        devCell.Children.Add(iconBox);
        devCell.Children.Add(info);
        devCell.Tapped += async (_, _) =>
        {
            if (_store is not null)
            {
                await EditDeviceDialog.ShowAsync(XamlRoot, _store, dev.Known);
                RenderLists(forceRebuild: true);
            }
        };
        Grid.SetColumn(devCell, 0);
        grid.Children.Add(devCell);

        // Col 1: Separate MAC Address column (click to copy)
        var macBtn = new Button
        {
            Content = new TextBlock
            {
                Text = dev.MacAddress,
                FontSize = 12,
                Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
            },
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            BorderThickness = new Thickness(0),
            Padding = new Thickness(6, 4, 6, 4),
            HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Center
        };
        ToolTipService.SetToolTip(macBtn, "Click to copy MAC");
        macBtn.Click += (_, _) => CopyToClipboard(dev.MacAddress);
        Grid.SetColumn(macBtn, 1);
        grid.Children.Add(macBtn);

        // Col 2: Unblock button
        var unblockBtn = new Button { Content = "Unblock", VerticalAlignment = VerticalAlignment.Center };
        unblockBtn.Click += async (_, _) =>
        {
            if (_store is not null)
            {
                await _store.QuickToggleBlockAsync(dev.Known);
                RenderLists(forceRebuild: true);
            }
        };
        Grid.SetColumn(unblockBtn, 2);
        grid.Children.Add(unblockBtn);

        return grid;
    }

    private async Task ConfirmAndBlockAsync(KnownDevice device)
    {
        if (_store is null) return;
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = $"Block \"{device.DisplayName}\"?",
            Content = "This device will lose internet access until you unblock it.",
            PrimaryButtonText = "Block",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary
        };
        if (await dialog.ShowAsync() == ContentDialogResult.Primary)
        {
            await _store.QuickToggleBlockAsync(device);
            RenderLists(forceRebuild: true);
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
                d.IpAddress.ToLowerInvariant().Contains(q) ||
                d.MacAddress.ToLowerInvariant().Contains(q) ||
                (d.Known.VendorName?.ToLowerInvariant().Contains(q) ?? false));

        var result = filtered.ToList();
        result.Sort((a, b) =>
        {
            int cmp = _sortColumn switch
            {
                SortColumn.Device => string.Compare(a.DisplayName, b.DisplayName, StringComparison.OrdinalIgnoreCase),
                SortColumn.IpAddress => NetworkFormatting.CompareIPStrings(a.IpAddress, b.IpAddress),
                SortColumn.Download => a.DownloadSpeedKBps.CompareTo(b.DownloadSpeedKBps),
                SortColumn.Upload => a.UploadSpeedKBps.CompareTo(b.UploadSpeedKBps),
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

    private static UIElement CreateTrustedSealBadge()
    {
        // Scalloped verified seal (matching macOS checkmark.seal.fill) with crisp dark checkmark inside
        var sealPath = (Microsoft.UI.Xaml.Shapes.Path)Microsoft.UI.Xaml.Markup.XamlReader.Load(
            "<Path xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' " +
            "Data='M12,1.5 L14.6,3.4 L17.8,3.2 L18.9,6.2 L21.7,7.9 L20.9,11 L22.5,13.8 L20.1,16 L19.9,19.2 L16.8,19.9 L14.7,22.3 L12,21.1 L9.3,22.3 L7.2,19.9 L4.1,19.2 L3.9,16 L1.5,13.8 L3.1,11 L2.3,7.9 L5.1,6.2 L6.2,3.2 L9.4,3.4 Z' " +
            "Fill='#2ECC71' Stretch='Uniform' Width='14' Height='14' />");

        var check = new FontIcon
        {
            Glyph = "\uE73E",
            FontSize = 8,
            FontWeight = Microsoft.UI.Text.FontWeights.Bold,
            Foreground = new SolidColorBrush(Color.FromArgb(255, 17, 17, 17)),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        };

        var grid = new Grid { Width = 14, Height = 14, VerticalAlignment = VerticalAlignment.Center };
        grid.Children.Add(sealPath);
        grid.Children.Add(check);
        return grid;
    }

    private static void CopyToClipboard(string text)
    {
        if (string.IsNullOrWhiteSpace(text) || text == "—") return;
        var pkg = new DataPackage();
        pkg.SetText(text);
        Clipboard.SetContent(pkg);
    }
}

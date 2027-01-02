using INetwork.Controls;
using INetwork.Models;
using INetwork.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using Microsoft.UI.Xaml.Shapes;
using Windows.ApplicationModel.DataTransfer;
using Windows.UI;

namespace INetwork.Views;

public sealed partial class StaticIPPage : Page
{
    private enum SortColumn { Device, StaticIP, MacAddress, Status }

    private const int MaxReservations = 20;
    private NetworkStore? _store;
    private string _searchText = string.Empty;
    private SortColumn _sortColumn = SortColumn.StaticIP;
    private bool _sortAscending = true;

    private static readonly SolidColorBrush ActiveBrush = new(Color.FromArgb(255, 46, 204, 113));
    private static readonly SolidColorBrush PendingBrush = new(Color.FromArgb(255, 255, 149, 0));

    public StaticIPPage()
    {
        InitializeComponent();
        BuildHeaderColumns();
    }

    private void BuildHeaderColumns()
    {
        HeaderGrid.Children.Clear();
        AddSortHeader("Device", SortColumn.Device, 0, HorizontalAlignment.Left);
        AddSortHeader("Static IP", SortColumn.StaticIP, 1, HorizontalAlignment.Center);
        AddSortHeader("MAC Address", SortColumn.MacAddress, 2, HorizontalAlignment.Center);
        AddSortHeader("Status", SortColumn.Status, 3, HorizontalAlignment.Center);
    }

    private void AddSortHeader(string title, SortColumn col, int colIndex, HorizontalAlignment align)
    {
        var btn = SortHeaderHelper.Create(
            title,
            isActive: _sortColumn == col,
            sortAscending: _sortAscending,
            alignment: align,
            onClick: () =>
            {
                if (_sortColumn == col)
                {
                    _sortAscending = !_sortAscending;
                }
                else
                {
                    _sortColumn = col;
                    _sortAscending = true;
                }
                BuildHeaderColumns();
                RenderList();
            });
        Grid.SetColumn(btn, colIndex);
        HeaderGrid.Children.Add(btn);
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        if (e.Parameter is NetworkStore store)
        {
            _store = store;
            _store.StaticIPsUpdated += Store_Updated;
            _ = _store.RefreshStaticIPsAsync();
            RenderList();
        }
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        if (_store is not null) _store.StaticIPsUpdated -= Store_Updated;
    }

    private void Store_Updated(object? sender, EventArgs e) => DispatcherQueue.TryEnqueue(RenderList);

    private void SearchBox_TextChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        _searchText = sender.Text ?? string.Empty;
        RenderList();
    }

    private void RenderList()
    {
        if (_store is null) return;
        var all = _store.StaticIPByMac.Values
            .OrderBy(r => r.IpAddress, Comparer<string>.Create(NetworkFormatting.CompareIPStrings))
            .ToList();

        AddButton.Visibility = all.Count >= MaxReservations ? Visibility.Collapsed : Visibility.Visible;
        CountFooter.Text = $"{all.Count} of {MaxReservations} static IP reservations used on Tenda router.";

        var merged = _store.GetMergedDevices().ToDictionary(m => m.MacAddress, StringComparer.OrdinalIgnoreCase);
        var q = _searchText.Trim().ToLowerInvariant();
        var filtered = string.IsNullOrEmpty(q)
            ? all.ToList()
            : all.Where(r =>
                r.IpAddress.ToLowerInvariant().Contains(q) ||
                r.MacAddress.ToLowerInvariant().Contains(q) ||
                r.Remark.ToLowerInvariant().Contains(q) ||
                (merged.TryGetValue(r.MacAddress, out var m) && m.DisplayName.ToLowerInvariant().Contains(q))).ToList();

        string NameFor(StaticIPReservation r) =>
            merged.TryGetValue(r.MacAddress, out var m) ? m.DisplayName : (string.IsNullOrWhiteSpace(r.Remark) ? r.MacAddress : r.Remark);

        int StatusRank(StaticIPReservation r)
        {
            var cur = merged.TryGetValue(r.MacAddress, out var m) ? (m.IpAddress ?? string.Empty) : string.Empty;
            return !string.IsNullOrEmpty(cur) && string.Equals(cur, r.IpAddress, StringComparison.OrdinalIgnoreCase) ? 0 : 1;
        }

        filtered.Sort((a, b) =>
        {
            var cmp = _sortColumn switch
            {
                SortColumn.Device => string.Compare(NameFor(a), NameFor(b), StringComparison.OrdinalIgnoreCase),
                SortColumn.StaticIP => NetworkFormatting.CompareIPStrings(a.IpAddress, b.IpAddress),
                SortColumn.MacAddress => string.Compare(a.MacAddress, b.MacAddress, StringComparison.OrdinalIgnoreCase),
                SortColumn.Status => StatusRank(a).CompareTo(StatusRank(b)),
                _ => 0
            };
            if (cmp != 0) return _sortAscending ? cmp : -cmp;
            return NetworkFormatting.CompareIPStrings(a.IpAddress, b.IpAddress);
        });

        if (filtered.Count == 0)
        {
            EmptyPanel.Visibility = Visibility.Visible;
            TablePanel.Visibility = Visibility.Collapsed;
            EmptyText.Text = string.IsNullOrWhiteSpace(_searchText) ? "No static IP reservations" : $"No static IPs match \"{_searchText.Trim()}\"";
            return;
        }

        EmptyPanel.Visibility = Visibility.Collapsed;
        TablePanel.Visibility = Visibility.Visible;
        RowsPanel.Children.Clear();

        for (var i = 0; i < filtered.Count; i++)
        {
            var r = filtered[i];
            merged.TryGetValue(r.MacAddress, out var dev);
            RowsPanel.Children.Add(BuildRow(r, dev));
            if (i < filtered.Count - 1)
            {
                RowsPanel.Children.Add(new Border
                {
                    Height = 1,
                    Background = (Brush)Application.Current.Resources["DividerStrokeColorDefaultBrush"]
                });
            }
        }
    }

    private Grid BuildRow(StaticIPReservation res, MergedDevice? dev)
    {
        var grid = new Grid { Padding = new Thickness(16, 10, 16, 10), ColumnSpacing = 8 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 160 });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(140) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(160) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(100) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(88) });

        var name = dev?.DisplayName ?? (string.IsNullOrWhiteSpace(res.Remark) ? res.MacAddress : res.Remark);
        var devText = new TextBlock
        {
            Text = name,
            FontSize = 13,
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            VerticalAlignment = VerticalAlignment.Center,
            TextTrimming = TextTrimming.CharacterEllipsis
        };
        Grid.SetColumn(devText, 0);
        grid.Children.Add(devText);

        var ipBtn = MakeCopyButton(res.IpAddress);
        Grid.SetColumn(ipBtn, 1);
        grid.Children.Add(ipBtn);

        var macBtn = MakeCopyButton(res.MacAddress);
        Grid.SetColumn(macBtn, 2);
        grid.Children.Add(macBtn);

        // Status: Active (current IP matches reservation) vs Pending (not yet applied)
        var currentIP = dev?.IpAddress ?? string.Empty;
        var isActive = !string.IsNullOrEmpty(currentIP) && string.Equals(currentIP, res.IpAddress, StringComparison.OrdinalIgnoreCase);
        var statusLabel = isActive ? "Active" : "Pending";
        var dotBrush = isActive ? ActiveBrush : PendingBrush;

        var statusStack = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        statusStack.Children.Add(new Ellipse { Width = 8, Height = 8, Fill = dotBrush });
        statusStack.Children.Add(new TextBlock { Text = statusLabel, FontSize = 12, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
        if (!isActive)
        {
            var tip = string.IsNullOrEmpty(currentIP)
                ? $"Applies {res.IpAddress} when this device connects or the router reboots."
                : $"Currently {currentIP}. Switches to {res.IpAddress} when this device reconnects or the router reboots.";
            ToolTipService.SetToolTip(statusStack, tip);
        }
        Grid.SetColumn(statusStack, 3);
        grid.Children.Add(statusStack);

        var removeBtn = new Button { Content = "Remove", HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
        removeBtn.Click += async (_, _) =>
        {
            if (_store is null) return;
            var dlg = new ContentDialog
            {
                XamlRoot = XamlRoot,
                Title = $"Remove static IP {res.IpAddress}?",
                Content = $"This removes the IP reservation for {name} ({res.MacAddress}).",
                PrimaryButtonText = "Remove",
                CloseButtonText = "Cancel",
                DefaultButton = ContentDialogButton.Primary
            };
            if (await dlg.ShowAsync() == ContentDialogResult.Primary)
            {
                await _store.RemoveStaticIPAsync(res.MacAddress);
            }
        };
        Grid.SetColumn(removeBtn, 4);
        grid.Children.Add(removeBtn);

        return grid;
    }

    private async void AddButton_Click(object sender, RoutedEventArgs e)
    {
        if (_store is null) return;
        var devices = _store.GetMergedDevices()
            .Where(d => !_store.StaticIPByMac.ContainsKey(d.MacAddress))
            .OrderBy(d => d.DisplayName, StringComparer.OrdinalIgnoreCase)
            .ToList();

        var deviceCombo = new ComboBox { PlaceholderText = "Select a device", HorizontalAlignment = HorizontalAlignment.Stretch };
        foreach (var d in devices)
        {
            deviceCombo.Items.Add(new ComboBoxItem { Content = $"{d.DisplayName}  ·  {d.MacAddress}", Tag = d });
        }

        var octetBox = new TextBox
        {
            PlaceholderText = _store.DhcpPool.StartHost.ToString(),
            MaxLength = 3,
            FontSize = 14,
            MinHeight = 0,
            BorderThickness = new Thickness(0),
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            Padding = new Thickness(0, 5, 10, 6),
            VerticalAlignment = VerticalAlignment.Center,
            HorizontalAlignment = HorizontalAlignment.Stretch
        };
        octetBox.Resources["TextControlBackgroundPointerOver"] = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
        octetBox.Resources["TextControlBackgroundFocused"] = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
        octetBox.Resources["TextControlBorderBrushFocused"] = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
        octetBox.Resources["TextControlBorderBrushPointerOver"] = new SolidColorBrush(Microsoft.UI.Colors.Transparent);

        deviceCombo.SelectionChanged += (_, _) =>
        {
            if (deviceCombo.SelectedItem is ComboBoxItem { Tag: MergedDevice m } && !string.IsNullOrEmpty(m.IpAddress))
            {
                var parts = m.IpAddress.Split('.');
                if (parts.Length == 4) octetBox.Text = parts[3];
            }
        };

        var primaryTextBrush = (Brush)Application.Current.Resources["TextFillColorPrimaryBrush"];
        var secondaryTextBrush = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"];

        var ipInnerGrid = new Grid();
        ipInnerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        ipInnerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        var prefixBlock = new TextBlock
        {
            Text = _store.DhcpPool.Prefix,
            FontSize = 14,
            Padding = new Thickness(11, 5, 0, 6),
            VerticalAlignment = VerticalAlignment.Center,
            Foreground = secondaryTextBrush
        };
        Grid.SetColumn(prefixBlock, 0);
        Grid.SetColumn(octetBox, 1);
        ipInnerGrid.Children.Add(prefixBlock);
        ipInnerGrid.Children.Add(octetBox);

        var defaultBorderBrush = (Brush)Application.Current.Resources["ControlStrokeColorDefaultBrush"];
        var accentBorderBrush = (Brush)Application.Current.Resources["AccentFillColorDefaultBrush"];
        var defaultBgBrush = (Brush)Application.Current.Resources["ControlFillColorDefaultBrush"];
        var focusedBgBrush = (Brush)Application.Current.Resources["TextControlBackgroundFocused"];

        var ipRow = new Border
        {
            Background = defaultBgBrush,
            BorderBrush = defaultBorderBrush,
            BorderThickness = new Thickness(1, 1, 1, 2),
            CornerRadius = new CornerRadius(4),
            MinHeight = 32,
            HorizontalAlignment = HorizontalAlignment.Stretch,
            Child = ipInnerGrid
        };

        var isOctetFocused = false;
        void UpdateIpRowVisuals()
        {
            ipRow.BorderBrush = isOctetFocused ? accentBorderBrush : defaultBorderBrush;
            ipRow.Background = isOctetFocused ? focusedBgBrush : defaultBgBrush;
            prefixBlock.Foreground = (isOctetFocused || !string.IsNullOrEmpty(octetBox.Text))
                ? primaryTextBrush
                : secondaryTextBrush;
        }

        octetBox.GotFocus += (_, _) => { isOctetFocused = true; UpdateIpRowVisuals(); };
        octetBox.LostFocus += (_, _) => { isOctetFocused = false; UpdateIpRowVisuals(); };
        octetBox.TextChanged += (_, _) => UpdateIpRowVisuals();
        ipRow.Tapped += (_, _) => octetBox.Focus(FocusState.Programmatic);

        var errText = new TextBlock { Foreground = new SolidColorBrush(Color.FromArgb(255, 255, 95, 87)), FontSize = 12, Visibility = Visibility.Collapsed, TextWrapping = TextWrapping.Wrap };

        var panel = new StackPanel { Spacing = 12, Width = 380 };
        panel.Children.Add(new TextBlock { Text = "Device", FontSize = 12, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
        panel.Children.Add(deviceCombo);
        panel.Children.Add(new TextBlock { Text = $"Static IP (Range: {_store.DhcpPool.StartHost} – {_store.DhcpPool.EndHost})", FontSize = 12, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
        panel.Children.Add(ipRow);
        panel.Children.Add(errText);

        var dlg = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = "Add Static IP",
            Content = panel,
            PrimaryButtonText = "Save",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary
        };

        dlg.PrimaryButtonClick += async (s, args) =>
        {
            var def = args.GetDeferral();
            errText.Visibility = Visibility.Collapsed;
            try
            {
                if (deviceCombo.SelectedItem is not ComboBoxItem { Tag: MergedDevice chosen })
                {
                    args.Cancel = true;
                    errText.Text = "Please select a device.";
                    errText.Visibility = Visibility.Visible;
                    return;
                }
                if (!int.TryParse(octetBox.Text.Trim(), out var octet) || octet < _store.DhcpPool.StartHost || octet > _store.DhcpPool.EndHost)
                {
                    args.Cancel = true;
                    errText.Text = $"Enter a host number between {_store.DhcpPool.StartHost} and {_store.DhcpPool.EndHost}.";
                    errText.Visibility = Visibility.Visible;
                    return;
                }
                var fullIP = _store.DhcpPool.FullIP(octet);
                if (_store.StaticIPByMac.Values.Any(r => r.IpAddress.Equals(fullIP, StringComparison.OrdinalIgnoreCase)))
                {
                    args.Cancel = true;
                    errText.Text = $"{fullIP} is already reserved.";
                    errText.Visibility = Visibility.Visible;
                    return;
                }
                await _store.AddOrUpdateStaticIPAsync(chosen.MacAddress, fullIP, chosen.DisplayName);
            }
            catch (Exception ex)
            {
                args.Cancel = true;
                errText.Text = ex.Message;
                errText.Visibility = Visibility.Visible;
            }
            finally
            {
                def.Complete();
            }
        };

        await dlg.ShowAsync();
    }

    private static Button MakeCopyButton(string text)
    {
        var btn = new Button
        {
            Content = new TextBlock { Text = text, FontSize = 12, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] },
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            BorderThickness = new Thickness(0),
            Padding = new Thickness(6, 4, 6, 4),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        };
        ToolTipService.SetToolTip(btn, "Click to copy");
        btn.Click += (_, _) =>
        {
            var pkg = new DataPackage();
            pkg.SetText(text);
            Clipboard.SetContent(pkg);
        };
        return btn;
    }
}

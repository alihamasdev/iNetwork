using INetwork.Controls;
using INetwork.Models;
using INetwork.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using Windows.UI;

namespace INetwork.Views;

public sealed partial class PortForwardingPage : Page
{
    private enum SortColumn { InternalIP, InternalPort, ExternalPort, Protocol }

    private const int MaxRules = 16;
    private NetworkStore? _store;
    private List<PortForwardingRule> _rules = [];
    private DhcpPoolConfig _pool = DhcpPoolConfig.Default;
    private string _searchText = string.Empty;
    private SortColumn _sortColumn = SortColumn.InternalIP;
    private bool _sortAscending = true;

    public PortForwardingPage()
    {
        InitializeComponent();
        BuildHeaderColumns();
    }

    private void BuildHeaderColumns()
    {
        HeaderGrid.Children.Clear();
        AddSortHeader("Internal IP", SortColumn.InternalIP, 0, HorizontalAlignment.Left);
        AddSortHeader("Internal Port", SortColumn.InternalPort, 1, HorizontalAlignment.Center);
        AddSortHeader("External Port", SortColumn.ExternalPort, 2, HorizontalAlignment.Center);
        AddSortHeader("Protocol", SortColumn.Protocol, 3, HorizontalAlignment.Center);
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

    protected override async void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        if (e.Parameter is NetworkStore store)
        {
            _store = store;
            await LoadRulesAsync();
        }
    }

    private async Task LoadRulesAsync()
    {
        if (_store is null) return;
        try
        {
            var (rules, pool) = await _store.Adapter.FetchPortForwardingAsync();
            _rules = rules;
            _pool = pool;
        }
        catch { }
        RenderList();
    }

    private void SearchBox_TextChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        _searchText = sender.Text ?? string.Empty;
        RenderList();
    }

    private void RenderList()
    {
        AddButton.Visibility = _rules.Count >= MaxRules ? Visibility.Collapsed : Visibility.Visible;
        CountFooter.Text = $"{_rules.Count} of {MaxRules} port forwarding rules used on Tenda router.";

        var deviceByIP = (_store?.GetMergedDevices() ?? [])
            .Where(d => !string.IsNullOrEmpty(d.IpAddress))
            .GroupBy(d => d.IpAddress, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(g => g.Key, g => g.First().DisplayName, StringComparer.OrdinalIgnoreCase);

        var q = _searchText.Trim().ToLowerInvariant();
        var filtered = _rules
            .Where(r => string.IsNullOrEmpty(q) ||
                r.InternalIP.ToLowerInvariant().Contains(q) ||
                r.InternalPort.ToString().Contains(q) ||
                r.ExternalPort.ToString().Contains(q) ||
                FormatProto(r.Protocol).ToLowerInvariant().Contains(q) ||
                (deviceByIP.TryGetValue(r.InternalIP, out var name) && name.ToLowerInvariant().Contains(q)))
            .ToList();

        filtered.Sort((a, b) =>
        {
            var cmp = _sortColumn switch
            {
                SortColumn.InternalIP => NetworkFormatting.CompareIPStrings(a.InternalIP, b.InternalIP),
                SortColumn.InternalPort => a.InternalPort.CompareTo(b.InternalPort),
                SortColumn.ExternalPort => a.ExternalPort.CompareTo(b.ExternalPort),
                SortColumn.Protocol => string.Compare(FormatProto(a.Protocol), FormatProto(b.Protocol), StringComparison.OrdinalIgnoreCase),
                _ => 0
            };
            if (cmp != 0) return _sortAscending ? cmp : -cmp;
            var ipCmp = NetworkFormatting.CompareIPStrings(a.InternalIP, b.InternalIP);
            return ipCmp != 0 ? ipCmp : a.InternalPort.CompareTo(b.InternalPort);
        });

        if (filtered.Count == 0)
        {
            EmptyPanel.Visibility = Visibility.Visible;
            TablePanel.Visibility = Visibility.Collapsed;
            EmptyText.Text = string.IsNullOrWhiteSpace(_searchText) ? "No port forwarding rules" : $"No rules match \"{_searchText.Trim()}\"";
            return;
        }

        EmptyPanel.Visibility = Visibility.Collapsed;
        TablePanel.Visibility = Visibility.Visible;
        RowsPanel.Children.Clear();

        for (var i = 0; i < filtered.Count; i++)
        {
            var r = filtered[i];
            deviceByIP.TryGetValue(r.InternalIP, out var devName);
            RowsPanel.Children.Add(BuildRow(r, devName));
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

    private Grid BuildRow(PortForwardingRule rule, string? devName)
    {
        var grid = new Grid { Padding = new Thickness(16, 10, 16, 10), ColumnSpacing = 8 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 160 });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(120) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(120) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(120) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(88) });

        var ipStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 1 };
        ipStack.Children.Add(new TextBlock { Text = rule.InternalIP, FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
        if (!string.IsNullOrWhiteSpace(devName))
        {
            ipStack.Children.Add(new TextBlock { Text = devName, FontSize = 11.5, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
        }
        Grid.SetColumn(ipStack, 0);
        grid.Children.Add(ipStack);

        var inText = new TextBlock { Text = rule.InternalPort.ToString(), FontSize = 12.5, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        Grid.SetColumn(inText, 1);
        grid.Children.Add(inText);

        var extText = new TextBlock { Text = rule.ExternalPort.ToString(), FontSize = 12.5, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        Grid.SetColumn(extText, 2);
        grid.Children.Add(extText);

        var protoPill = new Border
        {
            Background = (Brush)Application.Current.Resources["SubtleFillColorSecondaryBrush"],
            CornerRadius = new CornerRadius(4),
            Padding = new Thickness(8, 3, 8, 3),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            Child = new TextBlock { Text = FormatProto(rule.Protocol), FontSize = 11.5, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] }
        };
        Grid.SetColumn(protoPill, 3);
        grid.Children.Add(protoPill);

        var removeBtn = new Button { Content = "Remove", HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
        removeBtn.Click += async (_, _) =>
        {
            if (_store is null) return;
            var dlg = new ContentDialog
            {
                XamlRoot = XamlRoot,
                Title = $"Remove rule for {rule.InternalIP}:{rule.InternalPort}?",
                Content = "This port forwarding rule will be removed from your Tenda router.",
                PrimaryButtonText = "Remove",
                CloseButtonText = "Cancel",
                DefaultButton = ContentDialogButton.Primary
            };
            if (await dlg.ShowAsync() == ContentDialogResult.Primary)
            {
                var next = _rules.Where(x => x != rule).ToList();
                await _store.Adapter.SavePortForwardingAsync(next);
                await LoadRulesAsync();
            }
        };
        Grid.SetColumn(removeBtn, 4);
        grid.Children.Add(removeBtn);

        return grid;
    }

    private static readonly (string Label, int Port)[] PortPresets =
    [
        ("21 (FTP)", 21),
        ("23 (TELNET)", 23),
        ("25 (SMTP)", 25),
        ("53 (DNS)", 53),
        ("80 (HTTP)", 80),
        ("3389 (Remote Desktop)", 3389),
        ("9000", 9000)
    ];

    private async void AddButton_Click(object sender, RoutedEventArgs e)
    {
        if (_store is null) return;

        // 1. Device picker ComboBox (no Manual IP option — matching Static IP)
        var deviceCombo = new ComboBox
        {
            PlaceholderText = "Select a device",
            HorizontalAlignment = HorizontalAlignment.Stretch
        };
        var seenIPs = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var mergedDevices = _store.GetMergedDevices()
            .OrderByDescending(d => d.IsThisDevice)
            .ThenByDescending(d => d.IsOnline)
            .ThenBy(d => d.DisplayName, StringComparer.OrdinalIgnoreCase);

        foreach (var d in mergedDevices)
        {
            string? ip = d.IsOnline && !string.IsNullOrEmpty(d.IpAddress)
                ? d.IpAddress
                : (_store.StaticIPByMac.TryGetValue(d.MacAddress, out var res) ? res.IpAddress : null);
            if (string.IsNullOrEmpty(ip) || !ip.StartsWith(_pool.Prefix, StringComparison.OrdinalIgnoreCase) || !seenIPs.Add(ip)) continue;

            deviceCombo.Items.Add(new ComboBoxItem { Content = $"{d.DisplayName} · {ip}", Tag = ip });
        }

        // 2. Internal Port & External Port selectors (Tenda presets + Manual inline input)
        var (inPortContainer, getInPort, setInPort) = CreatePortSelector(21, onChanged: newPort =>
        {
            _syncExtPort?.Invoke(newPort);
        });
        var (extPortContainer, getExtPort, setExtPort) = CreatePortSelector(21, onChanged: null);
        _syncExtPort = setExtPort;

        // 3. Full-width Protocol ComboBox
        var protoCombo = new ComboBox { SelectedIndex = 0, HorizontalAlignment = HorizontalAlignment.Stretch };
        protoCombo.Items.Add(new ComboBoxItem { Content = "TCP & UDP", Tag = "both" });
        protoCombo.Items.Add(new ComboBoxItem { Content = "TCP", Tag = "tcp" });
        protoCombo.Items.Add(new ComboBoxItem { Content = "UDP", Tag = "udp" });

        var errText = new TextBlock { Foreground = new SolidColorBrush(Color.FromArgb(255, 255, 95, 87)), FontSize = 12, Visibility = Visibility.Collapsed, TextWrapping = TextWrapping.Wrap };

        var panel = new StackPanel { Spacing = 10, Width = 380 };
        panel.Children.Add(MakeFieldLabel("Internal IP"));
        panel.Children.Add(deviceCombo);
        panel.Children.Add(MakeFieldLabel("Internal Port"));
        panel.Children.Add(inPortContainer);
        panel.Children.Add(MakeFieldLabel("External Port"));
        panel.Children.Add(extPortContainer);
        panel.Children.Add(MakeFieldLabel("Protocol"));
        panel.Children.Add(protoCombo);
        panel.Children.Add(errText);

        var dlg = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = "Add Port Forwarding",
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
                if (deviceCombo.SelectedItem is not ComboBoxItem { Tag: string finalIP } || string.IsNullOrEmpty(finalIP))
                {
                    args.Cancel = true; errText.Text = "Please select a device."; errText.Visibility = Visibility.Visible; return;
                }

                var inPort = getInPort();
                var extPort = getExtPort();
                if (inPort is null || inPort < 1 || inPort > 65535 || extPort is null || extPort < 1 || extPort > 65535)
                {
                    args.Cancel = true; errText.Text = "Ports must be between 1 and 65535."; errText.Visibility = Visibility.Visible; return;
                }

                var proto = (protoCombo.SelectedItem as ComboBoxItem)?.Tag as string ?? "both";
                var next = new List<PortForwardingRule>(_rules) { new(finalIP, inPort.Value, extPort.Value, proto) };
                await _store.Adapter.SavePortForwardingAsync(next);
                await LoadRulesAsync();
            }
            catch (Exception ex)
            {
                args.Cancel = true; errText.Text = ex.Message; errText.Visibility = Visibility.Visible;
            }
            finally
            {
                def.Complete();
            }
        };

        await dlg.ShowAsync();
        _syncExtPort = null;
    }

    private Action<int>? _syncExtPort;

    private static (StackPanel Container, Func<int?> GetPort, Action<int> SetPort) CreatePortSelector(int initialPort, Action<int>? onChanged)
    {
        var currentPort = initialPort;
        var isManual = false;
        var group = $"PfPort_{Guid.NewGuid():N}";

        var label = new TextBlock { Text = FormatPortPreset(initialPort), VerticalAlignment = VerticalAlignment.Center };
        var dropBtn = new DropDownButton
        {
            Content = label,
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Left
        };
        var manualBox = new TextBox
        {
            PlaceholderText = "Enter port (1–65535)",
            HorizontalAlignment = HorizontalAlignment.Stretch,
            Visibility = Visibility.Collapsed
        };
        manualBox.TextChanged += (_, _) =>
        {
            if (isManual && int.TryParse(manualBox.Text.Trim(), out var parsed) && parsed is >= 1 and <= 65535)
            {
                currentPort = parsed;
                onChanged?.Invoke(parsed);
            }
        };

        var flyout = new MenuFlyout();
        foreach (var (text, port) in PortPresets)
        {
            var captured = port;
            var item = new RadioMenuFlyoutItem { Text = text, GroupName = group, Tag = captured, IsChecked = captured == initialPort };
            item.Click += (_, _) =>
            {
                isManual = false;
                currentPort = captured;
                label.Text = text;
                manualBox.Visibility = Visibility.Collapsed;
                onChanged?.Invoke(captured);
            };
            flyout.Items.Add(item);
        }
        flyout.Items.Add(new MenuFlyoutSeparator());
        var manualItem = new RadioMenuFlyoutItem { Text = "Manual", GroupName = group };
        manualItem.Click += (_, _) =>
        {
            isManual = true;
            label.Text = "Manual";
            manualBox.Text = currentPort.ToString();
            manualBox.Visibility = Visibility.Visible;
            manualBox.Focus(FocusState.Programmatic);
            manualBox.SelectAll();
        };
        flyout.Items.Add(manualItem);
        flyout.Opening += (_, _) =>
        {
            foreach (var entry in flyout.Items)
            {
                if (entry is RadioMenuFlyoutItem r && r.Tag is int p) r.IsChecked = !isManual && p == currentPort;
            }
            manualItem.IsChecked = isManual;
        };
        dropBtn.Flyout = flyout;

        var container = new StackPanel { Spacing = 6 };
        container.Children.Add(dropBtn);
        container.Children.Add(manualBox);

        int? GetPort() => isManual
            ? (int.TryParse(manualBox.Text.Trim(), out var p) ? p : null)
            : currentPort;

        void SetPort(int p)
        {
            currentPort = p;
            var match = PortPresets.FirstOrDefault(x => x.Port == p);
            if (!string.IsNullOrEmpty(match.Label))
            {
                isManual = false;
                label.Text = match.Label;
                manualBox.Visibility = Visibility.Collapsed;
            }
            else
            {
                isManual = true;
                label.Text = "Manual";
                manualBox.Text = p.ToString();
                manualBox.Visibility = Visibility.Visible;
            }
        }

        return (container, GetPort, SetPort);
    }

    private static string FormatPortPreset(int port)
    {
        var match = PortPresets.FirstOrDefault(x => x.Port == port);
        return string.IsNullOrEmpty(match.Label) ? port.ToString() : match.Label;
    }

    private static TextBlock MakeFieldLabel(string text) => new()
    {
        Text = text,
        FontSize = 12,
        Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
    };

    private static string FormatProto(string proto) => proto.ToLowerInvariant() switch
    {
        "tcp" => "TCP",
        "udp" => "UDP",
        _ => "TCP & UDP"
    };
}

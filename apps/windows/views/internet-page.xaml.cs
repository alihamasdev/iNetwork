using INetwork.Models;
using INetwork.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using Windows.UI;

namespace INetwork.Views;

public sealed partial class InternetPage : Page
{
    private NetworkStore? _store;
    private InternetSettingsSnapshot? _snapshot;
    private readonly Dictionary<InternetConnectionType, InternetProfileConfig> _drafts = [];
    private InternetConnectionType _selectedType = InternetConnectionType.Dhcp;
    private bool _isBinding;

    private static readonly SolidColorBrush ConnectedBrush = new(Color.FromArgb(255, 46, 204, 113));
    private static readonly SolidColorBrush ErrorBrush = new(Color.FromArgb(255, 255, 95, 87));
    private static readonly SolidColorBrush WarningBrush = new(Color.FromArgb(255, 255, 185, 0));

    public InternetPage()
    {
        InitializeComponent();
    }

    protected override async void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        if (e.Parameter is NetworkStore store)
        {
            _store = store;
            await LoadAsync();
        }
    }

    private async Task LoadAsync()
    {
        if (_store is null) return;
        try
        {
            _snapshot = await _store.Adapter.FetchInternetSettingsAsync();
            _drafts.Clear();
            foreach (var kv in _snapshot.Profiles)
            {
                _drafts[kv.Key] = kv.Value.Clone();
            }
            _selectedType = _snapshot.ActiveWanType;
            BindSelectedType();
        }
        catch (Exception ex)
        {
            ShowBanner(InfoBarSeverity.Error, ex.Message);
        }
    }

    private InternetProfileConfig CurrentDraft()
    {
        if (!_drafts.TryGetValue(_selectedType, out var cfg))
        {
            cfg = new InternetProfileConfig { Mtu = _selectedType.MtuBounds().DefaultMtu };
            _drafts[_selectedType] = cfg;
        }
        return cfg;
    }

    private void SaveControlsToDraft()
    {
        if (_isBinding) return;
        var d = CurrentDraft();
        d.ServerAddr = ServerAddrBox.Text;
        d.UserName = UserNameBox.Text;
        d.Password = PasswordBox.Password;
        d.Mtu = MtuBox.Text;
        d.ServerName = ServerNameBox.Text;
        d.ServiceName = ServiceNameBox.Text;
        d.IpType = (AddressTypeCombo.SelectedItem as ComboBoxItem)?.Tag as string ?? "auto";
        d.IpAddress = StaticIpBox.Text;
        d.SubnetMask = StaticMaskBox.Text;
        d.DefaultGateway = StaticGwBox.Text;
        d.PreferredDns = StaticDns1Box.Text;
        d.AlternateDns = StaticDns2Box.Text;
    }

    private void BindSelectedType()
    {
        _isBinding = true;
        try
        {
            var raw = _selectedType.RawValue();
            for (var i = 0; i < WanTypeCombo.Items.Count; i++)
            {
                if (WanTypeCombo.Items[i] is ComboBoxItem item && (item.Tag as string) == raw)
                {
                    WanTypeCombo.SelectedIndex = i;
                    break;
                }
            }

            var d = CurrentDraft();
            var (minMtu, maxMtu, defaultMtu) = _selectedType.MtuBounds();
            MtuRangeText.Text = $"Range: {minMtu}–{maxMtu}";
            MtuBox.PlaceholderText = defaultMtu;

            ServerAddrBox.Text = d.ServerAddr;
            UserNameBox.Text = d.UserName;
            PasswordBox.Password = d.Password;
            MtuBox.Text = string.IsNullOrWhiteSpace(d.Mtu) ? defaultMtu : d.Mtu;
            ServerNameBox.Text = d.ServerName;
            ServiceNameBox.Text = d.ServiceName;
            AddressTypeCombo.SelectedIndex = d.IpType == "manual" ? 1 : 0;
            StaticIpBox.Text = d.IpAddress;
            StaticMaskBox.Text = d.SubnetMask;
            StaticGwBox.Text = d.DefaultGateway;
            StaticDns1Box.Text = d.PreferredDns;
            StaticDns2Box.Text = d.AlternateDns;

            UpdateSectionVisibility();
            UpdateConnectionStatusRow();
        }
        finally
        {
            _isBinding = false;
        }
    }

    private void UpdateSectionVisibility()
    {
        ServerAddrSection.Visibility = _selectedType is InternetConnectionType.Pptp or InternetConnectionType.L2tp
            ? Visibility.Visible : Visibility.Collapsed;
        ServerAddrLabel.Text = _selectedType == InternetConnectionType.L2tp ? "L2TP Server Address" : "PPTP Server Address";

        CredentialsSection.Visibility = _selectedType is InternetConnectionType.Pppoe or InternetConnectionType.Pppoe2
            or InternetConnectionType.Pptp or InternetConnectionType.L2tp
            ? Visibility.Visible : Visibility.Collapsed;

        PppoeOptionalSection.Visibility = _selectedType is InternetConnectionType.Pppoe or InternetConnectionType.Pppoe2
            ? Visibility.Visible : Visibility.Collapsed;

        AddressTypeSection.Visibility = _selectedType.SupportsAddressType()
            ? Visibility.Visible : Visibility.Collapsed;

        var isManual = AddressTypeCombo.SelectedIndex == 1;
        StaticFieldsSection.Visibility = (_selectedType == InternetConnectionType.StaticIP || (_selectedType.SupportsAddressType() && isManual))
            ? Visibility.Visible : Visibility.Collapsed;
    }

    private void UpdateConnectionStatusRow()
    {
        if (_snapshot is null || _selectedType != _snapshot.ActiveWanType)
        {
            ConnectionStatusSection.Visibility = Visibility.Collapsed;
            return;
        }

        ConnectionStatusSection.Visibility = Visibility.Visible;
        var code = _snapshot.WanConnectStatus;
        var isConnected = code.Length >= 3 && code[2] == '1';
        var tail = code.Length >= 4 ? code[^4..] : code;
        var suggestClone = tail == "0205" && !string.IsNullOrWhiteSpace(_snapshot.HostMac);

        if (isConnected)
        {
            ConnectionStatusValueText.Text = "Connected! You can access the internet.";
            ConnectionStatusValueText.Foreground = ConnectedBrush;
        }
        else if (suggestClone)
        {
            ConnectionStatusValueText.Text = "No response from the remote server. Try cloning your PC's MAC address.";
            ConnectionStatusValueText.Foreground = WarningBrush;
        }
        else if (tail == "0101" || tail == "0201")
        {
            ConnectionStatusValueText.Text = "Ethernet cable is disconnected from the WAN port.";
            ConnectionStatusValueText.Foreground = ErrorBrush;
        }
        else
        {
            ConnectionStatusValueText.Text = "Disconnected from the internet.";
            ConnectionStatusValueText.Foreground = ErrorBrush;
        }

        CloneMacButton.Visibility = suggestClone ? Visibility.Visible : Visibility.Collapsed;
    }

    private void WanTypeCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isBinding) return;
        SaveControlsToDraft();
        var tag = (WanTypeCombo.SelectedItem as ComboBoxItem)?.Tag as string ?? "dhcp";
        _selectedType = InternetConnectionTypeExtensions.FromRaw(tag);
        BindSelectedType();
    }

    private void AddressTypeCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isBinding) return;
        SaveControlsToDraft();
        UpdateSectionVisibility();
    }

    private void Cancel_Click(object sender, RoutedEventArgs e)
    {
        if (_snapshot is null) return;
        _drafts.Clear();
        foreach (var kv in _snapshot.Profiles) _drafts[kv.Key] = kv.Value.Clone();
        _selectedType = _snapshot.ActiveWanType;
        StatusBanner.IsOpen = false;
        BindSelectedType();
    }

    private async void Save_Click(object sender, RoutedEventArgs e)
    {
        if (_store is null) return;
        SaveControlsToDraft();
        StatusBanner.IsOpen = false;

        var d = CurrentDraft();
        var (minMtu, maxMtu, _) = _selectedType.MtuBounds();
        if (!int.TryParse(d.Mtu.Trim(), out var mtu) || mtu < minMtu || mtu > maxMtu)
        {
            ShowBanner(InfoBarSeverity.Error, $"MTU must be between {minMtu} and {maxMtu}.");
            return;
        }

        if (_selectedType is InternetConnectionType.Pppoe or InternetConnectionType.Pppoe2 or InternetConnectionType.Pptp or InternetConnectionType.L2tp)
        {
            if (_selectedType is InternetConnectionType.Pptp or InternetConnectionType.L2tp && string.IsNullOrWhiteSpace(d.ServerAddr))
            {
                ShowBanner(InfoBarSeverity.Error, $"{(_selectedType == InternetConnectionType.L2tp ? "L2TP" : "PPTP")} Server Address is required.");
                return;
            }
            if (string.IsNullOrWhiteSpace(d.UserName)) { ShowBanner(InfoBarSeverity.Error, "User Name is required."); return; }
            if (string.IsNullOrEmpty(d.Password)) { ShowBanner(InfoBarSeverity.Error, "Password is required."); return; }
        }

        SaveButton.IsEnabled = false;
        try
        {
            await _store.Adapter.SaveInternetSettingsAsync(_selectedType, d);
            await LoadAsync();
        }
        catch (Exception ex)
        {
            ShowBanner(InfoBarSeverity.Error, ex.Message);
        }
        finally
        {
            SaveButton.IsEnabled = true;
        }
    }

    private async void CloneMacButton_Click(object sender, RoutedEventArgs e)
    {
        if (_store is null || _snapshot is null || string.IsNullOrWhiteSpace(_snapshot.HostMac)) return;
        CloneMacButton.IsEnabled = false;
        try
        {
            await _store.Adapter.CloneHostMacAsync(_snapshot.HostMac);
            await LoadAsync();
        }
        catch (Exception ex) { ShowBanner(InfoBarSeverity.Error, ex.Message); }
        finally { CloneMacButton.IsEnabled = true; }
    }

    private void ShowBanner(InfoBarSeverity severity, string message)
    {
        StatusBanner.Severity = severity;
        StatusBanner.Message = message;
        StatusBanner.IsOpen = true;
    }
}

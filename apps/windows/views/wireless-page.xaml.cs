using INetwork.Models;
using INetwork.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;

namespace INetwork.Views;

public sealed partial class WirelessPage : Page
{
    private NetworkStore? _store;
    private WifiSettings? _loaded;

    public WirelessPage()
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
            _loaded = await _store.LocalDeviceAdapter.FetchWifiSettingsAsync();
            ApplyBasic(_loaded);
            ApplyAdvanced(_loaded);
        }
        catch (Exception ex)
        {
            StatusBanner.Severity = InfoBarSeverity.Error;
            StatusBanner.Message = ex.Message;
            StatusBanner.IsOpen = true;
        }
    }

    private void ApplyBasic(WifiSettings s)
    {
        SsidBox.Text = s.Ssid;
        SelectByTag(SecurityCombo, s.SecurityMode);
        PasswordBox.Password = s.Password;
        HideSsidToggle.IsOn = s.HideSsid;
        UpdatePwdVisibility();
    }

    private void ApplyAdvanced(WifiSettings s)
    {
        var lockChannel = _store?.WifiRelayMode.LocksWirelessChannel() ?? false;
        var vis = lockChannel ? Visibility.Collapsed : Visibility.Visible;
        ChannelRow.Visibility = vis;
        ChannelDivider.Visibility = vis;
        BandwidthRow.Visibility = vis;
        BandwidthDivider.Visibility = vis;

        SelectByTag(ChannelCombo, s.Channel);
        SelectByTag(BandwidthCombo, s.Bandwidth);
        SelectByTag(PowerCombo, s.PowerLevel);
        CurrentChannelText.Text = $"Current: {s.CurrentChannel}";
        CurrentBandwidthText.Text = $"Current: {s.CurrentBandwidth}";
    }

    private void SecurityCombo_SelectionChanged(object sender, SelectionChangedEventArgs e) => UpdatePwdVisibility();

    private void UpdatePwdVisibility()
    {
        var isOpen = GetSelectedTag(SecurityCombo) == "none";
        PwdRow.Visibility = isOpen ? Visibility.Collapsed : Visibility.Visible;
        PwdDivider.Visibility = isOpen ? Visibility.Collapsed : Visibility.Visible;
    }

    private void CancelBasic_Click(object sender, RoutedEventArgs e) { if (_loaded is not null) ApplyBasic(_loaded); }
    private void CancelAdvanced_Click(object sender, RoutedEventArgs e) { if (_loaded is not null) ApplyAdvanced(_loaded); }

    private async void SaveBasic_Click(object sender, RoutedEventArgs e) => await SaveAllAsync();
    private async void SaveAdvanced_Click(object sender, RoutedEventArgs e) => await SaveAllAsync();

    private async Task SaveAllAsync()
    {
        if (_store is null || _loaded is null) return;
        StatusBanner.IsOpen = false;

        var sec = GetSelectedTag(SecurityCombo);
        if (sec != "none" && PasswordBox.Password.Length < 8)
        {
            StatusBanner.Severity = InfoBarSeverity.Error;
            StatusBanner.Message = "Wi-Fi password must be at least 8 characters.";
            StatusBanner.IsOpen = true;
            return;
        }

        var updated = _loaded with
        {
            Ssid = SsidBox.Text.Trim(),
            SecurityMode = sec,
            Password = sec == "none" ? string.Empty : PasswordBox.Password,
            HideSsid = HideSsidToggle.IsOn,
            Channel = GetSelectedTag(ChannelCombo),
            Bandwidth = GetSelectedTag(BandwidthCombo),
            PowerLevel = GetSelectedTag(PowerCombo)
        };

        SaveBasicBtn.IsEnabled = false;
        SaveAdvancedBtn.IsEnabled = false;
        try
        {
            await _store.LocalDeviceAdapter.SaveWifiSettingsAsync(updated);
            _loaded = updated;
        }
        catch (Exception ex)
        {
            StatusBanner.Severity = InfoBarSeverity.Error;
            StatusBanner.Message = ex.Message;
            StatusBanner.IsOpen = true;
        }
        finally
        {
            SaveBasicBtn.IsEnabled = true;
            SaveAdvancedBtn.IsEnabled = true;
        }
    }

    private static void SelectByTag(ComboBox combo, string tag)
    {
        for (var i = 0; i < combo.Items.Count; i++)
        {
            if (combo.Items[i] is ComboBoxItem item && string.Equals(item.Tag as string, tag, StringComparison.OrdinalIgnoreCase))
            {
                combo.SelectedIndex = i;
                return;
            }
        }
        if (combo.Items.Count > 0) combo.SelectedIndex = 0;
    }

    private static string GetSelectedTag(ComboBox combo) =>
        (combo.SelectedItem as ComboBoxItem)?.Tag as string ?? string.Empty;
}

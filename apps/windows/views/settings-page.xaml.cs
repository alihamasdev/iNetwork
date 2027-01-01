using INetwork.Models;
using INetwork.Services;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;

namespace INetwork.Views;

public sealed partial class SettingsPage : Page
{
    private NetworkStore? _store;
    private bool _isInitializing;

    public SettingsPage()
    {
        InitializeComponent();
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        if (e.Parameter is NetworkStore store)
        {
            _store = store;
            SyncControls();
        }
    }

    private void SyncControls()
    {
        if (_store is null) return;
        _isInitializing = true;

        ShowStaticIPPinToggle.IsOn = _store.ShowStaticIPPin;

        SpeedUnitSegmented.SelectedIndex = _store.SpeedUnit switch
        {
            SpeedUnit.Mixed => 0,
            SpeedUnit.KBps => 1,
            SpeedUnit.Mbps => 2,
            _ => 0
        };

        var intervalIndex = (int)Math.Clamp(Math.Round(_store.PollingIntervalSeconds), 1, 5) - 1;
        LiveIntervalComboBox.SelectedIndex = intervalIndex;

        _isInitializing = false;
    }

    private void ShowStaticIPPinToggle_Toggled(object sender, Microsoft.UI.Xaml.RoutedEventArgs e)
    {
        if (_isInitializing || _store is null) return;
        _store.ShowStaticIPPin = ShowStaticIPPinToggle.IsOn;
    }

    private void SpeedUnitSegmented_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isInitializing || _store is null) return;
        _store.SpeedUnit = SpeedUnitSegmented.SelectedIndex switch
        {
            0 => SpeedUnit.Mixed,
            1 => SpeedUnit.KBps,
            2 => SpeedUnit.Mbps,
            _ => SpeedUnit.Mixed
        };
    }

    private void LiveIntervalComboBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isInitializing || _store is null) return;
        if (LiveIntervalComboBox.SelectedIndex >= 0)
        {
            _store.PollingIntervalSeconds = LiveIntervalComboBox.SelectedIndex + 1;
        }
    }
}

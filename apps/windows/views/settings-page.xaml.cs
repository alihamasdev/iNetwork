using System.ComponentModel;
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
            if (_store is not null)
            {
                _store.PropertyChanged -= Store_PropertyChanged;
            }
            _store = store;
            _store.PropertyChanged += Store_PropertyChanged;
            _store.SyncLaunchAtLoginStatus();
            SyncControls();
        }
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        if (_store is not null)
        {
            _store.PropertyChanged -= Store_PropertyChanged;
        }
    }

    private void Store_PropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(NetworkStore.OpenAtLogin) && _store is not null)
        {
            _isInitializing = true;
            OpenAtLoginToggle.IsOn = _store.OpenAtLogin;
            _isInitializing = false;
        }
    }

    private void SyncControls()
    {
        if (_store is null) return;
        _isInitializing = true;

        OpenAtLoginToggle.IsOn = _store.OpenAtLogin;
        ShowStaticIPPinToggle.IsOn = _store.ShowStaticIPPin;
        NewDeviceAlertsToggle.IsOn = _store.NotifyOnUnknownDevice;

        SpeedUnitSegmented.SelectedIndex = _store.SpeedUnit switch
        {
            SpeedUnit.Mixed => 0,
            SpeedUnit.KBps => 1,
            SpeedUnit.Mbps => 2,
            _ => 0
        };

        var intervalIndex = (int)Math.Clamp(Math.Round(_store.PollingIntervalSeconds), 1, 5) - 1;
        LiveIntervalComboBox.SelectedIndex = intervalIndex;

        BackgroundIntervalComboBox.SelectedIndex = _store.BackgroundPollingIntervalSeconds switch
        {
            60 => 0,
            90 => 1,
            120 => 2,
            150 => 3,
            180 => 4,
            210 => 5,
            _ => 0
        };

        _isInitializing = false;
    }

    private void OpenAtLoginToggle_Toggled(object sender, Microsoft.UI.Xaml.RoutedEventArgs e)
    {
        if (_isInitializing || _store is null) return;
        _store.OpenAtLogin = OpenAtLoginToggle.IsOn;
        if (OpenAtLoginToggle.IsOn != _store.OpenAtLogin)
        {
            _isInitializing = true;
            OpenAtLoginToggle.IsOn = _store.OpenAtLogin;
            _isInitializing = false;
        }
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

    private void NewDeviceAlertsToggle_Toggled(object sender, Microsoft.UI.Xaml.RoutedEventArgs e)
    {
        if (_isInitializing || _store is null) return;
        _store.NotifyOnUnknownDevice = NewDeviceAlertsToggle.IsOn;
    }

    private void BackgroundIntervalComboBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isInitializing || _store is null) return;
        _store.BackgroundPollingIntervalSeconds = BackgroundIntervalComboBox.SelectedIndex switch
        {
            0 => 60,
            1 => 90,
            2 => 120,
            3 => 150,
            4 => 180,
            5 => 210,
            _ => 60
        };
    }
}

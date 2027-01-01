using INetwork.Models;
using INetwork.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using Windows.ApplicationModel.DataTransfer;

namespace INetwork.Views;

public sealed partial class RemoteAccessPage : Page
{
    private static readonly HttpClient PublicIpClient = new() { Timeout = TimeSpan.FromSeconds(4) };
    private NetworkStore? _store;
    private RemoteAccessSettings? _loaded;
    private string? _publicIP;
    private bool _isLoading;

    public RemoteAccessPage()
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
        _isLoading = true;
        try
        {
            var settingsTask = _store.Adapter.FetchRemoteAccessAsync();
            var ipTask = FetchPublicIPAsync();
            await Task.WhenAll(settingsTask, ipTask);
            _loaded = settingsTask.Result;
            _publicIP = ipTask.Result;
            ApplyToUI(_loaded);
        }
        catch (Exception ex)
        {
            StatusBanner.Severity = InfoBarSeverity.Error;
            StatusBanner.Message = ex.Message;
            StatusBanner.IsOpen = true;
        }
        finally
        {
            _isLoading = false;
        }
    }

    private static async Task<string?> FetchPublicIPAsync()
    {
        try
        {
            var ip = (await PublicIpClient.GetStringAsync("https://api.ipify.org")).Trim();
            return string.IsNullOrWhiteSpace(ip) ? null : ip;
        }
        catch
        {
            return null;
        }
    }

    private void ApplyToUI(RemoteAccessSettings s)
    {
        EnableToggle.IsOn = s.IsEnabled;
        AccessTypeSegmented.SelectedIndex = s.AccessType == "specified" ? 1 : 0;
        CustomIpBox.Text = s.CustomIP;
        PortBox.Text = s.Port.ToString();
        UpdateEnabledState(s.IsEnabled);
        UpdateCustomIpVisibility();
        UpdateUrlAndWarning();
    }

    private void UpdateEnabledState(bool enabled)
    {
        ConfigContainer.Opacity = enabled ? 1.0 : 0.45;
        CopyUrlButton.IsEnabled = enabled;
        AccessTypeSegmented.IsEnabled = enabled;
        CustomIpBox.IsEnabled = enabled;
        PortBox.IsEnabled = enabled;
        CancelButton.IsEnabled = enabled;
        SaveButton.IsEnabled = enabled;
    }

    private void UpdateCustomIpVisibility()
    {
        var isCustom = AccessTypeSegmented.SelectedIndex == 1;
        CustomIpRow.Visibility = isCustom ? Visibility.Visible : Visibility.Collapsed;
        CustomIpDivider.Visibility = isCustom ? Visibility.Visible : Visibility.Collapsed;
    }

    private void UpdateUrlAndWarning()
    {
        var port = int.TryParse(PortBox.Text.Trim(), out var p) && p is >= 1024 and <= 65534
            ? p
            : (_loaded?.Port ?? 8080);

        var displayIP = !string.IsNullOrEmpty(_publicIP) ? _publicIP : _loaded?.WanIP;
        RemoteUrlText.Text = string.IsNullOrEmpty(displayIP) ? "Public IP unavailable" : $"http://{displayIP}:{port}";

        var wan = (_loaded?.WanIP ?? string.Empty).Trim();
        string? warning = null;
        if (string.IsNullOrEmpty(wan) || wan == "0.0.0.0")
        {
            warning = "No active WAN IP detected on your router. Remote access requires an active internet connection.";
        }
        else
        {
            var isPrivate = IsPrivateOrCgnat(wan);
            if (!string.IsNullOrEmpty(_publicIP) && !wan.Equals(_publicIP, StringComparison.Ordinal))
            {
                warning = isPrivate
                    ? $"CGNAT or Double NAT detected: your router's WAN IP ({wan}) is a private address and does not match your public IP ({_publicIP}). Connections from outside your network may not reach this router."
                    : $"Your router's WAN IP ({wan}) differs from your public IP ({_publicIP}). Connections from outside your network may not reach this router.";
            }
            else if (isPrivate)
            {
                warning = $"CGNAT or Double NAT detected: your router's WAN IP ({wan}) is a private address, so connections from outside your network may not reach this router.";
            }
        }

        if (warning is not null)
        {
            WarningText.Text = warning;
            WarningSection.Visibility = Visibility.Visible;
        }
        else
        {
            WarningSection.Visibility = Visibility.Collapsed;
        }
    }

    private static bool IsPrivateOrCgnat(string ip)
    {
        return ip.StartsWith("10.", StringComparison.Ordinal) ||
               ip.StartsWith("192.168.", StringComparison.Ordinal) ||
               ip.StartsWith("100.64.", StringComparison.Ordinal) ||
               ip.StartsWith("172.16.", StringComparison.Ordinal);
    }

    private void AccessTypeSegmented_SelectionChanged(object sender, SelectionChangedEventArgs e) => UpdateCustomIpVisibility();
    private void PortBox_TextChanged(object sender, TextChangedEventArgs e) => UpdateUrlAndWarning();

    private void EnableToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        UpdateEnabledState(EnableToggle.IsOn);
        _ = SaveCurrentAsync();
    }

    private void CancelButton_Click(object sender, RoutedEventArgs e)
    {
        if (_loaded is not null)
        {
            _isLoading = true;
            ApplyToUI(_loaded);
            _isLoading = false;
        }
    }

    private async void SaveButton_Click(object sender, RoutedEventArgs e) => await SaveCurrentAsync();

    private async Task SaveCurrentAsync()
    {
        if (_store is null || _loaded is null) return;
        StatusBanner.IsOpen = false;

        if (!int.TryParse(PortBox.Text.Trim(), out var port) || port < 1024 || port > 65534)
        {
            StatusBanner.Severity = InfoBarSeverity.Error;
            StatusBanner.Message = "Port must be a number between 1024 and 65534.";
            StatusBanner.IsOpen = true;
            return;
        }

        var accessType = AccessTypeSegmented.SelectedIndex == 1 ? "specified" : "any";
        var updated = _loaded with
        {
            IsEnabled = EnableToggle.IsOn,
            AccessType = accessType,
            CustomIP = CustomIpBox.Text.Trim(),
            Port = port
        };

        SaveButton.IsEnabled = false;
        try
        {
            await _store.Adapter.SaveRemoteAccessAsync(updated);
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
            UpdateEnabledState(EnableToggle.IsOn);
        }
    }

    private void CopyUrlButton_Click(object sender, RoutedEventArgs e)
    {
        if (RemoteUrlText.Text.StartsWith("http://", StringComparison.Ordinal))
        {
            var pkg = new DataPackage();
            pkg.SetText(RemoteUrlText.Text);
            Clipboard.SetContent(pkg);
        }
    }
}

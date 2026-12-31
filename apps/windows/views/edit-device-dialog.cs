using INetwork.Controls;
using INetwork.Models;
using INetwork.Services;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.UI;

namespace INetwork.Views;

public static class EditDeviceDialog
{
    public static async Task ShowAsync(XamlRoot xamlRoot, NetworkStore store, KnownDevice device)
    {
        var isThisDevice = store.LiveDevicesByMac.TryGetValue(device.MacAddress, out var live) && live.IsThisDevice;
        var currentCategory = device.Category;
        var currentDownLimit = device.SavedDownloadLimitKBps >= AppConfig.TendaUnlimitedKBps ? 0 : Math.Max(0, device.SavedDownloadLimitKBps);
        var currentUpLimit = device.SavedUploadLimitKBps >= AppConfig.TendaUnlimitedKBps ? 0 : Math.Max(0, device.SavedUploadLimitKBps);

        var headerIcon = new FontIcon
        {
            Glyph = currentCategory.Glyph(),
            FontSize = 22,
            Foreground = isThisDevice
                ? new SolidColorBrush(Color.FromArgb(255, 10, 132, 255))
                : (Brush)Application.Current.Resources["TextFillColorPrimaryBrush"]
        };

        var iconBox = new Border
        {
            Width = 48,
            Height = 48,
            CornerRadius = new CornerRadius(12),
            HorizontalAlignment = HorizontalAlignment.Center,
            Background = isThisDevice
                ? new SolidColorBrush(Color.FromArgb(40, 10, 132, 255))
                : (Brush)Application.Current.Resources["SubtleFillColorSecondaryBrush"],
            Child = headerIcon
        };

        var nameBox = new TextBox
        {
            Text = device.CustomName ?? string.Empty,
            PlaceholderText = device.DisplayName,
            FontSize = 18,
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            TextAlignment = TextAlignment.Center,
            HorizontalAlignment = HorizontalAlignment.Stretch
        };

        var modelBox = new TextBox
        {
            Text = device.DeviceModel,
            PlaceholderText = "e.g., iPhone 15 Pro, Galaxy S23",
            Width = 220
        };

        var categoryCombo = new ComboBox { Width = 220 };
        var categories = Enum.GetValues<DeviceCategory>();
        foreach (var cat in categories)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
            row.Children.Add(new FontIcon { Glyph = cat.Glyph(), FontSize = 13 });
            row.Children.Add(new TextBlock { Text = cat.DisplayName(), VerticalAlignment = VerticalAlignment.Center });
            categoryCombo.Items.Add(new ComboBoxItem { Content = row, Tag = cat });
        }
        categoryCombo.SelectedIndex = Array.IndexOf(categories, currentCategory);
        categoryCombo.SelectionChanged += (_, _) =>
        {
            if (categoryCombo.SelectedItem is ComboBoxItem { Tag: DeviceCategory selected })
            {
                currentCategory = selected;
                headerIcon.Glyph = selected.Glyph();
            }
        };

        var trustedToggle = new ToggleSwitch
        {
            IsOn = device.IsTrusted,
            MinWidth = 0
        };

        var downSelect = new BandwidthLimitSelect { Width = 140 };
        downSelect.Configure(currentDownLimit, store.SpeedUnit, dimWhenUnlimited: false);
        downSelect.LimitSelected += (_, kbps) => currentDownLimit = kbps;

        var upSelect = new BandwidthLimitSelect { Width = 140 };
        upSelect.Configure(currentUpLimit, store.SpeedUnit, dimWhenUnlimited: false);
        upSelect.LimitSelected += (_, kbps) => currentUpLimit = kbps;

        var displayIP = (live is not null && !string.IsNullOrEmpty(live.IpAddress))
            ? live.IpAddress
            : (string.IsNullOrEmpty(device.LastIPAddress) ? "Offline" : device.LastIPAddress);

        var errorText = new TextBlock
        {
            Foreground = new SolidColorBrush(Color.FromArgb(255, 255, 95, 87)),
            FontSize = 12,
            TextWrapping = TextWrapping.Wrap,
            Visibility = Visibility.Collapsed
        };

        // Build clean grouped dialog body
        var rootPanel = new StackPanel { Spacing = 12, Width = 440 };

        // Header
        var headerStack = new StackPanel { Spacing = 10, Margin = new Thickness(0, 0, 0, 4) };
        headerStack.Children.Add(iconBox);
        headerStack.Children.Add(nameBox);
        rootPanel.Children.Add(headerStack);

        // Identity group
        rootPanel.Children.Add(MakeGroup(null,
            MakeRow("Model", modelBox),
            MakeRow("Device", categoryCombo),
            MakeRow("Trusted Device", trustedToggle)));

        // Bandwidth Control group
        rootPanel.Children.Add(MakeGroup("Bandwidth Control",
            MakeRow("Download Speed Limit", downSelect),
            MakeRow("Upload Speed Limit", upSelect)));

        // Hardware Info group
        var hwRows = new List<FrameworkElement>
        {
            MakeRow("IP Address", MakeValueText(displayIP)),
            MakeRow("MAC Address", MakeValueText(device.MacAddress)),
            MakeRow("MAC Type", MakeValueText(device.IsRandomizedMAC ? "Random MAC Address" : "Device MAC Address"))
        };
        if (!string.IsNullOrWhiteSpace(device.VendorName))
        {
            hwRows.Add(MakeRow("Manufacturer", MakeValueText(device.VendorName!)));
        }
        rootPanel.Children.Add(MakeGroup("Hardware Info", [.. hwRows]));
        rootPanel.Children.Add(errorText);

        var scroll = new ScrollViewer
        {
            Content = rootPanel,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            MaxHeight = 520,
            Padding = new Thickness(0, 0, 8, 0)
        };

        var dialog = new ContentDialog
        {
            XamlRoot = xamlRoot,
            Title = "Edit Device",
            Content = scroll,
            PrimaryButtonText = "Save",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary
        };

        dialog.PrimaryButtonClick += async (s, args) =>
        {
            var deferral = args.GetDeferral();
            s.IsPrimaryButtonEnabled = false;
            errorText.Visibility = Visibility.Collapsed;
            try
            {
                await store.UpdateDeviceDetailsAsync(
                    device: device,
                    customName: nameBox.Text,
                    deviceModel: modelBox.Text,
                    category: currentCategory,
                    isTrusted: trustedToggle.IsOn,
                    downloadLimitKBps: currentDownLimit,
                    uploadLimitKBps: currentUpLimit);
            }
            catch (Exception ex)
            {
                args.Cancel = true;
                errorText.Text = ex.Message;
                errorText.Visibility = Visibility.Visible;
            }
            finally
            {
                s.IsPrimaryButtonEnabled = true;
                deferral.Complete();
            }
        };

        await dialog.ShowAsync();
    }

    private static Border MakeGroup(string? header, params FrameworkElement[] rows)
    {
        var stack = new StackPanel();
        if (!string.IsNullOrEmpty(header))
        {
            stack.Children.Add(new TextBlock
            {
                Text = header,
                FontSize = 13,
                FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                Margin = new Thickness(14, 10, 14, 8),
                Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
            });
            stack.Children.Add(MakeDivider());
        }

        for (var i = 0; i < rows.Length; i++)
        {
            stack.Children.Add(rows[i]);
            if (i < rows.Length - 1)
            {
                stack.Children.Add(MakeDivider());
            }
        }

        return new Border
        {
            Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"],
            BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"],
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8),
            Child = stack
        };
    }

    private static Grid MakeRow(string label, FrameworkElement control)
    {
        var grid = new Grid { Padding = new Thickness(14, 10, 14, 10), ColumnSpacing = 12 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        var text = new TextBlock
        {
            Text = label,
            FontSize = 13,
            VerticalAlignment = VerticalAlignment.Center
        };
        Grid.SetColumn(text, 0);
        Grid.SetColumn(control, 1);
        control.VerticalAlignment = VerticalAlignment.Center;

        grid.Children.Add(text);
        grid.Children.Add(control);
        return grid;
    }

    private static TextBlock MakeValueText(string text) => new()
    {
        Text = text,
        FontSize = 13,
        IsTextSelectionEnabled = true,
        Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
    };

    private static Border MakeDivider() => new()
    {
        Height = 1,
        Background = (Brush)Application.Current.Resources["DividerStrokeColorDefaultBrush"]
    };
}

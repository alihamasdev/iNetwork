using INetwork.Models;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.System;

namespace INetwork.Controls;

public sealed partial class BandwidthLimitSelect : UserControl
{
    private int _activeLimitKBps;
    private SpeedUnit _speedUnit = SpeedUnit.Mixed;
    private bool _dimWhenUnlimited = true;
    private readonly string _radioGroup = $"LimitGroup_{Guid.NewGuid():N}";

    public event EventHandler<int>? LimitSelected;

    public BandwidthLimitSelect()
    {
        InitializeComponent();
        RebuildFlyout();
    }

    public int ActiveLimitKBps
    {
        get => _activeLimitKBps;
        set
        {
            _activeLimitKBps = value >= AppConfig.TendaUnlimitedKBps ? 0 : Math.Max(0, value);
            UpdateLabel();
            RebuildFlyout();
        }
    }

    public SpeedUnit SpeedUnit
    {
        get => _speedUnit;
        set
        {
            _speedUnit = value;
            UpdateLabel();
            RebuildFlyout();
        }
    }

    public bool DimWhenUnlimited
    {
        get => _dimWhenUnlimited;
        set
        {
            _dimWhenUnlimited = value;
            UpdateLabel();
        }
    }

    public void Configure(int limitKBps, SpeedUnit unit, bool dimWhenUnlimited = true)
    {
        _activeLimitKBps = limitKBps >= AppConfig.TendaUnlimitedKBps ? 0 : Math.Max(0, limitKBps);
        _speedUnit = unit;
        _dimWhenUnlimited = dimWhenUnlimited;
        UpdateLabel();
        RebuildFlyout();
    }

    private void UpdateLabel()
    {
        var isUnlimited = _activeLimitKBps <= 0;
        SelectedLabel.Text = NetworkFormatting.FormatLimit(_activeLimitKBps, _speedUnit);
        SelectedLabel.Opacity = (_dimWhenUnlimited && isUnlimited) ? 0.65 : 1.0;
    }

    private void RebuildFlyout()
    {
        var flyout = new MenuFlyout();

        var options = new SortedSet<int> { 0 };
        foreach (var preset in AppConfig.SpeedLimitPresetsKBps)
        {
            if (preset > 0 && preset < AppConfig.TendaUnlimitedKBps)
            {
                options.Add(preset);
            }
        }
        if (_activeLimitKBps > 0 && _activeLimitKBps < AppConfig.TendaUnlimitedKBps)
        {
            options.Add(_activeLimitKBps);
        }

        foreach (var kbps in options)
        {
            var captured = kbps;
            var item = new RadioMenuFlyoutItem
            {
                Text = NetworkFormatting.FormatLimit(kbps, _speedUnit),
                GroupName = _radioGroup,
                Tag = captured,
                IsChecked = captured == _activeLimitKBps
            };
            item.Click += (_, _) =>
            {
                if (_activeLimitKBps != captured)
                {
                    _activeLimitKBps = captured;
                    UpdateLabel();
                    LimitSelected?.Invoke(this, captured);
                }
            };
            flyout.Items.Add(item);
        }

        flyout.Items.Add(new MenuFlyoutSeparator());

        var manualItem = new MenuFlyoutItem
        {
            Text = "Manual"
        };
        manualItem.Click += (_, _) => EnterManualMode();
        flyout.Items.Add(manualItem);

        // Ensure the active radio bullet is always synced right as the menu opens
        flyout.Opening += (_, _) =>
        {
            foreach (var entry in flyout.Items)
            {
                if (entry is RadioMenuFlyoutItem radio && radio.Tag is int val)
                {
                    radio.IsChecked = val == _activeLimitKBps;
                }
            }
        };

        SelectButton.Flyout = flyout;
    }

    private void EnterManualMode()
    {
        ManualTextBox.Text = _activeLimitKBps > 0 ? _activeLimitKBps.ToString() : string.Empty;
        SelectButton.Visibility = Visibility.Collapsed;
        ManualGrid.Visibility = Visibility.Visible;
        ManualTextBox.Focus(FocusState.Programmatic);
        ManualTextBox.SelectAll();
    }

    private void ExitManualMode(bool commit)
    {
        if (ManualGrid.Visibility != Visibility.Visible) return;

        if (commit)
        {
            var text = ManualTextBox.Text.Trim();
            if (string.IsNullOrEmpty(text) || text == "0")
            {
                ApplyManualValue(0);
            }
            else if (int.TryParse(text, out var parsed) && parsed > 0)
            {
                var clamped = Math.Min(parsed, AppConfig.TendaUnlimitedKBps - 1);
                ApplyManualValue(clamped);
            }
        }

        ManualGrid.Visibility = Visibility.Collapsed;
        SelectButton.Visibility = Visibility.Visible;
    }

    private void ApplyManualValue(int kbps)
    {
        if (_activeLimitKBps != kbps)
        {
            _activeLimitKBps = kbps;
            UpdateLabel();
            RebuildFlyout();
            LimitSelected?.Invoke(this, kbps);
        }
    }

    private void ManualTextBox_KeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key == VirtualKey.Enter)
        {
            e.Handled = true;
            ExitManualMode(commit: true);
        }
        else if (e.Key == VirtualKey.Escape)
        {
            e.Handled = true;
            ExitManualMode(commit: false);
        }
    }

    private void ManualTextBox_LostFocus(object sender, RoutedEventArgs e)
    {
        ExitManualMode(commit: true);
    }
}

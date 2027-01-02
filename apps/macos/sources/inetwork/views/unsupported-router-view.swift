import SwiftUI

struct RelayModeUnsupportedView: View {
    let featureName: String
    let mode: WifiRelayMode
    let parentGatewayIP: String?
    let onConnectParent: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 36, weight: .regular))
                .foregroundStyle(.secondary)

            Text("Not Available in \(mode.displayName)")
                .font(.system(size: 16, weight: .semibold))
                .multilineTextAlignment(.center)

            Text(mode.unsupportedMessage(for: featureName))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)

            if let parentGatewayIP {
                UI.Button("Connect to Parent Router (\(parentGatewayIP))", variant: .prominent) {
                    onConnectParent()
                }
                .padding(.top, 4)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct UnsupportedRouterView: View {
    let compatibility: RouterCompatibility
    let isChecking: Bool
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: iconName)
                .font(.system(size: 38, weight: .regular))
                .foregroundStyle(.secondary)

            Text(titleText)
                .font(.title3.weight(.semibold))

            Text(detailText)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            UI.Button("Check Again", isBusy: isChecking, isDisabled: isChecking) {
                onRetry()
            }
            .padding(.top, 4)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var iconName: String {
        switch compatibility {
        case .supportedTenda: "wifi.router"
        case .unsupportedRouter: "wifi.router"
        case .mobileHotspot: "personalhotspot"
        case .offline: "wifi.slash"
        }
    }

    private var titleText: String {
        switch compatibility {
        case .supportedTenda:
            "Connected"
        case .unsupportedRouter(_, _, _, let isTenda):
            isTenda ? "Unsupported Tenda Model" : "Unsupported Router"
        case .mobileHotspot:
            "Mobile Hotspot Detected"
        case .offline:
            "No Network Connection"
        }
    }

    private var detailText: String {
        switch compatibility {
        case .supportedTenda:
            return ""
        case .unsupportedRouter(let brand, let model, let ip, let isTenda):
            let routerDesc: String = {
                if let brand, let model {
                    return "a \(brand) (\(model)) router"
                } else if let brand {
                    return "a \(brand) router"
                } else if let model {
                    return "a \(model) router"
                }
                return "an unrecognized router"
            }()
            if isTenda {
                return "You’re connected to \(routerDesc) at \(ip), which doesn’t expose Tenda’s local web management API. iNetwork supports Tenda F3, N-series, and AC-series routers."
            }
            return "You’re connected to \(routerDesc) at \(ip). iNetwork currently supports Tenda F3, N-series, and AC-series routers."
        case .mobileHotspot(let ip):
            return "You’re connected via a mobile hotspot (\(ip)). Router controls and bandwidth management aren’t available on cellular hotspots."
        case .offline:
            return "Connect your Mac to your Tenda Wi-Fi network to view live speeds and manage devices."
        }
    }
}

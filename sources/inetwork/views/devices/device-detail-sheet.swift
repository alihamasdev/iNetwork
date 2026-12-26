import SwiftUI

struct DeviceDetailSheet: View {
    @Environment(NetworkStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let device: KnownDevice

    @State private var name: String
    @State private var category: DeviceCategory
    @State private var deviceModel: String
    @State private var isTrusted: Bool
    @State private var downloadLimitKBps: Int
    @State private var uploadLimitKBps: Int
    @State private var isSaving = false
    @State private var saveError: String?

    private let speedLimitOptions: [(title: String, value: Int)] = [
        ("Unlimited", 0),
        ("128 KB/s", 128),
        ("256 KB/s", 256),
        ("512 KB/s", 512),
        ("1 MB/s", 1024),
        ("2 MB/s", 2048)
    ]

    init(device: KnownDevice) {
        self.device = device
        _name = State(initialValue: device.customName ?? "")
        _category = State(initialValue: device.category)
        _deviceModel = State(initialValue: device.deviceModel)
        _isTrusted = State(initialValue: device.isTrusted)
        _downloadLimitKBps = State(initialValue: Self.nearestPreset(for: device.savedDownloadLimitKBps))
        _uploadLimitKBps = State(initialValue: Self.nearestPreset(for: device.savedUploadLimitKBps))
    }

    private static func nearestPreset(for kbps: Int) -> Int {
        if kbps <= 0 { return 0 }
        let presets = [128, 256, 512, 1024, 2048]
        return presets.min(by: { abs($0 - kbps) < abs($1 - kbps) }) ?? 0
    }

    private var live: LiveDevice? {
        store.liveDevicesByMAC[device.macAddress]
    }

    private var currentlyBlocked: Bool {
        live?.isBlocked ?? device.isBlocked
    }

    private var displayIPAddress: String {
        if let liveIP = live?.ipAddress, !liveIP.isEmpty {
            return liveIP
        }
        return device.lastIPAddress.isEmpty ? "Offline" : device.lastIPAddress
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: category.symbolName)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Text(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? device.displayName : name)
                    .font(.title3.weight(.semibold))

                Spacer()
            }
            .padding(18)

            Divider()

            Form {
                Section("Identity") {
                    SettingsRow("Name") {
                        TextField("", text: $name, prompt: Text("e.g., Hamza's Phone"))
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 13))
                            .padding(.trailing, 4)
                            .frame(width: 220)
                    }
                    SettingsRow("Device") {
                        DropSelect(
                            "Device",
                            options: DeviceCategory.allCases.map { SelectOption($0.displayName, value: $0, symbol: $0.symbolName) },
                            selection: $category
                        )
                    }
                    SettingsRow("Model") {
                        TextField("", text: $deviceModel, prompt: Text("e.g., iPhone 15 Pro, Galaxy S23"))
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 13))
                            .padding(.trailing, 4)
                            .frame(width: 220)
                    }
                    SettingsRow("Trusted Device") {
                        Toggle("Trusted Device", isOn: $isTrusted)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }

                Section("Bandwidth Control") {
                    SettingsRow("Download Speed Limit") {
                        DropSelect("Download Speed Limit", options: speedLimitOptions, selection: $downloadLimitKBps)
                    }
                    SettingsRow("Upload Speed Limit") {
                        DropSelect("Upload Speed Limit", options: speedLimitOptions, selection: $uploadLimitKBps)
                    }
                }

                Section("Hardware Info") {
                    SettingsRow("IP Address") {
                        Text(displayIPAddress)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    SettingsRow("MAC Address") {
                        Text(device.macAddress)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    SettingsRow("MAC Type") {
                        Text(device.isRandomizedMAC ? "Random MAC Address" : "Device MAC Address")
                            .foregroundStyle(.secondary)
                    }
                    if let vendor = device.vendorName {
                        SettingsRow("Manufacturer") {
                            Text(vendor)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let saveError {
                    Section {
                        Label(saveError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .font(.system(size: 13))

            Divider()

            HStack {
                if currentlyBlocked {
                    Button("Unblock Internet Access") {
                        toggleBlockAndClose()
                    }
                    .buttonStyle(.appButton(.secondary))
                    .disabled(isSaving)
                } else {
                    Button("Block Internet Access") {
                        toggleBlockAndClose()
                    }
                    .buttonStyle(.appButton(.secondary, tint: AppButtonStyle.dangerTint))
                    .disabled(isSaving)
                }

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(.appButton(.secondary))
                .keyboardShortcut(.cancelAction)

                Button {
                    save()
                } label: {
                    if isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Save")
                    }
                }
                .buttonStyle(.appButton(.primary))
                .keyboardShortcut(.defaultAction)
                .disabled(isSaving)
            }
            .padding(14)
        }
        .frame(width: 540, height: 540)
    }

    private func toggleBlockAndClose() {
        isSaving = true
        saveError = nil
        Task {
            do {
                try await store.saveDeviceChanges(
                    device: device,
                    name: name,
                    category: category,
                    deviceModel: deviceModel,
                    isTrusted: isTrusted,
                    downloadLimitKBps: downloadLimitKBps,
                    uploadLimitKBps: uploadLimitKBps,
                    isBlocked: !currentlyBlocked
                )
                dismiss()
            } catch {
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isSaving = false
        }
    }

    private func save() {
        isSaving = true
        saveError = nil
        Task {
            do {
                try await store.saveDeviceChanges(
                    device: device,
                    name: name,
                    category: category,
                    deviceModel: deviceModel,
                    isTrusted: isTrusted,
                    downloadLimitKBps: downloadLimitKBps,
                    uploadLimitKBps: uploadLimitKBps,
                    isBlocked: currentlyBlocked
                )
                dismiss()
            } catch {
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isSaving = false
        }
    }
}

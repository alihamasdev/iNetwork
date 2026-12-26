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
    @State private var isBlocked: Bool
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var showForgetConfirm = false

    init(device: KnownDevice) {
        self.device = device
        _name = State(initialValue: device.customName ?? "")
        _category = State(initialValue: device.category)
        _deviceModel = State(initialValue: device.deviceModel)
        _isTrusted = State(initialValue: device.isTrusted)
        _downloadLimitKBps = State(initialValue: device.savedDownloadLimitKBps)
        _uploadLimitKBps = State(initialValue: device.savedUploadLimitKBps)
        _isBlocked = State(initialValue: device.isBlocked)
    }

    private var live: LiveDevice? {
        store.liveDevicesByMAC[device.macAddress]
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                Image(systemName: category.symbolName)
                    .font(.title)
                    .foregroundStyle(.tint)
                    .frame(width: 40, height: 40)
                    .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 2) {
                    Text(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? device.displayName : name)
                        .font(.title3.weight(.semibold))
                    HStack(spacing: 6) {
                        Text(device.macAddress)
                        if let ip = live?.ipAddress, !ip.isEmpty {
                            Text("•")
                            Text(ip)
                        } else if !device.lastIPAddress.isEmpty {
                            Text("•")
                            Text(device.lastIPAddress)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
                Spacer()

                if let live, !live.isBlocked {
                    VStack(alignment: .trailing, spacing: 2) {
                        Label(NetworkFormatting.formatSpeed(kbps: live.downloadSpeedKBps), systemImage: "arrow.down")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.blue)
                        Label(NetworkFormatting.formatSpeed(kbps: live.uploadSpeedKBps), systemImage: "arrow.up")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.green)
                    }
                }
            }
            .padding(18)

            Divider()

            Form {
                Section("Identity") {
                    TextField("Name", text: $name, prompt: Text("e.g., Hamza's Phone"))
                    Picker("Device", selection: $category) {
                        ForEach(DeviceCategory.allCases) { item in
                            Label(item.displayName, systemImage: item.symbolName).tag(item)
                        }
                    }
                    TextField("Model", text: $deviceModel, prompt: Text("e.g., iPhone 15 Pro, Galaxy S23"))
                    Toggle("Trusted Device", isOn: $isTrusted)
                }

                Section("Bandwidth Control") {
                    Toggle("Block Internet Access", isOn: $isBlocked)
                        .tint(.red)

                    if !isBlocked {
                        SpeedLimitControl(title: "Download Speed Limit", limitKBps: $downloadLimitKBps)
                        SpeedLimitControl(title: "Upload Speed Limit", limitKBps: $uploadLimitKBps)
                    }
                }

                Section("Hardware Info") {
                    LabeledContent("MAC Address", value: device.macAddress)
                    LabeledContent("Router Hostname", value: device.lastRouterHostname)
                    if let vendor = device.vendorName {
                        LabeledContent("Manufacturer", value: vendor)
                    }
                    if device.isRandomizedMAC {
                        Label(
                            "This device is using a randomized MAC address. Switch it to Device MAC in its Wi-Fi settings so it always keeps the same identity on your home network.",
                            systemImage: "exclamationmark.shield"
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }
                    LabeledContent("First Seen", value: device.firstSeenAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Last Seen", value: device.lastSeenAt.formatted(date: .abbreviated, time: .shortened))
                }

                if let saveError {
                    Section {
                        Label(saveError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Button("Forget Device", role: .destructive) {
                    showForgetConfirm = true
                }

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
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
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isSaving)
            }
            .padding(14)
        }
        .frame(width: 560, height: 620)
        .alert("Forget “\(device.displayName)”?", isPresented: $showForgetConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Forget", role: .destructive) {
                store.deleteDevice(device)
                dismiss()
            }
        } message: {
            Text("This removes the saved record for \(device.macAddress) from iNetwork. If the device reconnects later, it will be discovered again as a new device.")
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
                    isBlocked: isBlocked
                )
                dismiss()
            } catch {
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isSaving = false
        }
    }
}

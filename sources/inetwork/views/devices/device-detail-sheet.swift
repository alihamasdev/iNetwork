import SwiftUI

struct DeviceDetailSheet: View {
    @Environment(NetworkStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let device: KnownDevice

    @State private var customName: String
    @State private var category: DeviceCategory
    @State private var notes: String
    @State private var isTrusted: Bool
    @State private var downloadLimitKBps: Int
    @State private var uploadLimitKBps: Int
    @State private var isBlocked: Bool
    @State private var autoReapplyToRouter: Bool
    @State private var isSaving = false
    @State private var saveError: String?

    init(device: KnownDevice) {
        self.device = device
        _customName = State(initialValue: device.customName ?? "")
        _category = State(initialValue: device.category)
        _notes = State(initialValue: device.notes)
        _isTrusted = State(initialValue: device.isTrusted)
        _downloadLimitKBps = State(initialValue: device.savedDownloadLimitKBps)
        _uploadLimitKBps = State(initialValue: device.savedUploadLimitKBps)
        _isBlocked = State(initialValue: device.isBlocked)
        _autoReapplyToRouter = State(initialValue: device.autoReapplyToRouter)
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
                    Text(customName.isEmpty ? device.displayName : customName)
                        .font(.title3.weight(.semibold))
                    Text("\(device.macAddress) • \(live?.ipAddress ?? device.lastIPAddress)")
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
                Section("Persistent Identity (Never Forgotten)") {
                    TextField("Custom Device Name", text: $customName, prompt: Text("e.g., Hamza's iPhone, Living Room TV"))
                    Picker("Device Category", selection: $category) {
                        ForEach(DeviceCategory.allCases) { item in
                            Label(item.displayName, systemImage: item.symbolName).tag(item)
                        }
                    }
                    Toggle("Trusted Device", isOn: $isTrusted)
                    Toggle("Auto-restore name & speed limits if Tenda forgets them", isOn: $autoReapplyToRouter)
                    TextField("Notes", text: $notes, prompt: Text("Optional owner or room notes"), axis: .vertical)
                        .lineLimit(2...4)
                }

                Section("Bandwidth Control (Speed Limits)") {
                    Toggle("Block Internet Access", isOn: $isBlocked)
                        .tint(.red)

                    if !isBlocked {
                        SpeedLimitControl(title: "Download Speed Limit", limitKBps: $downloadLimitKBps)
                        SpeedLimitControl(title: "Upload Speed Limit", limitKBps: $uploadLimitKBps)
                    }
                }

                Section("Hardware & Discovery Info") {
                    LabeledContent("MAC Address", value: device.macAddress)
                    LabeledContent("Router Hostname", value: device.lastRouterHostname)
                    if let vendor = device.vendorName {
                        LabeledContent("Manufacturer (OUI)", value: vendor)
                    }
                    if device.isRandomizedMAC {
                        Label(
                            "This device is using a randomized Private Wi-Fi Address. If it rotates its MAC later, turn off Private Wi-Fi Address on that device for this home Wi-Fi.",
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
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    save()
                } label: {
                    if isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Save & Sync to Router")
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isSaving)
            }
            .padding(14)
        }
        .frame(width: 560, height: 640)
    }

    private func save() {
        isSaving = true
        saveError = nil
        Task {
            do {
                try await store.saveDeviceChanges(
                    device: device,
                    customName: customName,
                    category: category,
                    notes: notes,
                    isTrusted: isTrusted,
                    downloadLimitKBps: downloadLimitKBps,
                    uploadLimitKBps: uploadLimitKBps,
                    isBlocked: isBlocked,
                    autoReapply: autoReapplyToRouter
                )
                dismiss()
            } catch {
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isSaving = false
        }
    }
}

import AppKit
import Darwin
import Foundation
import Observation
import Synchronization

enum DeviceUsageKind: Sendable, Equatable {
    case application
    case systemDaemon
}

struct DeviceUsageEntry: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let kind: DeviceUsageKind
    let appPath: String?
    let processCount: Int
    let downloadKBps: Double
    let uploadKBps: Double
    let lastActiveAt: Date
    let searchableAliases: [String]

    var totalSpeedKBps: Double { downloadKBps + uploadKBps }
}

private struct ResolvedProcessGroup: Sendable {
    let id: String
    let name: String
    let kind: DeviceUsageKind
    let appPath: String?
}

private struct RawNettopSample: Sendable {
    let pid: Int32
    let fallbackName: String
    let deltaInBytes: UInt64
    let deltaOutBytes: UInt64
}

/// Resolves PIDs to their enclosing macOS `.app` bundle (rolling up helpers & XPC services)
/// or classifies standalone binaries/daemons as `.systemDaemon`.
nonisolated private final class ProcessGroupResolver: Sendable {
    private struct CacheState: Sendable {
        var pidCache: [Int32: ResolvedProcessGroup] = [:]
        var appNameCache: [String: String] = [:]
    }

    private let state = Mutex(CacheState())

    func resolve(pid: Int32, fallbackName: String) -> ResolvedProcessGroup {
        if let cached = state.withLock({ $0.pidCache[pid] }) {
            return cached
        }

        let resolved = computeGroup(pid: pid, fallbackName: fallbackName)
        state.withLock { $0.pidCache[pid] = resolved }
        return resolved
    }

    func prune(keeping activePIDs: Set<Int32>) {
        state.withLock { cache in
            if cache.pidCache.count > 400 {
                cache.pidCache = cache.pidCache.filter { activePIDs.contains($0.key) }
            }
        }
    }

    private func computeGroup(pid: Int32, fallbackName: String) -> ResolvedProcessGroup {
        let executablePath = pathForPID(pid)

        // 1. Direct enclosing `.app` bundle (outermost `.app` so Chrome/Electron/WebKit helpers roll up)
        if let executablePath, let appPath = outermostAppBundlePath(from: executablePath) {
            return ResolvedProcessGroup(
                id: "app:\(appPath)",
                name: displayNameForApp(at: appPath),
                kind: .application,
                appPath: appPath
            )
        }

        // 2. XPC services (e.g. com.apple.WebKit.Networking.xpc) roll up to their parent `.app`
        if let executablePath, executablePath.contains(".xpc/") {
            if let ancestorAppPath = findAncestorAppBundlePath(startingFrom: pid, maxDepth: 4) {
                return ResolvedProcessGroup(
                    id: "app:\(ancestorAppPath)",
                    name: displayNameForApp(at: ancestorAppPath),
                    kind: .application,
                    appPath: ancestorAppPath
                )
            }
        }

        // 3. Otherwise treat as a system / background daemon with its full binary name
        let daemonName: String
        if let executablePath, !executablePath.isEmpty {
            daemonName = URL(fileURLWithPath: executablePath).lastPathComponent
        } else {
            daemonName = fallbackName
        }

        return ResolvedProcessGroup(
            id: "daemon:\(daemonName)",
            name: daemonName,
            kind: .systemDaemon,
            appPath: nil
        )
    }

    private func pathForPID(_ pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
    }

    private func parentPID(of pid: Int32) -> Int32? {
        guard pid > 1 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let result = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard result == size else { return nil }
        let ppid = Int32(info.pbi_ppid)
        return ppid > 1 && ppid != pid ? ppid : nil
    }

    private func findAncestorAppBundlePath(startingFrom pid: Int32, maxDepth: Int) -> String? {
        var current = pid
        for _ in 0..<maxDepth {
            guard let ppid = parentPID(of: current) else { return nil }
            if let path = pathForPID(ppid), let appPath = outermostAppBundlePath(from: path) {
                return appPath
            }
            current = ppid
        }
        return nil
    }

    private func outermostAppBundlePath(from executablePath: String) -> String? {
        guard let range = executablePath.range(of: ".app/") else {
            if executablePath.hasSuffix(".app") {
                return executablePath
            }
            return nil
        }
        return String(executablePath[..<range.upperBound].dropLast())
    }

    private func displayNameForApp(at appPath: String) -> String {
        if let cached = state.withLock({ $0.appNameCache[appPath] }) {
            return cached
        }
        let url = URL(fileURLWithPath: appPath)
        let name: String
        if let bundle = Bundle(url: url) {
            if let display = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
               !display.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                name = display
            } else if let bundleName = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
                      !bundleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                name = bundleName
            } else {
                name = url.deletingPathExtension().lastPathComponent
            }
        } else {
            name = url.deletingPathExtension().lastPathComponent
        }
        state.withLock { $0.appNameCache[appPath] = name }
        return name
    }
}

/// Encapsulates incremental CSV parsing with Mutex-protected state (compiler-verified Sendable).
nonisolated private final class NettopStreamParser: Sendable {
    private struct ParserState {
        var lineBuffer = Data()
        var tickIndex = 0
        var currentTickRows: [RawNettopSample] = []
        var lastTickFlushedAt: Date?
        var pendingFlushTask: Task<Void, Never>?
        var isCancelled = false
    }

    private let queue: DispatchQueue
    private let intervalSeconds: Int
    private let onTick: @Sendable ([RawNettopSample], TimeInterval, Bool) -> Void
    private let state = Mutex(ParserState())

    init(
        queue: DispatchQueue,
        intervalSeconds: Int,
        onTick: @escaping @Sendable ([RawNettopSample], TimeInterval, Bool) -> Void
    ) {
        self.queue = queue
        self.intervalSeconds = intervalSeconds
        self.onTick = onTick
    }

    func cancel() {
        state.withLock { s in
            s.isCancelled = true
            s.pendingFlushTask?.cancel()
            s.pendingFlushTask = nil
        }
    }

    func append(_ data: Data) {
        queue.async { [weak self] in
            self?.consume(data)
        }
    }

    private func consume(_ data: Data) {
        let lines: [String] = state.withLock { s in
            guard !s.isCancelled else { return [] }
            s.lineBuffer.append(data)
            var extracted: [String] = []
            while let newlineRange = s.lineBuffer.firstRange(of: Data([0x0A])) {
                let lineData = s.lineBuffer.subdata(in: s.lineBuffer.startIndex..<newlineRange.lowerBound)
                s.lineBuffer.removeSubrange(s.lineBuffer.startIndex...newlineRange.lowerBound)
                if let str = String(data: lineData, encoding: .utf8) {
                    extracted.append(str)
                }
            }
            return extracted
        }

        for line in lines {
            handleLine(line)
        }
    }

    private func handleLine(_ rawLine: String) {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }

        if line.hasPrefix(",bytes_in,bytes_out") {
            let shouldFlush: Bool = state.withLock { s in
                s.tickIndex > 0 && !s.currentTickRows.isEmpty
            }
            if shouldFlush {
                flushCurrentTick()
            }
            state.withLock { s in
                s.tickIndex += 1
                if s.tickIndex == 1 {
                    s.lastTickFlushedAt = Date()
                }
            }
            return
        }

        let sample = Self.parseLine(line)
        let flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            self?.flushCurrentTick()
        }
        state.withLock { s in
            if let sample {
                s.currentTickRows.append(sample)
            }
            s.pendingFlushTask?.cancel()
            s.pendingFlushTask = flushTask
        }
    }

    private func flushCurrentTick() {
        let payload: ([RawNettopSample], TimeInterval, Bool)? = state.withLock { s in
            guard !s.isCancelled else { return nil }
            s.pendingFlushTask?.cancel()
            s.pendingFlushTask = nil

            guard s.tickIndex >= 1, !s.currentTickRows.isEmpty else {
                s.currentTickRows.removeAll(keepingCapacity: true)
                return nil
            }

            let isBaseline = (s.tickIndex == 1)
            let now = Date()
            let elapsed: TimeInterval
            if isBaseline {
                s.lastTickFlushedAt = now
                elapsed = Double(intervalSeconds)
            } else {
                elapsed = max(0.5, now.timeIntervalSince(s.lastTickFlushedAt ?? now.addingTimeInterval(-Double(intervalSeconds))))
                s.lastTickFlushedAt = now
            }

            let batch = s.currentTickRows
            s.currentTickRows.removeAll(keepingCapacity: true)
            return (batch, elapsed, isBaseline)
        }

        if let (batch, elapsed, isBaseline) = payload {
            onTick(batch, elapsed, isBaseline)
        }
    }

    private static func parseLine(_ line: String) -> RawNettopSample? {
        // Format: "<process_name>.<pid>,<bytes_in>,<bytes_out>,"
        let parts = line.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count >= 3 else { return nil }

        let nameAndPID = parts[0]
        guard let dotIndex = nameAndPID.lastIndex(of: ".") else { return nil }
        let namePart = String(nameAndPID[..<dotIndex])
        let pidPart = nameAndPID[nameAndPID.index(after: dotIndex)...]
        guard let pid = Int32(pidPart) else { return nil }

        let bytesIn = UInt64(parts[1]) ?? 0
        let bytesOut = UInt64(parts[2]) ?? 0

        return RawNettopSample(
            pid: pid,
            fallbackName: namePart,
            deltaInBytes: bytesIn,
            deltaOutBytes: bytesOut
        )
    }
}

/// Manages a background `/usr/bin/nettop` process attached to a PTY so libc line-buffers stdout
/// and flushes every delta tick immediately (avoiding 4 KB pipe block-buffering stalls).
nonisolated private final class NettopProcessController: Sendable {
    private struct ControllerState {
        var process: Process?
        var masterHandle: FileHandle?
        var parser: NettopStreamParser?
        var isStopped = false
    }

    private let state = Mutex(ControllerState())

    func start(
        intervalSeconds: Int,
        onTick: @escaping @Sendable ([RawNettopSample], TimeInterval, Bool) -> Void,
        onError: @escaping @Sendable (String) -> Void
    ) {
        stop()

        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        guard openpty(&masterFD, &slaveFD, nil, nil, nil) == 0 else {
            onError("Could not initialize macOS network monitor PTY.")
            return
        }

        let slaveHandle = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: true)
        let readHandle = FileHandle(fileDescriptor: masterFD, closeOnDealloc: true)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        proc.arguments = [
            "-P",
            "-d",
            "-L", "0",
            "-s", "\(max(1, intervalSeconds))",
            "-J", "bytes_in,bytes_out",
            "-x",
            "-n",
            "-t", "external"
        ]
        proc.standardOutput = slaveHandle
        proc.standardError = FileHandle.nullDevice

        let queue = DispatchQueue(label: "com.inetwork.nettop-parser", qos: .utility)
        let streamParser = NettopStreamParser(
            queue: queue,
            intervalSeconds: intervalSeconds,
            onTick: onTick
        )

        state.withLock { s in
            s.isStopped = false
            s.process = proc
            s.masterHandle = readHandle
            s.parser = streamParser
        }

        do {
            try proc.run()
        } catch {
            streamParser.cancel()
            try? slaveHandle.close()
            try? readHandle.close()
            onError("Could not start macOS network monitor: \(error.localizedDescription)")
            return
        }

        // Close parent's copy of slave FD so EOF propagates cleanly when nettop exits
        try? slaveHandle.close()

        readHandle.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let self else { return }
            let stopped = self.state.withLock(\.isStopped)
            if stopped {
                handle.readabilityHandler = nil
                return
            }
            streamParser.append(data)
        }
    }

    func stop() {
        let resources = state.withLock { s -> (Process?, FileHandle?, NettopStreamParser?) in
            s.isStopped = true
            let result = (s.process, s.masterHandle, s.parser)
            s.process = nil
            s.masterHandle = nil
            s.parser = nil
            return result
        }

        resources.2?.cancel()
        resources.1?.readabilityHandler = nil
        if let proc = resources.0, proc.isRunning {
            proc.terminate()
        }
        try? resources.1?.close()
    }
}

@MainActor
final class AppIconCache {
    static let shared = AppIconCache()
    private var cache: [String: NSImage] = [:]

    func icon(forAppPath path: String) -> NSImage {
        if let existing = cache[path] {
            return existing
        }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = NSSize(width: 28, height: 28)
        cache[path] = image
        return image
    }
}

@Observable
@MainActor
final class DeviceUsageMonitor {
    private(set) var entries: [DeviceUsageEntry] = []
    private(set) var totalDownloadKBps: Double = 0
    private(set) var totalUploadKBps: Double = 0
    private(set) var isRunning: Bool = false
    private(set) var isWarmingUp: Bool = false
    private(set) var lastUpdatedAt: Date?
    private(set) var errorMessage: String?

    private let controller = NettopProcessController()
    private let resolver = ProcessGroupResolver()
    private var currentIntervalSeconds: Int = 1

    private struct GroupAccumulator {
        let id: String
        let name: String
        let kind: DeviceUsageKind
        let appPath: String?
        var lastDownloadKBps: Double = 0
        var lastUploadKBps: Double = 0
        var lastProcessCount: Int = 0
        var lastActiveAt: Date = .distantPast
    }

    private var groupsByID: [String: GroupAccumulator] = [:]
    private var terminateObserver: NSObjectProtocol?

    init() {
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stop()
            }
        }
    }

    func start(intervalSeconds: Int = 1) {
        let clamped = max(1, min(5, intervalSeconds))
        if isRunning && currentIntervalSeconds == clamped {
            return
        }
        currentIntervalSeconds = clamped
        isRunning = true
        isWarmingUp = entries.isEmpty
        errorMessage = nil

        let resolver = self.resolver
        controller.start(
            intervalSeconds: clamped,
            onTick: { [weak self] samples, elapsed, isBaseline in
                // Resolve PIDs off the main actor so libproc calls never block UI
                var tickByGroup: [String: (group: ResolvedProcessGroup, inBytes: UInt64, outBytes: UInt64, pids: Set<Int32>)] = [:]
                var activePIDs = Set<Int32>()
                activePIDs.reserveCapacity(samples.count)

                for sample in samples {
                    activePIDs.insert(sample.pid)
                    let group = resolver.resolve(pid: sample.pid, fallbackName: sample.fallbackName)
                    if var existing = tickByGroup[group.id] {
                        existing.inBytes &+= sample.deltaInBytes
                        existing.outBytes &+= sample.deltaOutBytes
                        existing.pids.insert(sample.pid)
                        tickByGroup[group.id] = existing
                    } else {
                        tickByGroup[group.id] = (group, sample.deltaInBytes, sample.deltaOutBytes, [sample.pid])
                    }
                }
                resolver.prune(keeping: activePIDs)

                let resolvedTick = tickByGroup.map { entry in
                    ResolvedTickGroup(
                        group: entry.value.group,
                        inBytes: entry.value.inBytes,
                        outBytes: entry.value.outBytes,
                        processCount: entry.value.pids.count
                    )
                }

                Task { @MainActor [weak self] in
                    self?.applyTick(resolvedTick, elapsed: elapsed, isBaseline: isBaseline)
                }
            },
            onError: { [weak self] message in
                Task { @MainActor [weak self] in
                    self?.errorMessage = message
                    self?.isWarmingUp = false
                    self?.isRunning = false
                }
            }
        )
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        isWarmingUp = false
        controller.stop()
    }

    private struct ResolvedTickGroup: Sendable {
        let group: ResolvedProcessGroup
        let inBytes: UInt64
        let outBytes: UInt64
        let processCount: Int
    }

    private func applyTick(_ tickGroups: [ResolvedTickGroup], elapsed: TimeInterval, isBaseline: Bool) {
        guard isRunning else { return }

        let now = Date()

        if isBaseline {
            // Tick #1 arrives in ~10ms with cumulative bytes since process start.
            // Immediately seed the list (at 0.0 KB/s) so the UI renders right away without waiting for tick #2.
            for item in tickGroups {
                guard item.inBytes > 0 || item.outBytes > 0 else { continue }
                if groupsByID[item.group.id] == nil {
                    groupsByID[item.group.id] = GroupAccumulator(
                        id: item.group.id,
                        name: item.group.name,
                        kind: item.group.kind,
                        appPath: item.group.appPath,
                        lastDownloadKBps: 0,
                        lastUploadKBps: 0,
                        lastProcessCount: item.processCount,
                        lastActiveAt: .distantPast
                    )
                }
            }
            isWarmingUp = false
            rebuildEntries()
            return
        }

        // Zero out live speeds for previously seen groups before applying the new delta tick
        for key in groupsByID.keys {
            groupsByID[key]?.lastDownloadKBps = 0
            groupsByID[key]?.lastUploadKBps = 0
        }

        var tickTotalIn: UInt64 = 0
        var tickTotalOut: UInt64 = 0

        for item in tickGroups {
            let hasTraffic = item.inBytes > 0 || item.outBytes > 0
            let alreadyTracked = groupsByID[item.group.id] != nil
            guard hasTraffic || alreadyTracked else { continue }

            tickTotalIn &+= item.inBytes
            tickTotalOut &+= item.outBytes

            let downKBps = Double(item.inBytes) / 1024.0 / elapsed
            let upKBps = Double(item.outBytes) / 1024.0 / elapsed

            if var existing = groupsByID[item.group.id] {
                existing.lastDownloadKBps = downKBps
                existing.lastUploadKBps = upKBps
                existing.lastProcessCount = item.processCount
                if hasTraffic {
                    existing.lastActiveAt = now
                }
                groupsByID[item.group.id] = existing
            } else {
                groupsByID[item.group.id] = GroupAccumulator(
                    id: item.group.id,
                    name: item.group.name,
                    kind: item.group.kind,
                    appPath: item.group.appPath,
                    lastDownloadKBps: downKBps,
                    lastUploadKBps: upKBps,
                    lastProcessCount: item.processCount,
                    lastActiveAt: now
                )
            }
        }

        totalDownloadKBps = Double(tickTotalIn) / 1024.0 / elapsed
        totalUploadKBps = Double(tickTotalOut) / 1024.0 / elapsed
        lastUpdatedAt = now
        isWarmingUp = false

        rebuildEntries()
    }

    private func rebuildEntries() {
        var nextEntries: [DeviceUsageEntry] = []
        var systemDown: Double = 0
        var systemUp: Double = 0
        var systemProcessCount = 0
        var systemLastActive: Date = .distantPast
        var daemonNames: [String] = []

        for acc in groupsByID.values {
            switch acc.kind {
            case .application:
                nextEntries.append(
                    DeviceUsageEntry(
                        id: acc.id,
                        name: acc.name,
                        kind: .application,
                        appPath: acc.appPath,
                        processCount: acc.lastProcessCount,
                        downloadKBps: acc.lastDownloadKBps,
                        uploadKBps: acc.lastUploadKBps,
                        lastActiveAt: acc.lastActiveAt,
                        searchableAliases: []
                    )
                )
            case .systemDaemon:
                systemDown += acc.lastDownloadKBps
                systemUp += acc.lastUploadKBps
                systemProcessCount += max(1, acc.lastProcessCount)
                if acc.lastActiveAt > systemLastActive {
                    systemLastActive = acc.lastActiveAt
                }
                daemonNames.append(acc.name)
            }
        }

        if !daemonNames.isEmpty {
            nextEntries.append(
                DeviceUsageEntry(
                    id: "system-and-background",
                    name: "System & Background",
                    kind: .systemDaemon,
                    appPath: nil,
                    processCount: systemProcessCount,
                    downloadKBps: systemDown,
                    uploadKBps: systemUp,
                    lastActiveAt: systemLastActive,
                    searchableAliases: daemonNames
                )
            )
        }

        entries = nextEntries
    }
}

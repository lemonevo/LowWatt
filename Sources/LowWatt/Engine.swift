import Foundation
import SwiftUI

struct TrackedProcess: Identifiable, Equatable {
    let id: Int32
    let name: String
    var cpuPercent: Double
    var core: CoreKind
}

enum EnginePhase: Equatable {
    case idle
    case starting
    case scanning
    case pausedOnAc
    case sleeping(Date) // Target wake-up timestamp — zero 1Hz background wakeups!
}

enum ActiveTab: Int {
    case processes = 0
    case settings = 1
    case logs = 2
}

/// Lightweight per-run cancellation & wakeup token replacing generation counters.
private final class RunToken {
    private let lock = NSLock()
    private var cancelled = false
    private let mainWake = DispatchSemaphore(value: 0)
    private let balanceWake = DispatchSemaphore(value: 0)

    var isCancelled: Bool {
        lock.lock()
        let v = cancelled
        lock.unlock()
        return v
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        mainWake.signal()
        balanceWake.signal()
    }

    /// Wake sleeping loops immediately (e.g. when power adapter is unplugged).
    func wakeAll() {
        mainWake.signal()
        balanceWake.signal()
    }

    /// Sleep for `seconds` (or indefinitely if `nil`) until timeout, wake, or cancel.
    func wait(seconds: Int?, isBalance: Bool) -> Bool {
        let sem = isBalance ? balanceWake : mainWake
        if let s = seconds {
            _ = sem.wait(timeout: .now() + .seconds(max(s, 1)))
        } else {
            sem.wait()
        }
        return isCancelled
    }
}

final class AppViewModel: ObservableObject {
    static let shared = AppViewModel()

    @Published var config: AppConfig {
        didSet {
            guard config != oldValue else { return }
            config.save()
            if isRunning && config.schedulingDiffers(from: oldValue) {
                restart()
            }
        }
    }
    @Published var isRunning: Bool = false
    @Published var phase: EnginePhase = .idle
    @Published var powerSource: PowerSource = MacOSBridge.currentPowerSource()
    @Published var trackedProcesses: [TrackedProcess] = []
    @Published var logs: [String] = []

    // UI state on ObservableObject (avoids Xcode-only @State macro plugin)
    @Published var searchText: String = ""
    @Published var runningProcessSuggestions: [String] = []
    @Published var activeTab: ActiveTab = .processes
    @Published var cpuThresholdText: String
    @Published var balanceThresholdText: String

    var onStatusChange: ((Bool, Int) -> Void)?

    var efficiencyCount: Int { trackedProcesses.filter { $0.core == .efficiency }.count }
    var performanceCount: Int { trackedProcesses.filter { $0.core == .performance }.count }

    private var activeToken: RunToken?
    private var powerMonitor: PowerMonitor?
    private let mainQueue = DispatchQueue(label: "com.lowwatt.main", qos: .background)
    private let balanceQueue = DispatchQueue(label: "com.lowwatt.balance", qos: .background)
    private let selfPID = ProcessInfo.processInfo.processIdentifier
    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private init() {
        let loaded = AppConfig.load()
        self.config = loaded
        self.cpuThresholdText = String(Int(loaded.cpuThreshold))
        self.balanceThresholdText = String(Int(loaded.balanceThreshold))

        // Kernel power-change callback: wakes sleeping loops instantly when unplugged
        self.powerMonitor = PowerMonitor { [weak self] in
            guard let self else { return }
            let latest = MacOSBridge.currentPowerSource()
            DispatchQueue.main.async {
                if self.powerSource != latest {
                    self.powerSource = latest
                    self.activeToken?.wakeAll()
                }
            }
        }
    }

    // MARK: - Popover Lifecycle Memory Control

    func onPopoverOpen() {
        powerSource = MacOSBridge.currentPowerSource()
        refreshProcessSuggestions()
    }

    func onPopoverClose() {
        // Release transient search cache while popover is hidden
        runningProcessSuggestions.removeAll(keepingCapacity: false)
    }

    // MARK: - Search & Rule Management

    func refreshProcessSuggestions() {
        let myPID = selfPID
        DispatchQueue.global(qos: .userInitiated).async {
            let procs = MacOSBridge.listProcesses()
            var unique = Set<String>()
            for p in procs where p.pid != myPID && p.user != "root" && p.user != "Apple" && !p.user.hasPrefix("_") {
                if !p.name.isEmpty, !p.name.hasPrefix("PID ") {
                    unique.insert(p.name)
                }
            }
            let sorted = unique.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            DispatchQueue.main.async {
                self.runningProcessSuggestions = sorted
            }
        }
    }

    var filteredSuggestions: [String] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return runningProcessSuggestions
            .filter { $0.localizedCaseInsensitiveContains(q) && !config.customPatterns.contains($0) }
            .prefix(6)
            .map { $0 }
    }

    func addKeyword(_ raw: String? = nil) {
        let candidate = (raw ?? searchText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return }
        if !config.customPatterns.contains(candidate) {
            config.customPatterns.append(candidate)
        }
        if raw == nil { searchText = "" }
    }

    func removeKeyword(_ kw: String) {
        config.customPatterns.removeAll { $0 == kw }
    }

    func clearKeywords() {
        config.customPatterns.removeAll()
    }

    func syncThresholds() {
        var updated = config
        if let v = Double(cpuThresholdText.trimmingCharacters(in: .whitespaces)) {
            updated.cpuThreshold = min(max(v, 0), 1000)
        }
        if let v = Double(balanceThresholdText.trimmingCharacters(in: .whitespaces)) {
            updated.balanceThreshold = min(max(v, 0), 1000)
        }
        if updated != config { config = updated }
    }

    // MARK: - Engine Control

    func toggle() {
        isRunning ? stop() : start()
    }

    func restart() {
        stop(restoreCores: false)
        start()
    }

    func start() {
        guard !isRunning else { return }
        syncThresholds()

        var snapshot = config
        if snapshot.enablePerformanceCore {
            snapshot.enableBalanceMode = false
            snapshot.enableDefaultRules = false
            if config != snapshot { config = snapshot }
        }

        let regexPattern = snapshot.effectiveRegex()
        var compiledRegex: NSRegularExpression?
        if !snapshot.useGlobalSearch {
            do {
                compiledRegex = try NSRegularExpression(pattern: regexPattern, options: [])
            } catch {
                appendLog("Invalid regex '\(regexPattern)': \(error.localizedDescription)")
                return
            }
        }

        let token = RunToken()
        activeToken = token
        isRunning = true
        phase = .starting
        trackedProcesses = []
        appendLog(config.isChinese ? "调度已启动" : "Scheduler started.")
        notifyMenuBar()

        _ = MacOSBridge.setProcessCore(pid: selfPID, core: .efficiency)

        mainQueue.async { [weak self] in
            self?.runMainLoop(config: snapshot, regex: compiledRegex, token: token)
        }

        if snapshot.enableBalanceMode && !snapshot.enablePerformanceCore {
            balanceQueue.async { [weak self] in
                self?.runBalanceLoop(config: snapshot, regex: compiledRegex, token: token)
            }
        }
    }

    func stop(restoreCores: Bool = true) {
        guard isRunning else { return }
        activeToken?.cancel()
        activeToken = nil

        let toRestore = trackedProcesses
        isRunning = false
        phase = .idle
        trackedProcesses = []
        notifyMenuBar()

        guard restoreCores else { return }
        appendLog(config.isChinese ? "调度已停止，正在恢复已调度进程至性能核…" : "Scheduler stopped. Restoring processes…")

        DispatchQueue.global(qos: .utility).async { [weak self] in
            var count = 0
            for p in toRestore {
                if case .success = MacOSBridge.setProcessCore(pid: p.id, core: .performance) {
                    count += 1
                    self?.appendLog("Restored '\(p.name)' (PID \(p.id)) to performance cores")
                }
            }
            self?.appendLog("Restore complete (\(count) processes).")
        }
    }

    // MARK: - Background Loops

    private func runMainLoop(config: AppConfig, regex: NSRegularExpression?, token: RunToken) {
        let targetCore: CoreKind = config.enablePerformanceCore ? .performance : .efficiency
        let coreLabel = targetCore == .efficiency ? "efficiency" : "performance"
        var assignedPIDs = Set<Int32>()
        var sleepSecs = 50

        while !token.isCancelled {
            let power = MacOSBridge.currentPowerSource()
            if config.detectPowerAdapter && power == .acPower {
                DispatchQueue.main.async {
                    self.powerSource = power
                    self.phase = .pausedOnAc
                }
                // Zero-CPU sleep on AC power until PowerMonitor signals unplug or user stops
                if token.wait(seconds: nil, isBalance: false) { break }
                continue
            }

            DispatchQueue.main.async {
                self.powerSource = power
                self.phase = .scanning
            }

            let allProcs = MacOSBridge.listProcesses()
            let livePIDs = Set(allProcs.map(\.pid))
            assignedPIDs.formIntersection(livePIDs)

            let cpuByPID = Dictionary(uniqueKeysWithValues: allProcs.map { ($0.pid, $0.cpuPercent) })
            var newlyAssigned: [TrackedProcess] = []
            var scanLogs: [String] = []

            for entry in allProcs {
                guard !token.isCancelled else { break }
                guard matchesTarget(entry: entry, config: config, regex: regex), !assignedPIDs.contains(entry.pid) else {
                    continue
                }

                sleepSecs = shortenCooldown(sleepSecs)

                switch MacOSBridge.setProcessCore(pid: entry.pid, core: targetCore) {
                case .success:
                    assignedPIDs.insert(entry.pid)
                    newlyAssigned.append(TrackedProcess(
                        id: entry.pid,
                        name: entry.name,
                        cpuPercent: entry.cpuPercent,
                        core: targetCore
                    ))
                    scanLogs.append("Assigned '\(entry.name)' (PID \(entry.pid)) to \(coreLabel) cores")
                case .failure(let err):
                    scanLogs.append("Skipped '\(entry.name)' (PID \(entry.pid)): \(err.localizedDescription)")
                }
            }

            if config.enableFocusCheck && !token.isCancelled,
               let frontPID = MacOSBridge.frontmostAppPID(),
               frontPID != selfPID, !assignedPIDs.contains(frontPID) {
                if case .success = MacOSBridge.setProcessCore(pid: frontPID, core: .efficiency) {
                    assignedPIDs.insert(frontPID)
                    let entry = allProcs.first(where: { $0.pid == frontPID })
                    newlyAssigned.append(TrackedProcess(
                        id: frontPID,
                        name: entry?.name ?? "PID \(frontPID)",
                        cpuPercent: entry?.cpuPercent ?? 0,
                        core: .efficiency
                    ))
                    scanLogs.append("Foreground PID \(frontPID) assigned to efficiency cores")
                }
            }

            sleepSecs = backoffCooldown(sleepSecs)
            let wakeDate = Date().addingTimeInterval(Double(sleepSecs))
            scanLogs.append("Next scan in \(sleepSecs)s")

            // Single batched main-thread UI update per scan cycle
            DispatchQueue.main.async {
                guard !token.isCancelled else { return }
                self.trackedProcesses.removeAll { !livePIDs.contains($0.id) }
                for idx in self.trackedProcesses.indices {
                    if let cpu = cpuByPID[self.trackedProcesses[idx].id] {
                        self.trackedProcesses[idx].cpuPercent = cpu
                    }
                }
                for proc in newlyAssigned {
                    if let idx = self.trackedProcesses.firstIndex(where: { $0.id == proc.id }) {
                        self.trackedProcesses[idx] = proc
                    } else {
                        self.trackedProcesses.append(proc)
                    }
                }
                if !newlyAssigned.isEmpty {
                    self.trackedProcesses.sort {
                        $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                    }
                }
                self.phase = .sleeping(wakeDate)
                self.appendLogsOnMain(scanLogs)
                self.notifyMenuBar()
            }

            // Single uninterrupted low-power wait for the full sleep duration
            if token.wait(seconds: sleepSecs, isBalance: false) { break }
        }
    }

    private func runBalanceLoop(config: AppConfig, regex: NSRegularExpression?, token: RunToken) {
        var promotedPIDs = Set<Int32>()

        while !token.isCancelled {
            if config.detectPowerAdapter && MacOSBridge.currentPowerSource() == .acPower {
                // Zero-CPU sleep on AC power until unplugged
                if token.wait(seconds: nil, isBalance: true) { break }
                continue
            }

            let allProcs = MacOSBridge.listProcesses()
            let livePIDs = Set(allProcs.map(\.pid))
            promotedPIDs.formIntersection(livePIDs)

            let count = Double(max(allProcs.count, 1))
            let totalCPU = allProcs.reduce(0.0) { $0 + $1.cpuPercent }
            let avgScaled = (totalCPU / count) * 100.0

            if avgScaled > config.cpuThreshold {
                var updates: [(Int32, CoreKind, Double)] = []
                var rebalanceLogs: [String] = []

                for entry in allProcs {
                    guard !token.isCancelled else { break }
                    guard matchesTarget(entry: entry, config: config, regex: regex) else { continue }

                    let liveCPU = entry.cpuPercent
                    if !promotedPIDs.contains(entry.pid), liveCPU > config.balanceThreshold {
                        if case .success = MacOSBridge.setProcessCore(pid: entry.pid, core: .performance) {
                            promotedPIDs.insert(entry.pid)
                            updates.append((entry.pid, .performance, liveCPU))
                            rebalanceLogs.append(String(format: "[REASSIGN] '%@' (PID %d) %.1f%% → performance", entry.name, entry.pid, liveCPU))
                        }
                    } else if promotedPIDs.contains(entry.pid), liveCPU < config.balanceThreshold {
                        if case .success = MacOSBridge.setProcessCore(pid: entry.pid, core: .efficiency) {
                            promotedPIDs.remove(entry.pid)
                            updates.append((entry.pid, .efficiency, liveCPU))
                            rebalanceLogs.append(String(format: "[REASSIGN] '%@' (PID %d) %.1f%% → efficiency", entry.name, entry.pid, liveCPU))
                        }
                    }
                }

                if !updates.isEmpty {
                    DispatchQueue.main.async {
                        guard !token.isCancelled else { return }
                        for (pid, core, cpu) in updates {
                            if let idx = self.trackedProcesses.firstIndex(where: { $0.id == pid }) {
                                self.trackedProcesses[idx].core = core
                                self.trackedProcesses[idx].cpuPercent = cpu
                            }
                        }
                        self.appendLogsOnMain(rebalanceLogs)
                    }
                }
            }

            // 3s balance interval: 3x fewer wakeups while staying responsive to CPU spikes
            if token.wait(seconds: 3, isBalance: true) { break }
        }
    }

    // MARK: - Helpers

    private func matchesTarget(entry: ProcessEntry, config: AppConfig, regex: NSRegularExpression?) -> Bool {
        if entry.pid == selfPID || entry.command.contains("GPU") { return false }
        if config.useGlobalSearch {
            return entry.user != "root" && entry.user != "Apple" && !entry.user.hasPrefix("_")
        }
        if entry.command.contains("server") { return false }
        guard let re = regex else { return false }
        return re.firstMatch(in: entry.command, range: NSRange(entry.command.startIndex..., in: entry.command)) != nil
    }

    private func shortenCooldown(_ current: Int) -> Int {
        var s = current
        if s > 200 { s -= 46 }
        if s > 90  { s -= 19 }
        if s > 15  { s -= 3 }
        return s
    }

    private func backoffCooldown(_ current: Int) -> Int {
        var s = current
        if s > 305 { s -= 17 }
        if s > 10  { s += 1 }
        if s > 90  { s += 1 }
        if s > 120 { s += 2 }
        if s > 180 { s += 3 }
        if s > 200 { s += 5 }
        if s < 15  { s += 25 }
        return max(s, 10)
    }

    private func appendLog(_ message: String) {
        DispatchQueue.main.async {
            self.appendLogsOnMain([message])
        }
    }

    private func appendLogsOnMain(_ messages: [String]) {
        guard !messages.isEmpty else { return }
        let ts = timeFormatter.string(from: Date())
        for msg in messages {
            logs.append("[\(ts)] \(msg)")
        }
        if logs.count > 120 {
            logs.removeFirst(logs.count - 120)
        }
    }

    private func notifyMenuBar() {
        onStatusChange?(isRunning, trackedProcesses.count)
    }
}

private extension AppConfig {
    func schedulingDiffers(from other: AppConfig) -> Bool {
        customPatterns != other.customPatterns ||
        enableDefaultRules != other.enableDefaultRules ||
        defaultPatterns != other.defaultPatterns ||
        useGlobalSearch != other.useGlobalSearch ||
        enableFocusCheck != other.enableFocusCheck ||
        enableBalanceMode != other.enableBalanceMode ||
        enablePerformanceCore != other.enablePerformanceCore ||
        detectPowerAdapter != other.detectPowerAdapter
    }
}

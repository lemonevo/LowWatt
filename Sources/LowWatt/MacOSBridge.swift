import AppKit
import Foundation
import IOKit.ps

enum CoreKind: String, Equatable {
    case efficiency
    case performance
}

enum PowerSource: Equatable {
    case battery
    case acPower
    case unknown
}

struct ProcessEntry {
    let pid: Int32
    let user: String
    let cpuPercent: Double
    let name: String
    let command: String
}

/// Kernel-driven macOS power-source change observer (zero polling, zero CPU when idle).
final class PowerMonitor {
    private var runLoopSource: CFRunLoopSource?
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ rawCtx in
            guard let rawCtx else { return }
            Unmanaged<PowerMonitor>.fromOpaque(rawCtx).takeUnretainedValue().onChange()
        }, ctx)?.takeRetainedValue() {
            self.runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    deinit {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }
}

enum MacOSBridge {
    /// Zero-fork in-process power detection via IOKit (replaces `pmset -g batt`).
    static func currentPowerSource() -> PowerSource {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeRetainedValue() as String? else {
            return .unknown
        }
        if type == kIOPSACPowerValue { return .acPower }
        if type == kIOPSBatteryPowerValue { return .battery }
        return .unknown
    }

    /// Snapshot all running processes (PID, user, CPU%, command) in a single `/bin/ps` call.
    static func listProcesses() -> [ProcessEntry] {
        guard let out = runCommand("/bin/ps", arguments: ["-axo", "pid=,user=,%cpu=,command="]) else {
            return []
        }

        var entries: [ProcessEntry] = []
        entries.reserveCapacity(256)

        for rawLine in out.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            let scanner = Scanner(string: line)
            scanner.charactersToBeSkipped = .whitespaces
            guard let pid = scanner.scanInt32(),
                  let user = scanner.scanUpToCharacters(from: .whitespaces),
                  let cpuStr = scanner.scanUpToCharacters(from: .whitespaces) else {
                continue
            }
            let command = String(line[scanner.currentIndex...]).trimmingCharacters(in: .whitespaces)

            entries.append(ProcessEntry(
                pid: pid,
                user: user,
                cpuPercent: Double(cpuStr) ?? 0.0,
                name: extractDisplayName(command: command, pid: pid),
                command: command
            ))
        }
        return entries
    }

    /// Assign PID to Apple Silicon efficiency (`-b`) or performance/default (`-B`) cores.
    @discardableResult
    static func setProcessCore(pid: Int32, core: CoreKind) -> Result<Void, Error> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/taskpolicy")
        process.arguments = [core == .efficiency ? "-b" : "-B", "-p", "\(pid)"]
        let errPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errPipe

        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                return .success(())
            }
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let msg = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return .failure(NSError(domain: "taskpolicy", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: msg.isEmpty ? "exit \(process.terminationStatus)" : msg
            ]))
        } catch {
            return .failure(error)
        }
    }

    /// Native frontmost app PID via NSWorkspace — no Automation / AppleScript permission needed.
    static func frontmostAppPID() -> Int32? {
        if Thread.isMainThread {
            return NSWorkspace.shared.frontmostApplication?.processIdentifier
        }
        var pid: Int32?
        DispatchQueue.main.sync {
            pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        }
        return pid
    }

    private static func runCommand(_ path: String, arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private static func extractDisplayName(command: String, pid: Int32) -> String {
        guard !command.isEmpty else { return "PID \(pid)" }
        if let range = command.range(of: ".app/Contents/MacOS/") {
            let after = command[range.upperBound...]
            let exe = after.split(separator: " ", maxSplits: 1).first.map(String.init) ?? String(after)
            if !exe.isEmpty { return exe }
        }
        let firstToken = command.split(separator: " ", maxSplits: 1).first.map(String.init) ?? command
        let base = (firstToken as NSString).lastPathComponent
        return base.isEmpty ? "PID \(pid)" : base
    }
}

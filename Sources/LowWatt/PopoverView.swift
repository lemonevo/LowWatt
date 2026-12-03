import AppKit
import SwiftUI

private extension CoreKind {
    var tintColor: Color { self == .efficiency ? .blue : .orange }

    func badgeLabel(zh: Bool) -> String {
        self == .efficiency ? (zh ? "能效核" : "E-Core") : (zh ? "性能核" : "P-Core")
    }
}

struct PopoverView: View {
    @ObservedObject var vm: AppViewModel

    private var zh: Bool { vm.config.isChinese }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider()
            searchAndRulesSection
            Divider()
            tabPicker
            tabContent
            Divider()
            footerActionBar
        }
        .frame(width: 420, height: 580)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .opacity(vm.isRunning ? 1.0 : 0.72)

            VStack(alignment: .leading, spacing: 2) {
                Text("LowWatt")
                    .font(.headline)
                HStack(spacing: 6) {
                    Circle()
                        .fill(vm.isRunning ? Color.green : Color.secondary.opacity(0.4))
                        .frame(width: 7, height: 7)
                    statusSubtitleView
                }
            }

            Spacer()

            powerBadge

            Button(zh ? "EN" : "中") {
                vm.config.language = zh ? .english : .chinese
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                vm.stop()
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help(zh ? "退出应用" : "Quit")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Countdown ticks ONLY while the popover is visible (zero wakeups when closed).
    @ViewBuilder
    private var statusSubtitleView: some View {
        if !vm.isRunning {
            Text(zh ? "空闲" : "Idle")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if case .sleeping(let wakeDate) = vm.phase {
            TimelineView(.periodic(from: .now, by: 1.0)) { ctx in
                let rem = max(0, Int(ceil(wakeDate.timeIntervalSince(ctx.date))))
                Text(zh ? "运行中 · 下次扫描 \(rem)s" : "Running · Next in \(rem)s")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        } else {
            let text: String = {
                switch vm.phase {
                case .starting:   return zh ? "启动中…" : "Starting…"
                case .scanning:   return zh ? "扫描进程中…" : "Scanning…"
                case .pausedOnAc: return zh ? "插电暂停" : "Paused (AC Power)"
                default:          return zh ? "空闲" : "Idle"
                }
            }()
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var powerBadge: some View {
        let (icon, text, color): (String, String, Color) = {
            switch vm.powerSource {
            case .battery: return ("battery.75", zh ? "电池" : "Battery", .blue)
            case .acPower: return ("powerplug.fill", zh ? "电源" : "AC", .orange)
            case .unknown: return ("questionmark.circle", zh ? "未知" : "N/A", .secondary)
            }
        }()

        return Label(text, systemImage: icon)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }

    // MARK: - Live Search & Custom Rules

    private var searchAndRulesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(
                        zh ? "搜索运行中进程或输入关键字回车添加…" : "Search running apps or type keyword…",
                        text: $vm.searchText
                    )
                    .textFieldStyle(.plain)
                    .onSubmit { vm.addKeyword() }

                    if !vm.searchText.isEmpty {
                        Button { vm.searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                )

                Button(zh ? "添加" : "Add") { vm.addKeyword() }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if !vm.filteredSuggestions.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(zh ? "点击添加当前运行中的进程：" : "Click to add running process:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(vm.filteredSuggestions, id: \.self) { procName in
                                Button {
                                    vm.addKeyword(procName)
                                    vm.searchText = ""
                                } label: {
                                    Label(procName, systemImage: "plus.circle.fill")
                                        .font(.caption)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }

            if vm.config.customPatterns.isEmpty {
                Text(zh
                     ? "当前使用默认规则：\(vm.config.defaultPatterns)"
                     : "Using default rules: \(vm.config.defaultPatterns)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(vm.config.customPatterns, id: \.self) { kw in
                                HStack(spacing: 4) {
                                    Text(kw).font(.caption)
                                    Button { vm.removeKeyword(kw) } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8, weight: .bold))
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                            }
                        }
                    }

                    if vm.config.customPatterns.count > 1 {
                        Button(zh ? "清空" : "Clear") { vm.clearKeywords() }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))
    }

    // MARK: - Segmented Tabs

    private var tabPicker: some View {
        Picker("", selection: $vm.activeTab) {
            Text(zh ? "进程 (\(vm.trackedProcesses.count))" : "Processes (\(vm.trackedProcesses.count))")
                .tag(ActiveTab.processes)
            Text(zh ? "设置" : "Settings")
                .tag(ActiveTab.settings)
            Text(zh ? "日志" : "Logs")
                .tag(ActiveTab.logs)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch vm.activeTab {
        case .processes: processesTab
        case .settings:  settingsTab
        case .logs:      logsTab
        }
    }

    // MARK: - Tab 1: Tracked Processes

    private var processesTab: some View {
        Group {
            if vm.trackedProcesses.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: vm.isRunning ? "hourglass" : "cpu")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text(vm.isRunning
                         ? (zh ? "正在等待匹配进程…" : "Waiting for matching processes…")
                         : (zh ? "点击下方按钮开始调度进程" : "Click Run below to start scheduling"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        HStack(spacing: 5) {
                            Circle().fill(Color.blue).frame(width: 6, height: 6)
                            Text(zh ? "能效核 \(vm.efficiencyCount)" : "E-Core \(vm.efficiencyCount)")
                        }
                        HStack(spacing: 5) {
                            Circle().fill(Color.orange).frame(width: 6, height: 6)
                            Text(zh ? "性能核 \(vm.performanceCount)" : "P-Core \(vm.performanceCount)")
                        }
                        Spacer()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)

                    Divider()

                    List(vm.trackedProcesses) { proc in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(proc.core.tintColor)
                                .frame(width: 8, height: 8)
                            Text(proc.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text("PID \(proc.id)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Text(String(format: "%.1f%%", proc.cpuPercent))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                            Text(proc.core.badgeLabel(zh: zh))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(proc.core.tintColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(proc.core.tintColor.opacity(0.14), in: Capsule())
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Tab 2: Settings

    private var settingsTab: some View {
        Form {
            Section(zh ? "调度模式" : "Scheduling Options") {
                Toggle(zh ? "电源适配器检测（仅电池生效）" : "Detect Power Adapter (battery only)",
                       isOn: $vm.config.detectPowerAdapter)
                Toggle(zh ? "启用均衡模式（高负载自动升大核）" : "Enable Balanced Mode",
                       isOn: $vm.config.enableBalanceMode)
                    .disabled(vm.config.enablePerformanceCore)
                Toggle(zh ? "启用默认规则 (\(vm.config.defaultPatterns))" : "Enable Default Rules",
                       isOn: $vm.config.enableDefaultRules)
                Toggle(zh ? "启用前台检测（原生无弹窗权限）" : "Enable Foreground Detection",
                       isOn: $vm.config.enableFocusCheck)
                Toggle(zh ? "全量模式：调度全部用户进程" : "All-User-Processes Mode",
                       isOn: $vm.config.useGlobalSearch)
                Toggle(zh ? "启用自定义大核模式" : "Reverse Performance Core Mode",
                       isOn: $vm.config.enablePerformanceCore)
            }

            Section(zh ? "均衡模式阈值" : "Balance Thresholds") {
                thresholdRow(
                    title: zh ? "单进程升核阈值 (%)" : "Promote Threshold (%)",
                    text: $vm.balanceThresholdText
                )
                thresholdRow(
                    title: zh ? "系统 CPU 触发阈值 (%)" : "System CPU Trigger (%)",
                    text: $vm.cpuThresholdText
                )
            }
            .disabled(!vm.config.enableBalanceMode || vm.config.enablePerformanceCore)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func thresholdRow(title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 68)
                .multilineTextAlignment(.trailing)
                .onChange(of: text.wrappedValue) { _, _ in vm.syncThresholds() }
        }
    }

    // MARK: - Tab 3: Logs

    private var logsTab: some View {
        VStack(spacing: 0) {
            HStack {
                Text(zh ? "最近运行日志" : "Recent Logs")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(zh ? "清空" : "Clear") { vm.logs.removeAll() }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(vm.logs.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .id(idx)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                }
                .background(Color(nsColor: .textBackgroundColor))
                .onChange(of: vm.logs.count) { _, newCount in
                    if newCount > 0 { proxy.scrollTo(newCount - 1, anchor: .bottom) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Footer

    private var footerActionBar: some View {
        Button { vm.toggle() } label: {
            Label(
                vm.isRunning ? (zh ? "停止调度" : "Stop Scheduler") : (zh ? "运行调度" : "Run Scheduler"),
                systemImage: vm.isRunning ? "stop.fill" : "play.fill"
            )
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(vm.isRunning ? .red : .accentColor)
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

import AppKit
import SwiftUI

final class MenuBarAppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private let vm = AppViewModel.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "LowWatt")
            button.action = #selector(handleStatusClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover = NSPopover()
        popover.contentSize = NSSize(width: 420, height: 580)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        vm.onStatusChange = { [weak self] running, count in
            self?.statusItem.button?.title = (running && count > 0) ? " \(count)" : ""
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.showPopover()
        }
    }

    @objc private func handleStatusClick(_ sender: AnyObject?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showQuickContextMenu()
            return
        }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        // Lazily create SwiftUI hosting view only while popover is open (saves RAM when hidden)
        if popover.contentViewController == nil {
            popover.contentViewController = NSHostingController(rootView: PopoverView(vm: vm))
        }
        vm.onPopoverOpen()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate()
    }

    func popoverDidClose(_ notification: Notification) {
        // Release SwiftUI view hierarchy & transient caches immediately when popover closes
        popover.contentViewController = nil
        vm.onPopoverClose()
    }

    private func showQuickContextMenu() {
        let zh = vm.config.isChinese
        let menu = NSMenu()
        let toggleTitle = vm.isRunning
            ? (zh ? "停止调度" : "Stop Scheduler")
            : (zh ? "运行调度" : "Run Scheduler")
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(toggleFromMenu), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: zh ? "退出 LowWatt" : "Quit LowWatt", action: #selector(quitFromMenu), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func toggleFromMenu() { vm.toggle() }

    @objc private func quitFromMenu() {
        vm.stop()
        NSApplication.shared.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        vm.stop()
    }
}

let app = NSApplication.shared
let delegate = MenuBarAppDelegate()
app.delegate = delegate
app.run()

import AppKit
import SwiftUI
import Observation

enum StatusMenuItem: String, CaseIterable {
    case about = "About"
    case settings = "Settings"
    case quit = "Quit"
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var menuWindowController: MenuWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupPopover()
        Logger.shared.log("=== Authenticator Started ===", level: .info)
        // Read (and if needed migrate) the vault at launch. On failure the accounts list shows a
        // persistent "could not be read" banner with a retry button; nothing is written or deleted.
        let store = AccountStore.shared
        if let error = store.loadError {
            Logger.shared.log("Launch check: vault unavailable: \(error)", level: .error)
        } else {
            Logger.shared.log("Launch check: \(store.accounts.count) accounts", level: .info)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        SecretsStore.shared.clearCache()
        Logger.shared.log("App terminated, cache cleared", level: .debug)
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem?.button {
            if let image = NSImage(systemSymbolName: "key.fill", accessibilityDescription: "Authenticator") {
                image.isTemplate = true
                button.image = image
            }

            button.target = self
            button.action = #selector(handleClick(_:))

            button.sendAction(on: [NSEvent.EventTypeMask.leftMouseUp, NSEvent.EventTypeMask.rightMouseUp])
        }
    }

    private func setupPopover() {
        popover = NSPopover()
        popover?.contentSize = NSSize(width: 360, height: 480)
        popover?.behavior = .transient
        popover?.contentViewController = NSHostingController(rootView: AccountsPopoverView())
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }

        if event.type == .rightMouseUp {
            showRightClickMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let button = statusItem?.button, let popover = popover else { return }

        if popover.isShown {
            // Stamp last-activity on close so the inactivity timeout is measured from here.
            LockManager.shared.updateActivity()
            popover.performClose(nil)
        } else {
            // Event-driven auto-lock: check on open whether the inactivity timeout elapsed
            // (no background timer, so nothing drains battery while closed).
            LockManager.shared.checkAndLock()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // Privacy shield: the popover shows live codes; exclude its window from
            // screen capture so codes are not exposed in screenshots or shared screens.
            popover.contentViewController?.view.window?.sharingType = .none
        }
    }

    private func showRightClickMenu() {
        popover?.performClose(nil)

        let menu = NSMenu()
        for item in StatusMenuItem.allCases {
            let menuItem = NSMenuItem(title: item.rawValue, action: #selector(menuItemSelected(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = item
            menu.addItem(menuItem)
        }

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func menuItemSelected(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? StatusMenuItem {
            if item == .quit {
                NSApp.terminate(nil)
            } else {
                if menuWindowController == nil {
                    menuWindowController = MenuWindowController()
                }
                menuWindowController?.showWindow(with: item)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
}
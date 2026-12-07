// ZJLabel: print from any Mac app to a Zjiang ZJ-5820 label printer over Bluetooth.
//
// How a print reaches the printer:
//   any app ⌘P → macOS printer queue "ZJ-5820 Label" (PDF) → socket://127.0.0.1:9158
//   → ZJLabel (Bridge.swift): render, convert to TSPL, spool, send over Bluetooth, confirm.
//
// ZJLabel starts at login as a login item and runs in the background with no window or icon.
// Opening it from Applications shows its window (setup, alignment, defaults).
//
// Command line:
//   ZJLabel --render job.pdf out.png [ZJDarkness=12 ZJImage=Text …]   preview exactly what would print

import AppKit
import SwiftUI
import ServiceManagement
import Combine

let args = CommandLine.arguments
if args.count >= 4, args[1] == "--render" {
    guard let d = FileManager.default.contents(atPath: args[2]), let l = labelsFromStream(d).first else {
        print("cannot read a PDF from \(args[2])"); exit(1)
    }
    var kv: [String: String] = [:]
    for a in args.dropFirst(4) { let p = a.split(separator: "=", maxSplits: 1); if p.count == 2 { kv[String(p[0])] = String(p[1]) } }
    var o = Options(); o.apply(kv)
    try? previewPNG(l, o)?.write(to: URL(fileURLWithPath: args[3]))
    print(String(format: "label %.1f x %.1f mm (%dx%d dots) → %@", l.wmm, l.hmm, l.w, l.h, args[3]))
    exit(0)
}

/// Starting at login (a normal login item; see System Settings → General → Login Items).
enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }
    static func enable() -> String? {
        do { try SMAppService.mainApp.register(); return nil } catch { return error.localizedDescription }
    }
    static func disable() { try? SMAppService.mainApp.unregister() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let bridge = Bridge()
    var settingsWindow: NSWindow?
    lazy var settings = SettingsModel(bridge: bridge)
    private var paneWatch: AnyCancellable?
    private var launchedAtLogin = false

    func applicationWillFinishLaunching(_ n: Notification) {
        // A login-item launch carries keyAELaunchedAsLogInItem in its open-application event.
        let ev = NSAppleEventManager.shared().currentAppleEvent
        launchedAtLogin = ev?.eventID == AEEventID(kAEOpenApplication)
            && ev?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        log("ZJLabel \(appVersion) started\(launchedAtLogin ? " at login" : ""); Bluetooth permission: \(bluetoothPermission)")
        requestBluetoothPermission()
        bridge.onChange = { [weak self] in self?.settings.objectWillChange.send() }
        bridge.start()
        let ready = Config.printerAddress != nil && CUPS.queueInstalled && LoginItem.enabled
        if !launchedAtLogin || !ready { openSettings() }
    }

    // Opening the app while it runs in the background shows its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings(); return false
    }

    func openSettings() {
        settings.refresh()
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 580),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            // Native split view: on macOS 26 its sidebar is the floating Liquid Glass sidebar.
            let split = NSSplitViewController()
            let side = NSHostingController(rootView: SidebarView(m: settings))
            side.sizingOptions = []
            let sidebar = NSSplitViewItem(sidebarWithViewController: side)
            sidebar.minimumThickness = 200; sidebar.maximumThickness = 260; sidebar.canCollapse = false
            let page = NSHostingController(rootView: DetailView(m: settings))
            page.sizingOptions = []
            if #available(macOS 14.0, *) { page.sceneBridgingOptions = [.toolbars, .title] }   // page buttons → window toolbar
            let detail = NSSplitViewItem(viewController: page)
            detail.minimumThickness = 460
            split.addSplitViewItem(sidebar); split.addSplitViewItem(detail)
            w.contentViewController = split
            w.toolbar = NSToolbar(identifier: "main")
            w.toolbarStyle = .unified
            w.title = settings.pane.rawValue
            w.setContentSize(NSSize(width: 760, height: 580))
            w.minSize = NSSize(width: 680, height: 460)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            if #unavailable(macOS 14.0) {                        // newer systems take the title from the page
                paneWatch = settings.$pane.sink { [weak w] p in w?.title = p.rawValue }
            }
            settingsWindow = w
        }
        NSApp.setActivationPolicy(.regular)          // Dock icon only while the window is open
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // Closing the window keeps ZJLabel running in the background so printing keeps working.
    func windowWillClose(_ n: Notification) { NSApp.setActivationPolicy(.accessory) }
    func windowDidBecomeKey(_ n: Notification) { settings.refresh() }     // pick up changes made elsewhere

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

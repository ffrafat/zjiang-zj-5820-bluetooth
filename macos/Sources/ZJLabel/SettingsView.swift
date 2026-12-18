import SwiftUI
import ServiceManagement

struct PageSize: Hashable { let key: String; let name: String; let wmm: Double; let hmm: Double }

// MARK: - Model

final class SettingsModel: ObservableObject {
    let bridge: Bridge
    @Published var devices: [PairedDevice] = []
    @Published var selected: String? { didSet { choose() } }
    @Published var queueInstalled = false
    @Published var permission = bluetoothPermission
    @Published var message = ""
    @Published var alignX = Config.alignX { didSet { Config.alignX = alignX } }
    @Published var alignY = Config.alignY { didSet { Config.alignY = alignY } }
    @Published var sizes: [PageSize] = []
    @Published var pageSize = "w144h72"
    @Published var darkness = 10
    @Published var speed = 2
    @Published var media = "Gap"
    @Published var image = "Auto"
    @Published var pane: Pane = .printer
    @Published var startsAtLogin = LoginItem.enabled
    @Published var needsApproval = LoginItem.needsApproval
    private var loading = true

    init(bridge: Bridge) {
        self.bridge = bridge
        selected = Config.printerAddress
        refresh()
        loading = false
    }

    func refresh() {
        let wasLoading = loading
        loading = true
        defer { loading = wasLoading }
        permission = bluetoothPermission
        devices = pairedDevices().filter(\.looksLikePrinter)      // keyboards, headsets etc. are left out
        if let s = selected, !devices.contains(where: { $0.address == s }) {
            devices.append(PairedDevice(address: s, name: Config.printerName ?? s, looksLikePrinter: true))
        }
        if selected == nil, let first = devices.first(where: \.looksLikePrinter) { selected = first.address }
        queueInstalled = CUPS.queueInstalled
        sizes = CUPS.pageSizes()
        let d = CUPS.queueDefaults()
        pageSize = d["PageSize"] ?? "w144h72"
        darkness = Int(d["ZJDarkness"] ?? "") ?? 10
        speed = Int(d["ZJSpeed"] ?? "") ?? 2
        media = d["ZJMediaType"] ?? "Gap"
        image = d["ZJImage"] ?? "Auto"
        startsAtLogin = LoginItem.enabled
        needsApproval = LoginItem.needsApproval
    }

    var hasPrinter: Bool { selected != nil }
    var bluetoothOK: Bool { permission == "allowed" }
    var ready: Bool { hasPrinter && bluetoothOK && queueInstalled && startsAtLogin }
    var printerName: String { devices.first { $0.address == selected }?.name ?? Config.printerName ?? "No printer chosen" }

    private func choose() {
        guard let s = selected else { return }
        Config.printerAddress = s
        Config.printerName = devices.first { $0.address == s }?.name
        if !loading { log("printer set to \(Config.printerName ?? s) (\(s))") }
    }

    /// Start at login (to receive print jobs in the background) and add the macOS printer queue.
    func setUp() {
        if let err = LoginItem.enable() { message = "Couldn't turn on start at login: \(err)"; refresh(); return }
        if let err = CUPS.installQueue() { message = "Couldn't add the printer: \(err)"; refresh(); return }
        refresh()
        message = needsApproval
            ? "Almost done: allow ZJLabel in System Settings → General → Login Items."
            : "All set. Choose “\(Printer.queueDescription)” when you press ⌘P. You can close this window."
    }

    func setStartsAtLogin(_ on: Bool) {
        if on { if let err = LoginItem.enable() { message = "Couldn't turn on Open at Login: \(err)" } }
        else { LoginItem.disable() }
        refresh()
    }

    func remove() {
        let err = CUPS.removeQueue()
        LoginItem.disable()
        message = err.map { "Couldn't remove the printer: \($0)" } ?? "Removed. Quit ZJLabel, then you can delete the app."
        refresh()
    }

    var currentSize: PageSize { sizes.first { $0.key == pageSize } ?? PageSize(key: "w144h72", name: "2 x 1 in", wmm: 50.8, hmm: 25.4) }

    private func defaultOptions() -> Options { var o = Options(); o.apply(CUPS.queueDefaults()); return o }

    func printTest() {
        let s = currentSize
        bridge.enqueue([testLabel(widthMM: s.wmm, heightMM: s.hmm)], defaultOptions(), name: "test label")
    }

    func findLabelStart() {
        let s = currentSize
        bridge.alignToLabelStart(defaultOptions(), widthMM: s.wmm, heightMM: s.hmm)
    }

    func printAlignment() {
        let s = currentSize
        var o = defaultOptions(); o.offXmm = 0; o.offYmm = 0
        bridge.enqueue([alignmentLabel(widthMM: s.wmm, heightMM: s.hmm)], o, name: "alignment label")
    }

    func applyDefaults() {
        guard !loading, queueInstalled else { return }
        let kv = ["PageSize": pageSize, "ZJDarkness": String(darkness), "ZJSpeed": String(speed),
                  "ZJMediaType": media, "ZJImage": image]
        CUPS.setDefaults(kv)
        log("defaults set: " + kv.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
    }
}

// MARK: - Window

enum Pane: String, CaseIterable, Identifiable {
    case printer = "Printer", alignment = "Alignment", defaults = "Print Defaults", about = "About"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .printer: return "printer"
        case .alignment: return "viewfinder"
        case .defaults: return "slider.horizontal.3"
        case .about: return "info.circle"
        }
    }
}

/// Sidebar of the window. AppDelegate puts it in an NSSplitViewController sidebar item, which
/// macOS 26 draws as the floating Liquid Glass sidebar (like Shortcuts and System Settings).
struct SidebarView: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        List(selection: Binding(get: { Optional(m.pane) }, set: { if let p = $0 { m.pane = p } })) {
            Section("Printer") { row(.printer); row(.alignment); row(.defaults) }
            Section("ZJLabel") { row(.about) }
        }
        .listStyle(.sidebar)
    }
    private func row(_ p: Pane) -> some View { SwiftUI.Label(p.rawValue, systemImage: p.symbol).tag(p) }
}

/// The selected page: a grouped form, like System Settings. Its toolbar buttons go in the window toolbar.
struct DetailView: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        Group {
            switch m.pane {
            case .printer: PrinterPage(m: m)
            case .alignment: AlignmentPage(m: m)
            case .defaults: DefaultsPage(m: m)
            case .about: AboutPage(m: m)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(m.pane.rawValue)
        .toolbar {
            // One button on every page keeps the toolbar (and the large title) the same height throughout.
            ToolbarItem {
                if m.pane == .alignment {
                    Button { m.printAlignment() } label: { SwiftUI.Label("Print Alignment Label", systemImage: "printer") }
                        .help("Print the alignment label")
                        .disabled(!m.hasPrinter || !m.bluetoothOK)
                } else {
                    Button { m.printTest() } label: { SwiftUI.Label("Print Test Label", systemImage: "printer") }
                        .help("Print a test label")
                        .disabled(!m.hasPrinter || !m.bluetoothOK)
                }
            }
        }
    }
}

private func openURL(_ url: String) { NSWorkspace.shared.open(URL(string: url)!) }

/// A green check or a grey dash at the end of a setup row.
private struct Check: View {
    let ok: Bool
    var body: some View {
        Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .foregroundStyle(ok ? Color.green : Color.orange)
            .imageScale(.large)
    }
}

// MARK: - Printer

private struct PrinterPage: View {
    @ObservedObject var m: SettingsModel

    private var status: (String, Color) {
        switch m.bridge.state {
        case .printing: return ("Printing…", .blue)
        case .waiting(let n): return ("\(n) label\(n == 1 ? "" : "s") waiting for the printer", .orange)
        case .idle: return m.ready ? ("Ready", .green) : ("Setup needed", .orange)
        }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(Printer.queueDescription).font(.title3.weight(.semibold))
                        HStack(spacing: 6) {
                            Circle().fill(status.1).frame(width: 8, height: 8)
                            Text(status.0).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if case .waiting = m.bridge.state {
                        Button("Cancel Waiting") { m.bridge.cancelWaiting() }
                    }
                }
                .padding(.vertical, 4)
                LabeledContent("Last activity", value: m.bridge.lastEvent)
            }

            Section {
                if m.devices.isEmpty {
                    LabeledContent("Bluetooth printer") {
                        HStack(spacing: 8) {
                            Button("Bluetooth Settings…") { openURL("x-apple.systempreferences:com.apple.BluetoothSettings") }
                            Check(ok: false)
                        }
                    }
                } else if m.devices.count == 1 {
                    // One paired printer: nothing to choose, just show it.
                    LabeledContent("Bluetooth printer") {
                        HStack(spacing: 8) {
                            Text(m.printerName)
                            Check(ok: true)
                        }
                    }
                } else {
                    Picker("Bluetooth printer", selection: $m.selected) {
                        ForEach(m.devices) { Text($0.name).tag(Optional($0.address)) }
                    }
                }
                LabeledContent("Bluetooth access") {
                    HStack(spacing: 8) {
                        if m.permission == "denied" {
                            Button("Open Privacy Settings…") {
                                openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")
                            }
                        } else {
                            Text(m.bluetoothOK ? "Allowed" : "Not allowed yet")
                        }
                        Check(ok: m.bluetoothOK)
                    }
                }
                LabeledContent("In print dialogs") {
                    HStack(spacing: 8) {
                        Text(m.queueInstalled ? "Added" : "Not added")
                        Check(ok: m.queueInstalled)
                    }
                }
                LabeledContent("After changing the roll") {
                    Button("Find Label Start") { m.findLabelStart() }
                        .disabled(!m.hasPrinter || !m.bluetoothOK)
                        .help("Feeds paper to the start of the next label. Prints nothing.")
                }
                Toggle("Open at login", isOn: Binding(get: { m.startsAtLogin }, set: { m.setStartsAtLogin($0) }))
                if m.needsApproval {
                    LabeledContent("Login item needs approval") {
                        Button("Login Items Settings…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
            } header: {
                Text("Setup")
            } footer: {
                Text(m.message.isEmpty
                     ? "ZJLabel runs in the background with no window or icon and must be running for labels to print."
                     : m.message)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                HStack {
                    if m.queueInstalled || m.startsAtLogin {
                        Button("Remove Printer…", role: .destructive) { m.remove() }
                    }
                    Spacer()
                    Button("Refresh") { m.refresh() }
                    Button(m.ready ? "Set Up Again" : "Set Up Printing") { m.setUp() }
                        .modifier(Prominent(on: !m.ready))
                        .disabled(!m.hasPrinter)
                }
            }
        }
    }
}

private struct Prominent: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.buttonStyle(.borderedProminent) } else { content }
    }
}

// MARK: - Alignment

private struct AlignmentPage: View {
    @ObservedObject var m: SettingsModel

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    LabelPreview(size: m.currentSize, dx: m.alignX, dy: m.alignY, scale: 5)
                    Text(m.currentSize.name).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }

            Section {
                OffsetRow(title: "Horizontal", value: $m.alignX)
                OffsetRow(title: "Vertical", value: $m.alignY)
            } header: {
                Text("Offset")
            } footer: {
                HStack(alignment: .top) {
                    Text("Print the alignment label. If the frame isn't centred on the sticker, move it and print again. Positive values move the print right and down. The offset applies to every print.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset") { m.alignX = 0; m.alignY = 0 }
                        .disabled(m.alignX == 0 && m.alignY == 0)
                }
            }
        }
    }
}

// MARK: - Print defaults

private struct DefaultsPage: View {
    @ObservedObject var m: SettingsModel

    var body: some View {
        Form {
            Section("Paper") {
                Picker("Label size", selection: $m.pageSize) {
                    ForEach(m.sizes, id: \.key) { Text($0.name).tag($0.key) }
                }
                .onChange(of: m.pageSize) { _ in m.applyDefaults() }
                Picker("Paper type", selection: $m.media) {
                    Text("Labels with gaps").tag("Gap")
                    Text("Labels with black marks").tag("BlackMark")
                    Text("Continuous roll").tag("Continuous")
                }
                .onChange(of: m.media) { _ in m.applyDefaults() }
            }

            Section {
                LabeledContent("Darkness") {
                    HStack(spacing: 8) {
                        Slider(value: Binding(get: { Double(m.darkness) }, set: { m.darkness = Int($0.rounded()) }),
                               in: 1...15, step: 1) { editing in if !editing { m.applyDefaults() } }
                            .frame(maxWidth: 220)
                        Text("\(m.darkness)").monospacedDigit().foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
                    }
                }
                Picker("Speed", selection: $m.speed) {
                    ForEach(1...6, id: \.self) { v in Text(v == 1 ? "1 (slowest, sharpest)" : v == 6 ? "6 (fastest)" : "\(v)").tag(v) }
                }
                .onChange(of: m.speed) { _ in m.applyDefaults() }
                Picker("Images", selection: $m.image) {
                    Text("Auto").tag("Auto")
                    Text("Text and line art").tag("Text")
                    Text("Photo").tag("Photo")
                }
                .onChange(of: m.image) { _ in m.applyDefaults() }
            } header: {
                Text("Quality")
            } footer: {
                Text(m.queueInstalled
                     ? "Used for every print unless you change them in the print dialog under Printer Features, which also has white on black, mirror and one-off position tweaks."
                     : "Set up printing on the Printer page first.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .disabled(!m.queueInstalled)
    }
}

// MARK: - About

private struct AboutPage: View {
    @ObservedObject var m: SettingsModel

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                    Text("ZJLabel").font(.title.weight(.semibold))
                    Text("Version \(appVersion)").foregroundStyle(.secondary)
                    Text("Print from any Mac app to a Zjiang ZJ-5820 label printer over Bluetooth.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }

            Section {
                LabeledContent("Log file") { Button("Show Log") { NSWorkspace.shared.open(logURL) } }
                LabeledContent("Source code") { Button("Open on GitHub") { openURL(Project.url) } }
                LabeledContent("Background app") { Button("Quit ZJLabel") { NSApp.terminate(nil) } }
            } footer: {
                Text("You can close this window: ZJLabel keeps running with no window or icon and opens by itself at login. If you quit it, labels wait in the print queue until it runs again.\n\nOpen source, MIT license. Not affiliated with or endorsed by Zjiang.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Pieces

/// Title on the left; the offset and a stepper (0.25 mm steps) on the right.
private struct OffsetRow: View {
    let title: String
    @Binding var value: Double
    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(String(format: "%+.2f mm", value)).monospacedDigit()
                Stepper(title, value: $value, in: -5...5, step: 0.25).labelsHidden()
            }
        }
    }
}

/// The label as it will print: the alignment frame (5 mm sides, 3 mm top/bottom) moved by the offset.
private struct LabelPreview: View {
    let size: PageSize
    let dx: Double, dy: Double
    var scale: Double = 3.6
    var body: some View {
        let s = min(scale, 330 / size.wmm, 200 / size.hmm)        // points per mm
        let w = size.wmm * s, h = size.hmm * s
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(.white)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
            RoundedRectangle(cornerRadius: 2)
                .stroke(Color.black, lineWidth: 1.2)
                .frame(width: max(0, w - 10 * s), height: max(0, h - 6 * s))
                .offset(x: (5 + dx) * s, y: (3 + dy) * s)
            Text("ALIGNMENT").font(.system(size: 2.6 * s, weight: .bold)).foregroundStyle(.black)
                .frame(width: w, height: h).offset(x: dx * s, y: dy * s)
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .animation(.snappy, value: dx)
        .animation(.snappy, value: dy)
        .accessibilityLabel("Label preview")
    }
}

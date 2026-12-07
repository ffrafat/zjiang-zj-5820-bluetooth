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
        devices = pairedDevices()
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

// MARK: - Liquid Glass helpers (macOS 26+, with material fallbacks for older systems)

private struct GlassCard: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 24))
        } else {
            content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

private struct GlassButton: ViewModifier {
    var prominent: Bool
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if prominent { content.buttonStyle(.glassProminent) } else { content.buttonStyle(.glass) }
        } else {
            if prominent { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
        }
    }
}

private extension View {
    func glassCard() -> some View { modifier(GlassCard()) }
    func glassButton(prominent: Bool = false) -> some View { modifier(GlassButton(prominent: prominent)) }
}

/// A rounded card with an optional title, like the sections in Apple's own apps.
private struct Card<Content: View>: View {
    var title: String? = nil
    var symbol: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                SwiftUI.Label(title, systemImage: symbol ?? "circle").font(.headline).labelStyle(TitleIcon())
            }
            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}

private struct TitleIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.foregroundStyle(.orange).font(.system(size: 15, weight: .semibold))
            configuration.title
        }
    }
}

/// A checklist row: icon + title + detail, with a trailing accessory.
private struct StatusRow<Accessory: View>: View {
    let ok: Bool
    let title: String
    let detail: String
    @ViewBuilder var accessory: Accessory
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 20))
                .foregroundStyle(ok ? Color.green : Color.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            accessory
        }
    }
}

// MARK: - Window

enum Pane: String, CaseIterable, Identifiable {
    case printer = "Printer", alignment = "Alignment", defaults = "Print Defaults", about = "About"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .printer: return "printer.fill"
        case .alignment: return "viewfinder"
        case .defaults: return "slider.horizontal.3"
        case .about: return "info.circle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .printer: return .orange
        case .alignment: return .blue
        case .defaults: return .purple
        case .about: return .gray
        }
    }
}

/// Sidebar of the window (a native glass sidebar, see AppDelegate.openSettings).
struct SidebarView: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        List(selection: Binding(get: { Optional(m.pane) }, set: { if let p = $0 { m.pane = p } })) {
            ForEach(Pane.allCases) { p in
                SwiftUI.Label { Text(p.rawValue) } icon: { SidebarIcon(symbol: p.symbol, tint: p.tint) }
                    .tag(p)
            }
        }
        .listStyle(.sidebar)
    }
}

/// Content of the selected page.
struct SettingsView: View {
    @ObservedObject var m: SettingsModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch m.pane {
                case .printer: header; setup
                case .alignment: alignment
                case .defaults: defaults
                case .about: about
                }
            }
            .padding(24)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(backdrop)
    }

    /// A soft wash of the icon's orange behind the glass.
    private var backdrop: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(colors: [Color.orange.opacity(scheme == .dark ? 0.10 : 0.16), .clear],
                           startPoint: .top, endPoint: .center)
        }
        .ignoresSafeArea()
    }

    // MARK: Printer page

    private var statusText: (String, Color) {
        switch m.bridge.state {
        case .printing: return ("Printing…", .blue)
        case .waiting(let n): return ("\(n) waiting for printer", .orange)
        case .idle: return m.ready ? ("Ready", .green) : ("Setup needed", .orange)
        }
    }

    private var header: some View {
        Card {
            HStack(alignment: .center, spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text(Printer.queueDescription).font(.title2.weight(.semibold))
                    Text(m.printerName).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Circle().fill(statusText.1).frame(width: 8, height: 8)
                        Text(statusText.0).font(.callout.weight(.medium))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(statusText.1.opacity(0.15), in: Capsule())
                    .padding(.top, 2)
                }
                Spacer()
            }
            HStack {
                Button { m.printTest() } label: { SwiftUI.Label("Print Test Label", systemImage: "printer.fill") }
                    .glassButton(prominent: true).controlSize(.large)
                    .disabled(!m.hasPrinter || !m.bluetoothOK)
                if case .waiting = m.bridge.state {
                    Button("Cancel Waiting") { m.bridge.cancelWaiting() }.glassButton().controlSize(.large)
                }
                Spacer()
                Text(m.bridge.lastEvent).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private var setup: some View {
        Card(title: "Setup", symbol: "checklist") {
            StatusRow(ok: m.hasPrinter, title: "Bluetooth printer",
                      detail: m.devices.isEmpty ? "Pair the printer in Bluetooth settings first" : "Paired") {
                if m.devices.isEmpty {
                    Button("Bluetooth Settings…") { open("x-apple.systempreferences:com.apple.BluetoothSettings") }.glassButton()
                } else {
                    Picker("", selection: $m.selected) {
                        ForEach(m.devices) { Text($0.name).tag(Optional($0.address)) }
                    }
                    .labelsHidden().frame(maxWidth: 200)
                }
            }
            Divider()
            StatusRow(ok: m.bluetoothOK, title: "Bluetooth access",
                      detail: m.bluetoothOK ? "Allowed" : "Needed to send labels (\(m.permission))") {
                if m.permission == "denied" {
                    Button("Privacy Settings…") { open("x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") }.glassButton()
                }
            }
            Divider()
            StatusRow(ok: m.queueInstalled, title: "Printer in macOS",
                      detail: m.queueInstalled ? "“\(Printer.queueDescription)” is in every print dialog" : "Not added yet") { EmptyView() }
            Divider()
            StatusRow(ok: m.startsAtLogin, title: "Starts at login",
                      detail: m.startsAtLogin ? "Runs in the background, no window or icon" : "Off: printing stops after a restart") {
                if m.needsApproval {
                    Button("Login Items…") { SMAppService.openSystemSettingsLoginItems() }.glassButton()
                }
            }
            HStack {
                Button { m.setUp() } label: { Text(m.ready ? "Set Up Again" : "Set Up Printing").frame(minWidth: 120) }
                    .glassButton(prominent: !m.ready).controlSize(.large)
                    .disabled(!m.hasPrinter)
                Button("Refresh") { m.refresh() }.glassButton().controlSize(.large)
                Spacer()
                if m.queueInstalled || m.startsAtLogin {
                    Button("Remove", role: .destructive) { m.remove() }.glassButton().controlSize(.large)
                }
            }
            .padding(.top, 4)
            if !m.message.isEmpty {
                Text(m.message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Alignment page

    private var alignment: some View {
        VStack(spacing: 16) {
            Card {
                HStack {
                    Spacer()
                    LabelPreview(size: m.currentSize, dx: m.alignX, dy: m.alignY, scale: 5.5)
                    Spacer()
                }
                .padding(.vertical, 12)
                Text(m.currentSize.name).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            Card(title: "Position", symbol: "arrow.up.and.down.and.arrow.left.and.right") {
                Text("Print the alignment label. If the frame isn't centred on the sticker, nudge it and print again. + moves the print right or down. This applies to every print.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Nudge(title: "Horizontal", value: $m.alignX)
                Nudge(title: "Vertical", value: $m.alignY)
                HStack {
                    Button { m.printAlignment() } label: { SwiftUI.Label("Print Alignment Label", systemImage: "printer.fill") }
                        .glassButton(prominent: true).controlSize(.large)
                        .disabled(!m.hasPrinter || !m.bluetoothOK)
                    Button("Reset") { m.alignX = 0; m.alignY = 0 }.glassButton().controlSize(.large)
                        .disabled(m.alignX == 0 && m.alignY == 0)
                }
                .padding(.top, 4)
            }
        }
    }

    // MARK: Defaults page

    private var defaults: some View {
        Card(title: "For new prints", symbol: "slider.horizontal.3") {
            SettingRow("Label size") {
                Picker("", selection: $m.pageSize) {
                    ForEach(m.sizes, id: \.key) { Text($0.name).tag($0.key) }
                }
                .labelsHidden().frame(maxWidth: 260)
                .onChange(of: m.pageSize) { _ in m.applyDefaults() }
            }
            Divider()
            SettingRow("Darkness") {
                HStack(spacing: 10) {
                    Image(systemName: "sun.max").foregroundStyle(.secondary)
                    Slider(value: Binding(get: { Double(m.darkness) }, set: { m.darkness = Int($0.rounded()) }),
                           in: 1...15, step: 1) { editing in if !editing { m.applyDefaults() } }
                        .frame(maxWidth: 220)
                    Image(systemName: "circle.fill").foregroundStyle(.secondary)
                    Text("\(m.darkness)").monospacedDigit().frame(width: 22, alignment: .trailing)
                }
            }
            Divider()
            SettingRow("Print speed") {
                Picker("", selection: $m.speed) {
                    ForEach(1...6, id: \.self) { v in Text(v == 1 ? "1 (slowest, sharpest)" : v == 6 ? "6 (fastest)" : "\(v)").tag(v) }
                }
                .labelsHidden().frame(maxWidth: 260)
                .onChange(of: m.speed) { _ in m.applyDefaults() }
            }
            Divider()
            SettingRow("Paper") {
                Picker("", selection: $m.media) {
                    Text("Labels with gaps").tag("Gap")
                    Text("Labels with black marks").tag("BlackMark")
                    Text("Continuous roll").tag("Continuous")
                }
                .labelsHidden().frame(maxWidth: 260)
                .onChange(of: m.media) { _ in m.applyDefaults() }
            }
            Divider()
            SettingRow("Images") {
                Picker("", selection: $m.image) {
                    Text("Auto: sharp text, shaded photos").tag("Auto")
                    Text("Text and line art").tag("Text")
                    Text("Photo").tag("Photo")
                }
                .labelsHidden().frame(maxWidth: 260)
                .onChange(of: m.image) { _ in m.applyDefaults() }
            }
            Divider()
            Text(m.queueInstalled
                 ? "Used unless you change them in the print dialog, under Printer Features (which also has white on black, mirror and one-off position tweaks)."
                 : "Set up printing first.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .disabled(!m.queueInstalled)
    }

    // MARK: About page

    private var about: some View {
        VStack(spacing: 16) {
            Card {
                VStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112)
                    Text("ZJLabel").font(.largeTitle.weight(.semibold))
                    Text("Version \(appVersion)").foregroundStyle(.secondary)
                    Text("Print from any Mac app to a Zjiang ZJ-5820 label printer over Bluetooth.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            Card(title: "Running in the background", symbol: "moon.zzz.fill") {
                Text("You can close this window. ZJLabel keeps running with no window or icon, so labels print from any app, and starts by itself when you log in. If you quit it, labels wait in the print queue until it runs again.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Show Log") { NSWorkspace.shared.open(logURL) }.glassButton()
                    Button("Source Code") { open("https://github.com/ffrafat/ZJLabel") }.glassButton()
                    Spacer()
                    Button("Quit ZJLabel") { NSApp.terminate(nil) }.glassButton()
                }
            }
            Text("Open source, MIT license. Not affiliated with or endorsed by Zjiang.")
                .font(.caption).foregroundStyle(.tertiary).frame(maxWidth: .infinity)
        }
    }

    private func open(_ url: String) { NSWorkspace.shared.open(URL(string: url)!) }
}

/// System Settings style sidebar icon: a white symbol on a coloured rounded square.
private struct SidebarIcon: View {
    let symbol: String, tint: Color
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

// MARK: - Pieces

/// − value + control for an alignment offset (0.25 mm steps).
private struct Nudge: View {
    let title: String
    @Binding var value: Double
    var body: some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 80, alignment: .leading)
            Button { value = max(-5, value - 0.25) } label: { Image(systemName: "minus").frame(width: 14, height: 14) }
                .glassButton()
            Text(String(format: "%+.2f mm", value)).monospacedDigit().frame(width: 76)
            Button { value = min(5, value + 0.25) } label: { Image(systemName: "plus").frame(width: 14, height: 14) }
                .glassButton()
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

/// Title on the left, control right-aligned, like rows in System Settings.
private struct SettingRow<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 16)
            content
        }
    }
}

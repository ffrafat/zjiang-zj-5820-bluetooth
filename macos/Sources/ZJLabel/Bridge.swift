import Foundation

// Receives print jobs from the macOS printer queue and sends them to the printer.
//
// The queue sends each job (PDF) to socket://127.0.0.1:9158. Each job is rendered to TSPL and written
// to the spool folder, so it survives a restart; the spool is then sent over Bluetooth. Jobs the
// printer can't take yet (off, asleep, or connected to a phone) are retried every 15 s for up to 30 min.
//
// Everything runs on the main run loop (CFSocket source + Timer), because IOBluetooth's sync calls need it.

final class Bridge: ObservableObject {
    enum State: Equatable { case idle, printing, waiting(Int) }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastEvent = "No labels printed yet"
    var onChange: (() -> Void)?

    private var busy = false
    private var nextAttempt = Date.distantPast
    private var notifiedWaiting = false
    private(set) var idleSince = Date()
    private var timer: Timer?
    private var socketSource: CFRunLoopSource?
    private(set) var listening = false

    func start() {
        startListening()
        // Look at the spool every second.
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    private func startListening() {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET); addr.sin_port = Printer.port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")           // local only
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard ok == 0, listen(fd, 8) == 0 else {
            log("cannot listen on 127.0.0.1:\(Printer.port) (errno \(errno)). Is another copy running?")
            lastEvent = "Can't receive print jobs: port \(Printer.port) is in use"
            Darwin.close(fd)
            return
        }
        var ctx = CFSocketContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                  retain: nil, release: nil, copyDescription: nil)
        let sock = CFSocketCreateWithNative(nil, fd, CFSocketCallBackType.acceptCallBack.rawValue, { _, _, _, data, info in
            guard let data, let info else { return }
            let client = data.load(as: CFSocketNativeHandle.self)
            Unmanaged<Bridge>.fromOpaque(info).takeUnretainedValue().receive(from: client)
        }, &ctx)
        socketSource = CFSocketCreateRunLoopSource(nil, sock, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), socketSource, .commonModes)
        listening = true
        log("listening on 127.0.0.1:\(Printer.port) for queue \(Printer.queue); printer \(Config.printerAddress ?? "not chosen")")
    }

    private func receive(from c: Int32) {
        // Read the options while CUPS still shows this job as processing.
        var kv = CUPS.queueDefaults()
        kv.merge(CUPS.currentJobOptions()) { $1 }
        var data = Data(), buf = [UInt8](repeating: 0, count: 65536)
        while true { let n = read(c, &buf, buf.count); if n <= 0 { break }; data.append(buf, count: n) }
        Darwin.close(c)
        var o = Options(); o.apply(kv)
        let labels = labelsFromStream(data)
        let shown = kv.filter { $0.key.hasPrefix("ZJ") || $0.key == "copies" || $0.key == "media" }.sorted { $0.key < $1.key }
        log("job \(kv["job-id"] ?? "?"): \(data.count) bytes, \(labels.count) label(s); " +
            shown.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
        guard !labels.isEmpty else { return }
        enqueue(labels, o, name: "job \(kv["job-id"] ?? "?")")
    }

    /// Queue labels for printing (print jobs, and the app's test and alignment labels).
    func enqueue(_ labels: [Label], _ o: Options, name: String) {
        Spool.add(tspl(labels, o), labels: labels.count * o.copies, name: name)
        nextAttempt = .distantPast
        tick()
    }

    func cancelWaiting() {
        Spool.removeAll()
        log("waiting jobs cancelled")
        lastEvent = "Waiting labels cancelled"
        setState(.idle)
    }

    private func tick() {
        guard !busy else { return }
        if Spool.takeNew() > 0 { nextAttempt = .distantPast }
        for job in Spool.jobs where Date().timeIntervalSince(job.received) > 1800 {
            log("dropping \(job.name) after 30 min: printer never reachable")
            lastEvent = "A label was dropped: printer unreachable for 30 min"
            Spool.remove(job)
        }
        if Spool.jobs.isEmpty {
            if state != .idle { setState(.idle) } else { onChange?() }
            return
        }
        guard Date() >= nextAttempt else { return }
        process()
    }

    private func process() {
        busy = true
        setState(.printing)
        defer {
            busy = false
            let n = Spool.jobs.count
            setState(n == 0 ? .idle : .waiting(n))
        }
        let link: PrinterLink
        do { link = try PrinterLink.open(Config.printerAddress) } catch {
            log("printer unreachable (\(error)); \(Spool.jobs.count) job(s) waiting, retrying in 15 s")
            lastEvent = "Printer not reachable, will retry"
            nextAttempt = Date().addingTimeInterval(15)
            if !notifiedWaiting {
                notify("ZJ-5820 not reachable", "Turn the printer on or disconnect your phone. The label will print automatically.")
                notifiedWaiting = true
            }
            return
        }
        // Keep going while jobs keep arriving (several quick prints share one connection).
        while true {
            Spool.takeNew()
            guard let job = Spool.jobs.first else { break }
            guard let data = try? Data(contentsOf: job.url) else { Spool.remove(job); continue }
            do {
                try link.send(data)
                let status = try link.confirmDelivery()
                log("printed \(job.labels) label(s) (\(job.name), printer confirmed, status 0x\(String(status, radix: 16)))")
                lastEvent = "Printed \(job.labels) label\(job.labels == 1 ? "" : "s") at \(Date().formatted(date: .omitted, time: .shortened))"
                Spool.remove(job)
            } catch BTError.noReply {
                log("sent \(job.name) but printer did not confirm; will resend in 15 s")
                nextAttempt = Date().addingTimeInterval(15); break
            } catch {
                log("send failed: \(error)")
                nextAttempt = Date().addingTimeInterval(15); break
            }
        }
        link.close()
        if Spool.jobs.isEmpty {
            if notifiedWaiting { notify("ZJ-5820", "Waiting labels printed.") }
            notifiedWaiting = false
        }
    }

    private func setState(_ s: State) {
        if s == .idle, state != .idle { idleSince = Date() }
        state = s; onChange?()
    }
}

func notify(_ title: String, _ body: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", "display notification \"\(body)\" with title \"\(title)\""]
    try? p.run()
}

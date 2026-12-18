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
    private(set) var listening = false

    func start() {
        startListening()
        // Look at the spool every second.
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    private var printQueueListener: LocalListener?
    private var api: LocalAPI?

    private func startListening() {
        printQueueListener = LocalListener(port: Printer.port) { [weak self] c in self?.receive(from: c) }
        listening = printQueueListener != nil
        if listening {
            log("listening on 127.0.0.1:\(Printer.port) for queue \(Printer.queue); printer \(Config.printerAddress ?? "not chosen")")
        } else {
            lastEvent = "Can't receive print jobs: port \(Printer.port) is in use"
        }
        api = LocalAPI(bridge: self)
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

    /// Feed to the start of the next label (TSPL `HOME`), for after a roll change. Prints nothing.
    func alignToLabelStart(_ o: Options, widthMM: Double, heightMM: Double) {
        let f = { (v: Double) in String(format: "%.1f", v) }
        var job = "SIZE \(f(widthMM)) mm,\(f(heightMM)) mm\r\n"
        job += o.media == "BlackMark" ? "BLINE \(o.gapMM) mm,0 mm\r\n" : "GAP \(o.gapMM) mm,0 mm\r\n"
        job += "DIRECTION 1\r\nREFERENCE 0,0\r\nHOME\r\n"
        Spool.add(Data(job.utf8), labels: 0, name: "find label start")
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
                lastEvent = job.labels == 0
                    ? "Fed to the next label at \(Date().formatted(date: .omitted, time: .shortened))"
                    : "Printed \(job.labels) label\(job.labels == 1 ? "" : "s") at \(Date().formatted(date: .omitted, time: .shortened))"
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

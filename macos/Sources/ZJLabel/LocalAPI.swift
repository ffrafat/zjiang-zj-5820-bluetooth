import Foundation

// Local print API: lets browser extensions, scripts and Shortcuts print a label without the print dialog.
//
//   GET  http://127.0.0.1:9159/status                    → {"ready":true,"printer":"…","state":"idle",…}
//   POST http://127.0.0.1:9159/print?copies=1&image=Text  body: PNG / JPEG (1 pixel = 1 dot at 203 dpi,
//                                                         406 × 203 = 2 × 1 in) or a PDF (page size = label size)
//
// Query options: copies, darkness (0–15), speed (1–6), image (Auto | Text | Photo), invert (true/false);
// anything not given uses the defaults from the app's Print Defaults page.
//
// Only local programs can reach it (it listens on 127.0.0.1). Web pages are refused: a request with an
// Origin header must come from a browser extension, and the Host header must be 127.0.0.1 or localhost,
// which also stops DNS-rebinding tricks.

/// A TCP listener on 127.0.0.1, driven by the main run loop (like everything else in ZJLabel).
final class LocalListener {
    private let onClient: (Int32) -> Void
    private var source: CFRunLoopSource?

    init?(port: UInt16, onClient: @escaping (Int32) -> Void) {
        self.onClient = onClient
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET); addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")           // local only
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard ok == 0, listen(fd, 8) == 0 else {
            log("cannot listen on 127.0.0.1:\(port) (errno \(errno)). Is another copy running?")
            Darwin.close(fd)
            return nil
        }
        var ctx = CFSocketContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                  retain: nil, release: nil, copyDescription: nil)
        let sock = CFSocketCreateWithNative(nil, fd, CFSocketCallBackType.acceptCallBack.rawValue, { _, _, _, data, info in
            guard let data, let info else { return }
            let client = data.load(as: CFSocketNativeHandle.self)
            Unmanaged<LocalListener>.fromOpaque(info).takeUnretainedValue().onClient(client)
        }, &ctx)
        source = CFSocketCreateRunLoopSource(nil, sock, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
}

final class LocalAPI {
    private unowned let bridge: Bridge
    private var listener: LocalListener?

    init(bridge: Bridge) {
        self.bridge = bridge
        listener = LocalListener(port: Printer.apiPort) { [weak self] c in self?.handle(c) }
        if listener != nil { log("print API on http://127.0.0.1:\(Printer.apiPort)") }
    }

    private struct Request {
        var method = "", path = "", query: [String: String] = [:], headers: [String: String] = [:], body = Data()
    }

    private func handle(_ c: Int32) {
        defer { Darwin.close(c) }
        var tv = timeval(tv_sec: 5, tv_usec: 0)                  // never let a slow client stall the app
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var nosig: Int32 = 1
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &nosig, socklen_t(MemoryLayout<Int32>.size))
        guard let req = readRequest(c) else { return reply(c, 400, ["error": "bad request"]) }

        let origin = req.headers["origin"]
        let host = (req.headers["host"] ?? "").lowercased()
        guard host == "127.0.0.1:\(Printer.apiPort)" || host == "localhost:\(Printer.apiPort)" else {
            return reply(c, 403, ["error": "wrong host"])
        }
        if let origin, !["chrome-extension://", "moz-extension://", "safari-web-extension://"].contains(where: origin.hasPrefix) {
            log("print API: refused request from \(origin)")
            return reply(c, 403, ["error": "web pages can't print; use a browser extension or a local program"])
        }

        switch (req.method, req.path) {
        case ("OPTIONS", _):
            reply(c, 204, nil, origin: origin)
        case ("GET", "/status"):
            reply(c, 200, status(), origin: origin)
        case ("POST", "/print"):
            printJob(req, c, origin: origin)
        default:
            reply(c, 404, ["error": "not found; use GET /status or POST /print"], origin: origin)
        }
    }

    private func status() -> [String: Any] {
        var s: [String: Any] = ["app": "ZJLabel", "version": appVersion, "ready": Config.printerAddress != nil,
                                "printer": Config.printerName ?? "", "lastEvent": bridge.lastEvent]
        switch bridge.state {
        case .idle: s["state"] = "idle"
        case .printing: s["state"] = "printing"
        case .waiting(let n): s["state"] = "waiting"; s["waiting"] = n
        }
        return s
    }

    private func printJob(_ req: Request, _ c: Int32, origin: String?) {
        guard Config.printerAddress != nil else {
            return reply(c, 503, ["error": "no printer chosen: open ZJLabel and set it up"], origin: origin)
        }
        let labels: [Label]
        if req.body.starts(with: Data("%PDF-".utf8)) {
            labels = labelsFromStream(req.body)
        } else if let l = labelFromImage(req.body) {
            labels = [l]
        } else {
            return reply(c, 415, ["error": "send a PNG, JPEG or PDF"], origin: origin)
        }
        guard !labels.isEmpty else { return reply(c, 415, ["error": "no pages in the PDF"], origin: origin) }

        var kv = CUPS.queueDefaults()
        let names = ["copies": "copies", "darkness": "ZJDarkness", "speed": "ZJSpeed", "image": "ZJImage", "invert": "ZJInvert"]
        for (k, v) in req.query { kv[names[k] ?? k] = v }
        var o = Options(); o.apply(kv)
        let source = req.headers["x-zjlabel-source"] ?? (origin == nil ? "local program" : "browser extension")
        log("print API: \(labels.count) label(s) \(String(format: "%.1f x %.1f mm", labels[0].wmm, labels[0].hmm)) from \(source)")
        bridge.enqueue(labels, o, name: "API \(source)")
        reply(c, 200, ["ok": true, "labels": labels.count * o.copies], origin: origin)
    }

    // MARK: HTTP/1.1, just enough for one request per connection

    private func readRequest(_ c: Int32) -> Request? {
        var data = Data(), buf = [UInt8](repeating: 0, count: 65536)
        let sep = Data("\r\n\r\n".utf8)
        var headerEnd: Range<Data.Index>?
        while headerEnd == nil {
            let n = Darwin.read(c, &buf, buf.count); if n <= 0 { return nil }
            data.append(buf, count: n)
            headerEnd = data.range(of: sep)
            if headerEnd == nil, data.count > 16384 { return nil }
        }
        guard let end = headerEnd, let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { return nil }
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ")
        guard first.count >= 2 else { return nil }
        var r = Request()
        r.method = String(first[0]).uppercased()
        let url = URLComponents(string: String(first[1]))
        r.path = url?.path ?? "/"
        for q in url?.queryItems ?? [] { r.query[q.name] = q.value ?? "" }
        for l in lines {
            guard let i = l.firstIndex(of: ":") else { continue }
            r.headers[l[..<i].trimmingCharacters(in: .whitespaces).lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(r.headers["content-length"] ?? "0") ?? 0
        guard length <= 10_000_000 else { return nil }
        r.body = data[end.upperBound...]
        while r.body.count < length {
            let n = Darwin.read(c, &buf, min(buf.count, length - r.body.count)); if n <= 0 { return nil }
            r.body.append(buf, count: n)
        }
        r.body = Data(r.body.prefix(length))
        return r
    }

    private func reply(_ c: Int32, _ code: Int, _ json: [String: Any]?, origin: String? = nil) {
        let text = [200: "OK", 204: "No Content", 400: "Bad Request", 403: "Forbidden", 404: "Not Found",
                    415: "Unsupported Media Type", 503: "Service Unavailable"][code] ?? "Error"
        let body = json.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys]) } ?? Data()
        var head = "HTTP/1.1 \(code) \(text)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
        if !body.isEmpty { head += "Content-Type: application/json\r\n" }
        if let origin {
            head += "Access-Control-Allow-Origin: \(origin)\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
            head += "Access-Control-Allow-Headers: Content-Type, X-ZJLabel-Source\r\nVary: Origin\r\n"
        }
        let out = Data((head + "\r\n").utf8) + body
        out.withUnsafeBytes { p in _ = Darwin.write(c, p.baseAddress, p.count) }
    }
}

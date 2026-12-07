import Foundation

// The macOS printer queue (CUPS) side: adding/removing the queue and reading job options.

@discardableResult
func run(_ path: String, _ args: [String]) -> (status: Int32, output: String) {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.standardOutput = out; p.standardError = out
    guard (try? p.run()) != nil else { return (-1, "cannot run \(path)") }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

enum CUPS {
    static var ppdURL: URL? { Bundle.main.url(forResource: "ZJ5820-Label", withExtension: "ppd") }

    static var queueInstalled: Bool { run("/usr/bin/lpstat", ["-p", Printer.queue]).status == 0 }

    /// Add (or replace) the printer queue. Admin accounts can do this without a password;
    /// otherwise macOS asks for an administrator.
    static func installQueue() -> String? {
        guard let ppd = ppdURL?.path else { return "printer description missing from the app" }
        let args = ["-p", Printer.queue, "-E", "-v", "socket://127.0.0.1:\(Printer.port)", "-P", ppd,
                    "-D", Printer.queueDescription, "-L", "Bluetooth",
                    "-o", "printer-error-policy=retry-job", "-o", "printer-is-shared=false"]
        var r = run("/usr/sbin/lpadmin", args)
        if r.status != 0 {
            log("lpadmin as user failed (\(r.output.trimmingCharacters(in: .whitespacesAndNewlines))); asking for admin")
            r = runAsAdmin("/usr/sbin/lpadmin", args)
        }
        guard r.status == 0 else { return r.output.isEmpty ? "lpadmin failed" : r.output }
        run("/usr/sbin/cupsenable", [Printer.queue]); run("/usr/sbin/cupsaccept", [Printer.queue])
        log("printer queue \(Printer.queue) installed")
        return nil
    }

    static func removeQueue() -> String? {
        var r = run("/usr/sbin/lpadmin", ["-x", Printer.queue])
        if r.status != 0 { r = runAsAdmin("/usr/sbin/lpadmin", ["-x", Printer.queue]) }
        return r.status == 0 ? nil : r.output
    }

    /// Set queue defaults (e.g. PageSize, ZJDarkness) used when a print dialog doesn't override them.
    static func setDefaults(_ kv: [String: String]) {
        var args = ["-p", Printer.queue]
        for (k, v) in kv { args += ["-o", "\(k)=\(v)"] }
        if run("/usr/sbin/lpadmin", args).status != 0 { runAsAdmin("/usr/sbin/lpadmin", args) }
    }

    private static func runAsAdmin(_ tool: String, _ args: [String]) -> (status: Int32, output: String) {
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let cmd = ([tool] + args).map(q).joined(separator: " ")
        let script = "do shell script \"\(cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
        return run("/usr/bin/osascript", ["-e", script])
    }

    /// The queue's current defaults from its PPD (`*DefaultXxx: value`).
    static func queueDefaults() -> [String: String] {
        guard let url = URL(string: "http://localhost:631/printers/\(Printer.queue).ppd"),
              let txt = try? String(contentsOf: url, encoding: .isoLatin1) else { return [:] }
        var d: [String: String] = [:]
        for line in txt.split(separator: "\n") where line.hasPrefix("*Default") {
            let parts = line.dropFirst("*Default".count).split(separator: ":", maxSplits: 1)
            if parts.count == 2 { d[String(parts[0])] = parts[1].trimmingCharacters(in: .whitespaces) }
        }
        return d
    }

    /// Label sizes offered by the bundled PPD, from lines like
    /// `*PageSize w144h72/2 x 1 in: "<</PageSize[144.00 72.00]>>setpagedevice"`.
    static func pageSizes() -> [PageSize] {
        guard let url = ppdURL, let txt = try? String(contentsOf: url, encoding: .isoLatin1) else { return [] }
        return txt.split(separator: "\n").compactMap { line -> PageSize? in
            guard line.hasPrefix("*PageSize "), let colon = line.firstIndex(of: ":"),
                  let open = line.range(of: "PageSize["), let close = line.range(of: "]>>") else { return nil }
            let parts = line[line.index(line.startIndex, offsetBy: 10)..<colon].split(separator: "/", maxSplits: 1)
            let dims = line[open.upperBound..<close.lowerBound].split(separator: " ").compactMap { Double($0) }
            guard parts.count == 2, dims.count == 2 else { return nil }
            return PageSize(key: String(parts[0]), name: String(parts[1]), wmm: dims[0] / 72 * 25.4, hmm: dims[1] / 72 * 25.4)
        }
    }

    /// Options of the job CUPS is currently sending to us (from the print dialog).
    static func currentJobOptions() -> [String: String] {
        let body = """
        { NAME "Get-Jobs" OPERATION Get-Jobs GROUP operation-attributes-tag
          ATTR charset attributes-charset utf-8 ATTR naturalLanguage attributes-natural-language en
          ATTR uri printer-uri $uri ATTR keyword which-jobs not-completed
          ATTR keyword requested-attributes all ATTR name requesting-user-name $user }
        """
        let groups = ipp(body, uri: "ipp://localhost/printers/\(Printer.queue)")
        // the job being processed (state 5); else the oldest pending one
        let jobs = groups.filter { $0["job-id"] != nil }
        guard let job = jobs.first(where: { ($0["job-state"] as? Int) == 5 }) ?? jobs.min(by: {
            (($0["job-id"] as? Int) ?? 0) < (($1["job-id"] as? Int) ?? 0) }) else { return [:] }
        var kv: [String: String] = [:]
        for (k, v) in job where k.hasPrefix("ZJ") || k == "copies" || k == "job-id" || k == "media" { kv[k] = "\(v)" }
        return kv
    }

    /// Run an IPP request with ipptool and return the response attribute groups.
    private static func ipp(_ testBody: String, uri: String) -> [[String: Any]] {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("zj-\(UUID().uuidString).test")
        try? testBody.write(to: tmp, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ipptool")
        p.arguments = ["-X", "-T", "5", uri, tmp.path]
        p.standardOutput = out; p.standardError = Pipe()
        guard (try? p.run()) != nil else { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let tests = plist["Tests"] as? [[String: Any]] else { return [] }
        return tests.flatMap { ($0["ResponseAttributes"] as? [[String: Any]]) ?? [] }
    }
}

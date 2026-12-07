import Foundation

// Print jobs waiting for the printer, as files in ~/Library/Application Support/ZJLabel/Spool.
//
//   <received-ms>_<labels>_<name>.new   just written
//   <received-ms>_<labels>_<name>.job   taken in, printing or waiting for the printer
//
// Each file holds the finished TSPL bytes for one job.

enum Spool {
    static let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZJLabel/Spool")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    struct Job {
        let url: URL
        let received: Date
        let labels: Int
        let name: String
    }

    static func add(_ tspl: Data, labels: Int, name: String) {
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        let safe = name.replacingOccurrences(of: "_", with: "-").replacingOccurrences(of: "/", with: "-")
        let url = dir.appendingPathComponent("\(ms)_\(labels)_\(safe).new")
        let tmp = url.appendingPathExtension("tmp")
        do {
            try tspl.write(to: tmp)
            try FileManager.default.moveItem(at: tmp, to: url)     // appears complete, never half-written
        } catch { log("cannot write spool file: \(error)") }
    }

    private static func files(_ ext: String) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == ext }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static var hasNew: Bool { !files("new").isEmpty }

    /// Move new jobs into the app's queue; returns how many were taken.
    @discardableResult
    static func takeNew() -> Int {
        var n = 0
        for f in files("new") {
            if (try? FileManager.default.moveItem(at: f, to: f.deletingPathExtension().appendingPathExtension("job"))) != nil { n += 1 }
        }
        return n
    }

    static var jobs: [Job] {
        files("job").map { url in
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "_", maxSplits: 2).map(String.init)
            let ms = Double(parts.first ?? "") ?? 0
            return Job(url: url, received: Date(timeIntervalSince1970: ms / 1000),
                       labels: parts.count > 1 ? Int(parts[1]) ?? 1 : 1,
                       name: parts.count > 2 ? parts[2] : url.lastPathComponent)
        }
    }

    static func remove(_ job: Job) { try? FileManager.default.removeItem(at: job.url) }

    static func removeAll() {
        for f in files("job") + files("new") { try? FileManager.default.removeItem(at: f) }
    }
}

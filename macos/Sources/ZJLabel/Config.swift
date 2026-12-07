import Foundation

/// Fixed facts about the printer and the app's saved settings (UserDefaults).
/// The project's home: the ZJ-5820 knowledge hub this driver is part of.
enum Project {
    static let url = "https://github.com/ffrafat/zjiang-zj-5820-bluetooth"
}

enum Printer {
    static let dpi = 203.0
    static let headDots = 384            // 48 mm print head
    /// Head dot under the centre of the paper path. Measured on a ZJ-5820 with 2 in labels: the
    /// paper path is ~2.3 mm off the head's centre. Per-printer differences go in the alignment offsets.
    static let pathCenter = 209.5
    static let port: UInt16 = 9158       // CUPS sends jobs to socket://127.0.0.1:9158
    static let apiPort: UInt16 = 9159    // local print API for extensions and scripts (LocalAPI.swift)
    static let queue = "ZJ5820_Label"
    static let queueDescription = "ZJ-5820 Label"
}

enum Config {
    private static let d = UserDefaults.standard

    /// Bluetooth address of the chosen printer, e.g. "aa-bb-cc-dd-ee-ff".
    static var printerAddress: String? {
        get { d.string(forKey: "printerAddress") }
        set { d.set(newValue, forKey: "printerAddress") }
    }
    static var printerName: String? {
        get { d.string(forKey: "printerName") }
        set { d.set(newValue, forKey: "printerName") }
    }
    /// Alignment for this printer, in mm. + moves the print right / down on the label as you read it.
    static var alignX: Double {
        get { d.double(forKey: "alignX") }
        set { d.set(newValue, forKey: "alignX") }
    }
    static var alignY: Double {
        get { d.double(forKey: "alignY") }
        set { d.set(newValue, forKey: "alignY") }
    }
    static var didFirstLaunch: Bool {
        get { d.bool(forKey: "didFirstLaunch") }
        set { d.set(newValue, forKey: "didFirstLaunch") }
    }
}

let logURL: URL = {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/ZJLabel")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("ZJLabel.log")
}()

private let logFormatter = ISO8601DateFormatter()

func log(_ s: String) {
    let line = "[\(logFormatter.string(from: Date()))] \(s)\n"
    FileHandle.standardOutput.write(Data(line.utf8))
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
    } else {
        try? Data(line.utf8).write(to: logURL)
    }
}

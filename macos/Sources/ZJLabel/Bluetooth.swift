import Foundation
import IOBluetooth
import CoreBluetooth

// Bluetooth Classic SPP (RFCOMM) link to the printer.
//
// IOBluetooth's synchronous calls must run on the main thread, called from the main run loop
// (a run-loop source or timer), not from a GCD block. They spin the run loop themselves while waiting.

enum BTError: Error, CustomStringConvertible {
    case noPrinterChosen, noDevice, connect(Int32), write(Int32), noReply, stalled
    var description: String {
        switch self {
        case .noPrinterChosen: return "no printer chosen"
        case .noDevice: return "printer not found"
        case .connect(let r): return "could not connect (0x\(String(UInt32(bitPattern: r), radix: 16)))"
        case .write(let r): return "write failed (0x\(String(UInt32(bitPattern: r), radix: 16)))"
        case .noReply: return "printer did not confirm"
        case .stalled: return "printer stopped accepting data"
        }
    }
}

/// Bytes the printer sends back (replies to status queries).
private var rxBytes: [UInt8] = []
/// Result of the last asynchronous write: nil while it is still in flight.
private var writeStatus: IOReturn?
private final class RFDelegate: NSObject, IOBluetoothRFCOMMChannelDelegate {
    func rfcommChannelData(_ ch: IOBluetoothRFCOMMChannel!, data p: UnsafeMutableRawPointer!, length n: Int) {
        if let p, n > 0 { rxBytes += UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: n) }
    }
    func rfcommChannelWriteComplete(_ ch: IOBluetoothRFCOMMChannel!, refcon: UnsafeMutableRawPointer!, status: IOReturn) {
        writeStatus = status
    }
}
private let rfDelegate = RFDelegate()

struct PairedDevice: Hashable, Identifiable {
    let address: String, name: String, looksLikePrinter: Bool
    var id: String { address }
}

/// Paired Bluetooth devices; looksLikePrinter marks printers (device class "Imaging", or a printer-like name).
func pairedDevices() -> [PairedDevice] {
    let devs = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
    return devs.compactMap { d in
        guard let addr = d.addressString else { return nil }
        let name = d.name ?? addr
        let imaging = d.deviceClassMajor == UInt32(kBluetoothDeviceClassMajorImaging)
        let printerName = name.lowercased().contains("print") || name.lowercased().hasPrefix("zj")
        return PairedDevice(address: addr, name: name, looksLikePrinter: imaging || printerName)
    }.sorted { ($0.looksLikePrinter ? 0 : 1, $0.name) < ($1.looksLikePrinter ? 0 : 1, $1.name) }
}

final class PrinterLink {
    let device: IOBluetoothDevice
    let channel: IOBluetoothRFCOMMChannel

    private init(_ d: IOBluetoothDevice, _ c: IOBluetoothRFCOMMChannel) { device = d; channel = c }

    /// Connect to the printer's serial port service (RFCOMM; channel from SDP, else 1).
    static func open(_ address: String?) throws -> PrinterLink {
        guard let address else { throw BTError.noPrinterChosen }
        guard let dev = IOBluetoothDevice(addressString: address) else { throw BTError.noDevice }
        var last: Int32 = 0
        for attempt in 1...3 {
            let r = dev.openConnection()
            if r == kIOReturnSuccess {
                var channelID: BluetoothRFCOMMChannelID = 1
                if dev.performSDPQuery(nil) == kIOReturnSuccess {
                    for case let rec as IOBluetoothSDPServiceRecord in dev.services ?? [] {
                        var c: BluetoothRFCOMMChannelID = 0
                        if rec.getRFCOMMChannelID(&c) == kIOReturnSuccess { channelID = c; break }
                    }
                }
                var ch: IOBluetoothRFCOMMChannel?
                let rr = dev.openRFCOMMChannelSync(&ch, withChannelID: channelID, delegate: rfDelegate)
                if rr == kIOReturnSuccess, let ch { return PrinterLink(dev, ch) }
                last = rr
            } else { last = r }
            log("connect attempt \(attempt) failed (0x\(String(UInt32(bitPattern: last), radix: 16)))")
            dev.closeConnection()
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        }
        throw BTError.connect(last)
    }

    /// Send in chunks, one at a time. A synchronous write would block the whole app for good if the
    /// printer stops reading (cover open, paper jam, hung firmware), so each chunk gets a deadline.
    func send(_ data: Data, stallTimeout: TimeInterval = 20) throws {
        let mtu = max(Int(channel.getMTU()), 20)
        var off = 0
        while off < data.count {
            let end = min(off + mtu, data.count)
            var chunk = [UInt8](data.subdata(in: off..<end))
            try write(&chunk, timeout: stallTimeout)
            off = end
        }
    }

    private func write(_ bytes: inout [UInt8], timeout: TimeInterval) throws {
        writeStatus = nil
        let w = channel.writeAsync(&bytes, length: UInt16(bytes.count), refcon: nil)
        if w != kIOReturnSuccess { throw BTError.write(w) }
        let deadline = Date().addingTimeInterval(timeout)
        while writeStatus == nil {
            if Date() > deadline { throw BTError.stalled }
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        }
        if let st = writeStatus, st != kIOReturnSuccess { throw BTError.write(st) }
    }

    /// Delivery check. SPP has no print receipt, so after a job ask the printer for its status
    /// (ESC/POS DLE EOT 1, which it answers even in label mode). A reply proves it received the
    /// job's bytes in order; silence means the link dropped or the data was discarded.
    @discardableResult
    func confirmDelivery(timeout: TimeInterval = 8) throws -> UInt8 {
        rxBytes.removeAll()
        var q: [UInt8] = [0x10, 0x04, 0x01]
        try write(&q, timeout: 10)
        let deadline = Date().addingTimeInterval(timeout)
        while rxBytes.isEmpty && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        guard let b = rxBytes.last else { throw BTError.noReply }
        return b
    }

    func close() {
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))   // let the printer drain its buffer
        channel.close(); device.closeConnection()
    }
}

// MARK: - Permission

private var permissionProbe: CBCentralManager?

var bluetoothPermission: String {
    switch CBManager.authorization {
    case .allowedAlways: return "allowed"
    case .denied: return "denied"
    case .restricted: return "restricted"
    default: return "not determined"
    }
}

/// macOS asks once per app. Creating a CBCentralManager shows the prompt if it hasn't been answered.
func requestBluetoothPermission() {
    guard CBManager.authorization == .notDetermined, permissionProbe == nil else { return }
    permissionProbe = CBCentralManager(delegate: nil, queue: nil)
}

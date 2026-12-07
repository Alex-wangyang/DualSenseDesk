import Foundation
import IOKit.hid
import SwiftUI

struct PadInput: Equatable, Encodable {
    var buttons = 0
    var sticks = [Double](repeating: 0, count: 4)
    var triggers = [Double](repeating: 0, count: 2)
    var touches: [[Double]] = []
    var battery: Int?

    // The callback includes the report ID. Full Bluetooth reports have one extra header byte.
    init?(_ bytes: UnsafeBufferPointer<UInt8>, bluetooth: Bool) {
        guard let reportID = bytes.first else { return nil }
        let compact = bluetooth && reportID == 1 && bytes.count == 10
        let offset = bluetooth && !compact ? 2 : 1
        guard compact || (bluetooth ? (reportID == 0x31 && bytes.count == 78) :
                                        (reportID == 1 && bytes.count == 64)) else { return nil }
        for i in 0..<4 { sticks[i] = (Double(bytes[offset + i]) - 127.5) / 127.5 }
        let key = offset + (compact ? 4 : 7)
        let trigger = offset + (compact ? 7 : 4)
        for i in 0..<2 { triggers[i] = Double(bytes[trigger + i]) / 255 }
        let hat = Int(bytes[key] & 15)
        func set(_ index: Int, _ down: Bool) { if down { buttons |= 1 << index } }
        for (id, mask) in [(0,0x20),(1,0x40),(2,0x10),(3,0x80)] { set(id, Int(bytes[key]) & mask != 0) }
        for bit in 0..<8 { set(4 + bit, Int(bytes[key+1]) & (1 << bit) != 0) }
        set(12, [7,0,1].contains(hat)); set(13, [3,4,5].contains(hat))
        set(14, [5,6,7].contains(hat)); set(15, [1,2,3].contains(hat))
        set(16, bytes[key+2] & 1 != 0); set(17, bytes[key+2] & 2 != 0)
        guard !compact else { return }
        set(18, bytes[key+2] & 4 != 0)
        for i in [offset+32, offset+36] where bytes[i] & 0x80 == 0 {
            let x = Int(bytes[i+1]) + (Int(bytes[i+2] & 15) << 8)
            let y = Int(bytes[i+2] >> 4) + (Int(bytes[i+3]) << 4)
            touches.append([min(1, Double(x)/1919), min(1, Double(y)/1079)])
        }
        let power = bytes[offset+52]
        switch power >> 4 {
        case 0,1: battery = min(100, Int(power & 15) * 10 + 5)
        case 2: battery = 100
        default: break
        }
    }
}

// Each callback and its buffer belong to one HID device, including when two identical pads are plugged in.
final class LivePad {
    let device: IOHIDDevice
    let bluetooth: Bool
    let address: String
    let registryID: UInt64
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 128)
    private(set) var sample: PadInput?
    init?(device: IOHIDDevice, registryID: UInt64) {
        self.device = device
        self.registryID = registryID
        bluetooth = (IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String)?.localizedCaseInsensitiveContains("Bluetooth") == true
        guard IOHIDDeviceOpen(device, 0) == kIOReturnSuccess else { buffer.deallocate(); return nil }
        var bytes = [UInt8](repeating: 0,count: 20), length = 20
        let status = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 9, &bytes, &length)
        let serial = IOHIDDeviceGetProperty(device, kIOHIDSerialNumberKey as CFString) as? String
        let identity = status == 0 && length == 20 && bytes[0] == 9
            ? bytes[1...6].reversed().map { String(format:"%02X",$0) }.joined(separator:":") : nil
        guard let address = [identity, serial].compactMap({ $0 }).compactMap(Self.normalized).first else {
            IOHIDDeviceClose(device, 0); buffer.deallocate(); return nil
        }
        self.address = address
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 128, { context, result, _, _, _, bytes, length in
            guard result == 0, let context else { return }
            let pad = Unmanaged<LivePad>.fromOpaque(context).takeUnretainedValue()
            if let input = PadInput(UnsafeBufferPointer(start: bytes,count: length), bluetooth: pad.bluetooth) {
                pad.sample = input
            }
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }
    private static func normalized(_ raw: String) -> String? {
        let hex = raw.replacingOccurrences(of:"-",with:"").replacingOccurrences(of:":",with:"").uppercased()
        guard hex.count == 12, hex.allSatisfy(\.isHexDigit), hex != "000000000000", hex != "FFFFFFFFFFFF" else { return nil }
        let chars = Array(hex)
        return stride(from:0,to:12,by:2).map { String(chars[$0...($0+1)]) }.joined(separator:":")
    }
    deinit {
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 128, nil, nil)
        IOHIDDeviceClose(device, 0); buffer.deallocate()
    }
}

@MainActor
final class PadCollection: ObservableObject {
    @Published private(set) var live: [String: LivePad] = [:]
    @Published private(set) var known: [String]
    @Published private(set) var failures: [String:String] = [:]
    private var opened: [UInt64:LivePad] = [:]
    private var scanned: Set<UInt64> = []
    private let defaults:UserDefaults
    init(defaults:UserDefaults = .standard) {
        self.defaults=defaults
        known=defaults.stringArray(forKey:"knownDualSenseAddresses") ?? []
    }
    func scan(store: Store, library: DeviceLibrary) async {
        // Existing system pairings also belong in the gallery when offline.
        remember((store.book.usbReadings ?? []).map(\.controller))
        let discovery = Task {
            let names = await Task.detached { BluetoothNames.load() }.value
            if !Task.isCancelled { remember(names.dualSenseAddresses) }
        }
        defer { discovery.cancel() }
        while !Task.isCancelled {
            let devices = USBPairingReader.devices(usbOnly: false)
            let ids = Set(devices.map(\.id))
            for id in Array(opened.keys) where !ids.contains(id) { opened.removeValue(forKey:id) }
            scanned.formIntersection(ids)
            for item in devices where opened[item.id] == nil {
                opened[item.id] = LivePad(device:item.device,registryID:item.id)
            }
            var connected: [String:LivePad] = [:]
            for pad in opened.values where connected[pad.address] == nil || !pad.bluetooth { connected[pad.address] = pad }
            if live.mapValues(\.registryID) != connected.mapValues(\.registryID) { live = connected }
            remember(connected.keys.sorted())
            let remaining = failures.filter { connected[$0.key] != nil }
            if remaining != failures { failures = remaining }
            // Read once on attach. Failed reads retry; only successful USB reports can change the notebook.
            let pending = opened.values.filter { !$0.bluetooth && !scanned.contains($0.registryID) }
            var tables: [USBPairingTable] = []
            for pad in pending {
                do {
                    let table = try USBPairingReader.readOpen(pad.device)
                    guard table.controller == pad.address else { throw PairingReadError.layout }
                    tables.append(table); scanned.insert(pad.registryID); failures.removeValue(forKey:pad.address)
                } catch { failures[pad.address] = error.localizedDescription }
            }
            if !tables.isEmpty {
                let markers = library.removalTokens
                store.recordUSB(tables, onAttach: true, removalTokens: markers)
                let names = await Task.detached { BluetoothNames.load() }.value
                library.observe(tables.flatMap { $0.addresses.compactMap { $0 } }, names:names, removalTokensAtRead:markers)
            }
            do { try await Task.sleep(nanoseconds:1_000_000_000) } catch { break }
        }
        live.removeAll(); opened.removeAll(); scanned.removeAll()
    }
    func remember(_ addresses:[String]) {
        let next = Set(known + addresses.filter { DeviceLibrary.address($0) == $0 }).sorted()
        if next != known { known = next; defaults.set(next,forKey:"knownDualSenseAddresses") }
    }
}

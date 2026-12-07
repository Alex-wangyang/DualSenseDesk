import Foundation
import IOKit.hid

struct USBPairingTable {
    let controller: String
    let addresses: [String?]

    // USB includes the report ID. Each of the four seven-byte blocks has
    // a metadata byte followed by a little-endian Bluetooth address.
    // Metadata and block order are not independently verified button IDs.
    init?(report: [UInt8], identity: [UInt8]) {
        guard report.count == 42, report[0] == 0x0b,
              identity.count == 20, identity[0] == 0x09,
              report[1...9] == identity[1...9],
              let controller = Self.address(report[1...6]) else { return nil }
        var hosts: [String?] = []
        for offset in stride(from: 11, through: 32, by: 7) {
            let bytes = report[offset..<(offset + 6)]
            guard !bytes.allSatisfy({ $0 == 0xff }) else { return nil }
            hosts.append(Self.address(bytes))
        }
        self.controller = controller
        self.addresses = hosts
    }

    private static func address(_ bytes: ArraySlice<UInt8>) -> String? {
        guard !bytes.allSatisfy({ $0 == 0 }) else { return nil }
        return bytes.reversed().map { String(format: "%02X", $0) }.joined(separator: ":")
    }
}

enum PairingReadError: LocalizedError {
    case busy, report(Int, IOReturn), layout
    var errorDescription: String? {
        switch self {
        case .busy: return L10n.string("无法打开手柄的 USB 接口，请重新连接后刷新。")
        case let .report(id, code): return String(format: L10n.string("手柄未返回预期的报告 0x%02X（0x%08X）。"), id, code)
        case .layout: return L10n.string("此手柄返回了未识别的配对表格式。")
        }
    }
}

enum USBPairingReader {
    // Use registry entry IDs to distinguish multiple pads and reconnects.
    static func devices(usbOnly: Bool = true) -> [(id: UInt64, device: IOHIDDevice)] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        var query: [String: Any] = [kIOHIDVendorIDKey: 0x054c, kIOHIDProductIDKey: 0x0ce6,
                                    kIOHIDPrimaryUsagePageKey: 1, kIOHIDPrimaryUsageKey: 5]
        if usbOnly { query[kIOHIDTransportKey] = "USB" }
        IOHIDManagerSetDeviceMatching(manager, query as CFDictionary)
        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        return devices.compactMap { device in
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id) == KERN_SUCCESS else { return nil }
            return (id, device)
        }.sorted { $0.id < $1.id }
    }

    static func read(_ device: IOHIDDevice) throws -> USBPairingTable {
        guard IOHIDDeviceOpen(device, 0) == kIOReturnSuccess else { throw PairingReadError.busy }
        defer { IOHIDDeviceClose(device, 0) }
        return try readOpen(device)
    }

    static func readOpen(_ device: IOHIDDevice) throws -> USBPairingTable {
        func get(_ id: Int, length: Int) throws -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: length), count = length
            let status = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, id, &bytes, &count)
            guard status == kIOReturnSuccess, count == length else { throw PairingReadError.report(id, status) }
            return bytes
        }
        let identity = try get(0x09, length: 20)
        let report = try get(0x0b, length: 42)
        guard let table = USBPairingTable(report: report, identity: identity) else { throw PairingReadError.layout }
        return table
    }
}

struct BluetoothNames {
    var local: String?
    var peers: [String: String] = [:]
    var dualSenseAddresses: [String] = []

    init(data: Data) {
        guard let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let adapters = document["SPBluetoothDataType"] as? [[String: Any]] else { return }
        for adapter in adapters {
            if let info = adapter["controller_properties"] as? [String: Any],
               let address = info["controller_address"] as? String { local = Self.normalize(address) }
            for group in ["device_connected", "device_not_connected"] {
                for device in adapter[group] as? [[String: [String: Any]]] ?? [] {
                    for (name, info) in device {
                        if let address = info["device_address"] as? String {
                            let mac = Self.normalize(address)
                            peers[mac] = name
                            if (info["device_vendorID"] as? String)?.lowercased() == "0x054c",
                               (info["device_productID"] as? String)?.lowercased() == "0x0ce6" {
                                dualSenseAddresses.append(mac)
                            }
                        }
                    }
                }
            }
        }
    }
    static func normalize(_ value: String) -> String {
        value.replacingOccurrences(of: "-", with: ":").uppercased()
    }
    static func load() -> Self {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json", "-timeout", "5"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return Self(data: Data()) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Self(data: data)
    }
    func label(_ address: String?) -> String {
        guard let address else { return "无设备地址" }
        if address == local { return "这台 Mac" }
        return peers[address] ?? "未知名称"
    }
}

import SwiftUI

enum DeviceIcon: String, Codable, CaseIterable, Identifiable {
    case desktop, laptop, console, tablet, phone, tv, tabletRemote, computer, headset, other
    var id: Self { self }
    var symbol: String {
        switch self {
        case .desktop: return "desktopcomputer"
        case .laptop: return "laptopcomputer"
        case .console: return "gamecontroller.fill"
        case .tablet: return "ipad"
        case .phone: return "iphone"
        case .tv: return "tv"
        case .tabletRemote: return "appletv"
        case .computer: return "macmini"
        case .headset: return "headphones"
        case .other: return "dot.radiowaves.left.and.right"
        }
    }
    var title: String {
        switch self {
        case .desktop: return "台式机"
        case .laptop: return "笔记本"
        case .console: return "游戏机"
        case .tablet: return "平板"
        case .phone: return "手机"
        case .tv: return "电视"
        case .tabletRemote: return "机顶盒"
        case .computer: return "迷你主机"
        case .headset: return "耳机"
        case .other: return "其他"
        }
    }
}

struct LibraryDevice: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String?
    var systemName: String?
    var address: String?
    var icon = DeviceIcon.other
    // User's intended shortcut, shared across pads. USB row indices are independent.
    var preferredButton: Slot?
    // Removed entries have no visible address. The marker survives offline edits and re-pairing.
    var removal: RemovalMarker?
    var libraryAddress: String? { address ?? removal?.address }
    var isRemoved: Bool { address == nil && removal != nil }
    var title: String { name ?? systemName ?? "待命名设备" }
}

struct RemovalMarker: Codable, Equatable {
    let address: String
    let token: String
    var observations: [UUID]?

    init(address: String, after previous: RemovalMarker?, now: Date, observations: [UUID]) {
        self.observations = observations.sorted { $0.uuidString < $1.uuidString }
        let clock = Int64(now.timeIntervalSince1970 * 1000)
        let tick = max(clock, (previous?.tick ?? 0) + 1)
        self.address = address
        token = String(format: "%016lld", tick) + "-" + UUID().uuidString
    }
    init?(address: String, token: String) {
        guard token.count == 53, token.dropFirst(16).first == "-",
              token.prefix(16).allSatisfy({ $0.isASCII && $0.isNumber }),
              UUID(uuidString: String(token.dropFirst(17))) != nil else { return nil }
        self.address = address
        self.token = token
    }
    var tick: Int64 { Int64(token.prefix(16)) ?? 0 }
}

@MainActor
final class DeviceLibrary: ObservableObject {
    @Published private(set) var entries: [LibraryDevice] = []
    var devices: [LibraryDevice] { entries.filter { !$0.isRemoved } }
    @Published private(set) var error: String?
    private let file: URL
    private var loadFailed = false

    init(file: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DualSenseDesk/devices.json")) {
        self.file = file
        do {
            let saved = try JSONDecoder().decode([LibraryDevice].self, from: Data(contentsOf: file))
            let addresses = saved.compactMap(\.libraryAddress)
            guard Set(saved.map(\.id)).count == saved.count, Set(addresses).count == addresses.count,
                  saved.allSatisfy({ entry in
                      guard let marker = entry.removal else { return true }
                      return RemovalMarker(address: marker.address, token: marker.token) != nil &&
                          (entry.address == nil || entry.address == marker.address)
                  }), addresses.allSatisfy({ Self.address($0) == $0 }) else { throw CocoaError(.fileReadCorruptFile) }
            entries = saved
        } catch let e as CocoaError where e.code == .fileReadNoSuchFile {
            // First run starts with an empty library.
        } catch {
            loadFailed = true
            self.error = L10n.string("设备库读取失败，已暂停写入") + " · " + error.localizedDescription
        }
    }

    static func address(_ input: String) -> String? {
        let value = BluetoothNames.normalize(input.trimmingCharacters(in: .whitespacesAndNewlines))
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6, parts.allSatisfy({ $0.count == 2 && $0.utf8.allSatisfy {
            (48...57).contains($0) || (65...70).contains($0)
        } }), value != "00:00:00:00:00:00", value != "FF:FF:FF:FF:FF:FF" else { return nil }
        return value
    }

    func lookup(_ address: String) -> LibraryDevice? { devices.first { $0.address == address } }

    @discardableResult
    private func save(_ next: [LibraryDevice]) -> Bool {
        guard !loadFailed else { return false }
        do {
            let data = try JSONEncoder().encode(next)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            entries = next
            error = nil
            return true
        } catch {
            self.error = L10n.string("设备库保存失败") + " · " + error.localizedDescription
            return false
        }
    }

    var canSync: Bool { !loadFailed }
    func mergeDevices(_ incoming: [LibraryDevice]) -> Bool {
        var next=entries
        for device in incoming {
            if let i=next.firstIndex(where:{ $0.libraryAddress==device.libraryAddress }) { next[i]=device }
            else { next.append(device) }
        }
        return next==entries || save(next)
    }
    var removalTokens: [String:String] {
        Dictionary(uniqueKeysWithValues: entries.compactMap { $0.removal.map { ($0.address, $0.token) } })
    }

    func observe(_ addresses: [String], names: BluetoothNames, removalTokensAtRead: [String:String] = [:]) {
        var next = entries
        for address in Set(addresses).sorted() {
            guard Self.address(address) == address else { continue }
            let hint = address == names.local ? "这台 Mac" : names.peers[address]
            if let i = next.firstIndex(where: { $0.libraryAddress == address }) {
                if next[i].isRemoved, let marker = next[i].removal {
                    guard removalTokensAtRead[address] == marker.token else { continue }
                    next[i] = LibraryDevice(address: address, icon: address == names.local ? .desktop : .other, removal: marker)
                }
                if let hint { next[i].systemName = hint }
            } else {
                next.append(LibraryDevice(systemName: hint, address: address, icon: address == names.local ? .desktop : .other))
            }
        }
        if next != entries { save(next) }
    }

    func remove(_ device: LibraryDevice, report: DeviceRemovalReport) -> Bool {
        guard report.allowed, report.address == device.address, let address = device.address,
              let index = entries.firstIndex(of: device) else { return false }
        let marker = RemovalMarker(address: address, after: device.removal, now: Date(), observations: report.observationIDs)
        var next = entries
        next[index] = LibraryDevice(removal: marker)
        return save(next)
    }

    // The optional source is an observed, unnamed address being claimed by a
    // pre-registered device. Preserve the planned record's identity in one save.
    func register(_ draft: LibraryDevice, claiming source: UUID? = nil) -> Bool {
        var device = draft
        device.name = draft.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let name = device.name, !name.isEmpty else { error = L10n.string("请输入设备名称。"); return false }
        if let raw = device.address {
            guard let value = Self.address(raw) else { error = L10n.string("请输入六组十六进制蓝牙地址。"); return false }
            device.address = value
        }
        var next = entries
        if let address = device.address, let existing = next.first(where: { $0.libraryAddress == address }),
           existing.isRemoved || (existing.removal != device.removal && source != existing.id) {
            error = L10n.string("设备信息已变化，请重新打开。"); return false
        }
        if let source {
            guard let observed = next.first(where: { $0.id == source }), observed.name == nil,
                  let addr = observed.address, addr == device.address,
                  let pending = next.first(where: { $0.id == device.id }), pending.address == nil else {
                error = L10n.string("设备信息已变化，请重新打开。"); return false
            }
            device.systemName = observed.systemName
            device.removal = observed.removal
            next.removeAll { $0.id == source }
        }
        if let old = next.first(where: { $0.id == device.id }), let address = old.address, address != device.address {
            error = L10n.string("已有设备的地址固定；新地址请单独登记。"); return false
        }
        if let address = device.address, next.contains(where: { $0.address == address && $0.id != device.id }) {
            error = L10n.string("这个地址已在设备库，请从该地址的条目编辑或关联。"); return false
        }
        if let index = next.firstIndex(where: { $0.id == device.id }) { next[index] = device }
        else { next.append(device) }
        return save(next)
    }
}

import SwiftUI

struct DeviceRemovalReport {
    let address: String
    let uses: [(controller: String, slot: Int)]
    let unread: [String]
    let observationIDs: [UUID]
    let valid: Bool
    var allowed: Bool { valid && uses.isEmpty && unread.isEmpty }
}

@MainActor
final class Store: ObservableObject {
    @Published private(set) var book: Notebook
    @Published var selected: UUID {
        didSet { defaults.set(selected.uuidString, forKey: "selectedController") }
    }
    @Published var error: String?
    private let file: URL
    private let defaults: UserDefaults
    private var blocked = false
    var profile: PadProfile { book.profiles.first { $0.id == selected } ?? book.profiles[0] }

    init(file: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DualSenseDesk/slots.json"), defaults: UserDefaults = .standard) {
        self.file = file
        self.defaults = defaults
        let loaded: Notebook
        do { loaded = try Notebook.load(file) }
        catch {
            loaded = .fresh
            blocked = true
            self.error = L10n.string("无法读取已有记录，已暂停保存。") + "\n\(file.path)\n\(error.localizedDescription)"
        }
        book = loaded
        let last = defaults.string(forKey: "selectedController")
        selected = loaded.profiles.first { $0.id.uuidString == last }?.id ?? loaded.profiles[0].id
    }

    @discardableResult
    private func change(_ edit: (inout Notebook) -> Void) -> Bool {
        guard !blocked else { error = L10n.string("请先恢复槽位记录文件，再重启应用。"); return false }
        var next = book
        edit(&next)
        do {
            try next.save(file)
            book = next
            error = nil
            return true
        }
        catch { self.error = error.localizedDescription; return false }
    }

    func add(_ name: String) -> Bool {
        let pad = PadProfile(id: UUID(), name: name)
        guard change({ $0.profiles.append(pad) }) else { return false }
        selected = pad.id
        return true
    }
    var canSync: Bool { !blocked }
    var currentReadings: [String: [USBReading]] {
        let groups = Dictionary(grouping: book.usbReadings ?? [], by: \.controller)
        return groups.mapValues { readings in
            let replaced = Set(readings.flatMap { $0.predecessors ?? [] })
            let remaining = readings.filter { !replaced.contains($0.id) }
            let modern = remaining.filter { $0.predecessors != nil }
            // Pre-0.6 snapshots only recorded the time. Keep their existing ordering.
            let legacy = remaining.filter { $0.predecessors == nil }.max {
                ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString)
            }
            return (legacy.map { [$0] } ?? []) + modern.sorted {
                ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString)
            }
        }
    }

    // Include unseen legacy rows in the first USB verification after upgrading.
    func predecessors(for controller: String) -> [UUID] {
        let history = (book.usbReadings ?? []).filter { $0.controller == controller }
        let replaced = Set(history.flatMap { $0.predecessors ?? [] })
        return history.map(\.id).filter { !replaced.contains($0) }
    }

    func removalReport(address: String, known: [String]) -> DeviceRemovalReport {
        let current = currentReadings
        var uses: [(controller: String, slot: Int)] = []
        var unread: [String] = []
        for id in Set(known).union(current.keys).sorted() {
            guard let rows = current[id], !rows.isEmpty, DeviceLibrary.address(id) == id,
                  rows.allSatisfy({ $0.addresses.count == 4 &&
                    $0.addresses.compactMap({ $0 }).allSatisfy({ DeviceLibrary.address($0) == $0 }) }) else {
                unread.append(id)
                continue
            }
            for slot in 0..<4 where rows.contains(where: { $0.addresses[slot] == address }) {
                uses.append((id, slot + 1))
            }
        }
        return DeviceRemovalReport(address: address, uses: uses, unread: unread,
                                   observationIDs: current.values.flatMap { $0.map(\.id) },
                                   valid: canSync && error == nil && DeviceLibrary.address(address) == address)
    }

    func hasNewBinding(_ marker: RemovalMarker) -> Bool {
        let current = currentReadings.values.flatMap { $0 }.filter { $0.addresses.contains(marker.address) }
        guard !current.isEmpty else { return false }
        let frontier = Set(marker.observations ?? [])
        let history = Dictionary(grouping: book.usbReadings ?? [], by: \.id)
        for reading in current {
            if reading.observedRemovalTokens?.contains(marker.token) == true { return true }
            var pending = reading.predecessors ?? []
            var visited = Set<UUID>()
            while let id = pending.popLast() {
                if frontier.contains(id) { return true }
                if visited.insert(id).inserted { pending += history[id]?.first?.predecessors ?? [] }
            }
        }
        return false
    }

    func mergeReadings(_ readings:[USBReading]) -> Bool {
        let current=book.usbReadings ?? []
        let ids=Set(current.map(\.id))
        let added=readings.filter { !ids.contains($0.id) }
        guard !added.isEmpty else {return true}
        return change { $0.usbReadings=(current+added).sorted { ($0.date,$0.id.uuidString) < ($1.date,$1.id.uuidString) } }
    }
    func recordUSB(_ tables: [USBPairingTable], onAttach: Bool = false, removalTokens: [String:String] = [:]) {
        let saved = book.usbReadings ?? []
        let changed = tables.filter { table in
            onAttach || saved.last(where: { $0.controller == table.controller })?.addresses != table.addresses
        }
        guard !changed.isEmpty else { return }
        let date = Date()
        _ = change { book in
            book.usbReadings = saved + changed.map {
                USBReading(controller: $0.controller, date: date, addresses: $0.addresses,
                           predecessors: predecessors(for: $0.controller),
                           observedRemovalTokens: $0.addresses.compactMap { $0.flatMap { removalTokens[$0] } })
            }
        }
    }
    func update(_ id: UUID, _ edit: (inout PadProfile) -> Void) -> Bool {
        guard let index = book.profiles.firstIndex(where: { $0.id == id }) else { return false }
        return change { edit(&$0.profiles[index]) }
    }
}

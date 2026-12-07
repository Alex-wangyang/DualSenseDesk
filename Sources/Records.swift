import Foundation

enum Slot: Int, Codable, CaseIterable, Identifiable {
    case triangle = 1, circle, cross, square
    var id: Int { rawValue }
    var symbol: String { ["△", "○", "×", "□"][rawValue - 1] }
}

enum Evidence: String, Codable {
    case manual, bluetooth
    var label: String { self == .manual ? "手动确认" : "本机蓝牙重连" }
}

struct Entry: Codable, Equatable {
    var name: String
    var evidence: Evidence
    var confirmed: Date
}

struct PadProfile: Codable, Identifiable {
    let id: UUID
    var name: String
    var address: String?
    var records: [Int: Entry] = [:]
}

// A qualifying edge belongs to the chosen address and this short observation window.
// An already-connected device must disconnect first. A missing sample is not a disconnect.
struct ReconnectWatch {
    let address: String
    let deadline: Date
    private var sawDisconnected: Bool
    init(address: String, connected: Bool, now: Date) {
        self.address = address
        self.deadline = now.addingTimeInterval(90)
        self.sawDisconnected = !connected
    }
    mutating func observe(address: String, connected: Bool?, now: Date) -> Bool {
        guard now < deadline, address == self.address, let connected else { return false }
        if !connected { sawDisconnected = true }
        return connected && sawDisconnected
    }
}

struct USBReading: Codable, Identifiable, Equatable {
    var id = UUID()
    let controller: String
    let date: Date
    let addresses: [String?]
    // A successful attachment supersedes only the observations already seen on this Mac.
    var predecessors: [UUID]?
    var observedRemovalTokens: [String]?
}

struct Notebook: Codable {
    var profiles: [PadProfile]
    var usbReadings: [USBReading]?
    static var fresh: Self {
        Self(profiles: [PadProfile(id: UUID(), name: "我的 DualSense")])
    }
    static func load(_ url: URL) throws -> Self {
        do {
            let book = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
            guard !book.profiles.isEmpty, Set(book.profiles.map(\.id)).count == book.profiles.count
            else { throw CocoaError(.fileReadCorruptFile) }
            return book
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile { return .fresh }
    }
    func save(_ url: URL) throws {
        let data = try JSONEncoder().encode(self)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

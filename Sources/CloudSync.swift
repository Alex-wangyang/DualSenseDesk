import Foundation
import SwiftUI

// Each change gets a new immutable file. Offline Macs therefore never replace each other's files.
struct CloudState: Equatable {
    var fields: [String:String] = [:]
    var readings: [UUID:USBReading] = [:]
}
struct CloudChange: Codable {
    var version = 1
    var sequence: Int
    var id = UUID()
    var fields: [String:String]
    var readings: [USBReading]
}
struct CloudArchive {
    var state = CloudState()
    var sequence = 0
    init(_ changes: [CloudChange]) {
        for change in changes.sorted(by:{ ($0.sequence,$0.id.uuidString) < ($1.sequence,$1.id.uuidString) }) {
            sequence = max(sequence,change.sequence)
            state.fields.merge(change.fields) { _, newest in newest }
            for r in change.readings { state.readings[r.id] = r }
        }
    }
    func change(from local:CloudState, baseline:[String:String]?) -> CloudChange? {
        let writes = local.fields.filter { key, value in
            guard let remote = state.fields[key] else { return true }
            return remote != value && baseline != nil && baseline?[key] != value
        }
        let newRows = local.readings.values.filter { state.readings[$0.id] == nil }
        guard !writes.isEmpty || !newRows.isEmpty else { return nil }
        return CloudChange(sequence:sequence + 1,fields:writes,readings:newRows)
    }
}

enum SyncIssue: Error { case driveUnavailable, downloading, invalidFile, localStorage }

enum CloudFiles {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/DualSense Desk",isDirectory:true)
    }
    static func load(at folder:URL, requireCloud:Bool = true) throws -> CloudArchive {
        let fm = FileManager.default
        if requireCloud && !fm.isUbiquitousItem(at:folder.deletingLastPathComponent()) { throw SyncIssue.driveUnavailable }
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        let urls = try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.ubiquitousItemDownloadingStatusKey])
        var changes: [CloudChange] = []
        for url in urls {
            let name = url.lastPathComponent
            if name.hasPrefix(".change-") && name.hasSuffix(".json.icloud") {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                try fm.startDownloadingUbiquitousItem(at:folder.appendingPathComponent(real))
                throw SyncIssue.downloading
            }
            guard name.hasPrefix("change-"), url.pathExtension == "json" else { continue }
            if try url.resourceValues(forKeys:[.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus == .notDownloaded {
                try fm.startDownloadingUbiquitousItem(at:url)
                throw SyncIssue.downloading
            }
            var error: NSError?
            var decoded: Result<CloudChange,Error>?
            NSFileCoordinator().coordinate(readingItemAt:url,options:.withoutChanges,error:&error) { item in
                decoded = Result { try JSONDecoder().decode(CloudChange.self,from:Data(contentsOf:item)) }
            }
            if let error { throw error }
            guard let change = try decoded?.get(), change.version == 1, (1..<Int.max).contains(change.sequence),
                  change.readings.allSatisfy({ r in r.addresses.count == 4 && validAddress(r.controller) && r.addresses.compactMap({$0}).allSatisfy(validAddress) }) else {
                throw SyncIssue.invalidFile
            }
            changes.append(change)
        }
        return CloudArchive(changes)
    }
    static func validAddress(_ raw:String)->Bool {
        raw.range(of:"^([0-9A-F]{2}:){5}[0-9A-F]{2}$",options:.regularExpression) != nil
    }
    static func write(_ change:CloudChange, to folder:URL) throws {
        let url=folder.appendingPathComponent("change-\(change.id.uuidString).json")
        var error:NSError?, result:Result<Void,Error>?
        let encoder=JSONEncoder(); encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        let data=try encoder.encode(change)
        NSFileCoordinator().coordinate(writingItemAt:url,options:[],error:&error) { item in
            result=Result { try data.write(to:item,options:.atomic) }
        }
        if let error { throw error }
        guard let result else { throw SyncIssue.invalidFile }
        try result.get()
    }
}

@MainActor
final class CloudSync: ObservableObject {
    @Published private(set) var status = "等待同步"
    @Published private(set) var detail: String?
    @Published private(set) var busy = false
    @Published private(set) var removalError: String?
    private let defaults:UserDefaults
    private let folder:URL
    private let requireCloud:Bool
    private let computerName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
    init(defaults:UserDefaults = .standard, folder:URL = CloudFiles.folder, requireCloud:Bool = true) {
        self.defaults=defaults; self.folder=folder; self.requireCloud=requireCloud
    }

    private var monitor:Task<Void,Never>?
    func start(_ prefs:Preferences,_ store:Store,_ library:DeviceLibrary,_ pads:PadCollection) {
        guard monitor == nil else { return }
        monitor=Task {
            while !Task.isCancelled {
                prefs.discoverExistingFolder(folder)
                await run(prefs,store,library,pads)
                do {try await Task.sleep(nanoseconds:5_000_000_000)} catch {return}
            }
        }
    }
    private func snapshot(_ prefs:Preferences,_ store:Store,_ library:DeviceLibrary,_ pads:PadCollection) -> CloudState {
        var s=CloudState()
        s.fields["language"]=prefs.explicitLanguage; s.fields["theme"]=prefs.explicitTheme
        for id in pads.known { s.fields["pad/"+id] = "1" }
        for (id,value) in prefs.finishes { s.fields["finish/"+id]=value }
        for d in library.entries {
            if let marker = d.removal {
                let ids = (marker.observations ?? []).map(\.uuidString)
                s.fields["removed/"+marker.address+"/"+marker.token] = ids.isEmpty ? "1" : ids.joined(separator: ",")
            }
            guard let a=d.address else { continue }
            let k="device/"+a+"/" + (d.removal.map { $0.token + "/" } ?? "")
            s.fields[k+"icon"]=d.icon.rawValue
            // A system-generated local host label must identify the original Mac on its peers.
            s.fields[k+"systemName"]=d.systemName == "这台 Mac" ? computerName : d.systemName
            s.fields[k+"name"]=(d.name == "这台 Mac" && d.systemName == "这台 Mac") ? computerName : d.name
            s.fields[k+"button"]=d.preferredButton.map{String($0.rawValue)}
        }
        for r in store.book.usbReadings ?? [] {s.readings[r.id]=r}
        return s
    }
    func removeDevice(_ device: LibraryDevice, _ prefs: Preferences, _ store: Store,
                      _ library: DeviceLibrary, _ pads: PadCollection) async -> Bool {
        removalError = nil
        if prefs.syncEnabled {
            while busy {
                do { try await Task.sleep(nanoseconds: 50_000_000) } catch { return false }
            }
            guard await run(prefs,store,library,pads) else {
                removalError = L10n.string(status)
                return false
            }
        }
        guard let address = device.address, library.canSync, pads.failures.isEmpty,
              library.remove(device, report: store.removalReport(address: address, known: pads.known)) else {
            removalError = library.error ?? L10n.string("设备信息已变化，请重新打开。")
            return false
        }
        if prefs.syncEnabled { await run(prefs,store,library,pads) }
        if library.lookup(address) != nil {
            removalError = L10n.string("设备信息已变化，请重新打开。")
            return false
        }
        return true
    }

    // The greatest deletion token selects a fresh namespace for all later edits.
    // Legacy fields and edits from an offline Mac can never repopulate that namespace.
    private func mergeLibrary(_ fields: [String:String], store: Store,
                              library: DeviceLibrary) throws {
        var markers: [String:RemovalMarker] = [:]
        var addresses = Set<String>()
        for key in fields.keys {
            let parts = key.components(separatedBy: "/")
            guard parts.count >= 3 else { continue }
            let address = parts[1]
            if parts[0] == "removed" {
                guard parts.count == 3, let value = fields[key], DeviceLibrary.address(address) == address,
                      var marker = RemovalMarker(address: address, token: parts[2]) else { throw SyncIssue.invalidFile }
                if value != "1" {
                    let ids = value.components(separatedBy: ",")
                    let parsed = ids.compactMap(UUID.init(uuidString:))
                    guard parsed.count == ids.count else { throw SyncIssue.invalidFile }
                    marker.observations = parsed
                }
                if marker.token > (markers[address]?.token ?? "") { markers[address] = marker }
                addresses.insert(address)
            } else if parts[0] == "device", parts.last == "icon", DeviceLibrary.address(address) == address {
                addresses.insert(address)
            }
        }
        let existing = Dictionary(uniqueKeysWithValues: library.entries.compactMap { entry in
            entry.libraryAddress.map { ($0, entry) }
        })
        var devices: [LibraryDevice] = []
        for address in addresses.sorted() {
            let marker = markers[address]
            let old = existing[address]
            let prefix = "device/" + address + "/" + (marker.map { $0.token + "/" } ?? "")
            if let icon = fields[prefix + "icon"].flatMap(DeviceIcon.init(rawValue:)) {
                var device = LibraryDevice(address: address, removal: marker)
                if let old, old.removal == marker, old.address == address { device = old }
                let localHint = device.systemName == "这台 Mac" && fields[prefix+"systemName"] == computerName
                let localName = localHint && device.name == "这台 Mac" && fields[prefix+"name"] == computerName
                device.systemName = localHint ? device.systemName : fields[prefix+"systemName"]
                device.name = localName ? device.name : fields[prefix+"name"]
                device.icon = icon
                device.preferredButton = fields[prefix+"button"].flatMap(Int.init).flatMap(Slot.init(rawValue:))
                devices.append(device)
            } else if let marker {
                let observedAgain = store.hasNewBinding(marker)
                if observedAgain { devices.append(LibraryDevice(address: address, removal: marker)) }
                else if old?.removal != marker || old?.isRemoved != true { devices.append(LibraryDevice(removal: marker)) }
            }
        }
        guard library.mergeDevices(devices) else { throw SyncIssue.localStorage }
    }

    @discardableResult
    func run(_ prefs:Preferences,_ store:Store,_ library:DeviceLibrary,_ pads:PadCollection) async -> Bool {
        guard prefs.syncEnabled, !busy else { return false }
        busy=true; defer { busy=false }
        detail=nil
        do {
            let folder=self.folder, requireCloud=self.requireCloud
            let remote = try await Task.detached(priority:.utility) { try CloudFiles.load(at:folder,requireCloud:requireCloud) }.value
            guard prefs.syncEnabled, !Task.isCancelled else {return false}
            guard store.canSync && library.canSync else { throw SyncIssue.localStorage }
            let local=snapshot(prefs,store,library,pads)
            let baseline=defaults.dictionary(forKey:"cloudAppliedFields") as? [String:String]
            var merged=remote.state
            if let change=remote.change(from:local,baseline:baseline) {
                try await Task.detached(priority:.utility) { try CloudFiles.write(change,to:folder) }.value
                guard prefs.syncEnabled, !Task.isCancelled, local == snapshot(prefs,store,library,pads) else { status="同步未完成，将自动重试"; return false }
                merged.fields.merge(change.fields) { _,new in new }
                for r in change.readings {merged.readings[r.id]=r}
            }
            guard store.mergeReadings(Array(merged.readings.values)) else {throw SyncIssue.localStorage}
            let f=merged.fields
            var known:[String]=[]
            var finishes=prefs.finishes
            for (key,value) in f {
                let parts=key.components(separatedBy:"/")
                guard parts.count>=2, DeviceLibrary.address(parts[1]) == parts[1] else {continue}
                let id=parts[1]
                if parts[0]=="pad" {known.append(id)}
                if parts[0]=="finish",value.range(of:"^[0-9A-Fa-f]{6}$",options:.regularExpression) != nil {finishes[id]=value}
            }
            try mergeLibrary(f, store: store, library: library)
            pads.remember(known + merged.readings.values.map(\.controller))
            if finishes != prefs.finishes {prefs.finishes=finishes}
            if let s=f["language"].flatMap(UILanguage.init(rawValue:)), prefs.explicitLanguage != s.rawValue {prefs.language=s}
            if let s=f["theme"].flatMap(UITheme.init(rawValue:)), prefs.explicitTheme != s.rawValue {prefs.theme=s}
            let applied=snapshot(prefs,store,library,pads).fields
            if applied != baseline {defaults.set(applied,forKey:"cloudAppliedFields")}
            status="已与本机 iCloud Drive 文件夹同步"
            return true
        } catch SyncIssue.downloading {status="正在从 iCloud 下载"}
        catch SyncIssue.driveUnavailable {status="请在系统设置中开启 iCloud Drive"}
        catch SyncIssue.localStorage {status="请检查本地数据文件"}
        catch {status="同步未完成，将自动重试"; detail=error.localizedDescription}
        return false
    }
}

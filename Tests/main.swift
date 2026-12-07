import Foundation

let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: dir) }
let file = dir.appendingPathComponent("slots.json")
var book = try Notebook.load(file)
precondition(book.profiles.count == 1 && book.profiles[0].records.isEmpty)
precondition(Slot.allCases.map(\.symbol) == ["△", "○", "×", "□"])
let now = Date(timeIntervalSince1970: 1_700_000_000)
let second = PadProfile(id: UUID(), name: "第二只手柄")
book.profiles.append(second)
for slot in Slot.allCases {
    book.profiles[0].records[slot.rawValue] = Entry(name: slot.symbol, evidence: .manual, confirmed: now)
}
book.profiles[1].records[1] = Entry(name: "Mac", evidence: .bluetooth, confirmed: now)
book.profiles[1].address = "aa"
try book.save(file)
var reloaded = try Notebook.load(file)
precondition(reloaded.profiles[1].records[1]?.evidence == .bluetooth)
precondition(reloaded.profiles[1].address == "aa")
precondition(reloaded.profiles[0].records == book.profiles[0].records)
reloaded.profiles[1].records.removeValue(forKey: 1)
try reloaded.save(file)
let cleared = try Notebook.load(file)
precondition(cleared.profiles[1].records.isEmpty && cleared.profiles[0].records.count == 4)
try Data("broken".utf8).write(to: file)
do { _ = try Notebook.load(file); fatalError("Accepted corrupt file") } catch {}
var w = ReconnectWatch(address: "aa", connected: true, now: now)
precondition(!w.observe(address: "aa", connected: true, now: now))
precondition(!w.observe(address: "aa", connected: nil, now: now))
precondition(!w.observe(address: "aa", connected: true, now: now))
precondition(!w.observe(address: "other", connected: false, now: now))
precondition(!w.observe(address: "aa", connected: true, now: now))
precondition(!w.observe(address: "aa", connected: false, now: now))
precondition(!w.observe(address: "other", connected: true, now: now))
precondition(w.observe(address: "aa", connected: true, now: now))
let start = ReconnectWatch(address: "aa", connected: false, now: now)
var offline = start
precondition(offline.observe(address: "aa", connected: true, now: now))
precondition(!offline.observe(address: "aa", connected: true, now: now.addingTimeInterval(90)))
print("PASS: slot mapping, persistence, profile isolation, clearing, corrupt data, reconnect identity, timeout")

@MainActor
func verifyStore() throws {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let location = dir.appendingPathComponent("store/slots.json")
    let store = Store(file: location, defaults: defaults)
    let first = store.selected
    precondition(store.add("Pad B") && store.selected != first)
    let id = store.selected
    precondition(store.update(id) {
        $0.address = "pad-b"
        $0.records[1] = Entry(name: "Mac", evidence: .bluetooth, confirmed: now)
    })
    let reopened = Store(file: location, defaults: defaults)
    precondition(reopened.selected == id && reopened.profile.address == "pad-b")
    precondition(reopened.update(id) { $0.address = nil })
    precondition(reopened.profile.records[1]?.name == "Mac" && reopened.profile.address == nil)
    let failureTarget = dir.appendingPathComponent("transient")
    let retry = Store(file: failureTarget, defaults: defaults)
    try FileManager.default.createDirectory(at: failureTarget, withIntermediateDirectories: true)
    precondition(!retry.add("Attempt") && retry.error != nil && retry.book.profiles.count == 1)
    try FileManager.default.removeItem(at: failureTarget)
    precondition(retry.add("Retry") && retry.error == nil)
    let corrupt = Store(file: file, defaults: defaults)
    precondition(!corrupt.add("Can’t overwrite") && corrupt.error != nil)
    let original = try Data(contentsOf: file)
    precondition(original == Data("broken".utf8))
}
try verifyStore()
print("PASS: store relaunch, selection, unlink without data loss, save retry, corrupt file preservation")

// Synthetic USB fixtures. Keep real hardware addresses out of source and tests.
let pad: [UInt8] = [1, 2, 3, 4, 5, 6]
let host: [UInt8] = [11, 12, 13, 14, 15, 16]
let remote: [UInt8] = [21, 22, 23, 24, 25, 26]
let header = pad + [8, 37, 0]
let identity: [UInt8] = [9] + header + host + [0, 0, 0, 0]
var report: [UInt8] = [11] + header
report += [0] + host
report += [1] + host
report += [2] + remote
report += Array(repeating: 0, count: 11)
let actual = USBPairingTable(report: report, identity: identity)
precondition(actual?.addresses == ["10:0F:0E:0D:0C:0B","10:0F:0E:0D:0C:0B","1A:19:18:17:16:15",nil])
precondition(USBPairingTable(report: Array(report.dropLast()), identity: identity) == nil)
var mismatch = identity
mismatch[2] ^= 1
precondition(USBPairingTable(report: report, identity: mismatch) == nil)
let names = BluetoothNames(data: Data(#"{"SPBluetoothDataType":[{"controller_properties":{"controller_address":"10-0f-0e-0d-0c-0b"},"device_not_connected":[{"TV":{"device_address":"1a:19:18:17:16:15"}}]}]}"#.utf8))
precondition(names.label(actual!.addresses[0]) == "这台 Mac")
precondition(names.label(actual!.addresses[2]) == "TV")
precondition(names.label(actual!.addresses[3]) == "无设备地址")
precondition(BluetoothNames(data: Data()).label(actual!.addresses[2]) == "未知名称")
print("PASS: USB report identity and length, address byte order, duplicate hosts, absent address, local and cached names")

@MainActor
func verifyUSBHistory() throws {
    let file = dir.appendingPathComponent("history/slots.json")
    let original = Notebook.fresh
    try original.save(file)
    let store = Store(file: file)
    var otherReport = report, otherIdentity = identity
    otherReport[1] ^= 1
    otherIdentity[1] ^= 1
    let other = USBPairingTable(report: otherReport, identity: otherIdentity)!
    var rebound = report
    rebound.replaceSubrange(11..<17, with: remote)
    let updated = USBPairingTable(report: rebound, identity: identity)!
    store.recordUSB([actual!, other])
    store.recordUSB([])
    store.recordUSB([other, actual!])
    store.recordUSB([updated])
    let book = try Notebook.load(file)
    let history = book.usbReadings!
    precondition(history.map(\.controller) == [actual!.controller, other.controller, updated.controller])
    precondition(history.map(\.addresses) == [actual!.addresses, other.addresses, updated.addresses])
    precondition(book.profiles[0].id == original.profiles[0].id && book.profiles[0].records.isEmpty)
    // A new attachment is fresh hardware evidence even when all four addresses match.
    store.recordUSB([updated], onAttach: true)
    precondition(store.book.usbReadings?.count == 4 && store.book.usbReadings?.last?.id != history.last?.id)
}
try verifyUSBHistory()
print("PASS: offline USB history, per-controller deduplication, rebind and original rows preserved")

@MainActor
func verifyLibrary() throws {
    let file = dir.appendingPathComponent("library/devices.json")
    let lib = DeviceLibrary(file: file)
    let known = "10:0F:0E:0D:0C:0B", fresh = "1A:19:18:17:16:15"
    let pending = LibraryDevice(name: "Test tablet", icon: .tablet, preferredButton: .square)
    precondition(lib.register(pending))
    lib.observe([known, known], names: names)
    precondition(lib.devices.count == 2 && lib.lookup(known)?.systemName == "这台 Mac")
    let oldID = lib.lookup(known)!.id
    var edited = lib.lookup(known)!
    edited.name = "My desktop"; edited.icon = .desktop; edited.preferredButton = .triangle
    precondition(lib.register(edited))
    lib.observe([fresh], names: names)
    precondition(lib.devices.count == 3 && lib.lookup(known)?.id == oldID)
    var linked = pending
    linked.address = fresh.lowercased().replacingOccurrences(of: ":", with: "-")
    precondition(lib.register(linked, claiming: lib.lookup(fresh)!.id))
    lib.observe([fresh, known, fresh], names: names)
    let again = DeviceLibrary(file: file)
    precondition(again.devices.count == 2 && again.lookup(known)?.name == "My desktop")
    precondition(again.lookup(fresh)?.id == pending.id && again.lookup(fresh)?.icon == .tablet)
    precondition(again.lookup(fresh)?.preferredButton == .square)
    precondition(!again.register(LibraryDevice(name: "Duplicate", address: known)))
    edited.address = fresh
    precondition(!again.register(edited))
    precondition(!again.register(LibraryDevice(name: "bad", address: "not an address")))
    // The library survives returning an empty USB report and can be reopened offline.
    again.observe([], names: names)
    precondition(again.devices.count == 2)
    try Data("broken".utf8).write(to: file)
    let broken = DeviceLibrary(file: file)
    precondition(!broken.register(pending) && broken.error != nil)
    let original = try Data(contentsOf: file)
    precondition(original == Data("broken".utf8))
}
try verifyLibrary()
print("PASS: shared address book, pending device claim, rebind retention, duplicate addresses, custom labels/icons, restart and write protection")

// Start with a neutral full report; set exactly one button at a time.
func decode(_ bytes: [UInt8], bluetooth: Bool = false) -> PadInput? {
    bytes.withUnsafeBufferPointer { PadInput($0, bluetooth: bluetooth) }
}
var usb = [UInt8](repeating:0,count:64)
usb[0]=1;usb[8]=8;usb[33]=0x80;usb[37]=0x80;usb[53]=0x2a
precondition(decode(usb)?.buttons==0 && decode(usb)?.battery==100)
for (key,byte,bit) in [(0,8,5),(1,8,6),(2,8,4),(3,8,7)] + (0..<8).map({($0+4,9,$0)}) + (0..<3).map({($0+16,10,$0)}) {
    var frame=usb;frame[byte] |= UInt8(1<<bit)
    precondition(decode(frame)?.buttons == 1<<key)
}
for (hat,expected) in [(0,1<<12),(1,(1<<12)|(1<<15)),(2,1<<15),(4,1<<13),(6,1<<14)] {
    var frame=usb;frame[8]=UInt8(hat);precondition(decode(frame)?.buttons==expected)
}
usb[5]=255;usb[6]=128;usb[1]=0;usb[2]=255;usb[33]=1;usb[34]=255;usb[35]=7;usb[36]=0
let stream = decode(usb)!
precondition(stream.triggers[0]==1 && stream.sticks[0] == -1 && stream.sticks[1]==1 && stream.touches.count==1)
var bt=[UInt8]([0x31,0])+Array(usb.dropFirst())+Array(repeating:0,count:13)
precondition(decode(bt, bluetooth:true)==stream && decode(bt)==nil)
let simple:[UInt8]=[1,128,128,128,128,0x28,0,0,90,0]
precondition(decode(simple,bluetooth:true)?.buttons==1 && decode(simple,bluetooth:true)?.battery==nil)
precondition(decode(Array(usb.dropLast()))==nil)
print("PASS: USB and Bluetooth input layouts, individual buttons, diagonals, motion, touch, triggers and battery")

@MainActor
func verifyCloudSync() async throws {
    let folder=dir.appendingPathComponent("Shared Drive")
    let id="01:02:03:04:05:06", address="11:12:13:14:15:16"
    let suites=(0..<2).map { _ in "dualsense-test-"+UUID().uuidString }
    defer { for suite in suites {UserDefaults.standard.removePersistentDomain(forName:suite)} }
    let defaults=suites.map{UserDefaults(suiteName:$0)!}
    let prefs=defaults.map{Preferences(defaults:$0)}
    let pads=defaults.map{PadCollection(defaults:$0)}
    let libs=suites.map{DeviceLibrary(file:dir.appendingPathComponent($0+"/devices.json"))}
    let stores=suites.enumerated().map{Store(file:dir.appendingPathComponent($0.element+"/slots.json"),defaults:defaults[$0.offset])}
    let engines=defaults.map{CloudSync(defaults:$0,folder:folder,requireCloud:false)}
    func sync(_ i:Int) async {await engines[i].run(prefs[i],stores[i],libs[i],pads[i])}
    prefs[0].language = .english; prefs[0].theme = .dark; prefs[0].finishes[id]="AD1841"
    prefs[0].syncEnabled=true; prefs[1].syncEnabled=true
    let row=USBReading(controller:id,date:Date(),addresses:[address,nil,address,nil])
    precondition(stores[0].mergeReadings([row]))
    precondition(libs[0].register(LibraryDevice(name:"Original",address:address,icon:.laptop)))
    pads[0].remember([id])
    await sync(0); await sync(1)
    precondition(pads[1].known==[id] && pads[1].live.isEmpty && prefs[1].theme == .dark && prefs[1].language == .english)
    precondition(prefs[1].finishes[id]=="AD1841" && stores[1].book.usbReadings==[row])
    var left=libs[0].lookup(address)!, right=libs[1].lookup(address)!
    left.name="Renamed on first Mac"; right.icon = .desktop
    precondition(libs[0].register(left) && libs[1].register(right))
    prefs[1].theme = .light
    await sync(1); await sync(0); await sync(1)
    precondition(libs[1].lookup(address)?.name==left.name && libs[0].lookup(address)?.icon == .desktop)
    precondition(prefs[0].theme == .light && libs[1].devices.count==1)
    let count=try FileManager.default.contentsOfDirectory(atPath:folder.path).count
    await sync(0);await sync(1)
    let finalCount=try FileManager.default.contentsOfDirectory(atPath:folder.path).count
    precondition(finalCount==count)
    prefs[0].syncEnabled=false; prefs[0].theme = .system; await sync(0); await sync(1)
    precondition(prefs[1].theme == .light)
    prefs[0].syncEnabled = true
    let second = "02:02:03:04:05:06"
    let used = stores[0].removalReport(address: address, known: [id, second])
    precondition(used.uses.map(\.slot) == [1, 3] && used.unread == [second] && !used.allowed)
    let before = libs[0].lookup(address)!
    let denied = await engines[0].removeDevice(before,prefs[0],stores[0],libs[0],pads[0])
    precondition(!denied && libs[0].lookup(address) == before)
    let vacant = USBReading(controller:id,date:Date(),addresses:[nil,nil,nil,nil])
    precondition(stores[0].mergeReadings([vacant]))
    // A second controller appeared on the peer while the confirmation was open.
    let blocking = USBReading(controller:second,date:Date(),addresses:[nil,address,nil,nil])
    precondition(stores[1].mergeReadings([blocking]))
    await sync(1)
    precondition(stores[0].removalReport(address:address,known:pads[0].known).allowed)
    let staleConfirmation = await engines[0].removeDevice(before,prefs[0],stores[0],libs[0],pads[0])
    precondition(!staleConfirmation && stores[0].removalReport(address:address,known:pads[0].known).uses.first?.slot == 2)
    let alsoVacant = USBReading(controller:second,date:Date(),addresses:[nil,nil,nil,nil])
    precondition(stores[0].mergeReadings([alsoVacant]))
    let stalePeer = libs[1].lookup(address)!
    let removed = await engines[0].removeDevice(before,prefs[0],stores[0],libs[0],pads[0])
    precondition(removed && libs[0].devices.isEmpty && stores[0].book.usbReadings?.count == 4)
    let reopened = DeviceLibrary(file:dir.appendingPathComponent(suites[0]+"/devices.json"))
    precondition(reopened.devices.isEmpty && !reopened.register(before))
    // An offline edit of the previous incarnation cannot undo removal.
    var offlineEdit = stalePeer
    offlineEdit.name = "Obsolete name"
    precondition(libs[1].register(offlineEdit))
    await sync(1); await sync(0)
    precondition(libs.allSatisfy { $0.devices.isEmpty })
    libs[1].observe([address],names:BluetoothNames(data:Data()),removalTokensAtRead:[:])
    precondition(libs[1].devices.isEmpty && !libs[1].register(stalePeer))
    // A newly received USB reading wins even if it came through the other Mac.
    let rebound = USBReading(controller:second,date:Date(),addresses:[nil,nil,nil,address], predecessors:[blocking.id,alsoVacant.id])
    precondition(stores[1].mergeReadings([rebound]))
    await sync(1); await sync(1); await sync(0)
    for library in libs {
        let fresh = library.lookup(address)!
        precondition(fresh.name == nil && fresh.systemName == nil && fresh.icon == .other && fresh.id != before.id)
    }
    precondition(!libs[1].register(stalePeer))
    var rediscovered = libs[0].lookup(address)!
    rediscovered.name = "New binding"; rediscovered.icon = .phone
    precondition(libs[0].register(rediscovered))
    await sync(0); await sync(1)
    precondition(libs[1].lookup(address)?.name == "New binding" && libs[1].lookup(address)?.icon == .phone)
    let clearAgain = USBReading(controller:second,date:Date(),addresses:[nil,nil,nil,nil], predecessors:[blocking.id, rebound.id])
    precondition(stores[0].mergeReadings([clearAgain]))
    let removedAgain = await engines[0].removeDevice(rediscovered,prefs[0],stores[0],libs[0],pads[0])
    precondition(removedAgain && libs[0].devices.isEmpty)
    await sync(1)
    let marker = libs[1].entries.first!.removal!
    libs[1].observe([address],names:BluetoothNames(data:Data()),removalTokensAtRead:[address:marker.token])
    await sync(1); await sync(0)
    precondition(libs[0].lookup(address)?.name == nil && libs[0].lookup(address)?.id != rediscovered.id)
    print("PASS: protected slots, unread controller, confirmation recheck, durable cross-Mac deletion, stale edits, fresh USB rediscovery")
    try Data("bad".utf8).write(to:folder.appendingPathComponent("change-corrupt.json"))
    await sync(1)
    let corruptDelete = await engines[1].removeDevice(libs[1].lookup(address)!,prefs[1],stores[1],libs[1],pads[1])
    precondition(!corruptDelete && libs[1].lookup(address) != nil)
    precondition(engines[1].detail != nil && stores[1].book.usbReadings?.contains(row) == true)
}
try await verifyCloudSync()
print("PASS: fresh Mac restores without hardware, bidirectional per-field merge, settings, offline retention and corrupt data protection")

@MainActor
func verifyClockSkew() {
    let store = Store(file: dir.appendingPathComponent("skew/slots.json"))
    let controller = "20:21:22:23:24:25", address = "30:31:32:33:34:35"
    let past = now.addingTimeInterval(-86400), future = now.addingTimeInterval(86400)
    let first = USBReading(controller: controller,date: now,addresses: [nil,nil,nil,nil])
    let empty = USBReading(controller: controller,date: future,addresses: [nil,nil,nil,nil],predecessors: [first.id])
    let occupied = USBReading(controller: controller,date: past,addresses: [address,nil,nil,nil],predecessors: [first.id])
    precondition(store.mergeReadings([first,empty,occupied]))
    precondition(!store.removalReport(address:address,known:[controller]).allowed)
    let verified = USBReading(controller: controller,date: past,addresses: [nil,nil,nil,nil],
                              predecessors:store.predecessors(for:controller))
    precondition(store.mergeReadings([verified]))
    let report = store.removalReport(address:address,known:[controller])
    precondition(report.allowed && report.observationIDs == [verified.id])
    let marker = RemovalMarker(address:address,after:nil,now:now,observations:report.observationIDs)
    let delayed = USBReading(controller: controller,date: future,addresses:[address,nil,nil,nil],predecessors:[first.id])
    precondition(store.mergeReadings([delayed]) && !store.hasNewBinding(marker))
    let real = USBReading(controller: controller,date:past,addresses:[nil,address,nil,nil],
                          predecessors:store.predecessors(for:controller))
    precondition(store.mergeReadings([real]) && store.hasNewBinding(marker))
}
verifyClockSkew()
print("PASS: conflicting offline attachments, future-dated stale reports and causally verified USB rediscovery")

// Exercise the shipped preference writer in an isolated domain without restarting Bluetooth.
func verifyUSBPairingPreference() throws {
    precondition(USBPairingPreference.domain == "com.apple.bluetooth")
    precondition(USBPairingPreference.key == "enableGameControllerUSBBluetoothPairing")
    let domain = "local.dualsensedesk.test." + UUID().uuidString
    let key = USBPairingPreference.key as CFString
    defer {
        CFPreferencesSetValue(key, nil, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
    for enabled in [false, true, false] {
        let script = USBPairingPreference.writeScript(enabled: enabled)
        precondition(script.contains("$.kCFPreferencesAnyUser") && script.contains("$.kCFPreferencesCurrentHost"))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script
            .replacingOccurrences(of: USBPairingPreference.domain, with: domain)
            .replacingOccurrences(of: "$.kCFPreferencesAnyUser", with: "$.kCFPreferencesCurrentUser")]
        try process.run()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0)
        precondition(CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost))
        let value = CFPreferencesCopyValue(key, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        precondition((value as? NSNumber)?.boolValue == enabled)
    }
}
try verifyUSBPairingPreference()
print("PASS: USB auto-pairing preference domain, scope, both switch directions and independent readback")

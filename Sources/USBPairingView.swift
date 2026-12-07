import SwiftUI

struct USBPairingView: View {
    @ObservedObject var library: DeviceLibrary
    @ObservedObject var store: Store
    @ViewState private var editing: LibraryDevice?
    @ViewState private var generation = 0
    @ViewState private var tables: [USBPairingTable] = []
    @ViewState private var errors: [String] = []
    @ViewState private var names = BluetoothNames(data: Data())
    @ViewState private var scanned = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("手柄内的配对设备").font(.title.bold())
                Spacer()
                Button("重新读取") { generation += 1 }
            }
            if scanned && tables.isEmpty && errors.isEmpty {
                Label("用 USB 数据线接入 DualSense 即可读取。", systemImage: "cable.connector")
            }
            if !scanned { ProgressView("正在检查 USB…") }
            ForEach(Array(errors.enumerated()), id: \.offset) { Text($0.element).foregroundStyle(.secondary) }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(tables, id: \.controller) { table in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(table.addresses.indices, id: \.self) { i in
                                    if i > 0 { Divider() }
                                    let address = table.addresses[i]
                                    let device = address.flatMap(library.lookup)
                                    HStack(spacing: 12) {
                                        Text("记录 \(i + 1)").font(.caption).foregroundStyle(.secondary)
                                        DeviceBadge(icon: device?.icon ?? .other)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(device?.title ?? names.label(address)).font(.headline)
                                            if let address { Text(address).font(.caption.monospaced()).textSelection(.enabled) }
                                        }
                                        Spacer()
                                        if let slot = device?.preferredButton {
                                            Text("惯用 \(slot.symbol)").font(.callout).foregroundStyle(.secondary)
                                        }
                                        if let address {
                                            Button(device?.name == nil ? "命名或关联" : "编辑") {
                                                editing = device ?? LibraryDevice(systemName: names.peers[address], address: address)
                                            }
                                        }
                                    }.padding(.vertical, 7)
                                }
                            }.padding(.horizontal, 10)
                        } label: {
                            Label("DualSense · \(table.controller)", systemImage: "gamecontroller")
                        }
                    }
                    if !tables.isEmpty {
                        Text("行号来自 USB 报告。「惯用」是你为设备登记的组合键，同一设备出现在两行时会显示相同标注。")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let saved = store.book.usbReadings, !saved.isEmpty {
                        DisclosureGroup("已保存的 USB 记录（\(saved.count)）") {
                            ForEach(saved.reversed()) { reading in
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("DualSense · \(reading.controller)").font(.headline)
                                    Text(reading.date.formatted(date: .abbreviated, time: .standard)).font(.caption)
                                    ForEach(reading.addresses.indices, id: \.self) { index in
                                        HStack {
                                            Text("记录 \(index + 1)").foregroundStyle(.secondary)
                                            if let address = reading.addresses[index] {
                                                Text(library.lookup(address)?.title ?? "待命名设备")
                                                Text(address).font(.caption.monospaced()).textSelection(.enabled)
                                            } else { Text("无设备地址") }
                                        }
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .sheet(item: $editing) { device in DeviceEditor(library: library, initial: device) }
        .task(id: generation) {
            var previous: [UInt64]?
            while !Task.isCancelled {
                let ids = USBPairingReader.devices().map(\.id)
                if previous != ids {
                    previous = ids
                    let markers = library.removalTokens
                    let result = await Task.detached(priority: .userInitiated) {
                        let devices = USBPairingReader.devices()
                        var tables: [USBPairingTable] = [], errors: [String] = []
                        for pair in devices {
                            do { tables.append(try USBPairingReader.read(pair.device)) }
                            catch { errors.append(error.localizedDescription) }
                        }
                        return (devices.map(\.id), tables, errors, tables.isEmpty ? BluetoothNames(data: Data()) : BluetoothNames.load())
                    }.value
                    guard !Task.isCancelled else { return }
                    previous = result.0; tables = result.1; errors = result.2; names = result.3; scanned = true
                    library.observe(tables.flatMap { $0.addresses.compactMap { $0 } }, names: names, removalTokensAtRead: markers)
                    store.recordUSB(tables, onAttach: true, removalTokens: markers)
                }
                do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
            }
        }
    }
}

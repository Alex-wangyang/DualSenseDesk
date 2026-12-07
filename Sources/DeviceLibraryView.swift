import SwiftUI

struct DeviceBadge: View {
    let icon: DeviceIcon
    var body: some View {
        Image(systemName: icon.symbol)
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(Color.accentColor)
            .frame(width: 40, height: 40)
            .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct DeviceLibraryView: View {
    @ObservedObject var library: DeviceLibrary
    @ViewState private var editing: LibraryDevice?
    private var ordered: [LibraryDevice] {
        library.devices.filter { $0.address != nil }.sorted {
            let a = $0.preferredButton?.rawValue ?? 5, b = $1.preferredButton?.rawValue ?? 5
            return a == b ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : a < b
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("设备库").font(.title.bold())
                Spacer()
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260))], spacing: 12) {
                    ForEach(ordered) { device in
                        Button { editing = device } label: {
                            HStack(spacing: 12) {
                                DeviceBadge(icon: device.icon)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(verbatim:device.name ?? device.systemName ?? L10n.string("待命名设备")).font(.headline).lineLimit(1)
                                    Text(device.address ?? "待关联蓝牙地址")
                                        .font(.caption.monospaced()).foregroundStyle(.secondary)

                                }
                                Spacer()
                                Image(systemName: "pencil").foregroundStyle(.secondary)
                            }
                            .padding(12).frame(maxWidth: .infinity, minHeight: 83)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(2)
            }
        }
        .sheet(item: $editing) { device in
            DeviceEditor(library: library, initial: device)
        }
    }
}

struct DeviceEditor: View {
    @ObservedObject var library: DeviceLibrary
    let initial: LibraryDevice
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var pads: PadCollection
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var cloud: CloudSync
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name = ""
    @ViewState private var address = ""
    @ViewState private var icon: DeviceIcon = .other
    @ViewState private var button: Slot?
    @ViewState private var targetID: UUID?
    @ViewState private var targetSnapshot: LibraryDevice?
    @ViewState private var existedAtOpen = false
    @ViewState private var editorError: String?
    @ViewState private var confirmRemoval = false
    @ViewState private var removing = false
    @ViewState private var showRemovalError = false

    private var pending: [LibraryDevice] {
        library.devices.filter { $0.address == nil && $0.id != initial.id }
    }
    private var report: DeviceRemovalReport {
        store.removalReport(address: initial.address ?? "", known: pads.known)
    }
    private var storedInitial: LibraryDevice? {
        library.devices.first { $0.id == initial.id }
    }
    private var hasCurrentInitial: Bool { storedInitial == initial }
    private func finishHex(for controller: String) -> String {
        prefs.finishes[controller] ?? Finish.presets[0].hex
    }
    private func finishName(for controller: String) -> String {
        let hex = finishHex(for: controller)
        return Finish.presets.first { $0.hex.caseInsensitiveCompare(hex) == .orderedSame }?.name
            ?? L10n.string("自定义颜色")
    }
    private var displayName: String {
        initial.name ?? initial.systemName ?? L10n.string("待命名设备")
    }
    private var mayRemove: Bool {
        initial.address != nil && hasCurrentInitial && library.canSync && store.canSync &&
            report.allowed && pads.failures.isEmpty && !removing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("编辑设备").font(.title2.bold())
            if let mac = initial.address {
                LabeledContent("蓝牙地址") { Text(mac).font(.body.monospaced()).textSelection(.enabled) }
            } else {
                TextField("蓝牙地址（可等待 USB 读到后再关联）", text: $address)
                    .textFieldStyle(.roundedBorder)
            }
            if initial.address != nil && initial.name == nil && !pending.isEmpty {
                Picker("关联到", selection: $targetID) {
                    Text("单独命名").tag(UUID?.none)
                    ForEach(pending) { Text($0.title).tag(Optional($0.id)) }
                }
                .onChange(of: targetID) { id in
                    guard let id else {
                        targetSnapshot = nil
                        fill(initial)
                        return
                    }
                    guard let target = library.devices.first(where: { $0.id == id }) else {
                        editorError = L10n.string("设备信息已变化，请重新打开。")
                        return
                    }
                    targetSnapshot = target
                    fill(target)
                }
            }
            TextField("设备名称", text: $name).textFieldStyle(.roundedBorder)
            Text("设备图标").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 8) {
                ForEach(DeviceIcon.allCases) { item in
                    Button {
                        icon = item
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: item.symbol).font(.title2)
                            Text(LocalizedStringKey(item.title)).font(.caption)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(icon == item ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain).accessibilityAddTraits(icon == item ? [.isSelected] : [])
                }
            }
            if let error = editorError ?? library.error { Text(verbatim: error).font(.callout).foregroundStyle(.red) }

            if initial.address != nil {
                removalReportView
            }

            HStack {
                if initial.address != nil && hasCurrentInitial {
                    Button(role: .destructive) {
                        confirmRemoval = true
                    } label: {
                        if removing {
                            ProgressView().controlSize(.small)
                            Text("正在移除…")
                        } else {
                            Label("从设备库移除", systemImage: "trash")
                        }
                    }
                    .disabled(!mayRemove)
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction).disabled(removing)
                Button("保存") { commit() }.keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || removing)
            }
        }
        .padding(24).frame(width: 490)
        .onAppear { prepareEditor() }
        .confirmationDialog(removalTitle, isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("从设备库移除", role: .destructive) { removeDevice() }
                .disabled(!mayRemove)
            Button("取消", role: .cancel) { }
        } message: {
            Text("这会从已同步的 Mac 上移除该设备的名称和图标；不会更改手柄的物理蓝牙配对。")
        }
        .interactiveDismissDisabled(removing)
    }

    private var removalTitle: String {
        String(format: L10n.string("删除“%@”？"), displayName)
    }

    @ViewBuilder private var removalReportView: some View {
        Divider()
        VStack(alignment: .leading, spacing: 9) {
            Text("USB 配对使用情况").font(.headline)
            if !report.valid || !store.canSync || !library.canSync {
                Label("无法验证配对数据，已阻止删除。", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                if let error = store.error ?? library.error {
                    Text(verbatim: error).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }

            if !report.uses.isEmpty || !report.unread.isEmpty || !pads.failures.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if !report.uses.isEmpty {
                            Text("这些手柄仍在 USB 配对表中使用此设备：")
                                .font(.callout).foregroundStyle(.secondary)
                            ForEach(report.uses.indices, id: \.self) { index in
                                let use = report.uses[index]
                                usageRow(controller: use.controller, slot: use.slot)
                            }
                        }

                        if !report.unread.isEmpty {
                            Text("以下手柄的 USB 配对数据尚未读取：")
                                .font(.callout).foregroundStyle(.orange)
                            ForEach(report.unread, id: \.self) { controller in
                                Text(verbatim: controller).font(.caption.monospaced()).textSelection(.enabled)
                            }
                            Text("请通过 USB 连接对应手柄，等待读取完成后再重试。")
                                .font(.caption).foregroundStyle(.secondary)
                        }

                        if !pads.failures.isEmpty {
                            Text("连接中的手柄 USB 读取失败，请重新连接并等待读取完成后再重试。")
                                .font(.callout).foregroundStyle(.orange)
                            ForEach(pads.failures.keys.sorted(), id: \.self) { controller in
                                Text(verbatim: controller).font(.caption.monospaced()).textSelection(.enabled)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 132)
            }

            if report.valid && store.canSync && library.canSync &&
                report.uses.isEmpty && report.unread.isEmpty && pads.failures.isEmpty {
                Label("当前 USB 配对表中未发现此设备，可以安全删除。", systemImage: "checkmark.circle.fill")
                    .font(.callout).foregroundStyle(.green)
            }

            if showRemovalError, let error = cloud.removalError {
                Text(verbatim: error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }
            if initial.address != nil && !hasCurrentInitial {
                Text("设备信息已变化，请重新打开。")
                    .font(.callout).foregroundStyle(.red)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
    }

    private func usageRow(controller: String, slot: Int) -> some View {
        let hex = finishHex(for: controller)
        let symbol = Slot(rawValue: slot)?.symbol ?? String(slot)
        return HStack(spacing: 9) {
            Circle().fill(Color(nsColor: Finish.color(hex))).frame(width: 15, height: 15)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(finishName(for: controller))).font(.subheadline)
                Text(verbatim: controller).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            Text(verbatim: String(format: L10n.string("PS + %@"), symbol))
                .font(.callout.weight(.semibold))
                .accessibilityLabel(Text(verbatim: String(format: L10n.string("PS + %@"), symbol)))
        }
        .padding(.vertical, 4)
    }

    private func prepareEditor() {
        editorError = nil
        showRemovalError = false
        targetID = nil
        targetSnapshot = nil
        let stored = library.entries.first { $0.id == initial.id }
        existedAtOpen = stored != nil
        if let stored, stored != initial {
            editorError = L10n.string("设备信息已变化，请重新打开。")
        } else if stored == nil, let address = initial.libraryAddress,
                  library.entries.contains(where: { $0.libraryAddress == address }) {
            editorError = L10n.string("设备信息已变化，请重新打开。")
        }
        fill(initial)
        address = initial.address ?? ""
    }

    private func fill(_ device: LibraryDevice) {
        name = device.name ?? device.systemName ?? ""
        icon = device.icon
        button = device.preferredButton
    }

    private func commit() {
        guard editorError == nil else { return }
        if existedAtOpen {
            guard library.entries.first(where: { $0.id == initial.id }) == initial else {
                editorError = L10n.string("设备信息已变化，请重新打开。")
                return
            }
        } else if library.entries.contains(where: {
            $0.id == initial.id || (initial.libraryAddress != nil && $0.libraryAddress == initial.libraryAddress)
        }) {
            editorError = L10n.string("设备信息已变化，请重新打开。")
            return
        }

        var draft: LibraryDevice
        var source: UUID?
        if let targetID {
            guard let targetSnapshot, targetSnapshot.id == targetID,
                  library.devices.first(where: { $0.id == targetID }) == targetSnapshot else {
                editorError = L10n.string("设备信息已变化，请重新打开。")
                return
            }
            draft = targetSnapshot
            source = existedAtOpen ? initial.id : nil
        } else {
            draft = initial
            source = nil
        }
        draft.name = name
        draft.icon = icon
        draft.preferredButton = button
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.address = text.isEmpty ? nil : text
        if initial.address == nil, existedAtOpen,
           let normalized = DeviceLibrary.address(text), let found = library.lookup(normalized), found.name == nil {
            source = found.id
        }
        if library.register(draft, claiming: source) { dismiss() }
    }

    private func removeDevice() {
        guard mayRemove, let address = initial.address,
              library.entries.first(where: { $0.id == initial.id }) == initial,
              DeviceLibrary.address(address) == address else {
            editorError = L10n.string("设备信息已变化，请重新打开。")
            return
        }
        confirmRemoval = false
        showRemovalError = false
        removing = true
        Task {
            let success = await cloud.removeDevice(initial, prefs, store, library, pads)
            removing = false
            if success {
                dismiss()
            } else {
                showRemovalError = true
                if library.devices.first(where: { $0.id == initial.id }) != initial {
                    editorError = L10n.string("设备信息已变化，请重新打开。")
                }
            }
        }
    }
}

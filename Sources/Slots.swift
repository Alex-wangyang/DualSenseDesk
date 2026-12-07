import SwiftUI

private enum Action: String, CaseIterable, Identifiable {
    case identify = "识别已有槽位"
    case record = "手动记录"
    case pair = "重新配对"
    var id: Self { self }
}

struct SlotEditor: View {
    @ObservedObject var store: Store
    let profile: PadProfile
    let slot: Slot
    @Environment(\.dismiss) private var dismiss
    @ViewState private var action = Action.identify
    @ViewState private var name = ""
    @ViewState private var peers: [Peer] = []
    @ViewState private var address = ""
    @ViewState private var watch: ReconnectWatch?
    @ViewState private var matched = false
    @ViewState private var status = ""
    @ViewState private var paired = false
    @ViewState private var confirmClear = false
    @ViewState private var confirmUnlink = false
    private var peer: Peer? { peers.first { $0.id == address } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("PS + \(slot.symbol)　槽位 \(slot.rawValue)").font(.title.bold())
            Text(profile.name).foregroundStyle(.secondary)
            Picker("操作", selection: $action) {
                ForEach(Action.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            switch action {
            case .identify: identify
            case .pair:
                Text("拔掉 USB，关闭手柄。长按 PS + \(slot.symbol) 超过 5 秒，待指示灯双闪后，在目标设备的蓝牙设置中选择手柄。这会替换此格的原配对。")
                Toggle("我已在目标设备上完成配对", isOn: $paired)
                entryField
            case .record:
                Text("填写你已确认的设备名，记录仅保存在这台 Mac。")
                entryField
            }
            if let error = store.error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            Divider()
            HStack {
                if profile.records[slot.rawValue] != nil {
                    Button("清除此格记录", role: .destructive) { confirmClear = true }
                }
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                if action == .identify && matched {
                    Button("记为这台 Mac") { save(Host.current().localizedName ?? "这台 Mac", .bluetooth) }
                        .buttonStyle(.borderedProminent)
                } else if action != .identify {
                    Button("保存记录") { save(name.trimmingCharacters(in: .whitespacesAndNewlines), .manual) }
                        .buttonStyle(.borderedProminent)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (action == .pair && !paired))
                }
            }
        }
        .padding(26).frame(width: 540)
        .onAppear { name = profile.records[slot.rawValue]?.name ?? "" }
        .onChange(of: action) { _ in watch = nil; matched = false; status = ""; paired = false }
        .onChange(of: address) { _ in watch = nil; matched = false; status = "" }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { now in
            guard var active = watch else { return }
            guard now < active.deadline else {
                watch = nil; status = "等待超时，原记录已保留。设备离线时也可能无法切换。"; return
            }
            peers = pairedPads()
            if active.observe(address: address, connected: peer?.connected, now: now) {
                matched = true; watch = nil; status = "已观察到所选手柄通过蓝牙连入本机。"
            } else { watch = active }
        }
        .confirmationDialog("清除这格的本地记录？手柄配对保持原状。", isPresented: $confirmClear) {
            Button("清除记录", role: .destructive) {
                if store.update(profile.id, { $0.records.removeValue(forKey: slot.rawValue) }) { dismiss() }
            }
        }
    }
    private var entryField: some View { TextField("设备名称，例如客厅 PS5", text: $name).textFieldStyle(.roundedBorder) }
    private var identify: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("拔掉 USB，打开可能配过的设备。要识别本机，先选择手柄并开始监听，再按住 PS + \(slot.symbol) 约 3 秒，看到指示灯闪烁就松手。")
            Text("如果连到其他设备，请在那台设备上确认，再选择「手动记录」。")
                .foregroundStyle(.secondary)
            if let bound = profile.address {
                HStack {
                    Text("已关联 · \(bound)").font(.callout.monospacedDigit())
                    Button("更改关联…") { confirmUnlink = true }
                        .confirmationDialog("解除本地手柄关联？四格历史记录会保留，下次识别时可以选择新手柄。", isPresented: $confirmUnlink) {
                            Button("解除关联") {
                                if store.update(profile.id, { $0.address = nil }) { dismiss() }
                            }
                        }
                }
            }
            Button("读取已配对的蓝牙手柄") {
                peers = pairedPads()
                address = profile.address ?? (peers.count == 1 ? peers[0].id : "")
                watch = nil; matched = false
                status = peers.isEmpty ? "未找到蓝牙手柄。请检查系统蓝牙权限和配对状态，或使用手动记录。" : ""
            }
            if !peers.isEmpty {
                Picker("蓝牙手柄", selection: $address) {
                    Text("选择设备").tag("")
                    ForEach(peers.filter { profile.address == nil || $0.id == profile.address }) {
                        Text("\($0.name) · \($0.id)").tag($0.id)
                    }
                }
                if let peer {
                    Text(peer.connected ? "已连接。开始监听后请先关掉手柄，等候两秒，再切换槽位。" : "手柄当前离线。")
                        .font(.callout).foregroundStyle(.secondary)
                    Button(watch == nil ? "开始监听重连" : "监听中…") {
                        guard let latest = pairedPads().first(where: { $0.id == address }) else {
                            status = "设备不可见，请重新读取。"; return
                        }
                        guard !store.book.profiles.contains(where: { $0.id != profile.id && $0.address == address }) else {
                            status = "这只蓝牙手柄已关联其他手柄档案，请切换档案。"; return
                        }
                        matched = false
                        watch = ReconnectWatch(address: address, connected: latest.connected, now: .now)
                        status = "等待 90 秒。现在用所选槽位切换到本机。"
                    }.disabled(watch != nil)
                }
            }
            if !status.isEmpty { Text(status).font(.callout) }
        }
    }
    private func save(_ label: String, _ evidence: Evidence) {
        if store.update(profile.id, { pad in
            if evidence == .bluetooth { pad.address = address }
            pad.records[slot.rawValue] = Entry(name: label, evidence: evidence, confirmed: .now)
        }) { dismiss() }
    }
}

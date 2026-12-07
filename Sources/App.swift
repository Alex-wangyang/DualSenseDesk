import SwiftUI
import AppKit

typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct DualSenseDesk: App {
    @StateObject private var store=Store()
    @StateObject private var library=DeviceLibrary()
    @StateObject private var collection=PadCollection()
    @StateObject private var prefs=Preferences()
    @StateObject private var cloud=CloudSync()
    @StateObject private var usbPairing = USBPairingSetting()
    @Environment(\.openWindow) private var openWindow
    private func startSync() { cloud.start(prefs,store,library,collection) }
    var body: some Scene {
        Window(Text(verbatim:L10n.string("DualSense 手柄台")),id:"desk") {
            Desk(store:store,library:library,collection:collection,prefs:prefs)
                .environmentObject(store)
                .environmentObject(collection)
                .environmentObject(prefs)
                .environmentObject(cloud)
                .navigationTitle(Text(verbatim:L10n.string("DualSense 手柄台")))
                .environment(\.locale,prefs.language.locale)
                .preferredColorScheme(prefs.theme.scheme)
                .onAppear { usbPairing.refresh(); startSync() }
        }.defaultSize(width:780,height:550).windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(L10n.string("关于 DualSense 手柄台")) { showAboutPanel() }
            }
            CommandGroup(replacing:.appSettings) {
                Button(L10n.string("设置…")) { openWindow(id:"preferences") }
                    .keyboardShortcut(",",modifiers:.command)
            }
        }
        Window(Text(verbatim:L10n.string("设置")),id:"preferences") {
            PreferencesView(prefs:prefs,cloud:cloud,usbPairing:usbPairing) { Task { await cloud.run(prefs,store,library,collection) } }
                .navigationTitle(Text(verbatim:L10n.string("设置")))
                .environment(\.locale,prefs.language.locale)
                .preferredColorScheme(prefs.theme.scheme)
                .onAppear { usbPairing.refresh(); startSync() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in usbPairing.refresh() }
        }.windowResizability(.contentSize)
        MenuBarExtra("DualSense 手柄台",systemImage:"gamecontroller.fill") {
            Tray(collection:collection).environment(\.locale,prefs.language.locale)
        }
    }

    private func showAboutPanel() {
        let credits = NSMutableAttributedString(string: L10n.string("适用于标准版 PS5 DualSense 的独立 Mac 工具。"))
        for (title, file) in [("3D 模型 · Taohid Animation（CC BY 4.0）", "Model-Credits"),
                              ("震动测试 · PS5MacCompanion（MIT）", "PS5MacCompanion-LICENSE")] {
            guard let url = Bundle.main.url(forResource: file, withExtension: "txt") else { continue }
            credits.append(NSAttributedString(string: "\n"))
            credits.append(NSAttributedString(string: L10n.string(title), attributes: [.link: url]))
        }
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: L10n.string("DualSense 手柄台"), .credits: credits
        ])
    }
}
struct Tray: View {
    @ObservedObject var collection:PadCollection
    @Environment(\.openWindow) private var openWindow
    var body:some View {
        Text("已连接 \(collection.live.count) 只手柄")
        Button("打开手柄台") {openWindow(id:"desk"); NSApp.activate(ignoringOtherApps:true)}
        Divider()
        Button("设置…"){openWindow(id:"preferences");NSApp.activate(ignoringOtherApps:true)}
        Button("退出"){NSApp.terminate(nil)}
    }
}
private enum DeskPage { case gallery,detail }
private enum DetailPage:String,CaseIterable {case pairs="配对设备",test="手柄测试",finish="外观"}

struct Desk:View {
    @ObservedObject var store:Store
    @ObservedObject var library:DeviceLibrary
    @ObservedObject var collection:PadCollection
    @ObservedObject var prefs:Preferences
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openWindow) private var openWindow
    @ViewState private var page=DeskPage.gallery
    @ViewState private var tab=DetailPage.pairs
    @ViewState private var chosen:String?
    @ViewState private var showLibrary=false
    @ViewState private var editing:LibraryDevice?
    private var selected:String? {chosen ?? collection.known.first(where:{ collection.live[$0] != nil }) ?? collection.known.first}
    private var livePad:LivePad? {selected.flatMap{collection.live[$0]}}
    private var hex:String {selected.flatMap{prefs.finishes[$0]} ?? Finish.presets[0].hex}
    var body:some View {
        VStack(spacing:0) {
            if page == .gallery { gallery }
            else {details}
            if let error=store.error ?? library.error {Text(error).foregroundStyle(.red).font(.caption)}
        }.padding(18).frame(minWidth:600,minHeight:460).frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(scheme == .dark ? Color(nsColor:.windowBackgroundColor) : Color(red:0.978,green:0.975,blue:0.963))
        .task {await collection.scan(store:store,library:library)}
        .sheet(isPresented:$showLibrary) {
            VStack(alignment:.trailing) {
                DeviceLibraryView(library:library)
                Button("完成"){showLibrary=false}.keyboardShortcut(.cancelAction)
            }.padding(22).frame(width:640,height:440)
        }
        .sheet(item:$editing){device in DeviceEditor(library:library,initial:device)}
    }
    private var libraryButton:some View {
        Button {showLibrary=true} label:{Image(systemName:"square.grid.2x2").font(.system(size:16)).frame(width:34,height:34)}
            .buttonStyle(.plain).accessibilityLabel("设备库").help("设备库")
    }
    private var gallery:some View {
        VStack(spacing:0) {
            HStack {
                Spacer()
                Button {openWindow(id:"preferences")} label:{
                    Image(systemName:"gearshape").frame(width:34,height:34)
                }.buttonStyle(.plain).accessibilityLabel("设置").help("设置")
                libraryButton
            }
            if selected != nil {
                HStack(spacing:0){
                    arrow(-1)
                    ControllerArt(hex:hex,onOpen:{chosen=selected;tab = .pairs;page = .detail}).id(selected)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                    arrow(1)
                }
                Text("PS5 DualSense").font(.system(size:34,weight:.semibold)).tracking(-1.4)
                connection.padding(.top,8)
                HStack(spacing:2) {
                    ForEach(collection.known,id:\.self){id in
                        Button {chosen=id} label:{
                            Capsule().fill(id==selected ? Color.gray:Color.gray.opacity(0.35))
                                .frame(width:id==selected ? 15:5,height:5).frame(width:21,height:26)
                        }.buttonStyle(.plain).accessibilityLabel("选择手柄 \(id.suffix(5))")
                    }
                }.padding(.top,4).padding(.bottom,7)
            } else {
                Spacer();Image(systemName:"gamecontroller").font(.system(size:50,weight:.thin))
                Text("接入 DualSense 手柄").font(.title2).padding(.top,12);Spacer()
            }
        }
    }
    private func arrow(_ step:Int)->some View {
        Button {
            let ids=collection.known
            guard let selected,let index=ids.firstIndex(of:selected),ids.count>1 else{return}
            chosen=ids[(index+step+ids.count)%ids.count]
        } label:{
            Image(systemName:step<0 ? "chevron.left":"chevron.right").font(.system(size:29,weight:.light))
                .frame(width:62,height:80).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(collection.known.count<2)
            .keyboardShortcut(step<0 ? .leftArrow:.rightArrow,modifiers:[])
            .accessibilityLabel(Text(LocalizedStringKey(step<0 ? "上一只手柄":"下一只手柄")))
    }
    private var connection:some View {
        TimelineView(.periodic(from:.now,by:1)) { _ in
            HStack(spacing:7) {
                Circle().fill(livePad == nil ? Color.gray:Color.teal).frame(width:6,height:6)
                Text(LocalizedStringKey(livePad.map{$0.bluetooth ? "蓝牙已连接":"USB 已连接"} ?? "未连接"))
                if let percent=livePad?.sample?.battery {
                    Image(systemName:"battery.\(min(100,Int((Double(percent)/25).rounded())*25))percent").padding(.leading,6)
                    Text("\(percent)%").monospacedDigit()
                }
            }.font(.callout).foregroundStyle(.secondary)
        }
    }
    private var details:some View {
        VStack(spacing:18){
            HStack{
                Button {page = .gallery} label:{Image(systemName:"chevron.left").frame(width:34,height:34)}
                    .buttonStyle(.plain).accessibilityLabel("返回手柄选择")
                Spacer()
                Picker("手柄功能",selection:$tab){ForEach(DetailPage.allCases,id:\.self){Text(LocalizedStringKey($0.rawValue)).tag($0)}}
                    .pickerStyle(.segmented).labelsHidden().frame(width:268)
                Spacer();libraryButton
            }
            if tab == .test {
                Spacer(minLength:0)
                Tester(pad:livePad,singleConnected:collection.live.count==1)
                Spacer(minLength:0)
            } else {
                GeometryReader { geo in
                    HStack(spacing:22){
                        VStack(spacing:3){
                            ControllerArt(hex:hex).frame(height:min(geo.size.height*0.62,220))
                            Text("PS5 DualSense").font(.title2.weight(.semibold))
                            connection
                        }.frame(width:geo.size.width*0.39)
                        if tab == .finish {
                            FinishPicker(hex:Binding(get:{hex},set:{value in
                                if let selected {prefs.finishes[selected]=value}
                            })).frame(maxHeight:350)
                        } else { pairingRows }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }
        }
    }
    @ViewBuilder private var pairingRows:some View {
        if let id=selected,let failure=collection.failures[id] {Text(failure).foregroundStyle(.secondary)}
        else if let selected, let reading=store.currentReadings[selected]?.last {
            VStack(alignment:.leading,spacing:0) {
                ForEach(reading.addresses.indices,id:\.self){ i in
                    if i>0 {Divider()}
                    let address=reading.addresses[i]
                    let known=address.flatMap(library.lookup)
                    let name=known?.name ?? known?.systemName
                    HStack(spacing:12){
                        Text(String(format:"%02d",i+1)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        VStack(alignment:.leading,spacing:3){
                            Text(verbatim:name ?? L10n.string(address == nil ? "空":"未知设备")).font(.headline)
                            if name==nil,let address {Text(address).font(.caption.monospaced()).foregroundStyle(.secondary)}
                        }
                        Spacer()
                        if let address {
                            Button {editing=known ?? LibraryDevice(address:address)} label:{
                                if name == nil {Text("命名")} else {Image(systemName:"pencil")}
                            }.buttonStyle(.borderless).accessibilityLabel("编辑记录 \(i+1)")
                        }
                    }.padding(.vertical,13)
                }
            }
        } else {Text("接入 USB 后可查看配对设备").font(.callout).foregroundStyle(.secondary)}
    }
}

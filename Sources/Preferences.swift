import SwiftUI

enum UILanguage: String, CaseIterable { case system, english = "en", chinese = "zh-Hans"
    var locale: Locale {
        if self == .system {
            let first = Locale.preferredLanguages.first ?? "en"
            return Locale(identifier: first.hasPrefix("zh") ? "zh-Hans" : "en")
        }
        return Locale(identifier: rawValue)
    }
}
enum UITheme: String, CaseIterable { case system, light, dark
    var scheme: ColorScheme? { self == .system ? nil : self == .dark ? .dark : .light }
}

@MainActor
final class Preferences: ObservableObject {
    private let defaults: UserDefaults
    @Published var language: UILanguage { didSet { defaults.set(language.rawValue, forKey: "interfaceLanguage") } }
    @Published var theme: UITheme { didSet { defaults.set(theme.rawValue, forKey: "interfaceTheme") } }
    @Published var finishes: [String: String] { didSet { defaults.set(finishes, forKey: "controllerFinishes") } }
    @Published var syncEnabled: Bool { didSet { defaults.set(syncEnabled, forKey: "cloudSyncEnabled") } }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = UILanguage(rawValue: defaults.string(forKey: "interfaceLanguage") ?? "") ?? .system
        theme = UITheme(rawValue: defaults.string(forKey: "interfaceTheme") ?? "") ?? .system
        finishes = defaults.dictionary(forKey: "controllerFinishes") as? [String:String] ?? [:]
        syncEnabled = defaults.object(forKey: "cloudSyncEnabled") as? Bool ??
            FileManager.default.fileExists(atPath: CloudFiles.folder.path)
    }
    func discoverExistingFolder(_ folder:URL) {
        guard !syncEnabled, defaults.object(forKey:"cloudSyncEnabled") == nil,
              FileManager.default.fileExists(atPath:folder.path) else { return }
        syncEnabled=true
    }
    // An untouched preference on a new installation must yield to a saved cloud preference.
    var explicitLanguage: String? { defaults.string(forKey: "interfaceLanguage") }
    var explicitTheme: String? { defaults.string(forKey: "interfaceTheme") }
}

enum L10n {
    static func string(_ key: String) -> String {
        let selected = UILanguage(rawValue: UserDefaults.standard.string(forKey:"interfaceLanguage") ?? "") ?? .system
        guard let url = Bundle.main.url(forResource:selected.locale.identifier,withExtension:"lproj"),
              let bundle = Bundle(url:url) else { return key }
        return bundle.localizedString(forKey:key,value:key,table:nil)
    }
}

struct PreferencesView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var cloud: CloudSync
    @ObservedObject var usbPairing: USBPairingSetting
    let sync: () -> Void
    var body: some View {
        Form {
            Picker("语言",selection:$prefs.language) {
                Text("跟随系统").tag(UILanguage.system)
                Text(verbatim:"简体中文").tag(UILanguage.chinese)
                Text(verbatim:"English").tag(UILanguage.english)
            }
            Picker("界面外观",selection:$prefs.theme) {
                Text("跟随系统").tag(UITheme.system)
                Text("浅色").tag(UITheme.light)
                Text("深色").tag(UITheme.dark)
            }.pickerStyle(.segmented)
            Section {
                if let enabled = usbPairing.enabled {
                    Toggle("通过 USB 自动配对手柄", isOn: Binding(
                        get: { enabled }, set: { usbPairing.change(to: $0) }
                    )).disabled(usbPairing.busy)
                } else {
                    Text("无法读取本机的 USB 自动配对设置。")
                }
                if usbPairing.busy {
                    ProgressView().controlSize(.small)
                } else if let issue = usbPairing.issue, let requested = usbPairing.retryValue {
                    Text(LocalizedStringKey(issue)).foregroundStyle(.secondary)
                    Button("重试") { usbPairing.change(to: requested) }
                }
            } footer: {
                Text("关闭后，USB 仍可读取手柄槽位。此设置仅作用于这台 Mac。更改需要管理员授权，蓝牙设备会短暂断连。")
            }
            Section {
                Toggle("使用 iCloud Drive 同步",isOn:$prefs.syncEnabled)
                if prefs.syncEnabled {
                    HStack {
                        if cloud.busy { ProgressView().controlSize(.small) }
                        Text(LocalizedStringKey(cloud.status)).font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("立即同步",action:sync).disabled(cloud.busy)
                    }
                    if let issue = cloud.detail { Text(issue).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                    if FileManager.default.fileExists(atPath:CloudFiles.folder.path) {
                        Button("在 Finder 中显示文件夹") { NSWorkspace.shared.open(CloudFiles.folder) }
                    }
                }
            } footer: {
                Text("通过同一 Apple 账户的 iCloud Drive 共享设备库、手柄配色、配对记录和界面偏好。")
            }
        }.formStyle(.grouped).padding(8).frame(width:470)
    }
}

import AppKit
import CoreFoundation

// bluetoothd uses this exact spelling and scope when it starts its Sony USB listener.
enum USBPairingPreference {
    static let domain = "com.apple.bluetooth"
    static let key = "enableGameControllerUSBBluetoothPairing"

    static func read() -> Bool? {
        let app = domain as CFString
        guard CFPreferencesSynchronize(app, kCFPreferencesAnyUser, kCFPreferencesCurrentHost) else { return nil }
        if let value = CFPreferencesCopyValue(key as CFString, app, kCFPreferencesAnyUser, kCFPreferencesCurrentHost) {
            return (value as? NSNumber)?.boolValue
        }
        // On macOS 27 the daemon explicitly defaults a missing key to on.
        return ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27 ? true : nil
    }

    static func writeScript(enabled: Bool) -> String {
        """
        ObjC.import("Foundation")
        const key = $("\(key)"), domain = $("\(domain)")
        const user = $.kCFPreferencesAnyUser, host = $.kCFPreferencesCurrentHost
        $.CFPreferencesSetValue(key, \(enabled ? "$.kCFBooleanTrue" : "$.kCFBooleanFalse"), domain, user, host)
        if (!$.CFPreferencesSynchronize(domain, user, host)) throw Error("Preference write failed")
        const stored = $.CFPreferencesCopyValue(key, domain, user, host)
        if (ObjC.unwrap(ObjC.castRefToObject(stored)) !== \(enabled)) throw Error("Preference readback failed")
        """
    }

    enum Result { case applied, cancelled, failed, unverified }

    static func apply(_ enabled: Bool, prompt: String) -> Result {
        // Only Apple system executables run as administrator. The command is constructed from
        // fixed text and a Boolean; no executable from the user's writable app bundle runs as root.
        let command = """
        set -eu
        old=$(/usr/bin/pgrep -x -u root bluetoothd)
        test "$(/bin/ps -p "$old" -o comm= | /usr/bin/xargs)" = /usr/sbin/bluetoothd
        /usr/bin/osascript -l JavaScript >/dev/null <<'PREFERENCE'
        \(writeScript(enabled: enabled))
        PREFERENCE
        /bin/kill -TERM "$old"
        attempts=0
        while [ "$attempts" -lt 40 ]; do
            new=$(/usr/bin/pgrep -x -u root bluetoothd || true)
            if [ -n "$new" ] && [ "$old" != "$new" ]; then echo "$new"; exit 0; fi
            /bin/sleep 0.25
            attempts=$((attempts + 1))
        done
        exit 1
        """
        let authorize = """
        on run argv
            try
                return do shell script (item 1 of argv) with prompt (item 2 of argv) with administrator privileges
            on error number -128
                return "cancelled"
            end try
        end run
        """
        guard let output = run("/usr/bin/osascript", ["-e", authorize, command, prompt]) else { return .failed }
        if output == "cancelled" { return .cancelled }
        guard let pid = Int32(output), pid > 0, read() == enabled else { return .unverified }
        let predicate = "processID == \(pid) AND category == \"Server.SonyGamepadPairing\" AND eventMessage CONTAINS \"Defaults write to enable Classic GC USB BT Pairing\""
        for _ in 0..<6 {
            if let logs = run("/usr/bin/log", ["show", "--info", "--style", "compact", "--last", "2m", "--predicate", predicate]),
               logs.contains("current setting is \(enabled ? 1 : 0).") { return .applied }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return .unverified
    }

    private static func run(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
final class USBPairingSetting: ObservableObject {
    @Published private(set) var enabled = USBPairingPreference.read()
    @Published private(set) var busy = false
    @Published private(set) var issue: String?
    @Published private(set) var retryValue: Bool?

    func refresh() {
        if !busy { enabled = USBPairingPreference.read() }
    }

    func change(to requested: Bool) {
        guard !busy, enabled != nil else { return }
        busy = true
        issue = nil
        retryValue = nil
        let prompt = L10n.string("更改本机的手柄 USB 自动配对设置并重新启动蓝牙服务。")
        Task {
            let result = await Task.detached { USBPairingPreference.apply(requested, prompt: prompt) }.value
            enabled = USBPairingPreference.read()
            switch result {
            case .applied, .cancelled: break
            case .failed:
                issue = "操作未完成，开关显示当前系统设置。"
                retryValue = requested
            case .unverified:
                issue = "未能确认蓝牙服务已应用更改。"
                retryValue = requested
            }
            busy = false
        }
    }
}

import SwiftUI
import GameController
import CoreHaptics

struct Tester: View {
    let pad: LivePad?
    let singleConnected: Bool
    @ViewState private var controllers: [GCController] = []
    @ViewState private var engine: CHHapticEngine?
    @ViewState private var player: CHHapticPatternPlayer?
    @ViewState private var feedback: String?
    var body: some View {
        VStack(spacing: 12) {
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: pad == nil)) { _ in
                PadDiagram(input: pad?.sample)
            }
            if let pad, singleConnected {
                if controllers.count == 1, let c = controllers.first, c.haptics != nil {
                    HStack {
                        Image(systemName: "waveform").accessibilityLabel("震动测试")
                        pulseButton("左侧震动", .leftHandle, c)
                        pulseButton("右侧震动", .rightHandle, c)
                        if let feedback { Text(LocalizedStringKey(feedback)).font(.caption) }
                    }.id(pad.registryID)
                }
            } else if pad == nil { Text("未连接").foregroundStyle(.secondary) }
        }
        .onAppear { refreshHaptics() }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in refreshHaptics() }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in stopPulse(); refreshHaptics() }
        .onDisappear { stopPulse() }
        .onChange(of: pad?.registryID) { _ in stopPulse() }
    }
    private func refreshHaptics() {
        controllers = GCController.controllers().filter { $0.extendedGamepad is GCDualSenseGamepad }
    }
    private func pulseButton(_ title: String, _ side: GCHapticsLocality, _ c: GCController) -> some View {
        Button(LocalizedStringKey(title)) { pulse(side, c) }
            .disabled(c.haptics?.supportedLocalities.contains(side) != true)
    }
    private func stopPulse() {
        try? player?.stop(atTime: 0)
        engine?.stop(completionHandler: nil)
        engine = nil; player = nil; feedback = nil
    }
    // Adapted from PS5MacCompanion's per-handle Core Haptics implementation.
    private func pulse(_ side: GCHapticsLocality, _ c: GCController) {
        stopPulse()
        guard let e = c.haptics?.createEngine(withLocality: side) else { feedback = "此侧震动不可用"; return }
        do {
            engine = e
            try e.start()
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.55)
            ], relativeTime: 0, duration: 0.35)
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let p = try e.makePlayer(with: pattern)
            player = p
            try p.start(atTime: 0)
            feedback = "已发送 0.35 秒脉冲"
        } catch { stopPulse(); feedback = error.localizedDescription }
    }
}

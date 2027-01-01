import NiteCapCore
import SwiftUI

struct MenuView: View {
    @EnvironmentObject var model: AppModel
    var openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Keyboard").font(.headline)
                Spacer()
                Toggle("Backlight", isOn: Binding(get: { model.preferences.rung != .off }, set: { _ in model.perform(.toggle) }))
                    .toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
            LevelSlider()
            HStack(spacing: 6) {
                Text(model.levelName).font(.callout.weight(.medium)).monospacedDigit()
                Spacer()
                Circle().fill(model.statusColor).frame(width: 7, height: 7)
                Text(model.statusLine).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if model.preferences.functionKeys, model.functionKeysWorking {
                Text("F5 dimmer, F6 brighter, ⇧F5 on or off").font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Settings…", action: openSettings)
                Spacer()
                Button("Quit") { model.quit() }
            }.controlSize(.small)
        }
        .padding(14)
        .frame(width: 290)
    }
}

/// A plain slider with a marked stretch for the levels macOS doesn't have.
struct LevelSlider: View {
    @EnvironmentObject var model: AppModel
    @FocusState private var focused: Bool

    private var last: Int { model.ladder.rungs.count - 1 }

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { g in
                let knob = 18.0
                let track = g.size.width - knob
                let x = track * Double(model.index) / Double(last)
                let dimWidth = track * Double(model.ladder.firstNormalIndex) / Double(last) + knob / 2
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12)).frame(height: 6)
                    Capsule().fill(Color.indigo.opacity(0.35)).frame(width: dimWidth, height: 6)
                    Capsule().fill(Color.accentColor).frame(width: x + knob / 2, height: 6)
                    Circle().fill(Color.white)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.25)))
                        .frame(width: knob, height: knob).offset(x: x)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    let i = Int((min(max((v.location.x - knob / 2) / track, 0), 1) * Double(last)).rounded())
                    model.select(model.ladder.rungs[i])
                })
            }
            .frame(height: 22)
            HStack {
                Text("Extra dim").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text("Full").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { model.perform(.dimmer); return .handled }
        .onKeyPress(.rightArrow) { model.perform(.brighter); return .handled }
        .onAppear { focused = true }
        .accessibilityElement()
        .accessibilityLabel("Keyboard brightness")
        .accessibilityValue(model.levelName)
        .accessibilityAdjustableAction { model.perform($0 == .increment ? .brighter : .dimmer) }
    }
}

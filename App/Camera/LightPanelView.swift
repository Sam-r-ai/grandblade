import SwiftUI
import GrandBladeCore

/// Bottom card over the camera. The preview and ring stay visible and update live.
struct LightPanelView: View {
    let controller: RecordController

    var body: some View {
        let settings = controller.lightSettings
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Light")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                Spacer()
                Toggle("Light on", isOn: Binding(
                    get: { controller.lightSettings.isOn },
                    set: { value in controller.updateLight { $0.isOn = value } }))
                    .labelsHidden()
                    .accessibilityLabel("Light on")
                    .accessibilityIdentifier("light.power")
                Button(action: { controller.showLightPanel = false }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white.opacity(0.16)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close light settings")
                .accessibilityIdentifier("light.close")
            }

            presetRow(settings)

            sliderRow(title: "Brightness",
                      value: Binding(get: { controller.lightSettings.brightness },
                                     set: { v in controller.updateLight { $0.brightness = v } }),
                      range: LightSettings.brightnessRange,
                      identifier: "light.brightness")

            sliderRow(title: "Warmth",
                      value: Binding(get: { controller.lightSettings.warmth },
                                     set: { v in controller.updateLight { $0.warmth = v; $0.swatchId = nil } }),
                      range: LightSettings.warmthRange,
                      identifier: "light.warmth")

            sliderRow(title: "Ring size",
                      value: Binding(get: { controller.lightSettings.ringInset },
                                     set: { v in controller.updateLight { $0.ringInset = v } }),
                      range: LightSettings.ringInsetRange,
                      identifier: "light.ringSize")

            HStack(spacing: 12) {
                ForEach(LightSwatch.all) { swatch in
                    swatchButton(swatch, selected: settings.swatchId == swatch.id)
                }
            }
            .frame(maxWidth: .infinity)

            if controller.cameraPosition == .back {
                Text("The ring works with the front camera. The light button uses the torch on this camera.")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
        }
        .foregroundStyle(Color.white)
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(white: 0.09))
                .accessibilityElement()
                .accessibilityLabel("Light settings")
                .accessibilityIdentifier("light.panel")
        )
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // MARK: Presets

    private func presetRow(_ settings: LightSettings) -> some View {
        HStack(spacing: 8) {
            presetChip(title: "Default", identifier: "light.preset.default",
                       selected: LightPresets.matches(LightPresets.look(.standard), settings)) {
                controller.applyLightPreset(.standard)
            }
            presetChip(title: "Warm", identifier: "light.preset.warm",
                       selected: LightPresets.matches(LightPresets.look(.warm), settings)) {
                controller.applyLightPreset(.warm)
            }
            presetChip(title: "Soft", identifier: "light.preset.soft",
                       selected: LightPresets.matches(LightPresets.look(.soft), settings)) {
                controller.applyLightPreset(.soft)
            }
            let mine = controller.lightMine
            presetChip(title: mine == nil ? "Save mine" : "Mine", identifier: "light.preset.mine",
                       selected: mine.map { LightPresets.matches($0, settings) } ?? false) {
                controller.tapLightMine()
            }
            if mine != nil {
                presetChip(title: "Save", identifier: "light.preset.saveMine", selected: false) {
                    controller.overwriteLightMine()
                }
            }
        }
    }

    private func presetChip(title: String, identifier: String, selected: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .frame(maxWidth: .infinity)
                .background(Capsule().fill(selected ? Color.white.opacity(0.9) : Color.white.opacity(0.14)))
                .foregroundStyle(selected ? Color.black : Color.white)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(selected ? "selected" : "")
        .accessibilityIdentifier(identifier)
    }

    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, identifier: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 84, alignment: .leading)
            Slider(value: value, in: range)
                .tint(Color.white)
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
        }
    }

    private func swatchButton(_ swatch: LightSwatch, selected: Bool) -> some View {
        Button(action: { controller.updateLight { $0.swatchId = swatch.id } }) {
            Circle()
                .fill(swatch.color.swiftUIColor)
                .frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(Color.white.opacity(selected ? 1.0 : 0.25), lineWidth: selected ? 3 : 1))
                .padding(3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(swatch.name)
        .accessibilityValue(selected ? "selected" : "not selected")
        .accessibilityIdentifier("light.swatch.\(swatch.id)")
    }
}

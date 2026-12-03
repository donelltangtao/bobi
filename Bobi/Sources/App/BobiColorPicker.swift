import SwiftUI

/// Settings › Notch: the colour of Bobi's bubble. A preset, any colour, or the rainbow.
struct BobiColorPicker: View {
    @State private var value = BobiAppearance.value
    @State private var custom: Color = BobiAppearance.color(at: 0)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ForEach(BobiAppearance.presets) { preset in
                    Button { choose(preset.id) } label: {
                        Circle()
                            .fill(swatch(preset.id))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().stroke(Color.primary.opacity(value == preset.id ? 0.9 : 0), lineWidth: 2).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .help(preset.name)
                }
                ColorPicker("", selection: $custom, supportsOpacity: false)
                    .labelsHidden()
                    .help(String(localized: "bobi.color.custom", defaultValue: "Any colour"))
                    .onChange(of: custom) { _, c in
                        if let hex = Self.hex(c), hex != value, !BobiAppearance.presets.contains(where: { $0.id == hex }) {
                            choose(hex)
                        }
                    }
            }
            Text(name)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
    }

    private var name: String {
        BobiAppearance.presets.first { $0.id == value }?.name ?? value.uppercased()
    }

    private func choose(_ id: String) {
        value = id
        BobiAppearance.set(id)
    }

    private func swatch(_ id: String) -> AnyShapeStyle {
        if id == BobiAppearance.rainbow {
            return AnyShapeStyle(AngularGradient(colors: [.pink, .yellow, .green, .cyan, .purple, .pink], center: .center))
        }
        let c = BobiAppearance.parse(id) ?? (0.65, 0.55, 0.98)
        return AnyShapeStyle(Color(red: c.r, green: c.g, blue: c.b))
    }

    static func hex(_ color: Color) -> String? {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}

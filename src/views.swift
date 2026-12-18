import SwiftUI

/// One colour family, three stops close in hue. Used only where the eye must go:
/// the chosen mode, the brightness level and the save action. The rest is neutral.
private enum Style {
    static let amber = Color(red: 0.98, green: 0.75, blue: 0.14)
    static let orange = Color(red: 0.98, green: 0.57, blue: 0.24)
    static let rose = Color(red: 0.98, green: 0.44, blue: 0.52)
    static let dusk = LinearGradient(colors: [amber, orange, rose], startPoint: .leading, endPoint: .trailing)
    static let duskDeep = LinearGradient(colors: [orange, rose], startPoint: .leading, endPoint: .trailing)

    /// Thin edge that catches light at the top and fades at the bottom.
    static func edge(_ dark: Bool) -> LinearGradient {
        LinearGradient(colors: dark ? [.white.opacity(0.22), .white.opacity(0.04)]
                                    : [.white.opacity(0.9), .black.opacity(0.08)],
                       startPoint: .top, endPoint: .bottom)
    }
}

/// Graphite surface with two faint glows, like the last light at the horizon.
private struct Backdrop: View {
    let dark: Bool
    var body: some View {
        ZStack {
            LinearGradient(colors: dark
                ? [Color(red: 0.105, green: 0.10, blue: 0.115).opacity(0.86), Color(red: 0.04, green: 0.038, blue: 0.048).opacity(0.94)]
                : [Color.white.opacity(0.80), Color(red: 0.945, green: 0.94, blue: 0.95).opacity(0.90)],
                startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Style.orange.opacity(dark ? 0.15 : 0.13), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 230)
            RadialGradient(colors: [Style.rose.opacity(dark ? 0.09 : 0.08), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 230)
        }
    }
}

/// The blur behind the panel. Always active, because the panel never takes the keyboard.
private struct Frost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

struct PillSlider: View {
    let symbol: String
    let label: String
    let warm: Bool
    var range = 0...100
    @Binding var value: Int
    @Environment(\.colorScheme) private var scheme

    private var fill: LinearGradient {
        if warm { return Style.duskDeep }
        let c = scheme == .dark ? [Color(white: 0.36), Color(white: 0.52)] : [Color(white: 0.62), Color(white: 0.50)]
        return LinearGradient(colors: c, startPoint: .leading, endPoint: .trailing)
    }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let low = range.lowerBound, span = range.upperBound - low
            let part = CGFloat(value - low) / CGFloat(span)
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.07))
                Capsule().fill(fill).frame(width: h + (w - h) * part)
                Capsule().strokeBorder(Style.edge(scheme == .dark).opacity(0.5), lineWidth: 0.5)
                HStack {
                    Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white).frame(width: h)
                    Spacer()
                    Text(value < 0 ? "\u{2212}\(-value)" : "\(value)").font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(part > 0.85 ? Color.white : Color.primary.opacity(0.7))
                        .padding(.trailing, 13)
                }
            }
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                let v = low + Int((CGFloat(span) * (d.location.x - h / 2) / (w - h)).rounded())
                let c = max(low, min(range.upperBound, v))
                if c != value { value = c }
            })
        }
        .frame(height: 34)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(value)")
        .accessibilityAdjustableAction { value = max(range.lowerBound, min(range.upperBound, value + ($0 == .increment ? 2 : -2))) }
    }
}

struct PresetTile: View {
    let preset: Preset
    let on: Bool
    let tap: () -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Button(action: tap) {
            VStack(spacing: 7) {
                Image(systemName: preset.symbol).font(.system(size: 15, weight: .semibold)).frame(height: 18)
                    .foregroundStyle(on ? AnyShapeStyle(Style.dusk) : AnyShapeStyle(Color.primary.opacity(0.6)))
                Text(preset.id).font(.system(size: 11, weight: on ? .semibold : .medium))
                    .foregroundStyle(Color.primary.opacity(on ? 1 : 0.6))
            }
            .frame(maxWidth: .infinity).frame(height: 62)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                let dark = scheme == .dark
                shape.fill(LinearGradient(
                    colors: on ? (dark ? [.white.opacity(0.17), .white.opacity(0.08)] : [.white, .white.opacity(0.75)])
                               : [.primary.opacity(0.06), .primary.opacity(0.035)],
                    startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(Style.edge(dark).opacity(on ? 1 : 0.4), lineWidth: on ? 1 : 0.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Panel: View {
    @ObservedObject var m: Model
    var close: () -> Void = {}
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("Dusk").font(.system(size: 15, weight: .semibold))
                Spacer()
                if m.edited {
                    Button("Save to \(m.active ?? "")") { m.saveActive() }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Style.duskDeep)
                } else {
                    Text(m.link == .waiting ? "Waiting for the monitor" : m.monitorName)
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary).frame(width: 22, height: 22)
                        .background(Circle().fill(.primary.opacity(0.09)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain).accessibilityLabel("Close")
            }
            HStack(spacing: 8) {
                ForEach(m.presets) { p in PresetTile(preset: p, on: p.id == m.active) { m.choose(p) } }
            }
            VStack(spacing: 8) {
                PillSlider(symbol: "sun.max.fill", label: "Brightness", warm: true, range: Model.range,
                           value: Binding(get: { m.brightness }, set: { m.set(.brightness, $0) }))
                PillSlider(symbol: "circle.lefthalf.filled", label: "Contrast", warm: false,
                           value: Binding(get: { m.contrast }, set: { m.set(.contrast, $0) }))
            }
            .disabled(!(m.readOnce && (m.connected || m.link == .waiting)))
            .opacity(m.readOnce && (m.connected || m.link == .waiting) ? 1 : 0.35)

            if m.link == .lost {
                Text("Monitor does not answer. Unplug its cable or hub for 15 seconds. Dusk keeps trying.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(RedLevel.allCases, id: \.self) { l in
                        Button { m.setRed(l) } label: {
                            Text(l == .off ? "Red off" : l.rawValue.capitalized)
                                .font(.system(size: 11, weight: .medium)).fixedSize()
                                .foregroundStyle(m.red != l ? Color.secondary : l == .off ? Color.primary : Color.white)
                                .frame(maxWidth: .infinity).frame(height: 26)
                                .background(Capsule().fill(m.red == l
                                    ? AnyShapeStyle(LinearGradient(colors: l == .off
                                        ? [.primary.opacity(0.16), .primary.opacity(0.09)]
                                        : [Color(red: 0.80, green: 0.25, blue: 0.27).opacity(0.75), Color(red: 0.55, green: 0.13, blue: 0.17).opacity(0.75)],
                                        startPoint: .top, endPoint: .bottom))
                                    : AnyShapeStyle(Color.clear)))
                                .contentShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }
                .padding(3).background(Capsule().fill(.primary.opacity(0.07)))
                Button { m.setGrey(!m.grey) } label: {
                    Text("Grey").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(m.grey ? Color.black.opacity(0.85) : Color.secondary)
                        .frame(width: 48, height: 32)
                        .background(Capsule().fill(m.grey
                            ? AnyShapeStyle(LinearGradient(colors: [Color(white: 0.90), Color(white: 0.70)], startPoint: .top, endPoint: .bottom))
                            : AnyShapeStyle(.primary.opacity(0.07))))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(m.grey ? .isSelected : [])
            }

            HStack {
                Toggle("Open at login", isOn: Binding(get: { m.atLogin }, set: { m.setLogin($0) }))
                    .toggleStyle(.checkbox)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain)
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(16).frame(width: 300)
        .background(Backdrop(dark: scheme == .dark))
        .background(Frost())
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .strokeBorder(Style.edge(scheme == .dark), lineWidth: 1))
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())  // drag any empty part to move; buttons and sliders win
        .allowsWindowActivationEvents(true)
        .focusEffectDisabled()
    }
}

struct Toast: View {
    let symbol: String
    let text: String
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(Style.dusk)
            Text(text).monospacedDigit()
        }
        .font(.system(size: 15, weight: .semibold))
        .padding(.horizontal, 20).frame(height: 44)
        .background(Capsule().fill(.regularMaterial))
        .fixedSize()
    }
}

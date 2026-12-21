import SwiftUI

struct GlassTabItem: Identifiable, Hashable {
    let id: Int
    let title: String
    let icon: String
}

struct GlassTabBar: View {
    @Binding var selection: Int
    let items: [GlassTabItem]
    var useGlass: Bool = true
    @GestureState private var finger: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    private let accent = Color(red: 1, green: 0.65, blue: 0.25)
    private let height: CGFloat = 66
    private let inset: CGFloat = 5
    private let margin: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            if !items.isEmpty && geo.size.width > 2 * inset {
                panel(width: geo.size.width)
            }
        }
        .frame(height: height)
    }

    private func panel(width: CGFloat) -> some View {
        let cell = (width - 2 * inset) / CGFloat(items.count)
        let first = inset + cell / 2
        let resting = first + CGFloat(items.firstIndex { $0.id == selection } ?? 0) * cell
        let x = min(max(finger ?? resting, first), width - first)
        let down = finger != nil
        let lensW = cell + 16
        let lensH = min(height + 8, lensW)
        let bend = down && useGlass && !reduceMotion && !opaque
        let index = min(items.count - 1, max(0, Int((x - inset) / cell)))
        return ZStack {
            base
            Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.07))
                .frame(width: cell, height: height - 2 * inset)
                .position(x: resting, y: height / 2)
                .opacity(down ? 0 : 1)
                .animation(reduceMotion ? nil : .spring(duration: 0.27), value: selection)
            if down {
                Capsule().fill(opaque ? Color(white: 0.31) : Color.primary.opacity(0.16))
                    .frame(width: lensW, height: lensH)
                    .shadow(color: .black.opacity(0.28), radius: 4, y: 2)
                    .position(x: x, y: height / 2)
            }
            // Only rasterize SwiftUI glyphs, never the system material.
            HStack(spacing: 0) {
                ForEach(items) { item in
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 23, weight: .semibold)).frame(height: 27)
                        Text(item.title).font(.system(size: 11, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.72)
                    }
                    .foregroundStyle(item.id == (down ? items[index].id : selection) && !bend ? accent : Color.primary)
                    .frame(width: cell, height: height)
                }
            }
            .frame(width: width, height: height)
            .padding(margin)
            .layerEffect(ShaderLibrary.pmLens(
                .float2(Float(x + margin), Float(height / 2 + margin)),
                .float2(Float(lensW / 2), Float(lensH / 2)),
                .float(0.17), .float(0.42), .float(1.15)),
                maxSampleOffset: CGSize(width: 40, height: 40), isEnabled: bend)
            .frame(width: width, height: height)
            if down {
                Capsule().strokeBorder(AngularGradient(colors: [.yellow, .mint, .orange, .white.opacity(0.25), .pink, .purple, .cyan, .yellow], center: .center), lineWidth: 1.5)
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.28), lineWidth: 0.6))
                    .overlay(Capsule().stroke(.black.opacity(0.55), lineWidth: 0.8).padding(-0.7))
                    .frame(width: lensW, height: lensH)
                    .position(x: x, y: height / 2)
            }
        }
        .frame(width: width, height: height)
        .contentShape(Capsule())
        .gesture(DragGesture(minimumDistance: 0)
            .updating($finger) { value, state, transaction in
                transaction.disablesAnimations = true
                state = value.location.x
            }
            .onEnded { value in
                let i = min(items.count - 1, max(0, Int((value.location.x - inset) / cell)))
                selection = items[i].id
            })
        .sensoryFeedback(.selection, trigger: index)
        .accessibilityRepresentation {
            HStack(spacing: 0) {
                ForEach(items) { item in
                    Button { selection = item.id } label: {
                        Color.clear.frame(width: cell, height: height)
                    }
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(item.id == selection ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder private var base: some View {
        if !useGlass {
            Capsule().fill(Color(uiColor: .secondarySystemBackground))
                .overlay(Capsule().strokeBorder(.primary.opacity(0.14), lineWidth: 0.8))
        } else if opaque {
            Capsule().fill(Color(white: 0.19))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                Color.clear.glassEffect(.regular, in: Capsule())
            } else { material }
            #else
            material
            #endif
        }
    }

    private var material: some View {
        Capsule().fill(.ultraThinMaterial)
            .overlay(Capsule().strokeBorder(.primary.opacity(0.16), lineWidth: 0.8))
    }
}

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
    @Namespace private var tabGlassNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    private let accent = Color(red: 1, green: 0.65, blue: 0.25)
    private let height: CGFloat = 66
    private let inset: CGFloat = 5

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
        let index = min(items.count - 1, max(0, Int((x - inset) / cell)))
        return Group {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 16) {
                    panelLayers(width: width, cell: cell, resting: resting, x: x, down: down, lensW: lensW, lensH: lensH, index: index)
                }
            } else {
                panelLayers(width: width, cell: cell, resting: resting, x: x, down: down, lensW: lensW, lensH: lensH, index: index)
            }
            #else
            panelLayers(width: width, cell: cell, resting: resting, x: x, down: down, lensW: lensW, lensH: lensH, index: index)
            #endif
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

    @ViewBuilder
    private func panelLayers(width: CGFloat, cell: CGFloat, resting: CGFloat, x: CGFloat, down: Bool, lensW: CGFloat, lensH: CGFloat, index: Int) -> some View {


        ZStack {
            base
            Group {
                if useGlass && !opaque {
                    #if compiler(>=6.2)
                    if #available(iOS 26.0, *) {
                        Capsule()
                            .fill(.clear)
                            .glassEffect(.regular.interactive(), in: Capsule())
                            .glassEffectID("selected-tab", in: tabGlassNamespace)
                    } else {
                        Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.07))
                    }
                    #else
                    Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.07))
                    #endif
                } else {
                    Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.07))
                }
            }
            .frame(width: down ? lensW : cell, height: down ? lensH : height - 2 * inset)
            .position(x: down ? x : resting, y: height / 2)
            .animation(reduceMotion ? nil : .spring(duration: 0.27), value: selection)
            .animation(reduceMotion ? nil : .spring(duration: 0.18), value: down)
            // Only rasterize SwiftUI glyphs, never the system material.
            HStack(spacing: 0) {
                ForEach(items) { item in
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 23, weight: .semibold)).frame(height: 27)
                        Text(item.title).font(.system(size: 11, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.72)
                    }
                    .foregroundStyle(item.id == (down ? items[index].id : selection) ? accent : Color.primary)
                    .frame(width: cell, height: height)
                }
            }
            .frame(width: width, height: height)
            .frame(width: width, height: height)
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

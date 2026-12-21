import SwiftUI

struct GlassTabItem: Identifiable, Hashable {
    let id: Int
    let title: String
    let icon: String
}

struct GlassTabBar: View {
    @Binding var selection: Int
    let items: [GlassTabItem]
    var useGlass = true
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState private var finger: CGFloat? = nil

    var body: some View {
        GeometryReader { geo in
            if !items.isEmpty && geo.size.width > 10 {
                let cell = (geo.size.width - 10) / CGFloat(items.count)
                let start = items.firstIndex { $0.id == selection } ?? 0
                let x = min(max((finger ?? (CGFloat(start) + 0.5) * cell) - cell / 2, 0), CGFloat(items.count - 1) * cell)
                let active = min(items.count - 1, Int((x / cell).rounded()))
                HStack(spacing: 0) {
                    ForEach(items) { item in
                        VStack(spacing: 3) {
                            Image(systemName: item.icon).font(.system(size: 23, weight: .semibold)).frame(height: 27)
                            Text(item.title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(item.id == items[active].id ? Color.orange : Color.primary)
                        .frame(width: cell, height: 56)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(item.title)
                        .accessibilityAddTraits(item.id == selection ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { selection = item.id }
                    }
                }
                .background(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.11)).frame(width: cell, height: 56)
                        .offset(x: x).animation(reduced || finger != nil ? nil : .spring(duration: 0.26), value: x)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).updating($finger) { value, state, _ in
                    state = value.location.x
                }.onEnded { value in
                    selection = items[max(0, min(items.count - 1, Int(value.location.x / cell)))].id
                })
                .sensoryFeedback(.selection, trigger: active)
                .padding(5)
                .modifier(BarSurface(enabled: useGlass && !opaque))
            }
        }.frame(height: 66)
    }
}

private struct BarSurface: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                content.background(.ultraThinMaterial, in: Capsule())
            }
            #else
            content.background(.ultraThinMaterial, in: Capsule())
            #endif
        } else {
            content.background(Color(uiColor: .secondarySystemBackground), in: Capsule())
        }
    }
}

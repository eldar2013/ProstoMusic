import SwiftUI

struct GlassTabItem: Identifiable, Hashable {
    let id: Int
    let title: String
    let icon: String
}

/// Custom bar only for older systems or when transparent UI is disabled.
struct GlassTabBar: View {
    @Binding var selection: Int
    let items: [GlassTabItem]
    var useGlass = true
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @GestureState private var finger: CGFloat? = nil
    private var glass: Bool { useGlass && !opaque }
    private var accent: Color { scheme == .dark ? .orange : Color(red: 0.70, green: 0.29, blue: 0.02) }

    var body: some View {
        GeometryReader { geo in
            if !items.isEmpty && geo.size.width > 10 {
                row(width: geo.size.width)
            }
        }.frame(height: 66)
    }

    private func row(width: CGFloat) -> some View {
        let cell = (width - 10) / CGFloat(items.count)
        let chosen = items.firstIndex { $0.id == selection } ?? 0
        let first = 5 + cell / 2
        let x = min(max(first, finger ?? (first + CGFloat(chosen) * cell)), width - first)
        let index = min(items.count - 1, max(0, Int((x - 5) / cell)))
        let lifted = glass && !reduced && finger != nil
        return ZStack {
            if glass {
                Capsule().fill(.ultraThinMaterial)
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.16), lineWidth: 0.8))
            } else {
                Capsule().fill(Color(uiColor: .secondarySystemBackground))
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.12), lineWidth: 1))
            }
            Capsule().fill(accent.opacity(glass ? 0.16 : 0.12))
                .background {
                    if glass { Capsule().fill(.thinMaterial) }
                }
                .overlay {
                    if glass {
                        Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.82), .white.opacity(0.1), .white.opacity(0.52)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    }
                }
                .frame(width: cell + (lifted ? 12 : 0), height: lifted ? 70 : 56)
                .shadow(color: .black.opacity(glass ? 0.13 : 0), radius: 5, y: 2)
                .position(x: x, y: 33)
                .animation(reduced || finger != nil ? nil : .spring(duration: 0.24), value: x)
            HStack(spacing: 0) {
                ForEach(items) { item in
                    let active = item.id == items[index].id
                    VStack(spacing: 3) {
                        Image(systemName: item.icon).font(.system(size: 22, weight: .semibold)).frame(height: 26)
                        Text(item.title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.65)
                    }
                    .foregroundStyle(active ? accent : Color.primary)
                    .scaleEffect(lifted && active ? 1.09 : 1)
                    .frame(width: cell, height: 56)
                }
            }
        }
        .frame(width: width, height: 66)
        .contentShape(Capsule())
        .gesture(DragGesture(minimumDistance: 0).updating($finger) { value, state, _ in
            state = value.location.x
        }.onEnded { value in
            let i = min(items.count - 1, max(0, Int((value.location.x - 5) / cell)))
            selection = items[i].id
        })
        .sensoryFeedback(.selection, trigger: index)
        .accessibilityRepresentation {
            HStack {
                ForEach(items) { item in
                    Button(item.title) { selection = item.id }
                        .accessibilityAddTraits(item.id == selection ? .isSelected : [])
                }
            }
        }
    }
}


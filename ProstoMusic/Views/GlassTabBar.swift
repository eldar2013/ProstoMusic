import SwiftUI
import UIKit

struct GlassTabItem: Identifiable, Hashable {
    let id: Int
    let title: String
    let icon: String
}

struct GlassTabBar: View {
    @Binding var selection: Int
    let items: [GlassTabItem]
    private let accent = Color(red: 1, green: 0.65, blue: 0.25)
    private let barHeight: CGFloat = 66
    private let inset: CGFloat = 5
    @State private var touchX: CGFloat?
    @State private var previewIndex: Int?
    private var isTouching: Bool { touchX != nil }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let itemWidth = (width - inset * 2) / CGFloat(max(items.count, 1))
            let selectedIndex = items.firstIndex(where: { $0.id == selection }) ?? 0
            let restX = inset + itemWidth * (CGFloat(selectedIndex) + 0.5)
            let lensX = touchX ?? restX
            let lensSize = CGSize(width: itemWidth + 12, height: barHeight + 5)
            ZStack {
                Capsule().fill(Color.white.opacity(0.025))
                    .modifier(TabBarGlassEffect(interactive: false))
                Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.8)
                itemsRow(itemWidth: itemWidth, active: false)
                itemsRow(itemWidth: itemWidth, active: true)
                    .scaleEffect(isTouching ? 1.12 : 1.04, anchor: UnitPoint(x: lensX / max(width, 1), y: 0.5))
                    .mask(Capsule().frame(width: lensSize.width, height: lensSize.height).position(x: lensX, y: barHeight / 2))
                Capsule()
                    .fill(accent.opacity(isTouching ? 0.10 : 0.07))
                    .modifier(TabBarGlassEffect(interactive: true))
                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.62), accent.opacity(0.38), .white.opacity(0.22)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                    .shadow(color: accent.opacity(0.22), radius: 10)
                    .frame(width: lensSize.width, height: lensSize.height)
                    .position(x: lensX, y: barHeight / 2)
                    .allowsHitTesting(false)
            }
            .overlay {
                itemsRow(itemWidth: itemWidth, active: false)
                    .allowsHitTesting(false)
            }
            .clipShape(Capsule())
            .frame(width: width, height: barHeight)
            .contentShape(Capsule())
            .scaleEffect(x: isTouching ? 1.035 : 1, y: isTouching ? 1.025 : 1)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard !items.isEmpty else { return }
                let x = min(max(value.location.x, inset + itemWidth / 2), width - inset - itemWidth / 2)
                let idx = min(max(Int((x - inset) / max(itemWidth, 1)), 0), items.count - 1)
                if touchX == nil { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                touchX = x
                if previewIndex != idx { previewIndex = idx; UISelectionFeedbackGenerator().selectionChanged() }
            }.onEnded { value in
                guard !items.isEmpty else { touchX = nil; return }
                let x = min(max(value.location.x, inset + itemWidth / 2), width - inset - itemWidth / 2)
                selection = items[min(max(Int((x - inset) / max(itemWidth, 1)), 0), items.count - 1)].id
                touchX = nil
                previewIndex = nil
            })
            .animation(.spring(response: 0.36, dampingFraction: 0.76), value: touchX)
            .animation(.spring(response: 0.38, dampingFraction: 0.8), value: selection)
        }
        .frame(height: barHeight)
        .accessibilityElement()
        .accessibilityLabel("Панель навигации")
        .accessibilityValue(items.first(where: { $0.id == selection })?.title ?? "")
    }

    private func itemsRow(itemWidth: CGFloat, active: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let selected = item.id == selection
                VStack(spacing: 3) {
                    Image(systemName: item.icon).font(.system(size: 24, weight: .semibold)).frame(height: 28)
                    Text(item.title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                }
                .foregroundStyle(active ? accent : (selected && !isTouching ? accent : .white))
                .frame(maxWidth: .infinity).frame(height: barHeight)
            }
        }
        .padding(.horizontal, inset)
    }
}

private struct TabBarGlassEffect: ViewModifier {
    let interactive: Bool

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if interactive {
                content.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                content.glassEffect(.regular, in: Capsule())
            }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(interactive ? 0.34 : 0.22), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
    }
}

#Preview {
    ZStack(alignment: .bottom) {
        Color(red: 0.105, green: 0.105, blue: 0.12).ignoresSafeArea()
        GlassTabBar(selection: .constant(0), items: [
            .init(id: 0, title: "Главная", icon: "house.fill"),
            .init(id: 1, title: "Поиск", icon: "magnifyingglass"),
            .init(id: 2, title: "Профиль", icon: "person.crop.circle"),
            .init(id: 3, title: "Настройки", icon: "gearshape.fill")
        ]).padding(.horizontal, 26).padding(.bottom, 8)
    }.preferredColorScheme(.dark)
}

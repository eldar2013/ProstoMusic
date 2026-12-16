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

    private let accent = Color(red: 1.00, green: 0.65, blue: 0.25)
    private let lensTint = Color(red: 1.00, green: 0.84, blue: 0.40)
    private let selectedPill = Color(red: 0.13, green: 0.125, blue: 0.133)
    private let barHeight: CGFloat = 66
    private let inset: CGFloat = 5

    @State private var touchX: CGFloat?
    @State private var previewIndex: Int?
    private var isTouching: Bool { touchX != nil }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let itemWidth = (width - inset * 2) / CGFloat(max(items.count, 1))
            let restX = inset + itemWidth * (CGFloat(selection) + 0.5)
            let lensX = touchX ?? restX
            let lensSize = CGSize(width: itemWidth + 16, height: barHeight + 8)

            ZStack(alignment: .topLeading) {
                Color.clear.frame(width: width, height: barHeight)
                    .modifier(GlassBarBackground())

                Capsule()
                    .fill(selectedPill.opacity(0.85))
                    .frame(width: itemWidth, height: barHeight - inset * 2)
                    .position(x: restX, y: barHeight / 2)
                    .opacity(isTouching ? 0 : 1)

                itemsRow(itemWidth: itemWidth, tinted: false)

                itemsRow(itemWidth: itemWidth, tinted: true)
                    .scaleEffect(isTouching ? 1.14 : 1,
                                 anchor: UnitPoint(x: lensX / max(width, 1), y: 0.5))
                    .mask(Capsule().frame(width: lensSize.width, height: lensSize.height)
                        .position(x: lensX, y: barHeight / 2))
                    .opacity(isTouching ? 1 : 0)

                GlassLens()
                    .frame(width: lensSize.width, height: lensSize.height)
                    .scaleEffect(isTouching ? 1 : 0.86)
                    .opacity(isTouching ? 1 : 0)
                    .position(x: lensX, y: barHeight / 2)
            }
            .frame(width: width, height: barHeight)
            .contentShape(Capsule())
            .scaleEffect(x: isTouching ? 1.05 : 1, y: isTouching ? 1.04 : 1)
            .gesture(dragGesture(width: width, itemWidth: itemWidth))
            .animation(.spring(response: 0.38, dampingFraction: 0.78), value: touchX)
            .animation(.spring(response: 0.42, dampingFraction: 0.80), value: selection)
        }
        .frame(height: barHeight)
        .accessibilityElement()
        .accessibilityLabel("Панель навигации")
        .accessibilityValue(items.indices.contains(selection) ? items[selection].title : "")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: selection = min(selection + 1, items.count - 1)
            case .decrement: selection = max(selection - 1, 0)
            @unknown default: break
            }
        }
    }

    private func itemsRow(itemWidth: CGFloat, tinted: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let active = !isTouching && item.id == selection
                VStack(spacing: 3) {
                    Image(systemName: item.icon)
                        .font(.system(size: 24, weight: .semibold))
                        .frame(height: 28)
                    Text(item.title)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(tinted ? lensTint : (active ? accent : Color.white))
                .frame(width: itemWidth, height: barHeight)
            }
        }
        .padding(.horizontal, inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(false)
    }

    private func index(for x: CGFloat, itemWidth: CGFloat) -> Int {
        min(max(Int((x - inset) / itemWidth), 0), items.count - 1)
    }

    private func dragGesture(width: CGFloat, itemWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let minX = inset + itemWidth * 0.5
                let maxX = width - inset - itemWidth * 0.5
                let x = min(max(value.location.x, minX), maxX)
                if touchX == nil { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                touchX = x
                let idx = index(for: x, itemWidth: itemWidth)
                if idx != previewIndex {
                    previewIndex = idx
                    UISelectionFeedbackGenerator().selectionChanged()
                }
            }
            .onEnded { value in
                selection = index(for: value.location.x, itemWidth: itemWidth)
                touchX = nil
                previewIndex = nil
            }
    }
}

private struct GlassBarBackground: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else { fallback(content) }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().fill(Color.white.opacity(0.04)))
            .overlay(Capsule().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08), .white.opacity(0.22)],
                               startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
    }
}

private struct GlassLens: View {
    var body: some View {
        ZStack {
            lensBase
            Capsule()
                .strokeBorder(AngularGradient(colors: [.cyan, .green, .yellow, .orange, .pink, .purple, .blue, .cyan],
                                              center: .center), lineWidth: 2.2)
                .blur(radius: 0.6)
                .opacity(0.8)
                .mask(LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .clear, location: 0.28),
                    .init(color: .clear, location: 0.72),
                    .init(color: .black, location: 1)
                ], startPoint: .top, endPoint: .bottom))
            Capsule().strokeBorder(LinearGradient(
                colors: [.white.opacity(0.70), .white.opacity(0.10), .white.opacity(0.35)],
                startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            Capsule().stroke(Color.black.opacity(0.35), lineWidth: 0.8).padding(-0.8)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private var lensBase: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Color.clear.glassEffect(.clear, in: Capsule())
        } else { fallbackBase }
        #else
        fallbackBase
        #endif
    }

    private var fallbackBase: some View {
        Capsule().fill(.ultraThinMaterial).overlay(Capsule().fill(Color.white.opacity(0.08)))
    }
}

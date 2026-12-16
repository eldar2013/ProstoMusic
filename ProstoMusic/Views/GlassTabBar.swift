import SwiftUI
import UIKit

// MARK: - Модель вкладки

struct GlassTabItem: Identifiable, Hashable {
    let id: Int
    let title: String
    let icon: String
}

// MARK: - Нижняя панель в стиле Liquid Glass (по видео)
//
// Что воспроизведено из видео:
//  1. Плавающая капсула со стеклом, поля по бокам, не прижата к краям.
//  2. В покое: выбранная вкладка = тёмная «таблетка» + оранжевые иконка и подпись.
//  3. При касании/перетаскивании: «таблетка» превращается в светлую прозрачную ЛИНЗУ,
//     крупнее вкладки, с радужной кромкой сверху и снизу и тёмным внешним контуром.
//  4. Содержимое под линзой увеличено (~1.14x) и подкрашено в тёплый жёлто-оранжевый.
//  5. Вся панель при касании слегка растягивается (~+5% по ширине), после отпускания возвращается.
//  6. Линза едет за пальцем с пружинным запаздыванием, на отпускании «приземляется» на ближайшую вкладку.
//
// iOS 26+: нативный glassEffect (настоящее преломление). iOS 16–25: материал + градиентные кромки.
// Значения анимации и размеров — оценка по кадрам видео, подгоните на устройстве.

struct GlassTabBar: View {
    @Binding var selection: Int
    let items: [GlassTabItem]

    // Цвета сняты с кадров видео (пипеткой)
    private let accent = Color(red: 1.00, green: 0.65, blue: 0.25)      // ≈ #FFA640
    private let lensTint = Color(red: 1.00, green: 0.84, blue: 0.40)    // тёплый жёлтый внутри линзы
    private let selectedPill = Color(red: 0.13, green: 0.125, blue: 0.133) // ≈ #212022

    private let barHeight: CGFloat = 66
    private let inset: CGFloat = 5

    /// Центр линзы по X, пока палец на панели. nil — палец отпущен.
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
            let lensSize = CGSize(width: itemWidth + 16, height: barHeight + 8)

            ZStack(alignment: .topLeading) {
                // 1. Стеклянная подложка
                Color.clear
                    .frame(width: width, height: barHeight)
                    .modifier(GlassBarBackground())

                // 2. Тёмная «таблетка» выбранной вкладки (только в покое)
                Capsule()
                    .fill(selectedPill.opacity(0.85))
                    .frame(width: itemWidth, height: barHeight - inset * 2)
                    .position(x: restX, y: barHeight / 2)
                    .opacity(isTouching ? 0 : 1)

                // 3. Иконки: белые, выбранная оранжевая (в покое)
                itemsRow(itemWidth: itemWidth, tinted: false)

                // 4. Увеличенная тёплая копия, видимая только внутри линзы
                itemsRow(itemWidth: itemWidth, tinted: true)
                    .scaleEffect(isTouching ? 1.14 : 1,
                                 anchor: UnitPoint(x: lensX / max(width, 1), y: 0.5))
                    .mask(
                        Capsule()
                            .frame(width: lensSize.width, height: lensSize.height)
                            .position(x: lensX, y: barHeight / 2)
                    )
                    .opacity(isTouching ? 1 : 0)

                // 5. Линза
                GlassLens()
                    .frame(width: lensSize.width, height: lensSize.height)
                    .scaleEffect(isTouching ? 1 : 0.86)
                    .opacity(isTouching ? 1 : 0)
                    .position(x: lensX, y: barHeight / 2)
            }
            .frame(width: width, height: barHeight)
            .contentShape(Capsule())
            // вся панель слегка «набухает» под пальцем
            .scaleEffect(x: isTouching ? 1.05 : 1, y: isTouching ? 1.04 : 1)
            .gesture(dragGesture(width: width, itemWidth: itemWidth))
            .animation(.spring(response: 0.38, dampingFraction: 0.78), value: touchX)
            .animation(.spring(response: 0.42, dampingFraction: 0.80), value: selection)
        }
        .frame(height: barHeight)
        .accessibilityElement()
        .accessibilityLabel("Панель навигации")
        .accessibilityValue(items.first(where: { $0.id == selection })?.title ?? "")
        .accessibilityAdjustableAction { direction in
            guard !items.isEmpty else { return }
            let current = items.firstIndex(where: { $0.id == selection }) ?? 0
            let next: Int
            switch direction {
            case .increment: next = min(current + 1, items.count - 1)
            case .decrement: next = max(current - 1, 0)
            @unknown default: return
            }
            selection = items[next].id
        }
    }

    // MARK: Ряд иконок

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

    // MARK: Жест

    private func index(for x: CGFloat, itemWidth: CGFloat) -> Int {
        guard !items.isEmpty, itemWidth > 0 else { return selection }
        let raw = Int((x - inset) / itemWidth)
        let safeIndex = min(max(raw, 0), items.count - 1)
        return items[safeIndex].id
    }

    private func clampedX(_ x: CGFloat, width: CGFloat, itemWidth: CGFloat) -> CGFloat {
        let minX = inset + itemWidth * 0.5
        let maxX = max(minX, width - inset - itemWidth * 0.5)
        return min(max(x, minX), maxX)
    }

    private func dragGesture(width: CGFloat, itemWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard !items.isEmpty, itemWidth > 0 else { return }
                let x = clampedX(value.location.x, width: width, itemWidth: itemWidth)
                let idx = index(for: x, itemWidth: itemWidth)

                if touchX == nil {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                touchX = x

                if idx != previewIndex {
                    previewIndex = idx
                    UISelectionFeedbackGenerator().selectionChanged()
                }
            }
            .onEnded { value in
                guard !items.isEmpty, itemWidth > 0 else {
                    touchX = nil
                    previewIndex = nil
                    return
                }
                let x = clampedX(value.location.x, width: width, itemWidth: itemWidth)
                selection = index(for: x, itemWidth: itemWidth)
                touchX = nil
                previewIndex = nil
            }
    }
}

// MARK: - Подложка панели

private struct GlassBarBackground: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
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
            .overlay(Capsule().fill(Color.white.opacity(0.04)))
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.45), .white.opacity(0.08), .white.opacity(0.22)],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            )
            .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
    }
}

// MARK: - Линза

private struct GlassLens: View {
    var body: some View {
        ZStack {
            lensBase

            // Радужная дисперсия на верхней и нижней кромке
            Capsule()
                .strokeBorder(
                    AngularGradient(
                        colors: [.cyan, .green, .yellow, .orange, .pink, .purple, .blue, .cyan],
                        center: .center
                    ),
                    lineWidth: 2.2
                )
                .blur(radius: 0.6)
                .opacity(0.8)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.00),
                            .init(color: .clear, location: 0.28),
                            .init(color: .clear, location: 0.72),
                            .init(color: .black, location: 1.00)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                )

            // Тонкий светлый ободок
            Capsule().strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.70), .white.opacity(0.10), .white.opacity(0.35)],
                    startPoint: .top, endPoint: .bottom
                ),
                lineWidth: 0.8
            )

            // Тёмный внешний контур (двойной контур как в видео)
            Capsule()
                .stroke(Color.black.opacity(0.35), lineWidth: 0.8)
                .padding(-0.8)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var lensBase: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Color.clear.glassEffect(.clear, in: Capsule())
        } else {
            fallbackBase
        }
        #else
        fallbackBase
        #endif
    }

    private var fallbackBase: some View {
        Capsule()
            .fill(.ultraThinMaterial)
            .overlay(Capsule().fill(Color.white.opacity(0.08)))
    }
}

// MARK: - Превью (тёмный фон и оранжевый фон, как в видео)

#Preview("Dark") {
    ZStack(alignment: .bottom) {
        Color(red: 0.11, green: 0.11, blue: 0.12).ignoresSafeArea()
        GlassTabBar(
            selection: .constant(0),
            items: [
                .init(id: 0, title: "Главная", icon: "house.fill"),
                .init(id: 1, title: "Серверы", icon: "server.rack"),
                .init(id: 2, title: "Настройки", icon: "gearshape.fill")
            ]
        )
        .padding(.horizontal, 26)
        .padding(.bottom, 8)
    }
    .preferredColorScheme(.dark)
}

#Preview("Orange") {
    ZStack(alignment: .bottom) {
        LinearGradient(colors: [.orange, .brown], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        GlassTabBar(
            selection: .constant(1),
            items: [
                .init(id: 0, title: "Главная", icon: "house.fill"),
                .init(id: 1, title: "Серверы", icon: "server.rack"),
                .init(id: 2, title: "Настройки", icon: "gearshape.fill")
            ]
        )
        .padding(.horizontal, 26)
        .padding(.bottom, 8)
    }
}

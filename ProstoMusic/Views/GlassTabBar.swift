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
    private let selectedPill = Color(red: 0.13, green: 0.125, blue: 0.133)
    private let barHeight: CGFloat = 66
    private let inset: CGFloat = 5
    @State private var lastHapticIndex: Int?

    var body: some View {
        GeometryReader { geo in
            let itemWidth = (geo.size.width - inset * 2) / CGFloat(max(items.count, 1))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.clear)
                    .modifier(GlassBarBackground())

                Capsule()
                    .fill(selectedPill.opacity(0.88))
                    .frame(width: itemWidth, height: barHeight - inset * 2)
                    .offset(x: inset + itemWidth * CGFloat(selection))
                    .animation(.spring(response: 0.38, dampingFraction: 0.78), value: selection)

                HStack(spacing: 0) {
                    ForEach(items) { item in
                        Button {
                            guard selection != item.id else { return }
                            selection = item.id
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 23, weight: .semibold))
                                    .frame(height: 28)
                                Text(item.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .foregroundStyle(selection == item.id ? accent : Color.white)
                            .frame(width: itemWidth, height: barHeight)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.title)
                        .accessibilityAddTraits(selection == item.id ? .isSelected : [])
                    }
                }
                .padding(.horizontal, inset)
            }
            .frame(width: geo.size.width, height: barHeight)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        let index = min(max(Int((value.location.x - inset) / max(itemWidth, 1)), 0), items.count - 1)
                        guard items.indices.contains(index), selection != items[index].id else { return }
                        selection = items[index].id
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
            )
        }
        .frame(height: barHeight)
        .accessibilityElement(children: .contain)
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
            .overlay(Capsule().fill(Color.white.opacity(0.035)))
            .overlay(Capsule().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08), .white.opacity(0.22)],
                               startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
    }
}

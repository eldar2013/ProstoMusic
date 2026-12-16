import SwiftUI

struct ContentView: View {
    @State private var tracks = Track.preview
    @State private var selectedTrack = Track.preview[0]
    @State private var selectedTab = 0
    @State private var showingPlayer = false
    private let catalog = DemoMusicCatalog()

    private let tabs: [GlassTabItem] = [
        .init(id: 0, title: "Главная", icon: "house.fill"),
        .init(id: 1, title: "Поиск", icon: "magnifyingglass"),
        .init(id: 2, title: "Профиль", icon: "person.crop.circle"),
        .init(id: 3, title: "Настройки", icon: "gearshape.fill")
    ]

    var body: some View {
        ZStack {
            Color(red: 0.285, green: 0.285, blue: 0.285).ignoresSafeArea()

            Group {
                switch selectedTab {
                case 1: SearchPlaceholderView()
                case 2: AccountPlaceholderView()
                case 3: SettingsPlaceholderView()
                default: homeView
                }
            }
        }
        .preferredColorScheme(.dark)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            GlassTabBar(selection: $selectedTab, items: tabs)
                .padding(.horizontal, 26)
                .padding(.bottom, 8)
                .background(.clear)
        }
        .sheet(isPresented: $showingPlayer) {
            PlayerView(track: selectedTrack)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
        }
        .task {
            if let loaded = try? await catalog.featuredTracks() {
                tracks = loaded
                if let first = loaded.first { selectedTrack = first }
            }
        }
    }

    private var homeView: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                // Горизонтальная лента: карточки непрерывно листаются слева направо.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        ForEach(tracks) { track in
                            Button {
                                selectedTrack = track
                                showingPlayer = true
                            } label: {
                                TrackCard(track: track)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                }
                .frame(height: 190)
                .padding(.top, 8)

                Spacer(minLength: 18)

                VStack(spacing: 8) {
                    Text("Привет")
                        .font(.system(size: 43, weight: .semibold, design: .rounded))
                        .tracking(-1.2)
                    Text("Что будем слушать?")
                        .font(.system(size: 35, weight: .bold, design: .rounded))
                        .tracking(-1.3)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.75)
                        .lineLimit(2)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)

                Spacer(minLength: 28)

                Button {
                    if let random = catalog.randomTrack(from: tracks) {
                        selectedTrack = random
                        showingPlayer = true
                    }
                } label: {
                    HStack(spacing: 13) {
                        Image(systemName: "dice.fill")
                            .font(.system(size: 25, weight: .medium))
                            .frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Случайная музыка")
                                .font(.system(size: 17, weight: .semibold))
                            Text("Выбрать что-нибудь наугад")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.68))
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(.trailing, 5)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .modifier(HomeGlassCapsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 28)
                .padding(.bottom, max(proxy.safeAreaInsets.bottom == 0 ? 22 : 14, 14))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct HomeGlassCapsule: ViewModifier {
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
            .overlay(Capsule().fill(.white.opacity(0.035)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
    }
}

private struct TrackCard: View {
    let track: Track

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(artColor.opacity(0.24))
                Circle()
                    .fill(artColor.opacity(0.36))
                    .frame(width: 94, height: 94)
                    .blur(radius: 1)
                Image(systemName: track.symbol)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(.white)
            }
            .frame(width: 126, height: 126)
            Text(track.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(track.artist)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
        }
        .frame(width: 126, alignment: .leading)
    }

    private var artColor: Color {
        switch track.tintName {
        case "purple": .purple
        case "teal": .teal
        case "orange": .orange
        case "blue": .blue
        case "cyan": .cyan
        default: .indigo
        }
    }
}

private struct SearchPlaceholderView: View {
    var body: some View { PlaceholderScreen(icon: "magnifyingglass", title: "Поиск", subtitle: "Здесь появится поиск музыки.") }
}
private struct AccountPlaceholderView: View {
    var body: some View { PlaceholderScreen(icon: "person.crop.circle", title: "Профиль", subtitle: "Твой профиль и избранное появятся здесь.") }
}
private struct SettingsPlaceholderView: View {
    var body: some View { PlaceholderScreen(icon: "gearshape.fill", title: "Настройки", subtitle: "Настройки приложения появятся здесь.") }
}
private struct PlaceholderScreen: View {
    let icon: String
    let title: String
    let subtitle: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 42)).foregroundStyle(.white.opacity(0.7))
            Text(title).font(.largeTitle.bold()).foregroundStyle(.white)
            Text(subtitle).foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    ContentView()
}

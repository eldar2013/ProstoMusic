import SwiftUI

struct ContentView: View {
    @State private var tracks = Track.preview
    @State private var selectedTrack = Track.preview[0]
    @State private var selectedTab = 0
    @State private var showingPlayer = false

    private let catalog = DemoMusicCatalog()

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(uiColor: .systemBackground), Color(uiColor: .secondarySystemBackground)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            Group {
                switch selectedTab {
                case 1:
                    SearchPlaceholderView()
                case 2:
                    AccountPlaceholderView()
                case 3:
                    SettingsPlaceholderView()
                default:
                    homeView
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomBar(selectedTab: $selectedTab)
                .padding(.horizontal, 22)
                .padding(.bottom, 8)
        }
        .sheet(isPresented: $showingPlayer) {
            PlayerView(track: selectedTrack)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .task {
            if let loaded = try? await catalog.featuredTracks() {
                tracks = loaded
                if let first = loaded.first { selectedTrack = first }
            }
        }
    }

    private var homeView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Привет")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("Что будем слушать?")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .tracking(-1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 24)

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Для тебя")
                            .font(.title2.bold())
                        Spacer()
                        Image(systemName: "arrow.left.arrow.right")
                            .foregroundStyle(.secondary)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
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
                        .padding(.vertical, 2)
                    }
                }

                Button {
                    if let random = catalog.randomTrack(from: tracks) {
                        selectedTrack = random
                        showingPlayer = true
                    }
                } label: {
                    HStack(spacing: 16) {
                        Image(systemName: "shuffle")
                            .font(.system(size: 23, weight: .semibold))
                            .frame(width: 52, height: 52)
                            .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 18))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Случайная музыка")
                                .font(.headline)
                            Text("Включить что-нибудь неожиданное")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.headline)
                    }
                    .foregroundStyle(.white)
                    .padding(18)
                    .background {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(LinearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                }
                .buttonStyle(.plain)

                Text("Твоя музыка. Без лишнего.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
    }
}

private struct TrackCard: View {
    let track: Track

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .fill(artColor.opacity(0.20))
                Circle()
                    .fill(artColor.opacity(0.35))
                    .frame(width: 105, height: 105)
                    .blur(radius: 1)
                Image(systemName: track.symbol)
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(artColor)
            }
            .frame(width: 148, height: 148)

            Text(track.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(track.artist)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 148, alignment: .leading)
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

private struct BottomBar: View {
    @Binding var selectedTab: Int
    private let items = [("house.fill", "Главная"), ("magnifyingglass", "Поиск"), ("person.crop.circle", "Профиль"), ("gearshape", "Настройки")]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        selectedTab = index
                    }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: items[index].0)
                            .font(.system(size: 18, weight: .semibold))
                        Text(items[index].1)
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(selectedTab == index ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background {
                        if selectedTab == index {
                            Capsule().fill(.primary.opacity(0.08))
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 18, y: 7)
    }
}

private struct SearchPlaceholderView: View {
    var body: some View { PlaceholderScreen(icon: "magnifyingglass", title: "Поиск", subtitle: "Здесь появится поиск музыки.") }
}
private struct AccountPlaceholderView: View {
    var body: some View { PlaceholderScreen(icon: "person.crop.circle", title: "Профиль", subtitle: "Твой профиль и избранное появятся здесь.") }
}
private struct SettingsPlaceholderView: View {
    var body: some View { PlaceholderScreen(icon: "gearshape", title: "Настройки", subtitle: "Настройки приложения появятся здесь.") }
}
private struct PlaceholderScreen: View {
    let icon: String
    let title: String
    let subtitle: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 42)).foregroundStyle(.secondary)
            Text(title).font(.largeTitle.bold())
            Text(subtitle).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    ContentView()
}

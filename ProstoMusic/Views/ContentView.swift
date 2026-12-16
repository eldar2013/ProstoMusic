import SwiftUI

struct ContentView: View {
    @State private var tracks: [Track] = []
    @State private var selectedTrack: Track?
    @StateObject private var audioPlayer = AudioPlayerService()
    @State private var selectedTab = 0
    @State private var showingPlayer = false
    private let catalog = InternetArchiveMusicCatalog()

    private let tabs: [GlassTabItem] = [
        .init(id: 0, title: "Главная", icon: "house.fill"),
        .init(id: 1, title: "Поиск", icon: "magnifyingglass"),
        .init(id: 2, title: "Профиль", icon: "person.crop.circle"),
        .init(id: 3, title: "Настройки", icon: "gearshape.fill")
    ]

    var body: some View {
        ZStack {
            Color(red: 0.105, green: 0.105, blue: 0.12).ignoresSafeArea()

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
                .background(Color.clear)
        }
        .sheet(isPresented: $showingPlayer) {
            if let selectedTrack {
                PlayerView(track: selectedTrack, queue: tracks, audioPlayer: audioPlayer)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.hidden)
            }
        }
        .task {
            if let loaded = try? await catalog.featuredTracks(), !loaded.isEmpty {
                tracks = loaded
            }
        }
    }

    private var homeView: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("ProstoMusic")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .tracking(1.4)
                            .foregroundStyle(.white.opacity(0.55))
                        Text("Твоя музыка.")
                            .font(.system(size: 29, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 24)

                if tracks.isEmpty {
                    ProgressView("Ищем бесплатную музыку…")
                        .tint(.white)
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(height: 220)
                } else {
                    VStack(spacing: 18) {
                        MarqueeTrackLane(tracks: tracks, reverse: false, onSelect: openTrack)
                        MarqueeTrackLane(tracks: tracks, reverse: true, onSelect: openTrack)
                    }
                    .frame(height: 220)
                }

                Spacer(minLength: 18)

                VStack(spacing: 8) {
                    Text("Привет")
                        .font(.system(size: 43, weight: .semibold, design: .rounded))
                        .tracking(-1.2)
                    Text("Что будем слушать?")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .tracking(-1.3)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.75)
                        .lineLimit(2)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)

                Spacer(minLength: 22)

                HStack {
                    Button {
                        if let random = catalog.randomTrack(from: tracks) {
                            openTrack(random)
                        }
                    } label: {
                        Image(systemName: "dice.fill")
                            .font(.system(size: 23, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .modifier(HomeGlassCircle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Случайная песня")
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.bottom, max(proxy.safeAreaInsets.bottom == 0 ? 20 : 12, 12))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func openTrack(_ track: Track) {
        selectedTrack = track
        audioPlayer.select(track, from: tracks)
        showingPlayer = true
    }
}

private struct MarqueeTrackLane: View {
    let tracks: [Track]
    let reverse: Bool
    let onSelect: (Track) -> Void

    private let tileSize: CGFloat = 88
    private let spacing: CGFloat = 13
    private let speed: Double = 23

    var body: some View {
        GeometryReader { geometry in
            let cycleWidth = CGFloat(max(tracks.count, 1)) * (tileSize + spacing)
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                let elapsed = timeline.date.timeIntervalSinceReferenceDate
                let distance = CGFloat(elapsed * speed).truncatingRemainder(dividingBy: max(cycleWidth, 1))
                let offset = reverse ? distance - cycleWidth : -distance

                HStack(spacing: spacing) {
                    ForEach(0..<3, id: \.self) { copy in
                        HStack(spacing: spacing) {
                            ForEach(tracks) { track in
                                Button {
                                    onSelect(track)
                                } label: {
                                    TrackArtwork(track: track, isAnimating: true)
                                        .frame(width: tileSize, height: tileSize)
                                        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous)
                                            .stroke(.white.opacity(0.16), lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .offset(x: offset)
                .frame(height: tileSize)
            }
            .frame(width: geometry.size.width, height: tileSize, alignment: .leading)
            .clipped()
        }
        .frame(height: tileSize)
    }
}

struct TrackArtwork: View {
    let track: Track
    var isAnimating: Bool = false

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isAnimating)) { timeline in
                let phase = timeline.date.timeIntervalSinceReferenceDate * 2.8
                let beat = 1 + (isAnimating ? 0.045 * (0.5 + 0.5 * sin(phase)) : 0)
                ZStack {
                    LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing)
                    Circle()
                        .fill(.white.opacity(0.23))
                        .frame(width: proxy.size.width * 0.8)
                        .offset(x: proxy.size.width * 0.32, y: -proxy.size.height * 0.28)
                        .blur(radius: 1)
                    Circle()
                        .fill(palette.last?.opacity(0.9) ?? .pink)
                        .frame(width: proxy.size.width * 0.72)
                        .offset(x: -proxy.size.width * 0.35, y: proxy.size.height * 0.36)
                        .blur(radius: 2)
                    Image(systemName: track.symbol)
                        .font(.system(size: proxy.size.width * 0.40, weight: .light))
                        .foregroundStyle(.white.opacity(0.96))
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                        .scaleEffect(beat)
                    if let artworkURL = track.artworkURL {
                        AsyncImage(url: artworkURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.clear
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
            }
        }
    }

    private var palette: [Color] {
        switch track.tintName {
        case "purple": [Color(red: 0.32, green: 0.12, blue: 0.72), .pink, .orange]
        case "teal": [Color(red: 0.02, green: 0.52, blue: 0.55), .cyan, .blue]
        case "orange": [Color(red: 0.95, green: 0.30, blue: 0.12), .orange, .yellow]
        case "blue": [Color(red: 0.08, green: 0.24, blue: 0.72), .purple, .cyan]
        case "cyan": [Color(red: 0.02, green: 0.48, blue: 0.68), .mint, .blue]
        default: [.indigo, .purple, .pink]
        }
    }
}

private struct HomeGlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Circle())
        } else { fallback(content) }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().fill(.white.opacity(0.035)))
            .overlay(Circle().strokeBorder(.white.opacity(0.32), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.24), radius: 16, y: 7)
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

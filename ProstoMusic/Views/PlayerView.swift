import SwiftUI

struct PlayerView: View {
    let track: Track
    let queue: [Track]
    let sourceTracks: [Track]
    @ObservedObject var audioPlayer: AudioPlayerService
    var useGlass: Bool = true
    var onDownload: (Track) -> Void = { _ in }
    var onFavorite: (Track) -> Void = { _ in }
    var isDownloaded = false
    var isDownloading = false
    var isFavorite = false
    @Environment(\.dismiss) private var dismiss
    @State private var showsLyrics = false
    @State private var showsEqualizer = false
    @State private var showsSources = false
    @StateObject private var lyricsService = LyricsService()

    private var displayedTrack: Track { audioPlayer.currentTrack ?? track }
    private var isPlaying: Bool { audioPlayer.currentTrack?.id == displayedTrack.id && audioPlayer.isPlaying }
    private var isLoading: Bool { audioPlayer.currentTrack?.id == displayedTrack.id && audioPlayer.isBuffering }
    private var progress: Double { audioPlayer.duration > 0 ? audioPlayer.currentTime / audioPlayer.duration : 0 }
    private var matchingSources: [Track] { TrackGrouping.matching(displayedTrack, in: sourceTracks + queue + [displayedTrack]) }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                header.padding(.top, 8)
                Spacer(minLength: 12)

                ZStack {
                    if showsEqualizer {
                        CircularEqualizer(isAnimating: isPlaying, meter: audioPlayer.meter)
                    } else {
                        TrackArtwork(track: displayedTrack, isAnimating: isPlaying)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(.primary.opacity(0.35), lineWidth: 0.8))
                            .shadow(color: .black.opacity(0.3), radius: 24, y: 12)

                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: showsLyrics ? 0 : min(geo.size.height * 0.46, geo.size.width * 1.12))

                Spacer(minLength: 20)

                VStack(spacing: 5) {
                    Text(displayedTrack.title)
                        .font(.system(size: 29, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(displayedTrack.artist)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.65))
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 5) {
                    WaveformProgress(progress: progress, isPlaying: isPlaying)
                        .frame(height: 42)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                            audioPlayer.seek(to: min(max(value.location.x / max(geo.size.width - 44, 1), 0), 1))
                        })
                    HStack {
                        Text(timeString(audioPlayer.currentTime))
                        Spacer()
                        Text(timeString(audioPlayer.duration > 0 ? audioPlayer.duration : displayedTrack.duration))
                    }
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.78))
                }
                .padding(.top, 20)
                .padding(.horizontal, 22)

                Spacer(minLength: 15)

                if let error = audioPlayer.errorMessage {
                    Text(error).font(.system(size: 12)).foregroundStyle(.red.opacity(0.9)).padding(.horizontal, 24)
                }

                if showsLyrics {
                    Group {
                        if lyricsService.isLoading {
                            ProgressView("Ищем текст песни…")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if let document = lyricsService.document {
                            SynchronizedLyricsView(document: document, currentTime: audioPlayer.currentTime)
                                .frame(height: max(geo.size.height * 0.34, 190))
                        } else {
                            Text(lyricsService.errorMessage ?? "Текст пока не найден.")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .padding(.horizontal, 6)
                } else {
                    HStack(alignment: .center, spacing: 0) {
                        Button { onDownload(displayedTrack) } label: {
                            Group {
                                if isDownloading { ProgressView().tint(.primary) }
                                else { Image(systemName: isDownloaded ? "checkmark.circle.fill" : "arrow.down.to.line")
                                    .foregroundStyle(isDownloaded ? .green : .primary) }
                            }.font(.system(size: 22, weight: .semibold)).frame(width: 42, height: 52)
                        }.disabled(isDownloaded || isDownloading)
                        Spacer(minLength: 8)
                        Button { audioPlayer.restartCurrentTrack() } label: { Image(systemName: "repeat").font(.system(size: 22, weight: .medium)) }
                            .accessibilityLabel("Начать песню заново")
                            .accessibilityHint("Перематывает текущую песню в начало и запускает её снова")
                        Spacer(minLength: 8)
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.62)) {
                                audioPlayer.togglePlayback(displayedTrack, from: queue)
                            }
                        } label: {
                            ZStack {
                                Circle().fill(Color.primary).frame(width: 82, height: 82)
                                if isLoading { ProgressView().tint(Color(uiColor: .systemBackground)).scaleEffect(1.25) }
                                else { Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 29, weight: .bold)).foregroundStyle(Color(uiColor: .systemBackground)) }
                            }
                        }
                        Spacer(minLength: 8)
                        VStack(spacing: 17) {
                            Button { audioPlayer.playPrevious() } label: { Image(systemName: "backward.end.fill").font(.system(size: 24)) }
                            Button { audioPlayer.playNext() } label: { Image(systemName: "forward.end.fill").font(.system(size: 24)) }
                        }
                        Spacer(minLength: 8)
                        Button { onFavorite(displayedTrack) } label: {
                            Image(systemName: isFavorite ? "heart.fill" : "heart")
                                .font(.system(size: 25, weight: .semibold))
                                .foregroundStyle(isFavorite ? Color(red: 1, green: 0.65, blue: 0.25) : .primary)
                                .frame(width: 42, height: 52)
                        }
                    }.foregroundStyle(.primary).buttonStyle(.plain)
                }

                Spacer(minLength: 16)

                HStack(spacing: 10) {
                    Button {
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                            let shouldLoad = !showsLyrics
                            showsLyrics.toggle()
                            if shouldLoad {
                                Task { await lyricsService.load(for: displayedTrack) }
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: showsLyrics ? "music.note" : "text.alignleft")
                                .font(.system(size: 18, weight: .semibold))
                            Spacer()
                            Text(showsLyrics ? "Плеер" : "Текст песни")
                                .font(.system(size: 15, weight: .semibold))
                            Spacer()
                            Image(systemName: "text.alignleft").opacity(0)
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 18)
                        .frame(height: 56)
                        .modifier(PlayerGlassCapsule(useGlass: useGlass))
                    }
                    .buttonStyle(.plain)

                    Button { showsSources = true } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "square.stack.3d.up")
                                .font(.system(size: 18, weight: .semibold))
                            Text("Источники")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(.primary)
                        .frame(width: 92, height: 56)
                        .modifier(PlayerGlassCapsule(useGlass: useGlass))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Показать источники этой песни")
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        }
        .onChange(of: displayedTrack.id) { _, _ in
            if showsLyrics { Task { await lyricsService.load(for: displayedTrack) } }
        }
        .sheet(isPresented: $showsSources) {
            NavigationStack {
                List {
                    Section {
                        ForEach(matchingSources) { source in
                            Button {
                                audioPlayer.select(source, from: queue + sourceTracks)
                                audioPlayer.play()
                                showsSources = false
                            } label: {
                                HStack(spacing: 12) {
                                    TrackArtwork(track: source).frame(width: 48, height: 48)
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(sourceName(for: source)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                        Text(source.title).font(.caption).foregroundStyle(.primary.opacity(0.65)).lineLimit(1)
                                        Text(source.licenseURL.contains("creativecommons.org") ? "Creative Commons" : "Доступно в каталоге")
                                            .font(.caption2).foregroundStyle(.primary.opacity(0.48))
                                    }
                                    Spacer()
                                    if source.id == displayedTrack.id {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(red: 1, green: 0.65, blue: 0.25))
                                    } else {
                                        Image(systemName: "play.circle").foregroundStyle(.primary.opacity(0.8))
                                    }
                                }.padding(.vertical, 4)
                            }.listRowBackground(Color.primary.opacity(0.055))
                        }
                    } header: { Text("Доступные версии") }
                    Section {
                        Text("Показаны только реально найденные версии, которые ProstoMusic может воспроизводить напрямую. Закрытые каталоги не выдаются за доступные потоки.")
                            .font(.footnote).foregroundStyle(.primary.opacity(0.6))
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Color(uiColor: .systemBackground))
                .navigationTitle("Источники")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { showsSources = false }.foregroundStyle(.primary) } }
                .toolbar(useGlass ? .visible : .hidden, for: .navigationBar)
                .safeAreaInset(edge: .top) {
                    if !useGlass {
                        HStack { Text("Источники").bold(); Spacer(); Button("Готово") { showsSources = false }.buttonStyle(.plain) }.padding().background(Color(uiColor: .systemBackground))
                    }
                }
            }.pmSheet(useGlass)
                    }
    }

    private func sourceName(for track: Track) -> String {
        if track.id.hasPrefix("soundcloud:") { return "SoundCloud" }
        if track.id.hasPrefix("audius:") { return "Audius" }
        if track.sourceURL.host?.contains("archive.org") == true { return "Internet Archive" }
        return track.sourceURL.host ?? "Музыкальный каталог"
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 42, height: 42)
                    .modifier(PlayerGlassCircle(useGlass: useGlass))
            }
            Button {
                audioPlayer.stop()
                dismiss()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 42, height: 42)
                    .modifier(PlayerGlassCircle(useGlass: useGlass))
            }.accessibilityLabel("Остановить и закрыть песню")
            Spacer(minLength: 0)
            Text(track.title)
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Button {
                showsEqualizer.toggle()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 42, height: 42)
                    .modifier(PlayerGlassCircle(useGlass: useGlass))
            }
            .accessibilityLabel(showsEqualizer ? "Показать обложку" : "Показать эквалайзер")
        }
    }

    private func timeString(_ seconds: TimeInterval) -> String {
        let value = Int(seconds)
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

private struct CircularEqualizer: View {
    let isAnimating: Bool
    @ObservedObject var meter: AudioMeter

    var body: some View {
        GeometryReader { proxy in
            let radius = min(proxy.size.width, proxy.size.height) * 0.43
            let innerRadius = radius * 0.66
            let discSize = max((innerRadius - 2) * 2, 0)
            ZStack {
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(red: 0.19, green: 0.09, blue: 0.31).opacity(0.82),
                                 Color(red: 0.10, green: 0.07, blue: 0.17).opacity(0.55)],
                        center: .center, startRadius: 0, endRadius: innerRadius
                    ))
                    .frame(width: discSize, height: discSize)
                Circle()
                    .stroke(Color(red: 0.77, green: 0.32, blue: 0.98).opacity(0.22), lineWidth: 1)
                    .frame(width: discSize + 2, height: discSize + 2)
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isAnimating)) { timeline in
                    let phase = isAnimating ? timeline.date.timeIntervalSinceReferenceDate * 2.0 : 0
                    Canvas { context, size in
                        drawVisualizer(in: &context, size: size, phase: phase, spectrum: meter.audioSpectrum)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityLabel("Круговой спектральный эквалайзер, реагирующий на музыку")
    }

    private func drawVisualizer(in context: inout GraphicsContext, size: CGSize, phase: Double, spectrum: [Double]) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) * 0.43
        let innerRadius = radius * 0.66
        let count = 40
        let lineWidth = max(1.35, min(2.4, radius * 0.012))
        let colors: [Color] = [
            Color(red: 0.98, green: 0.35, blue: 0.72),
            Color(red: 0.77, green: 0.32, blue: 0.98),
            Color(red: 0.48, green: 0.38, blue: 1.0)
        ]

        let bands = spectrum.isEmpty ? Array(repeating: 0.0, count: 8) : spectrum
        let bandCount = bands.count
        let bass = max(bands[0], bands[min(1, bandCount - 1)])
        var paths = [Path(), Path(), Path()]

        for index in 0..<count {
            let angle = Double(index) / Double(count) * .pi * 2 - .pi / 2
            let position = Double(index) / Double(count) * Double(bandCount)
            let bandIndex = Int(position) % bandCount
            let nextIndex = (bandIndex + 1) % bandCount
            let fraction = position - floor(position)
            let band = bands[bandIndex] * (1 - fraction) + bands[nextIndex] * fraction
            let previous = bands[(bandIndex + bandCount - 1) % bandCount]
            let amplitude = band * 0.78 + previous * 0.12 + bass * 0.10
            let idle = isAnimating ? 0.025 + 0.018 * (0.5 + 0.5 * sin(phase * 1.4 + Double(index) * 0.11)) : 0
            let length = 5 + idle * radius + (isAnimating ? amplitude * radius * 0.58 : 0)
            let outerRadius = min(innerRadius + length, radius)

            let colorIndex = min(index * colors.count / count, colors.count - 1)
            paths[colorIndex].move(to: CGPoint(
                x: center.x + cos(CGFloat(angle)) * innerRadius,
                y: center.y + sin(CGFloat(angle)) * innerRadius
            ))
            paths[colorIndex].addLine(to: CGPoint(
                x: center.x + cos(CGFloat(angle)) * outerRadius,
                y: center.y + sin(CGFloat(angle)) * outerRadius
            ))
        }

        for index in paths.indices {
            context.stroke(paths[index], with: .color(colors[index].opacity(0.82)),
                           style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        }
    }
}

private struct WaveformProgress: View {
    let progress: Double
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12, paused: !isPlaying)) { timeline in
            let phase = isPlaying ? timeline.date.timeIntervalSinceReferenceDate * 3 : 0
            Canvas { context, size in
                let count = 48
                let mid = size.height / 2
                for index in 0..<count {
                    let x = CGFloat(index) / CGFloat(count - 1) * size.width
                    let wave = abs(sin(Double(index) * 0.57 + phase * 0.12))
                    let detail = abs(cos(Double(index) * 0.19 + phase * 0.08))
                    let height = 4 + CGFloat(wave * detail) * (size.height * 0.78)
                    let rect = CGRect(x: x, y: mid - height / 2, width: 2.2, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.1),
                                 with: .color(x / size.width <= progress ? .primary : .primary.opacity(0.28)))
                }
            }
        }
    }
}

private struct PlayerGlassCapsule: ViewModifier {
    var useGlass: Bool

    func body(content: Content) -> some View {
        if !useGlass {
            content
                .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.2), lineWidth: 0.8))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular, in: Capsule())
            } else { fallback(content) }
            #else
            fallback(content)
            #endif
        }
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.3), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.22), radius: 16, y: 7)
    }
}

private struct PlayerGlassCircle: ViewModifier {
    var useGlass: Bool

    func body(content: Content) -> some View {
        if !useGlass {
            content
                .background(Color(uiColor: .secondarySystemBackground), in: Circle())
                .overlay(Circle().stroke(.primary.opacity(0.2), lineWidth: 0.8))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular, in: Circle())
            } else {
                content.background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.primary.opacity(0.3), lineWidth: 0.8))
            }
            #else
            content.background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(.primary.opacity(0.3), lineWidth: 0.8))
            #endif
        }
    }
}

#Preview {
    Text("Player preview requires an audio track")
}


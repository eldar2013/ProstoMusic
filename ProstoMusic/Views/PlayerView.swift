import SwiftUI

struct PlayerView: View {
    let track: Track
    let queue: [Track]
    let sourceTracks: [Track]
    @ObservedObject var audioPlayer: AudioPlayerService
    var onDownload: (Track) -> Void = { _ in }
    var onFavorite: (Track) -> Void = { _ in }
    var isDownloaded = false
    var isDownloading = false
    var isFavorite = false
    @Environment(\.dismiss) private var dismiss
    @State private var showsLyrics = false
    @State private var showsEqualizer = false
    @State private var showsSources = false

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
                        CircularEqualizer(isAnimating: isPlaying, audioLevel: audioPlayer.audioLevel, spectrum: audioPlayer.audioSpectrum)
                            .padding(geo.size.width * 0.13)
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        TrackArtwork(track: displayedTrack, isAnimating: isPlaying)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.35), lineWidth: 0.8))
                            .shadow(color: .black.opacity(0.3), radius: 24, y: 12)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: min(geo.size.width - 44, geo.size.height * 0.43))

                Spacer(minLength: 20)

                VStack(spacing: 5) {
                    Text(displayedTrack.title)
                        .font(.system(size: 29, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(displayedTrack.artist)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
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
                    .foregroundStyle(.white.opacity(0.78))
                }
                .padding(.top, 20)
                .padding(.horizontal, 22)

                Spacer(minLength: 15)

                if let error = audioPlayer.errorMessage {
                    Text(error).font(.system(size: 12)).foregroundStyle(.red.opacity(0.9)).padding(.horizontal, 24)
                }

                if showsLyrics {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Текст песни")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Текст появится после подключения источника, который предоставляет его на законных основаниях.")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.62))
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    }
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(alignment: .center, spacing: 0) {
                        Button { onDownload(displayedTrack) } label: {
                            Group {
                                if isDownloading { ProgressView().tint(.white) }
                                else { Image(systemName: isDownloaded ? "checkmark.circle.fill" : "arrow.down.to.line")
                                    .foregroundStyle(isDownloaded ? .green : .white) }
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
                                Circle().fill(.white).frame(width: 82, height: 82)
                                if isLoading { ProgressView().tint(.black).scaleEffect(1.25) }
                                else { Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 29, weight: .bold)).foregroundStyle(.black) }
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
                                .foregroundStyle(isFavorite ? Color(red: 1, green: 0.65, blue: 0.25) : .white)
                                .frame(width: 42, height: 52)
                        }
                    }.foregroundStyle(.white).buttonStyle(.plain)
                }

                Spacer(minLength: 16)

                HStack(spacing: 10) {
                    Button {
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                            showsLyrics.toggle()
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
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(height: 56)
                        .modifier(PlayerGlassCapsule())
                    }
                    .buttonStyle(.plain)

                    Button { showsSources = true } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "square.stack.3d.up")
                                .font(.system(size: 18, weight: .semibold))
                            Text("Источники")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(width: 92, height: 56)
                        .modifier(PlayerGlassCapsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Показать источники этой песни")
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.105, green: 0.105, blue: 0.12).ignoresSafeArea())
        }
        .preferredColorScheme(.dark)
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
                                        Text(sourceName(for: source)).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                        Text(source.title).font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                                        Text(source.licenseURL.contains("creativecommons.org") ? "Creative Commons" : "Доступно в каталоге")
                                            .font(.caption2).foregroundStyle(.white.opacity(0.48))
                                    }
                                    Spacer()
                                    if source.id == displayedTrack.id {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(red: 1, green: 0.65, blue: 0.25))
                                    } else {
                                        Image(systemName: "play.circle").foregroundStyle(.white.opacity(0.8))
                                    }
                                }.padding(.vertical, 4)
                            }.listRowBackground(Color.white.opacity(0.055))
                        }
                    } header: { Text("Доступные версии") }
                    Section {
                        Text("Показаны только реально найденные версии, которые ProstoMusic может воспроизводить напрямую. Закрытые каталоги не выдаются за доступные потоки.")
                            .font(.footnote).foregroundStyle(.white.opacity(0.6))
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Color(red: 0.105, green: 0.105, blue: 0.12))
                .navigationTitle("Источники")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { showsSources = false }.foregroundStyle(.white) } }
            }
            .preferredColorScheme(.dark)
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
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .modifier(PlayerGlassCircle())
            }
            Button {
                audioPlayer.stop()
                dismiss()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .modifier(PlayerGlassCircle())
            }.accessibilityLabel("Остановить и закрыть песню")
            Spacer(minLength: 0)
            Text(track.title)
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Button {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                    showsEqualizer.toggle()
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .modifier(PlayerGlassCircle())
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
    let audioLevel: Double
    let spectrum: [Double]

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isAnimating)) { timeline in
                let phase = isAnimating ? timeline.date.timeIntervalSinceReferenceDate * 2.4 : 0.0
                Canvas { context, size in
                    drawRings(in: &context, size: size, phase: phase, level: audioLevel, spectrum: spectrum)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("Круговой эквалайзер, реагирующий на уровень аудиосигнала")
    }

    private func drawRings(in context: inout GraphicsContext, size: CGSize, phase: Double, level: Double, spectrum: [Double]) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let baseRadius = min(size.width, size.height) * 0.31
        let colors: [Color] = [.cyan, .purple, .pink, .orange]

        for ring in 0..<4 {
            var path = Path()
            let pointCount = 180
            let ringColor = colors[ring].opacity(0.85 - Double(ring) * 0.12)

            for index in 0...pointCount {
                let angle = Double(index) / Double(pointCount) * Double.pi * 2
                let frequency = Double(5 + ring)
                let direction = ring.isMultiple(of: 2) ? 1.0 : -0.8
                let wave = sin(angle * frequency + phase * direction)
                let detail = cos(angle * 11.0 - phase * 0.7)
                let signal = min(max(level, 0), 1)
                let band = spectrum.isEmpty ? signal : spectrum[(index * spectrum.count / pointCount) % spectrum.count]
                let idlePulse = 1.0 + 1.5 * (0.5 + 0.5 * sin(phase * 1.7 + Double(ring)))
                let bassBoost = spectrum.count >= 3 ? max(spectrum[0], spectrum[1], spectrum[2]) : band
                let responsiveBand = band * 0.72 + bassBoost * 0.28
                let amplitude = isAnimating
                    ? idlePulse + responsiveBand * (ring == 0 ? 76.0 : 58.0) + signal * (5.0 + 3.0 * wave + detail)
                    : 1.0
                let radius = baseRadius + CGFloat(ring) * 10.0 + CGFloat(amplitude)
                let point = CGPoint(
                    x: center.x + CGFloat(cos(angle)) * radius,
                    y: center.y + CGFloat(sin(angle)) * radius
                )

                if index == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }

            path.closeSubpath()
            context.stroke(path, with: .color(ringColor), lineWidth: ring == 0 ? 2.8 : 1.8)
        }

        let centerDot = CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)
        context.fill(Path(ellipseIn: centerDot), with: .color(.white))
    }
}

private struct WaveformProgress: View {
    let progress: Double
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !isPlaying)) { timeline in
            let phase = isPlaying ? timeline.date.timeIntervalSinceReferenceDate * 3 : 0
            Canvas { context, size in
                let count = 92
                let mid = size.height / 2
                for index in 0..<count {
                    let x = CGFloat(index) / CGFloat(count - 1) * size.width
                    let wave = abs(sin(Double(index) * 0.57 + phase * 0.12))
                    let detail = abs(cos(Double(index) * 0.19 + phase * 0.08))
                    let height = 4 + CGFloat(wave * detail) * (size.height * 0.78)
                    let rect = CGRect(x: x, y: mid - height / 2, width: 2.2, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.1),
                                 with: .color(x / size.width <= progress ? .white : .white.opacity(0.28)))
                }
            }
        }
    }
}

private struct PlayerGlassCapsule: ViewModifier {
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
            .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.22), radius: 16, y: 7)
    }
}

private struct PlayerGlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Circle())
        } else {
            content.background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 0.8))
        }
        #else
        content.background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 0.8))
        #endif
    }
}

#Preview {
    Text("Player preview requires an audio track")
}

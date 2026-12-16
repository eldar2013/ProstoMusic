import SwiftUI

struct PlayerView: View {
    let track: Track
    @Environment(\.dismiss) private var dismiss
    @State private var isPlaying = false
    @State private var showsLyrics = false
    @State private var progress = 0.18

    var body: some View {
        VStack(spacing: 22) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.headline)
                        .frame(width: 42, height: 42)
                        .background(.ultraThinMaterial, in: Circle())
                }
                Spacer()
                VStack(spacing: 2) {
                    Text("СЕЙЧАС ИГРАЕТ")
                        .font(.caption2.weight(.bold))
                        .tracking(1.4)
                        .foregroundStyle(.secondary)
                    Text(track.album)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
                Spacer()
                Button {} label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.headline)
                        .frame(width: 42, height: 42)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
            .padding(.top, 12)

            Spacer(minLength: 4)

            ZStack {
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(LinearGradient(colors: [artColor.opacity(0.8), artColor.opacity(0.35), .black.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle()
                    .stroke(.white.opacity(0.18), lineWidth: 1)
                    .padding(28)
                Circle()
                    .fill(.white.opacity(0.08))
                    .padding(58)
                Image(systemName: track.symbol)
                    .font(.system(size: 94, weight: .ultraLight))
                    .foregroundStyle(.white)
                    .symbolEffect(.pulse, isActive: isPlaying)
            }
            .aspectRatio(1, contentMode: .fit)
            .padding(.horizontal, 12)
            .shadow(color: artColor.opacity(0.25), radius: 28, y: 14)

            VStack(spacing: 5) {
                Text(track.title).font(.title2.bold()).lineLimit(1)
                Text(track.artist).font(.subheadline).foregroundStyle(.secondary)
            }

            VStack(spacing: 8) {
                Slider(value: $progress)
                    .tint(.primary)
                HStack {
                    Text(timeString(track.duration * progress))
                    Spacer()
                    Text(timeString(track.duration))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 42) {
                Button {} label: { Image(systemName: "shuffle").font(.title3) }
                Button {} label: { Image(systemName: "backward.end.fill").font(.title) }
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { isPlaying.toggle() }
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .foregroundStyle(.background)
                        .frame(width: 68, height: 68)
                        .background(.primary, in: Circle())
                }
                Button {} label: { Image(systemName: "forward.end.fill").font(.title) }
                Button {} label: { Image(systemName: "repeat").font(.title3) }
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.spring()) { showsLyrics.toggle() }
            } label: {
                HStack {
                    Image(systemName: showsLyrics ? "music.note" : "text.alignleft")
                    Text(showsLyrics ? "Обложка и плеер" : "Текст песни")
                    Spacer()
                    Image(systemName: "chevron.up")
                }
                .font(.subheadline.weight(.semibold))
                .padding(18)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)

            if showsLyrics {
                Text("Текст песни появится, когда подключим источник, который предоставляет его на законных основаниях.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                    .padding(.horizontal, 4)
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 18)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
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

    private func timeString(_ seconds: TimeInterval) -> String {
        let value = Int(seconds)
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

#Preview {
    PlayerView(track: Track.preview[0])
}

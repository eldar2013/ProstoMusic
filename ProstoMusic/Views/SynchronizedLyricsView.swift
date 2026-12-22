import SwiftUI

struct SynchronizedLyricsView: View {
    let document: LyricsDocument
    let currentTime: TimeInterval

    private var activeLine: TimedLyricLine? {
        document.lines.last(where: { $0.start <= currentTime })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Текст песни")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Spacer()
                if !document.isSynchronized {
                    Text("Без синхронизации")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.55))
                } else if !document.isWordSynchronized {
                    Text("По строкам")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(document.lines) { line in
                            lyricLine(line)
                                .id(line.id)
                        }
                    }
                    .padding(.vertical, 30)
                    .padding(.horizontal, 4)
                }
                .scrollIndicators(.hidden)
                .onChange(of: activeLine?.id) { _, newValue in
                    guard let newValue, document.isSynchronized else { return }
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
                .onAppear {
                    if let id = activeLine?.id { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func lyricLine(_ line: TimedLyricLine) -> some View {
        let isActive = activeLine?.id == line.id
        if document.isSynchronized {
            lyricWords(line, isActive: isActive)
                .font(.system(size: isActive ? 27 : 23, weight: isActive ? .bold : .semibold, design: .rounded))
                .lineSpacing(5)
                .animation(.easeInOut(duration: 0.18), value: activeLine?.id)
        } else {
            Text(line.text)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func lyricWords(_ line: TimedLyricLine, isActive: Bool) -> some View {
        line.words.reduce(Text("")) { result, word in
            let isSung = currentTime >= word.start
            let displayText = word.text.last?.isWhitespace == true ? word.text : word.text + " "
            let fragment = Text(displayText)
                .foregroundColor(isSung ? .white : Color(uiColor: .secondaryLabel).opacity(0.62))
            return result + fragment
        }
    }
}

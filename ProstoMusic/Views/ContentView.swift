import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ContentView: View {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("liquidGlassEnabled") private var liquidGlassEnabled = true
    @AppStorage("profileName") private var profileName = "Мой профиль"
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var profileImageData = UserDefaults.standard.data(forKey: "profileImageData")
    @State private var selectedProfilePhoto: PhotosPickerItem?
    @State private var showingProfileEditor = false
    @State private var showingProfileActions = false
    @State private var selectedProfileLibrary = 0
    @State private var tracks: [Track] = []
    @State private var searchResults: [Track] = []
    @State private var selectedTrack: Track?
    @StateObject private var audioPlayer = AudioPlayerService()
    @State private var selectedTab = 0
    @State private var showingPlayer = false
    @State private var searchText = ""
    @State private var searchHistory = UserDefaults.standard.stringArray(forKey: "searchHistory") ?? []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var homeError: String?
    @State private var retryCount = 0
    @State private var isExportingFavorites = false
    @State private var isImportingFavorites = false
    @State private var playlistMessage: String?
    @State private var downloadError: String?
    @State private var showingPlaylistActions = false
    @State private var isSelectingFavorites = false
    @State private var selectedFavoriteIDs: Set<String> = []
    @State private var favoriteLibrary: [Track] = (try? JSONDecoder().decode([Track].self, from: UserDefaults.standard.data(forKey: "favoriteTracks") ?? Data())) ?? []
    @State private var downloadedLibrary: [Track] = (try? JSONDecoder().decode([Track].self, from: UserDefaults.standard.data(forKey: "downloadedTracks") ?? Data())) ?? []
    @State private var activeDownloads: [String: Track] = [:]
    @State private var downloadProgress: [String: Double] = [:]
    @State private var downloadTasks: [String: Task<Void, Never>] = [:]
    private var catalog: FreeMusicCatalog { FreeMusicCatalog() }
    private var glass: Bool { liquidGlassEnabled && !reduceTransparency }
    private let accent = Color(red: 1, green: 0.65, blue: 0.25)
    private let tabs: [GlassTabItem] = [
        .init(id: 0, title: "Главная", icon: "house.fill"),
        .init(id: 1, title: "Поиск", icon: "magnifyingglass"),
        .init(id: 2, title: "Профиль", icon: "person.crop.circle"),
        .init(id: 3, title: "Настройки", icon: "gearshape.fill")
    ]
    private var allKnownTracks: [Track] {
        var unique: [String: Track] = [:]
        (tracks + searchResults).forEach { unique[$0.id] = $0 }
        return Array(unique.values)
    }
    private var groupedSearchResults: [TrackGroup] { TrackGrouping.group(searchResults) }
    private var featuredDisplayTracks: [Track] { TrackGrouping.group(tracks).map(\.primary) }
    private var favorites: Set<String> { Set(favoriteLibrary.map(\.id)) }
    private var favoriteTracks: [Track] { favoriteLibrary }

    var body: some View {
        Group {
            if hasCompletedOnboarding { navigation }
            else { OnboardingFlowView { hasCompletedOnboarding = true } }
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .fileExporter(isPresented: $isExportingFavorites, document: PMPlaylistDocument(tracks: favoriteLibrary), contentType: .pmpls, defaultFilename: "ProstoMusic-Favorites", onCompletion: handlePlaylistExport)
        .fileImporter(isPresented: $isImportingFavorites, allowedContentTypes: [.data], allowsMultipleSelection: false, onCompletion: importFavorites)
        .alert("Плейлист", isPresented: Binding(get: { playlistMessage != nil }, set: { if !$0 { playlistMessage = nil } })) {
            Button("OK", role: .cancel) { playlistMessage = nil }
        } message: { Text(playlistMessage ?? "") }
        .sheet(isPresented: $showingPlayer) { playerSheet.pmSheet(glass) }
        .task(id: retryCount) { await reloadHome() }
        .task(id: searchText) { await reloadSearch() }
    }

    @ViewBuilder private var navigation: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), glass {
            if let track = audioPlayer.currentTrack {
                systemTabs.tabViewBottomAccessory { miniPlayer(track) }
            } else {
                systemTabs
            }
        } else {
            alternateNavigation
        }
        #else
        alternateNavigation
        #endif
    }

    #if compiler(>=6.2)
    // UIKit owns the selection lens. No overlay, contentShape or drag gesture
    // should intercept touches anywhere on the native tab bar.
    @available(iOS 26.0, *)
    private var systemTabs: some View {
        TabView(selection: $selectedTab) {
            Tab("Главная", systemImage: "house.fill", value: 0) { homeView }
            Tab("Поиск", systemImage: "magnifyingglass", value: 1) { searchView }
            Tab("Профиль", systemImage: "person.crop.circle", value: 2) { profileView }
            Tab("Настройки", systemImage: "gearshape.fill", value: 3) { settingsView }
        }
        .tint(accent)
    }
    #endif

    @ViewBuilder private func page(_ id: Int) -> some View {
        switch id {
        case 1: searchView
        case 2: profileView
        case 3: settingsView
        default: homeView
        }
    }

    private var alternateNavigation: some View {
        page(selectedTab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    if let track = audioPlayer.currentTrack {
                        miniPlayer(track)
                            .background {
                                if glass { Capsule().fill(.ultraThinMaterial) }
                                else { Capsule().fill(Color(uiColor: .secondarySystemBackground)) }
                            }
                    }
                    GlassTabBar(selection: $selectedTab, items: tabs, useGlass: glass)
                }
                .padding(.horizontal, 22).padding(.bottom, 8)
            }
    }

    private func miniPlayer(_ track: Track) -> some View {
        Button {
            selectedTrack = track
            showingPlayer = true
        } label: {
            HStack(spacing: 10) {
                TrackArtwork(track: track).frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                    Text(track.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if audioPlayer.isBuffering { ProgressView().tint(.primary).scaleEffect(0.8) }
                else { Image(systemName: audioPlayer.isPlaying ? "waveform" : "play.fill").font(.body.bold()).foregroundStyle(.primary) }
            }.padding(.vertical, 5).padding(.horizontal, 14).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var playerSheet: some View {
        if let selectedTrack {
            let current = audioPlayer.currentTrack ?? selectedTrack
            PlayerView(track: selectedTrack, queue: downloadedLibrary + tracks, sourceTracks: allKnownTracks + downloadedLibrary,
                       audioPlayer: audioPlayer, useGlass: glass, onDownload: downloadTrack, onFavorite: toggleFavorite,
                       isDownloaded: downloadedLibrary.contains(where: { $0.id == current.id }),
                       isDownloading: activeDownloads[current.id] != nil,
                       isFavorite: favorites.contains(current.id))
                .presentationDetents([.large]).presentationDragIndicator(.hidden)
        }
    }

    @MainActor private func reloadHome() async {
        let provider = catalog
        audioPlayer.setStreamURLRefresher { track in await provider.refreshedTrack(track) }
        tracks = []
        homeError = nil
        do {
            let loaded = try await provider.featuredTracks()
            guard !Task.isCancelled else { return }
            tracks = loaded
            if loaded.isEmpty { homeError = "Каталоги не вернули треков." }
        } catch {
            guard !Task.isCancelled else { return }
            homeError = "Не удалось загрузить каталоги. Проверь подключение к интернету."
        }
    }

    @MainActor private func reloadSearch() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = catalog
        searchResults = []
        isSearching = !query.isEmpty
        searchError = nil
        guard !query.isEmpty else { return }
        do {
            try await Task.sleep(for: .milliseconds(350))
            let results = try await provider.searchTracks(query: query)
            guard !Task.isCancelled else { return }
            searchResults = results
            if results.isEmpty { searchError = "Ничего не найдено или каталоги недоступны." }
        } catch {
            guard !Task.isCancelled else { return }
            searchError = "Не удалось выполнить поиск. Проверь подключение к интернету."
        }
        isSearching = false
    }

    private var settingsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("Настройки", systemImage: "gearshape.fill").font(.largeTitle.bold())
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Liquid Glass", isOn: $liquidGlassEnabled).font(.headline).tint(accent)
                    Text(glassDescription).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(16).pmSurface(RoundedRectangle(cornerRadius: 18))
            }.padding(22)
        }
    }

    private var glassDescription: String {
        if !liquidGlassEnabled { return "Нижняя панель и мини-плеер непрозрачные." }
        if reduceTransparency { return "В настройках iPhone включено понижение прозрачности. Панель будет непрозрачной." }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { return "Системная панель iOS с эффектом Liquid Glass. Удерживай вкладку и веди пальцем по панели." }
        #endif
        return "Используется системное размытие. Для Liquid Glass нужны iOS 26 и сборка с iOS 26 SDK."
    }

    private var homeView: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("ProstoMusic").font(.system(size: 14, weight: .bold, design: .rounded)).tracking(1.4).foregroundStyle(.primary.opacity(0.55))
                    Text("Твоя музыка.").font(.system(size: 29, weight: .bold, design: .rounded)).foregroundStyle(.primary)
                }.padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 24)
                if tracks.isEmpty {
                    VStack(spacing: 10) {
                        if let homeError {
                            Text(homeError).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button("Повторить") { retryCount += 1 }
                        } else {
                            ProgressView().tint(.primary)
                            Text("Загружаем бесплатную музыку…").font(.footnote).foregroundStyle(.secondary)
                        }
                    }.frame(height: 220)
                } else {
                    VStack(spacing: 18) {
                        MarqueeTrackLane(tracks: featuredDisplayTracks, reverse: false, onSelect: { openTrack($0, from: tracks, shuffle: true) })
                        MarqueeTrackLane(tracks: featuredDisplayTracks, reverse: true, onSelect: { openTrack($0, from: tracks, shuffle: true) })
                    }.frame(height: 220)
                }
                Spacer(minLength: 18)
                VStack(spacing: 8) {
                    Text("Привет").font(.system(size: 43, weight: .semibold, design: .rounded)).tracking(-1.2)
                    Text("Что будем слушать?").font(.system(size: 34, weight: .bold, design: .rounded)).tracking(-1.3).multilineTextAlignment(.center).minimumScaleFactor(0.75).lineLimit(2)
                }.foregroundStyle(.primary).frame(maxWidth: .infinity)
                Spacer(minLength: 22)
                HStack {
                    Button {
                        if let random = catalog.randomTrack(from: tracks) { openTrack(random, from: tracks, shuffle: true) }
                    } label: {
                        Image(systemName: "dice.fill").font(.system(size: 23, weight: .semibold)).foregroundStyle(.primary)
                            .frame(width: 56, height: 56).pmSurface(Circle()).overlay(Circle().stroke(.primary.opacity(0.3)))
                    }.buttonStyle(.plain).accessibilityLabel("Случайная песня")
                    Spacer()
                }.padding(.horizontal, 24).padding(.bottom, proxy.safeAreaInsets.bottom == 0 ? 20 : 12)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var searchView: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Поиск").font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(.primary)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.primary.opacity(0.55))
                TextField("Название песни или исполнитель", text: $searchText)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                    .onSubmit { addSearchHistory(searchText) }
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.primary.opacity(0.5)) }
                }
            }.padding(15).pmSurface(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.12)))
            if isSearching { ProgressView("Ищем в SoundCloud, Audius и Internet Archive…").tint(.primary).foregroundStyle(.primary.opacity(0.7)) }
            if let searchError { Text(searchError).font(.footnote).foregroundStyle(.orange) }
            if searchText.isEmpty { historyView }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(groupedSearchResults) { group in
                        trackRow(group.primary, queue: searchResults, sourceCount: group.sourceCount)
                    }
                }
            }
        }.padding(.horizontal, 22).padding(.top, 22)
    }
    @ViewBuilder private var historyView: some View {
        if searchHistory.isEmpty {
            Text("Ищи музыку в SoundCloud, Audius и Internet Archive. Доступность отдельных треков зависит от источника.")
                .font(.subheadline).foregroundStyle(.primary.opacity(0.55))
        } else {
            HStack {
                Text("История поиска").font(.headline)
                Spacer()
                Button("Удалить историю поиска", role: .destructive) {
                    searchHistory.removeAll()
                    UserDefaults.standard.removeObject(forKey: "searchHistory")
                }.font(.caption.weight(.semibold))
            }
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(searchHistory, id: \.self) { query in
                        HStack(spacing: 12) {
                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(.secondary)
                            Button { searchText = query } label: {
                                Text(query).font(.subheadline).foregroundStyle(.primary.opacity(0.9))
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Button {
                                searchHistory.removeAll { $0 == query }
                                UserDefaults.standard.set(searchHistory, forKey: "searchHistory")
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: 32, height: 36)
                            }.buttonStyle(.plain).accessibilityLabel("Удалить запрос \(query) из истории")
                        }.padding(.horizontal, 12).pmSurface(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }.frame(maxHeight: 230)
        }
    }

    private func switchSelection() {
        isSelectingFavorites.toggle()
        selectedFavoriteIDs.removeAll()
    }
    @ViewBuilder private var profileMenuItems: some View {
        Button { showingProfileEditor = true } label: { Label("Изменить", systemImage: "pencil") }
        Button { showingPlaylistActions = true } label: { Label("Плей-лист", systemImage: "music.note.list") }
        Button { switchSelection() } label: {
            Label(isSelectingFavorites ? "Отменить выбор" : "Выбрать", systemImage: isSelectingFavorites ? "xmark.circle" : "checkmark.circle")
        }
        Button { downloadAllFavorites() } label: { Label("Скачать", systemImage: "arrow.down.circle") }
    }
    private var profileMenuButton: some View {
        Image(systemName: "ellipsis").font(.system(size: 20, weight: .bold)).foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .pmSurface(Circle())
            .overlay(Circle().stroke(.primary.opacity(0.2), lineWidth: 0.8)).contentShape(Circle())
    }
    private var profileView: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                profileAvatar(size: 58)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profileName).font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(.primary).lineLimit(1)
                    Text("ProstoMusic").font(.subheadline).foregroundStyle(.primary.opacity(0.55))
                }
                Spacer()
                if glass {
                    Menu { profileMenuItems } label: { profileMenuButton }.menuStyle(.automatic)
                } else {
                    Button { showingProfileActions = true } label: { profileMenuButton }
                        .buttonStyle(.plain).accessibilityLabel("Действия профиля")
                }
            }
            HStack {
                Label("\(favorites.count) избранных", systemImage: "heart.fill").foregroundStyle(accent)
                Spacer()
                Text("Хранятся на этом устройстве").font(.caption).foregroundStyle(.primary.opacity(0.45))
            }.padding(14).pmSurface(RoundedRectangle(cornerRadius: 15))
            HStack(spacing: 12) {
                profileLibraryButton(title: "Избранные песни", icon: "heart.fill", index: 0)
                profileLibraryButton(title: "Скачанные песни", icon: "arrow.down.circle.fill", index: 1)
            }
            if selectedProfileLibrary == 0 { favoriteSection } else { downloadsSection }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22).padding(.top, 22)
        .overlay(alignment: .topTrailing) { if showingProfileActions && !glass { profileActions } }
        .overlay { if showingPlaylistActions && !glass { playlistActionsOverlay } }
        .confirmationDialog("Плей-лист", isPresented: Binding(get: { showingPlaylistActions && glass }, set: { showingPlaylistActions = $0 }), titleVisibility: .visible) {
            Button("Экспорт .pmpls") { isExportingFavorites = true }
            Button("Импорт .pmpls") { isImportingFavorites = true }
            Button("Отмена", role: .cancel) {}
        }
        .sheet(isPresented: $showingProfileEditor) {
            profileEditor.pmSheet(glass).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .onChange(of: selectedProfilePhoto) { _, item in
            Task {
                guard let data = try? await item?.loadTransferable(type: Data.self), UIImage(data: data) != nil else { return }
                profileImageData = data
                UserDefaults.standard.set(data, forKey: "profileImageData")
            }
        }
    }
    private var playlistActionsOverlay: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { showingPlaylistActions = false }

            VStack(spacing: 12) {
                Text("Плей-лист")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Button {
                    showingPlaylistActions = false
                    Task { @MainActor in
                        await Task.yield()
                        isExportingFavorites = true
                    }
                } label: {
                    Label("Экспорт .pmpls", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .pmSurface(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    showingPlaylistActions = false
                    Task { @MainActor in
                        await Task.yield()
                        isImportingFavorites = true
                    }
                } label: {
                    Label("Импорт .pmpls", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .pmSurface(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                Button("Отмена") { showingPlaylistActions = false }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
            .padding(20)
            .frame(maxWidth: 310)
            .background(
                Color(uiColor: .systemBackground),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(.primary.opacity(0.10), lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.22), radius: 24, y: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .zIndex(20)
    }

    private var profileActions: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear.contentShape(Rectangle()).onTapGesture { showingProfileActions = false }
            VStack(alignment: .leading, spacing: 4) {
                profileAction("Изменить", icon: "pencil") { showingProfileEditor = true }
                profileAction("Плей-лист", icon: "music.note.list") { showingPlaylistActions = true }
                profileAction(isSelectingFavorites ? "Отменить выбор" : "Выбрать", icon: isSelectingFavorites ? "xmark.circle" : "checkmark.circle") { switchSelection() }
                profileAction("Скачать", icon: "arrow.down.circle") { downloadAllFavorites() }
            }
            .padding(8).frame(width: 210)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.primary.opacity(0.14), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.16), radius: 16, y: 7).padding(.top, 58).padding(.trailing, 2)
        }.zIndex(10)
    }
    @ViewBuilder private var favoriteSection: some View {
        HStack {
            Text("Избранные песни").font(.title3.bold())
            Spacer()
            if isSelectingFavorites {
                Button("Выбрать все") { selectedFavoriteIDs = Set(favoriteTracks.map(\.id)) }
                    .font(.caption.weight(.semibold)).foregroundStyle(accent)
                Button("Готово") { switchSelection() }.font(.caption.weight(.semibold)).foregroundStyle(.primary)
            }
        }
        if isSelectingFavorites {
            HStack {
                Text("Выбрано: \(selectedFavoriteIDs.count)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(role: .destructive) {
                    favoriteLibrary.removeAll { selectedFavoriteIDs.contains($0.id) }
                    switchSelection()
                    saveFavorites()
                } label: { Label("Удалить", systemImage: "trash").font(.caption.weight(.semibold)) }
                .disabled(selectedFavoriteIDs.isEmpty)
            }
        }
        if favoriteTracks.isEmpty {
            emptyLibrary("Пока ничего нет", detail: "Добавляй песни кнопкой с сердцем в результатах поиска.", icon: "heart")
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(favoriteTracks) { track in
                        HStack(spacing: 10) {
                            if isSelectingFavorites {
                                Button {
                                    if !selectedFavoriteIDs.insert(track.id).inserted { selectedFavoriteIDs.remove(track.id) }
                                } label: {
                                    Image(systemName: selectedFavoriteIDs.contains(track.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 23, weight: .semibold))
                                        .foregroundStyle(selectedFavoriteIDs.contains(track.id) ? accent : Color.primary.opacity(0.5))
                                        .frame(width: 34, height: 44)
                                }.buttonStyle(.plain).accessibilityLabel(selectedFavoriteIDs.contains(track.id) ? "Снять выбор" : "Выбрать песню")
                            }
                            trackRow(track, queue: favoriteTracks)
                        }
                    }
                }
            }
        }
    }
    private func emptyLibrary(_ title: String, detail: String, icon: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 34)).foregroundStyle(.primary.opacity(0.4))
            Text(title).font(.headline)
            Text(detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.top, 35)
    }
    private var downloadsSection: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if let downloadError {
                    Text(downloadError).font(.footnote).foregroundStyle(.red)
                    Button("Закрыть") { self.downloadError = nil }
                }
                if !activeDownloads.isEmpty {
                    Text("Загрузка").font(.headline)
                    ForEach(activeDownloads.values.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }) { track in
                        downloadRow(track)
                    }
                }
                if downloadedLibrary.isEmpty && activeDownloads.isEmpty {
                    emptyLibrary("Пока нет скачанных песен", detail: "Скачанные песни появятся здесь и будут доступны без интернета.", icon: "arrow.down.circle")
                }
                ForEach(downloadedLibrary) { track in
                    HStack(spacing: 10) {
                        TrackArtwork(track: track).frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 12))
                        Button { playDownloadedTrack(track) } label: { trackInfo(track) }.buttonStyle(.plain)
                        Button { removeDownload(track) } label: {
                            Image(systemName: "trash").foregroundStyle(.red.opacity(0.85)).frame(width: 40, height: 44)
                        }.buttonStyle(.plain).accessibilityLabel("Удалить скачанную песню")
                    }.padding(10).pmSurface(RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }
    private func downloadRow(_ track: Track) -> some View {
        let progress = downloadProgress[track.id] ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                if progress > 0 { Text("\(Int(progress * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                else { Text("Подготовка…").font(.caption).foregroundStyle(.secondary) }
                Button { downloadTasks[track.id]?.cancel() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Отменить загрузку")
            }
            if progress > 0 { ProgressView(value: progress).tint(accent) }
            else { ProgressView().progressViewStyle(.linear).tint(accent) }
        }.padding(12).pmSurface(RoundedRectangle(cornerRadius: 13))
    }
    private func profileLibraryButton(title: String, icon: String, index: Int) -> some View {
        let selected = selectedProfileLibrary == index
        return Button {
            selectedProfileLibrary = index
            if index == 1 { isSelectingFavorites = false; selectedFavoriteIDs.removeAll() }
        } label: {
            VStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 22, weight: .semibold))
                Text(title).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2)
            }.foregroundStyle(selected ? accent : Color.primary).frame(maxWidth: .infinity, minHeight: 82)
            .pmSurface(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.primary.opacity(selected ? 0.28 : 0.14), lineWidth: selected ? 1.2 : 0.8))
        }.buttonStyle(.plain)
    }
    private var profileEditor: some View {
        NavigationStack {
            VStack(spacing: 22) {
                profileAvatar(size: 112)
                PhotosPicker(selection: $selectedProfilePhoto, matching: .images, photoLibrary: .shared()) {
                    Label("Выбрать фото", systemImage: "photo").font(.headline).foregroundStyle(accent)
                        .padding(.horizontal, 18).padding(.vertical, 11).pmSurface(Capsule())
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Имя профиля").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    TextField("Введите имя", text: $profileName).textInputAutocapitalization(.words).autocorrectionDisabled()
                        .padding(14).pmSurface(RoundedRectangle(cornerRadius: 14))
                }
                Spacer(minLength: 0)
            }.padding(24).navigationTitle("Изменить профиль").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { showingProfileEditor = false }.foregroundStyle(accent) }
            }
                .toolbar(glass ? .visible : .hidden, for: .navigationBar)
                .safeAreaInset(edge: .top) {
                    if !glass {
                        HStack { Text("Изменить профиль").bold(); Spacer(); Button("Готово") { showingProfileEditor = false }.buttonStyle(.plain) }.padding().background(Color(uiColor: .systemBackground))
                    }
                }
        }
    }
    @ViewBuilder private func profileAvatar(size: CGFloat) -> some View {
        if let data = profileImageData, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
                .overlay(Circle().stroke(.primary.opacity(0.16), lineWidth: 0.8))
        } else { Image(systemName: "person.crop.circle.fill").font(.system(size: size)).foregroundStyle(accent).frame(width: size, height: size) }
    }
    private func profileAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button { showingProfileActions = false; action() } label: {
            Label(title, systemImage: icon).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 11).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func trackInfo(_ track: Track, sourceCount: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(track.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
            Text(track.artist).font(.caption).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
            if sourceCount > 1 { Text("\(sourceCount) источника").font(.caption2.weight(.semibold)).foregroundStyle(accent) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func trackRow(_ track: Track, queue: [Track]? = nil, sourceCount: Int = 1) -> some View {
        let saved = downloadedLibrary.contains { $0.id == track.id }
        return HStack(spacing: 10) {
            Button { downloadTrack(track) } label: {
                Group {
                    if activeDownloads[track.id] != nil { ProgressView().tint(.primary) }
                    else {
                        Image(systemName: saved ? "checkmark.circle.fill" : "arrow.down.circle")
                            .font(.system(size: 21, weight: .semibold)).foregroundStyle(saved ? Color.green : Color.primary.opacity(0.8))
                    }
                }.frame(width: 30, height: 44)
            }.buttonStyle(.plain).disabled(activeDownloads[track.id] != nil || saved).accessibilityLabel("Скачать песню")
            Button { openTrack(track, from: queue ?? [track]) } label: {
                TrackArtwork(track: track).frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 12)).contentShape(RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain).accessibilityLabel("Воспроизвести \(track.title)")
            Button { openTrack(track, from: queue ?? [track]) } label: { trackInfo(track, sourceCount: sourceCount) }.buttonStyle(.plain)
            Button { toggleFavorite(track) } label: {
                Image(systemName: favorites.contains(track.id) ? "heart.fill" : "heart")
                    .font(.system(size: 19, weight: .semibold)).foregroundStyle(favorites.contains(track.id) ? accent : Color.primary.opacity(0.7)).frame(width: 40, height: 44)
            }.buttonStyle(.plain).accessibilityLabel(favorites.contains(track.id) ? "Убрать из избранного" : "Добавить в избранное")
        }.padding(10).pmSurface(RoundedRectangle(cornerRadius: 16))
    }
    private func addSearchHistory(_ rawQuery: String) {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        searchHistory.removeAll { $0.localizedCaseInsensitiveCompare(query) == .orderedSame }
        searchHistory.insert(query, at: 0)
        if searchHistory.count > 30 { searchHistory = Array(searchHistory.prefix(30)) }
        UserDefaults.standard.set(searchHistory, forKey: "searchHistory")
    }
    private func downloadAllFavorites() { for track in favoriteLibrary { downloadTrack(track) } }
    private func handlePlaylistExport(_ result: Result<URL, Error>) {
        switch result {
        case .success: playlistMessage = "Избранное экспортировано в файл .pmpls."
        case .failure(let error): playlistMessage = "Не удалось экспортировать плейлист: \(error.localizedDescription)"
        }
    }
    private func importFavorites(from result: Result<[URL], Error>) {
        do {
            let urls = try result.get()
            guard let url = urls.first else { return }
            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
            let importedTracks = try PMPlaylistDocument.decode(from: Data(contentsOf: url))
            var knownIDs = Set(favoriteLibrary.map(\.id))
            let newTracks = importedTracks.filter { knownIDs.insert($0.id).inserted }
            favoriteLibrary.append(contentsOf: newTracks)
            saveFavorites()
            playlistMessage = "Импортировано песен: \(newTracks.count). Всего в избранном: \(favoriteLibrary.count)."
        } catch { playlistMessage = "Не удалось импортировать плейлист: \(error.localizedDescription)" }
    }
    private func saveFavorites() {
        if let data = try? JSONEncoder().encode(favoriteLibrary) { UserDefaults.standard.set(data, forKey: "favoriteTracks") }
    }
    private func toggleFavorite(_ track: Track) {
        if favoriteLibrary.contains(where: { $0.id == track.id }) { favoriteLibrary.removeAll { $0.id == track.id } }
        else { favoriteLibrary.append(track) }
        saveFavorites()
    }
    private func openTrack(_ track: Track, from queue: [Track]? = nil, shuffle: Bool = false) {
        selectedTrack = track
        audioPlayer.select(track, from: queue ?? [track], shuffle: shuffle)
        audioPlayer.play()
        showingPlayer = true
    }
    private func downloadTrack(_ track: Track) {
        guard !downloadedLibrary.contains(where: { $0.id == track.id }), activeDownloads[track.id] == nil else { return }
        activeDownloads[track.id] = track
        downloadProgress[track.id] = 0
        downloadTasks[track.id] = Task {
            defer {
                activeDownloads.removeValue(forKey: track.id)
                downloadProgress.removeValue(forKey: track.id)
                downloadTasks.removeValue(forKey: track.id)
            }
            do {
                let freshTrack = try await catalog.downloadableTrack(track)
                try Task.checkCancellation()
                _ = try await OfflineAudioCache.shared.localOrDownload(freshTrack) { value in
                    Task { @MainActor in downloadProgress[track.id] = value }
                }
                try Task.checkCancellation()
                if !downloadedLibrary.contains(where: { $0.id == track.id }) {
                    downloadedLibrary.append(freshTrack)
                    if let data = try? JSONEncoder().encode(downloadedLibrary) { UserDefaults.standard.set(data, forKey: "downloadedTracks") }
                }
            } catch is CancellationError { return }
            catch { downloadError = "Не удалось скачать «\(track.title)»: \(error.localizedDescription)" }
        }
    }
    private func playDownloadedTrack(_ track: Track) {
        Task {
            guard let localURL = await OfflineAudioCache.shared.cachedURL(for: track) else { return }
            let localTrack = track.replacingStreamURL(with: localURL)
            var localQueue: [Track] = []
            for item in downloadedLibrary {
                if let cachedURL = await OfflineAudioCache.shared.cachedURL(for: item) {
                    localQueue.append(item.replacingStreamURL(with: cachedURL))
                }
            }
            openTrack(localTrack, from: localQueue.isEmpty ? [localTrack] : localQueue)
        }
    }
    private func removeDownload(_ track: Track) {
        Task {
            await OfflineAudioCache.shared.remove(track)
            downloadedLibrary.removeAll { $0.id == track.id }
            if let data = try? JSONEncoder().encode(downloadedLibrary) { UserDefaults.standard.set(data, forKey: "downloadedTracks") }
        }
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
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: spacing) {
                            ForEach(tracks) { track in
                                Button { onSelect(track) } label: {
                                    TrackArtwork(track: track, isAnimating: true).frame(width: tileSize, height: tileSize)
                                        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(.primary.opacity(0.16), lineWidth: 0.8))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }.offset(x: offset).frame(height: tileSize)
            }.frame(width: geometry.size.width, height: tileSize, alignment: .leading).clipped()
        }.frame(height: tileSize)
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
                    Circle().fill(.primary.opacity(0.23)).frame(width: proxy.size.width * 0.8).offset(x: proxy.size.width * 0.32, y: -proxy.size.height * 0.28).blur(radius: 1)
                    Circle().fill(palette.last?.opacity(0.9) ?? .pink).frame(width: proxy.size.width * 0.72).offset(x: -proxy.size.width * 0.35, y: proxy.size.height * 0.36).blur(radius: 2)
                    Image(systemName: track.symbol).font(.system(size: proxy.size.width * 0.40, weight: .light)).foregroundStyle(.primary.opacity(0.96)).shadow(color: .black.opacity(0.25), radius: 8, y: 4).scaleEffect(beat)
                    if let artworkURL = track.artworkURL {
                        AsyncImage(url: artworkURL) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() }
                            else { artworkFallback }
                        }.frame(width: proxy.size.width, height: proxy.size.height).clipped()
                    }
                }.frame(width: proxy.size.width, height: proxy.size.height).clipped()
            }
        }
    }
    private var artworkFallback: some View {
        ZStack {
            LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: track.symbol).font(.system(size: 42, weight: .light)).foregroundStyle(.primary.opacity(0.9))
        }
    }
    private var palette: [Color] {
        switch track.tintName {
        case "purple": [Color(red: 0.32, green: 0.12, blue: 0.72), .pink, .orange]
        case "teal": [Color(red: 0.02, green: 0.52, blue: 0.55), .cyan, .blue]
        case "orange": [Color(red: 0.95, green: 0.30, blue: 0.12), .orange, .yellow]
        case "blue": [Color(red: 0.08, green: 0.24, blue: 0.72), .purple, .cyan]
        case "cyan": [Color(red: 0.02, green: 0.48, blue: 0.58), .mint, .blue]
        default: [.indigo, .purple, .pink]
        }
    }
}


private struct PMSurface<S: Shape>: ViewModifier {
    let shape: S
    @AppStorage("liquidGlassEnabled") private var enabled = true
    @Environment(\.accessibilityReduceTransparency) private var reduce
    func body(content: Content) -> some View {
        if !enabled || reduce {
            content.background(Color(uiColor: .secondarySystemBackground), in: shape)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular, in: shape)
            } else { content.background(.ultraThinMaterial, in: shape) }
            #else
            content.background(.ultraThinMaterial, in: shape)
            #endif
        }
    }
}
extension View {
    func pmSurface<S: Shape>(_ shape: S) -> some View { modifier(PMSurface(shape: shape)) }
    @ViewBuilder func pmSheet(_ glass: Bool) -> some View {
        if glass { self } else { self.presentationBackground(Color(uiColor: .systemBackground)) }
    }
}


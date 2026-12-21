import SwiftUI
import PhotosUI

struct ContentView: View {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("liquidGlassEnabled") private var liquidGlassEnabled = true
    @AppStorage("profileName") private var profileName = "Мой профиль"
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
    @State private var searchHistory: [String] = UserDefaults.standard.stringArray(forKey: "searchHistory") ?? []
    @State private var isSearching = false
    @State private var searchError: String?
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
    private let catalog = FreeMusicCatalog()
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
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if hasCompletedOnboarding {
                Group {
                    switch selectedTab {
                    case 1: searchView
                    case 2: profileView
                    case 3: settingsView
                    default: homeView
                    }
                }
            } else {
                OnboardingFlowView {
                    hasCompletedOnboarding = true
                }
            }
        }
        .onAppear {
            audioPlayer.setStreamURLRefresher { track in
                await catalog.refreshedTrack(track)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if hasCompletedOnboarding {
            VStack(alignment: .trailing, spacing: 8) {
                if let currentTrack = audioPlayer.currentTrack {
                    Button {
                        selectedTrack = currentTrack
                        showingPlayer = true
                    } label: {
                        HStack(spacing: 9) {
                            TrackArtwork(track: currentTrack).frame(width: 42, height: 42)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(currentTrack.title).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                                Text(currentTrack.artist).font(.caption2).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
                            }
                            if audioPlayer.isBuffering { ProgressView().tint(.primary).scaleEffect(0.8) }
                            else { Image(systemName: audioPlayer.isPlaying ? "waveform" : "play.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.primary) }
                        }.padding(6).padding(.trailing, 5)
                            .background(liquidGlassEnabled ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.primary.opacity(0.07)), in: Capsule())
                            .overlay(Capsule().stroke(.primary.opacity(0.22), lineWidth: 0.8))
                    }.buttonStyle(.plain).padding(.trailing, 26)
                }
                GlassTabBar(selection: $selectedTab, items: tabs, useGlass: liquidGlassEnabled).padding(.horizontal, 26)
            }.padding(.bottom, 8)
            }
        }
        .fileExporter(isPresented: $isExportingFavorites, document: PMPlaylistDocument(tracks: favoriteLibrary), contentType: .pmpls, defaultFilename: "ProstoMusic-Favorites", onCompletion: handlePlaylistExport)
        .fileImporter(isPresented: $isImportingFavorites, allowedContentTypes: [.data], allowsMultipleSelection: false, onCompletion: importFavorites)
        .alert("Плейлист", isPresented: Binding(get: { playlistMessage != nil }, set: { if !$0 { playlistMessage = nil } })) {
            Button("OK", role: .cancel) { playlistMessage = nil }
        } message: {
            Text(playlistMessage ?? "")
        }
        .sheet(isPresented: $showingPlayer) {
            if let selectedTrack {
                PlayerView(track: selectedTrack, queue: downloadedLibrary + tracks, sourceTracks: allKnownTracks + downloadedLibrary, audioPlayer: audioPlayer, useGlass: liquidGlassEnabled,
                           onDownload: downloadTrack, onFavorite: toggleFavorite,
                           isDownloaded: downloadedLibrary.contains(where: { $0.id == selectedTrack.id }),
                           isDownloading: activeDownloads[selectedTrack.id] != nil,
                           isFavorite: favorites.contains(selectedTrack.id))
                    .presentationDetents([.large]).presentationDragIndicator(.hidden)
            }
        }
        .task {
            do {
                let loaded = try await catalog.featuredTracks()
                if !loaded.isEmpty { tracks = loaded }
            } catch { searchError = "Не удалось загрузить бесплатные каталоги. Проверь подключение к интернету." }
        }
        .task(id: searchText) {
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { searchResults = []; searchError = nil; return }
            isSearching = true
            searchError = nil
            do {
                try await Task.sleep(for: .milliseconds(350))
                let results = try await catalog.searchTracks(query: query)
                if searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query { searchResults = results }
            } catch {
                searchError = "Не удалось выполнить поиск. Проверь подключение к интернету."
                searchResults = []
            }
            isSearching = false
        }
    }

    private var homeView: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("ProstoMusic").font(.system(size: 14, weight: .bold, design: .rounded)).tracking(1.4).foregroundStyle(.primary.opacity(0.55))
                        Text("Твоя музыка.").font(.system(size: 29, weight: .bold, design: .rounded)).foregroundStyle(.primary)
                    }
                }.padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 24)
                if tracks.isEmpty {
                    VStack(spacing: 10) {
                        ProgressView().tint(.primary)
                        Text(searchError ?? "Загружаем бесплатную музыку…").font(.footnote).foregroundStyle(.primary.opacity(0.65)).multilineTextAlignment(.center)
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
                        Image(systemName: "dice.fill").font(.system(size: 23, weight: .semibold)).foregroundStyle(.primary).frame(width: 56, height: 56).background(liquidGlassEnabled ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.primary.opacity(0.07)), in: Circle()).overlay(Circle().stroke(.primary.opacity(0.3)))
                    }.buttonStyle(.plain)
                    Spacer()
                }.padding(.horizontal, 24).padding(.bottom, max(proxy.safeAreaInsets.bottom == 0 ? 20 : 12, 12))
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var searchView: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Поиск").font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(.primary)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.primary.opacity(0.55))
                TextField("Название песни или исполнитель", text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { addSearchHistory(searchText) }
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.primary.opacity(0.5)) }
                }
            }.padding(15).background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.12)))
            if isSearching { ProgressView("Ищем в SoundCloud, Audius и Internet Archive…").tint(.primary).foregroundStyle(.primary.opacity(0.7)) }
            if let searchError { Text(searchError).font(.footnote).foregroundStyle(.orange) }
            if searchText.isEmpty {
                if !searchHistory.isEmpty {
                    HStack {
                        Text("История поиска").font(.headline).foregroundStyle(.primary)
                        Spacer()
                        Button("Удалить историю поиска", role: .destructive) {
                            searchHistory.removeAll()
                            UserDefaults.standard.removeObject(forKey: "searchHistory")
                        }
                        .font(.caption.weight(.semibold))
                    }
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(searchHistory, id: \.self) { query in
                                HStack(spacing: 12) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .foregroundStyle(.primary.opacity(0.45))
                                    Button {
                                        searchText = query
                                    } label: {
                                        Text(query)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary.opacity(0.9))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    Button {
                                        removeSearchHistoryItem(query)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.primary.opacity(0.45))
                                            .frame(width: 32, height: 36)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Удалить запрос \(query) из истории")
                                }
                                .padding(.horizontal, 12)
                                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                    .frame(maxHeight: 230)
                } else {
                    Text("Ищи музыку в SoundCloud, Audius и Internet Archive. Доступность отдельных треков зависит от источника.")
                        .font(.subheadline).foregroundStyle(.primary.opacity(0.55))
                }
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(groupedSearchResults) { group in
                        trackRow(group.primary, queue: searchResults, sourceCount: group.sourceCount)
                    }
                }
            }
        }.padding(.horizontal, 22).padding(.top, 22)
    }

    @ViewBuilder
    private var profileMenuItems: some View {
        Button {
            showingProfileEditor = true
        } label: {
            Label("Изменить", systemImage: "pencil")
        }
        Button {
            showingPlaylistActions = true
        } label: {
            Label("Плей-лист", systemImage: "music.note.list")
        }
        Button {
            if isSelectingFavorites {
                isSelectingFavorites = false
                selectedFavoriteIDs.removeAll()
            } else {
                selectedFavoriteIDs.removeAll()
                isSelectingFavorites = true
            }
        } label: {
            Label(isSelectingFavorites ? "Отменить выбор" : "Выбрать",
                  systemImage: isSelectingFavorites ? "xmark.circle" : "checkmark.circle")
        }
        Button {
            downloadAllFavorites()
        } label: {
            Label("Скачать", systemImage: "arrow.down.circle")
        }
    }

    private var profileMenuButton: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .background(liquidGlassEnabled ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.primary.opacity(0.07)), in: Circle())
            .overlay(Circle().stroke(.primary.opacity(0.2), lineWidth: 0.8))
            .contentShape(Circle())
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
                Group {
                    if liquidGlassEnabled {
                        Menu {
                            profileMenuItems
                        } label: {
                            profileMenuButton
                        }
                        .menuStyle(.automatic)
                    } else {
                        Button { showingProfileActions = true } label: {
                            profileMenuButton
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Действия профиля")
                    }
                }
            }
            HStack {
                Label("\(favorites.count) избранных", systemImage: "heart.fill").foregroundStyle(accent)
                Spacer()
                Text("Хранятся на этом устройстве").font(.caption).foregroundStyle(.primary.opacity(0.45))
            }.padding(14).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 15))
            HStack(spacing: 12) {
                profileLibraryButton(title: "Избранные песни", icon: "heart.fill", index: 0)
                profileLibraryButton(title: "Скачанные песни", icon: "arrow.down.circle.fill", index: 1)
            }
            if selectedProfileLibrary == 0 {
                HStack {
                    Text("Избранные песни").font(.title3.bold()).foregroundStyle(.primary)
                    Spacer()
                    if isSelectingFavorites {
                        Button("Выбрать все") {
                            selectedFavoriteIDs = Set(favoriteTracks.map(\.id))
                        }
                        .font(.caption.weight(.semibold)).foregroundStyle(accent)
                        Button("Готово") {
                            isSelectingFavorites = false
                            selectedFavoriteIDs.removeAll()
                        }
                        .font(.caption.weight(.semibold)).foregroundStyle(.primary)
                    }
                }
                if isSelectingFavorites {
                    HStack {
                        Text("Выбрано: \(selectedFavoriteIDs.count)")
                            .font(.caption).foregroundStyle(.primary.opacity(0.65))
                        Spacer()
                        Button(role: .destructive) {
                            deleteSelectedFavorites()
                        } label: {
                            Label("Удалить", systemImage: "trash").font(.caption.weight(.semibold))
                        }
                        .disabled(selectedFavoriteIDs.isEmpty)
                    }
                }
                if favoriteTracks.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "heart").font(.system(size: 34)).foregroundStyle(.primary.opacity(0.4))
                        Text("Пока ничего нет").font(.headline).foregroundStyle(.primary)
                        Text("Добавляй песни кнопкой с сердцем в результатах поиска.")
                            .font(.footnote).foregroundStyle(.primary.opacity(0.55)).multilineTextAlignment(.center)
                    }.frame(maxWidth: .infinity).padding(.top, 35)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(favoriteTracks) { track in
                                if isSelectingFavorites {
                                    HStack(spacing: 10) {
                                        Button { toggleFavoriteSelection(track) } label: {
                                            Image(systemName: selectedFavoriteIDs.contains(track.id) ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 23, weight: .semibold))
                                                .foregroundStyle(selectedFavoriteIDs.contains(track.id) ? accent : .primary.opacity(0.5))
                                                .frame(width: 34, height: 44)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(selectedFavoriteIDs.contains(track.id) ? "Снять выбор" : "Выбрать песню")
                                        trackRow(track, queue: favoriteTracks)
                                    }
                                } else {
                                    trackRow(track, queue: favoriteTracks)
                                }
                            }
                        }
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if !activeDownloads.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Загрузка").font(.headline).foregroundStyle(.primary)
                                ForEach(activeDownloads.values.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }) { track in
                                    let progress = downloadProgress[track.id] ?? 0
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(spacing: 8) {
                                            Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                            Spacer(minLength: 4)
                                            if progress > 0 {
                                                Text("\(Int(progress * 100))%")
                                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                            } else {
                                                Text("Подготовка…").font(.caption).foregroundStyle(.secondary)
                                            }
                                            Button { cancelDownload(track) } label: {
                                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel("Отменить загрузку")
                                        }
                                        if progress > 0 {
                                            ProgressView(value: progress).tint(accent)
                                        } else {
                                            ProgressView().progressViewStyle(.linear).tint(accent)
                                        }
                                    }
                                    .padding(12)
                                    .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if downloadedLibrary.isEmpty && activeDownloads.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "arrow.down.circle").font(.system(size: 34)).foregroundStyle(.primary.opacity(0.4))
                                Text("Пока нет скачанных песен").font(.headline).foregroundStyle(.primary)
                                Text("Скачанные песни появятся здесь и будут доступны без интернета.")
                                    .font(.footnote).foregroundStyle(.primary.opacity(0.55)).multilineTextAlignment(.center)
                            }.frame(maxWidth: .infinity).padding(.top, 35)
                        }
                        ForEach(downloadedLibrary) { track in
                            HStack(spacing: 10) {
                                TrackArtwork(track: track).frame(width: 54, height: 54)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                Button { playDownloadedTrack(track) } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(track.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                                        Text(track.artist).font(.caption).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.buttonStyle(.plain)
                                Button { removeDownload(track) } label: {
                                    Image(systemName: "trash").foregroundStyle(.red.opacity(0.85)).frame(width: 40, height: 44)
                                }.buttonStyle(.plain).accessibilityLabel("Удалить скачанную песню")
                            }.padding(10).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 16))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22).padding(.top, 22)
        .overlay(alignment: .topTrailing) {
            if showingProfileActions && !liquidGlassEnabled {
                ZStack(alignment: .topTrailing) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { showingProfileActions = false }
                    VStack(alignment: .leading, spacing: 4) {
                        profileAction("Изменить", icon: "pencil") {
                            showingProfileActions = false
                            showingProfileEditor = true
                        }
                        profileAction("Плей-лист", icon: "music.note.list") {
                            showingProfileActions = false
                            showingPlaylistActions = true
                        }
                        profileAction(isSelectingFavorites ? "Отменить выбор" : "Выбрать", icon: isSelectingFavorites ? "xmark.circle" : "checkmark.circle") {
                            showingProfileActions = false
                            if isSelectingFavorites {
                                isSelectingFavorites = false
                                selectedFavoriteIDs.removeAll()
                            } else {
                                selectedFavoriteIDs.removeAll()
                                isSelectingFavorites = true
                            }
                        }
                        profileAction("Скачать", icon: "arrow.down.circle") {
                            showingProfileActions = false
                            downloadAllFavorites()
                        }
                    }
                    .padding(8)
                    .frame(width: 210)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.primary.opacity(0.14), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.16), radius: 16, y: 7)
                    .padding(.top, 58)
                    .padding(.trailing, 2)
                }
                .zIndex(10)
            }
        }
        .confirmationDialog("Плей-лист", isPresented: $showingPlaylistActions, titleVisibility: .visible) {
            Button("Экспорт .pmpls") { isExportingFavorites = true }
            Button("Импорт .pmpls") { isImportingFavorites = true }
            Button("Отмена", role: .cancel) {}
        }
        .sheet(isPresented: $showingProfileEditor) {
            profileEditor
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: selectedProfilePhoto) { _, item in
            Task {
                guard let data = try? await item?.loadTransferable(type: Data.self),
                      UIImage(data: data) != nil else { return }
                profileImageData = data
                UserDefaults.standard.set(data, forKey: "profileImageData")
            }
        }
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
            }
            .foregroundStyle(selected ? accent : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 82)
            .background {
                if liquidGlassEnabled {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.ultraThinMaterial)
                } else {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.primary.opacity(selected ? 0.11 : 0.055))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.primary.opacity(selected ? 0.28 : 0.14), lineWidth: selected ? 1.2 : 0.8))
        }
        .buttonStyle(.plain)
    }

    private var settingsView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "gearshape.fill").font(.system(size: 32)).foregroundStyle(accent)
                Text("Настройки").font(.largeTitle.bold()).foregroundStyle(.primary)
            }
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Оформление").font(.title3.bold()).foregroundStyle(.primary)
                    Text("Включает или отключает эффекты Liquid Glass в приложении.")
                        .font(.footnote).foregroundStyle(.primary.opacity(0.55))
                }
                Spacer()
                Toggle("Liquid Glass", isOn: $liquidGlassEnabled).labelsHidden().tint(accent)
            }
            .padding(14)
            .background(liquidGlassEnabled ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.primary.opacity(0.055)), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.14), lineWidth: 0.8))
            Spacer(minLength: 0)
        }.padding(.horizontal, 22).padding(.top, 22)
    }

    private var profileEditor: some View {
        NavigationStack {
            VStack(spacing: 22) {
                profileAvatar(size: 112)
                PhotosPicker(selection: $selectedProfilePhoto, matching: .images, photoLibrary: .shared()) {
                    Label("Выбрать фото", systemImage: "photo")
                        .font(.headline)
                        .foregroundStyle(accent)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Имя профиля").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    TextField("Введите имя", text: $profileName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .padding(14)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                }
                Spacer(minLength: 0)
            }
            .padding(24)
            .navigationTitle("Изменить профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { showingProfileEditor = false }.foregroundStyle(accent)
                }
            }
        }
    }

    @ViewBuilder
    private func profileAvatar(size: CGFloat) -> some View {
        if let data = profileImageData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().stroke(.primary.opacity(0.16), lineWidth: 0.8))
        } else {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: size))
                .foregroundStyle(accent)
                .frame(width: size, height: size)
        }
    }

    private func profileAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func trackRow(_ track: Track, queue: [Track]? = nil, sourceCount: Int = 1) -> some View {
        HStack(spacing: 10) {
            Button { downloadTrack(track) } label: {
                Group {
                    if activeDownloads[track.id] != nil {
                        ProgressView().tint(.primary)
                    } else {
                        Image(systemName: downloadedLibrary.contains(where: { $0.id == track.id }) ? "checkmark.circle.fill" : "arrow.down.circle")
                            .font(.system(size: 21, weight: .semibold)).foregroundStyle(downloadedLibrary.contains(where: { $0.id == track.id }) ? .green : .primary.opacity(0.8))
                    }
                }.frame(width: 30, height: 44)
            }.buttonStyle(.plain).disabled(activeDownloads[track.id] != nil || downloadedLibrary.contains(where: { $0.id == track.id }))
                .accessibilityLabel("Скачать песню")
            Button { openTrack(track, from: queue ?? [track]) } label: {
                TrackArtwork(track: track)
                    .frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Воспроизвести \(track.title)")
            Button { openTrack(track, from: queue ?? [track]) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                    Text(track.artist).font(.caption).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
                    if sourceCount > 1 { Text("\(sourceCount) источника").font(.caption2.weight(.semibold)).foregroundStyle(accent) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            Button { toggleFavorite(track) } label: {
                Image(systemName: favorites.contains(track.id) ? "heart.fill" : "heart")
                    .font(.system(size: 19, weight: .semibold)).foregroundStyle(favorites.contains(track.id) ? accent : .primary.opacity(0.7)).frame(width: 40, height: 44)
            }.buttonStyle(.plain).accessibilityLabel(favorites.contains(track.id) ? "Убрать из избранного" : "Добавить в избранное")
        }
        .padding(10)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 16))
    }

    private func addSearchHistory(_ rawQuery: String) {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        searchHistory.removeAll { $0.localizedCaseInsensitiveCompare(query) == .orderedSame }
        searchHistory.insert(query, at: 0)
        if searchHistory.count > 30 { searchHistory = Array(searchHistory.prefix(30)) }
        UserDefaults.standard.set(searchHistory, forKey: "searchHistory")
    }

    private func removeSearchHistoryItem(_ query: String) {
        searchHistory.removeAll { $0 == query }
        UserDefaults.standard.set(searchHistory, forKey: "searchHistory")
    }

    private func toggleFavoriteSelection(_ track: Track) {
        if selectedFavoriteIDs.contains(track.id) {
            selectedFavoriteIDs.remove(track.id)
        } else {
            selectedFavoriteIDs.insert(track.id)
        }
    }

    private func deleteSelectedFavorites() {
        favoriteLibrary.removeAll { selectedFavoriteIDs.contains($0.id) }
        selectedFavoriteIDs.removeAll()
        isSelectingFavorites = false
        if let data = try? JSONEncoder().encode(favoriteLibrary) {
            UserDefaults.standard.set(data, forKey: "favoriteTracks")
        }
    }

    private func downloadAllFavorites() {
        for track in favoriteLibrary {
            downloadTrack(track)
        }
    }

    private func handlePlaylistExport(_ result: Result<URL, Error>) {
        switch result {
        case .success:
            playlistMessage = "Избранное экспортировано в файл .pmpls."
        case .failure(let error):
            playlistMessage = "Не удалось экспортировать плейлист: \(error.localizedDescription)"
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
            if let data = try? JSONEncoder().encode(favoriteLibrary) {
                UserDefaults.standard.set(data, forKey: "favoriteTracks")
            }
            playlistMessage = "Импортировано песен: \(newTracks.count). Всего в избранном: \(favoriteLibrary.count)."
        } catch {
            playlistMessage = "Не удалось импортировать плейлист: \(error.localizedDescription)"
        }
    }

    private func toggleFavorite(_ track: Track) {
        if favoriteLibrary.contains(where: { $0.id == track.id }) { favoriteLibrary.removeAll { $0.id == track.id } } else { favoriteLibrary.append(track) }
        if let data = try? JSONEncoder().encode(favoriteLibrary) { UserDefaults.standard.set(data, forKey: "favoriteTracks") }
    }

    private func openTrack(_ track: Track, from queue: [Track]? = nil, shuffle: Bool = false) {
        selectedTrack = track
        let playbackQueue = queue ?? [track]
        audioPlayer.select(track, from: playbackQueue, shuffle: shuffle)
        audioPlayer.play()
        showingPlayer = true
    }

    private func downloadTrack(_ track: Track) {
        guard !downloadedLibrary.contains(where: { $0.id == track.id }),
              activeDownloads[track.id] == nil else { return }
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
                    if let data = try? JSONEncoder().encode(downloadedLibrary) {
                        UserDefaults.standard.set(data, forKey: "downloadedTracks")
                    }
                }
            } catch is CancellationError {
                // The user cancelled this download.
            } catch {
                downloadError = "Не удалось скачать «\(track.title)»: \(error.localizedDescription)"
            }
        }
    }

    private func cancelDownload(_ track: Track) {
        downloadTasks[track.id]?.cancel()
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
            selectedTrack = localTrack
            audioPlayer.select(localTrack, from: localQueue.isEmpty ? [localTrack] : localQueue)
            audioPlayer.play()
            showingPlayer = true
        }
    }

    private func removeDownload(_ track: Track) {
        Task {
            await OfflineAudioCache.shared.remove(track)
            downloadedLibrary.removeAll { $0.id == track.id }
            if let data = try? JSONEncoder().encode(downloadedLibrary) {
                UserDefaults.standard.set(data, forKey: "downloadedTracks")
            }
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
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else {
                                artworkFallback
                            }
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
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
        case "cyan": [Color(red: 0.02, green: 0.48, blue: 0.68), .mint, .blue]
        default: [.indigo, .purple, .pink]
        }
    }
}

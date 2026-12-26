import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    let library: Library
    let emulator: Emulator
    let saveStates: SaveStateStore
    let settings: AppSettings

    @State private var selection: Game.ID?
    @State private var addingGames = false
    @State private var renaming: Game.ID?
    @State private var newName = ""
    @State private var visibleNotice: Emulator.Notice?
    @Environment(\.openWindow) private var openWindow

    private var currentGame: Game? {
        emulator.currentGameID.flatMap(library.game)
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            detail
        }
        .fileImporter(isPresented: $addingGames, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result, let game = library.addGames(from: urls) {
                selection = game.id
            }
        }
        .alert("Rename Game", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let renaming { library.rename(renaming, to: newName) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .onAppear { openedFiles.openWindow = openWindow }
        .onChange(of: openedFiles.pending, initial: true) { _, urls in
            guard !urls.isEmpty else { return }
            openedFiles.pending.removeAll()
            // Add every ROM opened; start the last one, as a double-click asks,
            // unless it is already running: reloading would lose unsaved play.
            let games = library.games(openingROMs: urls)
            if let game = games.last {
                selection = game.id
                if emulator.currentGameID != game.id {
                    play(game)
                }
            }
        }
    }

    private var openedFiles: OpenedFiles { .shared }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $selection) {
            ForEach(library.games) { game in
                GameRow(game: game)
            }
        }
        .contextMenu(forSelectionType: Game.ID.self) { ids in
            if let id = ids.first, let game = library.game(id) {
                Button("Play") { play(game) }
                restoreMenu(for: game)
                Button("Rename…") {
                    newName = game.name
                    renaming = id
                }
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([game.rom])
                }
                Divider()
                Button("Remove from Library", role: .destructive) {
                    library.remove(ids)
                }
            }
        } primaryAction: { ids in
            if let id = ids.first, let game = library.game(id) {
                play(game)
            }
        }
        .onDeleteCommand {
            if let selection { library.remove([selection]) }
        }
        .overlay {
            if library.games.isEmpty {
                ContentUnavailableView {
                    Label("No Games", systemImage: "square.stack")
                } description: {
                    Text("Add ROM images with the + button, or drop them here.")
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let game = library.addGames(from: urls) else { return false }
            selection = game.id
            return true
        }
        .toolbar {
            ToolbarItem {
                Button("Add Games…", systemImage: "plus") { addingGames = true }
            }
        }
    }

    private func play(_ game: Game) {
        library.markPlayed(game.id)
        emulator.play(game)
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let game = currentGame {
            ScreenView(emulator: emulator, aspect: settings.aspect)
                .overlay(alignment: .top) {
                    if let visibleNotice {
                        Text(visibleNotice.text)
                            .font(.callout)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .glassEffect()
                            .padding(.top, 12)
                            .transition(.opacity)
                    }
                }
                .task(id: emulator.notice) {
                    guard let notice = emulator.notice else { return }
                    withAnimation { visibleNotice = notice }
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation { visibleNotice = nil }
                }
                .navigationTitle(game.name)
                .navigationSubtitle(emulator.speed == PlaySpeed.normal ? "" : String(localized: "Speed \(PlaySpeed.title(emulator.speed))"))
                .toolbar {
                    ToolbarItemGroup {
                        Button("Save State", systemImage: "square.and.arrow.down") { saveStates.save(emulator) }
                            .help("Save the game as it is now (⌘S)")
                        restoreMenu(for: game)
                    }
                    ToolbarItem {
                        Button("Reset", systemImage: "arrow.counterclockwise") { emulator.reset() }
                            .help("Reset the console")
                    }
                }
        } else {
            ContentUnavailableView {
                Label("No Game Running", systemImage: "gamecontroller")
            } description: {
                Text("Double-click a game in the sidebar to start it.")
            }
        }
    }

    /// Saved states of `game`, newest first; choosing one restores it.
    private func restoreMenu(for game: Game) -> some View {
        let states = saveStates.states(for: game.id)
        return Menu {
            ForEach(states) { state in
                Button {
                    library.markPlayed(game.id)
                    saveStates.restore(state, of: game, in: emulator)
                } label: {
                    Label {
                        Text(state.date.formatted(date: .abbreviated, time: .shortened))
                    } icon: {
                        if let thumbnail = state.thumbnail {
                            Image(nsImage: thumbnail)
                        }
                    }
                }
            }
            if !states.isEmpty {
                Divider()
                Menu("Delete") {
                    ForEach(states) { state in
                        Button(state.date.formatted(date: .abbreviated, time: .shortened), role: .destructive) {
                            saveStates.delete(state)
                        }
                    }
                }
            }
            Button("Show Saved States in Finder") { saveStates.showInFinder(for: game.id) }
        } label: {
            Label("Restore", systemImage: "clock.arrow.circlepath")
        }
        .help("Go back to a saved state")
    }
}

struct GameRow: View {
    let game: Game

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(game.name)
                    .lineLimit(1)
                Spacer()
                if let lastPlayed = game.lastPlayed {
                    Text(shortDate(lastPlayed))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Text(game.rom.lastPathComponent)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
}

/// Like Mail: the time for today, then "Yesterday", the weekday, or the date.
func shortDate(_ date: Date) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) {
        return date.formatted(date: .omitted, time: .shortened)
    }
    if calendar.isDateInYesterday(date) {
        return String(localized: "Yesterday")
    }
    if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: .now)).day, days < 7 {
        return date.formatted(.dateTime.weekday(.wide))
    }
    return date.formatted(date: .numeric, time: .omitted)
}

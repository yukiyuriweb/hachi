import Foundation
import Observation

/// A game: a name and its ROM image.
struct Game: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var rom: URL
    var lastPlayed: Date?
}

/// File extensions FCEUmm reads as ROM images.
let romExtensions: Set<String> = ["nes", "fds", "unf", "unif"]

/// The user's games, kept in Application Support.
@MainActor @Observable
final class Library {
    private(set) var games: [Game] = []
    private let fileURL: URL

    init(directory: URL) {
        fileURL = directory.appendingPathComponent("Library.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Game].self, from: data) {
            games = saved
        }
    }

    func game(_ id: Game.ID) -> Game? {
        games.first { $0.id == id }
    }

    /// The games for ROM files opened from the Finder, in the order given;
    /// new ones are added to the library (saved once).
    func games(openingROMs urls: [URL]) -> [Game] {
        var seen = Set<URL>()
        let urls = urls.map(\.standardizedFileURL).filter { seen.insert($0).inserted }
        addGames(from: urls.filter { url in !games.contains { $0.rom.standardizedFileURL == url } })
        return urls.compactMap { url in games.first { $0.rom.standardizedFileURL == url } }
    }

    /// Adds a game for each ROM image among `urls` (skipping ones already in
    /// the library) and returns the first one added.
    @discardableResult
    func addGames(from urls: [URL]) -> Game? {
        let roms = urls
            .filter { romExtensions.contains($0.pathExtension.lowercased()) }
            .filter { url in !games.contains { $0.rom == url } }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let added = roms.map { Game(name: $0.deletingPathExtension().lastPathComponent, rom: $0) }
        guard !added.isEmpty else { return nil }
        games.append(contentsOf: added)
        save()
        return added.first
    }

    func rename(_ id: Game.ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = games.firstIndex(where: { $0.id == id }) else { return }
        games[i].name = name
        save()
    }

    func remove(_ ids: Set<Game.ID>) {
        games.removeAll { ids.contains($0.id) }
        save()
    }

    func markPlayed(_ id: Game.ID) {
        guard let i = games.firstIndex(where: { $0.id == id }) else { return }
        games[i].lastPlayed = .now
        save()
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(games)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Hachi: could not save library: \(error)")
        }
    }
}

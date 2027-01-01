import CryptoKit
import Foundation
import Observation

/// A game: a name and its ROM image.
struct Game: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var rom: URL
    var lastPlayed: Date?
    /// Original file name when imported into Hachi's ROMs folder.
    var originalFileName: String?

    var displayFileName: String {
        originalFileName ?? rom.lastPathComponent
    }
}

/// File extensions FCEUmm reads as ROM images.
let romExtensions: Set<String> = ["nes", "fds", "unf", "unif"]

/// Result of importing ROM files or folders into the library.
struct ImportResult: Equatable {
    var added: Int
    var skipped: Int
    var firstAdded: Game?
}

/// The user's games, kept in Application Support.
@MainActor @Observable
final class Library {
    private(set) var games: [Game] = []
    private let fileURL: URL
    let romsDirectory: URL

    init(directory: URL) {
        fileURL = directory.appendingPathComponent("Library.json")
        romsDirectory = directory.appendingPathComponent("ROMs", isDirectory: true)
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Game].self, from: data) {
            games = saved
        }
    }

    func game(_ id: Game.ID) -> Game? {
        games.first { $0.id == id }
    }

    /// The games for ROM files opened from the Finder, in the order given;
    /// new ones are copied into the library (saved once).
    func games(openingROMs urls: [URL]) -> [Game] {
        var seen = Set<URL>()
        let urls = urls.map(\.standardizedFileURL).filter { seen.insert($0).inserted }
        var matched: [Game] = []
        var addedAny = false

        for url in urls {
            if let existing = games.first(where: { $0.rom.standardizedFileURL == url }) {
                matched.append(existing)
                continue
            }
            guard romExtensions.contains(url.pathExtension.lowercased()),
                  let imported = importROM(at: url) else {
                continue
            }
            if let game = imported.game {
                matched.append(game)
            }
            if imported.isNew {
                addedAny = true
            }
        }

        if addedAny { save() }
        return matched
    }

    /// Adds a game for each ROM image found in `urls` (searching folders
    /// recursively and skipping duplicates by content hash).
    @discardableResult
    func addGames(from urls: [URL]) -> ImportResult {
        let candidates = expandROMURLs(from: urls)
        var addedCount = 0
        var skippedCount = 0
        var firstAdded: Game?

        for url in candidates {
            guard let imported = importROM(at: url) else {
                skippedCount += 1
                continue
            }
            if imported.isNew, let game = imported.game {
                addedCount += 1
                if firstAdded == nil { firstAdded = game }
            } else {
                skippedCount += 1
            }
        }

        if addedCount > 0 { save() }
        return ImportResult(added: addedCount, skipped: skippedCount, firstAdded: firstAdded)
    }

    func rename(_ id: Game.ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = games.firstIndex(where: { $0.id == id }) else { return }
        games[i].name = name
        save()
    }

    func isManagedROM(_ url: URL) -> Bool {
        url.standardizedFileURL.deletingLastPathComponent() == romsDirectory.standardizedFileURL
    }

    func remove(_ ids: Set<Game.ID>, deletingFiles: Bool = false) {
        let removed = games.filter { ids.contains($0.id) }
        games.removeAll { ids.contains($0.id) }
        if deletingFiles {
            let remainingROMs = Set(games.map { $0.rom.standardizedFileURL })
            for url in Set(removed.map { $0.rom.standardizedFileURL }) {
                guard isManagedROM(url), !remainingROMs.contains(url) else { continue }
                try? FileManager.default.removeItem(at: url)
            }
        }
        save()
    }

    func markPlayed(_ id: Game.ID) {
        guard let i = games.firstIndex(where: { $0.id == id }) else { return }
        games[i].lastPlayed = .now
        save()
    }

    private func expandROMURLs(from urls: [URL]) -> [URL] {
        let fm = FileManager.default
        var found: [URL] = []
        var seen = Set<URL>()

        for rawURL in urls {
            let url = rawURL.standardizedFileURL
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            if values?.isDirectory == true {
                guard let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) else { continue }
                for case let fileURL as URL in enumerator {
                    guard romExtensions.contains(fileURL.pathExtension.lowercased()),
                          (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
                    let standardized = fileURL.standardizedFileURL
                    guard seen.insert(standardized).inserted else { continue }
                    found.append(standardized)
                }
            } else if romExtensions.contains(url.pathExtension.lowercased()),
                      seen.insert(url).inserted {
                found.append(url)
            }
        }

        return found.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    private func importROM(at url: URL) -> (game: Game?, isNew: Bool)? {
        let standardized = url.standardizedFileURL
        guard let data = try? Data(contentsOf: standardized) else { return nil }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let ext = standardized.pathExtension.lowercased()
        let destination = romsDirectory
            .appendingPathComponent(hash)
            .appendingPathExtension(ext)
            .standardizedFileURL

        if let existing = games.first(where: { $0.rom.standardizedFileURL == destination }) {
            return (existing, false)
        }

        do {
            try FileManager.default.createDirectory(at: romsDirectory, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: destination.path) {
                try data.write(to: destination, options: .atomic)
            }
        } catch {
            NSLog("Hachi: could not copy ROM \(standardized.lastPathComponent): \(error)")
            return nil
        }

        let game = Game(
            name: standardized.deletingPathExtension().lastPathComponent,
            rom: destination,
            originalFileName: standardized.lastPathComponent
        )
        games.append(game)
        return (game, true)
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

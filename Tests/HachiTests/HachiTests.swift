import Foundation
import Testing
@testable import Hachi

@Suite struct FaceLayoutTests {
    @Test func nintendoControllersPlayTheButtonWithTheirLetter() {
        for category in ["Switch Pro Controller", "Nintendo Switch Joy-Con (L/R)", "Joy-Con (L/R)"] {
            let layout = FaceLayout(productCategory: category)
            #expect(layout == .nintendo)
            #expect([layout.buttonA, layout.buttonB] == [.a, .b])
        }
    }

    @Test func otherControllersPlayTheButtonInTheirPlace() {
        for category in ["Xbox One", "DualSense", "MFi"] {
            let layout = FaceLayout(productCategory: category)
            #expect(layout == .positional)
            // A at the bottom is the NES's B, B on the right its A.
            #expect([layout.buttonA, layout.buttonB] == [.b, .a])
        }
    }
}

@Suite struct PlaySpeedTests {
    @Test func stepsAndStopsAtTheEnds() {
        #expect(PlaySpeed.step(from: 1, by: 1) == 1.25)
        #expect(PlaySpeed.step(from: 1, by: -1) == 0.75)
        #expect(PlaySpeed.step(from: 4, by: 1) == 4)
        #expect(PlaySpeed.step(from: 0.25, by: -1) == 0.25)
    }

    @Test func titles() {
        #expect(PlaySpeed.title(2) == "2×")
        #expect(PlaySpeed.title(0.25) == "0.25×")
    }
}

@Suite struct AudioResamplerTests {
    private func run(_ resampler: inout AudioResampler, frames: Int, speed: Double) -> [Int16] {
        // Frame i holds (i, -i).
        let input = (0..<frames).flatMap { [Int16($0), Int16(-$0)] }
        var output: [Int16] = []
        input.withUnsafeBufferPointer { resampler.resample($0.baseAddress!, frames: frames, speed: speed, into: &output) }
        return output
    }

    @Test func fasterPlayGivesFewerFrames() {
        var resampler = AudioResampler()
        #expect(run(&resampler, frames: 8, speed: 2) == [0, 0, 2, -2, 4, -4, 6, -6])
    }

    @Test func slowerPlayGivesMoreFrames() {
        var resampler = AudioResampler()
        #expect(run(&resampler, frames: 2, speed: 0.5) == [0, 0, 0, 0, 1, -1, 1, -1])
    }

    @Test func keepsItsPlaceAcrossBatches() {
        var resampler = AudioResampler()
        let total = (0..<10).map { _ in run(&resampler, frames: 5, speed: 1.5).count / 2 }.reduce(0, +)
        #expect(total == 34)  // ceil(50 / 1.5)
    }
}

@Suite struct ScreenAspectTests {
    @Test func ratiosMatchNES() {
        #expect(abs(Double(ScreenAspect.television.ratio) - 4.0 / 3.0) < 1e-6)
        #expect(abs(Double(ScreenAspect.pixel.ratio) - 16.0 / 15.0) < 1e-6)
    }
}

@Suite struct ROMExtensionTests {
    @Test func recognizesSupportedNESExtensions() {
        for ext in ["nes", "fds", "unf", "unif"] {
            #expect(romExtensions.contains(ext))
        }
        #expect(!romExtensions.contains("sfc"))
    }
}

@MainActor
@Suite struct LibraryImportTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("HachiTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func recursivelyImportsROMsIntoHashedStorageAndSkipsDuplicates() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let supportDir = root.appendingPathComponent("Support", isDirectory: true)
        let sourceDir = root.appendingPathComponent("Source", isDirectory: true)
        let nestedDir = sourceDir.appendingPathComponent("Sub/Deep", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)

        let marioData = Data("mario-rom".utf8)
        let zeldaData = Data("zelda-rom".utf8)
        let marioURL = sourceDir.appendingPathComponent("スーパーマリオ.nes")
        let duplicateURL = nestedDir.appendingPathComponent("Super Mario Bros.nes")
        let zeldaURL = nestedDir.appendingPathComponent("Zelda.FDS")
        let hiddenURL = sourceDir.appendingPathComponent(".hidden.nes")
        let otherURL = sourceDir.appendingPathComponent("readme.txt")

        try marioData.write(to: marioURL)
        try marioData.write(to: duplicateURL)
        try zeldaData.write(to: zeldaURL)
        try Data("hidden".utf8).write(to: hiddenURL)
        try Data("not a rom".utf8).write(to: otherURL)

        let library = Library(directory: supportDir)
        let result = library.addGames(from: [sourceDir])

        #expect(result.added == 2)
        #expect(result.skipped == 1)
        #expect(library.games.count == 2)

        for game in library.games {
            #expect(game.rom.deletingLastPathComponent().standardizedFileURL == library.romsDirectory.standardizedFileURL)
            #expect(game.rom.deletingPathExtension().lastPathComponent.count == 64)
            #expect(FileManager.default.fileExists(atPath: game.rom.path))
        }

        let opened = library.games(openingROMs: [duplicateURL])
        #expect(opened.count == 1)
        #expect(library.games.count == 2)
        #expect(opened.first?.originalFileName == "Super Mario Bros.nes" || opened.first?.originalFileName == "スーパーマリオ.nes")
    }

    @Test func decodesLegacyLibraryWithoutOriginalFileName() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let legacyJSON = """
        [{"id":"00000000-0000-0000-0000-000000000001","name":"Legacy","rom":"file:///tmp/Legacy.nes"}]
        """
        try Data(legacyJSON.utf8).write(to: root.appendingPathComponent("Library.json"))

        let library = Library(directory: root)
        #expect(library.games.count == 1)
        #expect(library.games[0].originalFileName == nil)
        #expect(library.games[0].displayFileName == "Legacy.nes")
    }

    @Test func removeCanKeepOrDeleteManagedROMFilesOnly() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let supportDir = root.appendingPathComponent("Support", isDirectory: true)
        let externalROM = root.appendingPathComponent("External.nes")
        let managedSource = root.appendingPathComponent("Managed.nes")
        let keptSource = root.appendingPathComponent("Kept.nes")
        try Data("external".utf8).write(to: externalROM)
        try Data("managed".utf8).write(to: managedSource)
        try Data("kept".utf8).write(to: keptSource)

        let legacyID = UUID()
        try FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        let legacyJSON = try JSONEncoder().encode([Game(id: legacyID, name: "External", rom: externalROM)])
        try legacyJSON.write(to: supportDir.appendingPathComponent("Library.json"))

        let library = Library(directory: supportDir)
        let managedGame = try #require(library.addGames(from: [managedSource]).firstAdded)
        let keptGame = try #require(library.addGames(from: [keptSource]).firstAdded)

        #expect(library.isManagedROM(managedGame.rom))
        #expect(!library.isManagedROM(externalROM))

        library.remove([keptGame.id], deletingFiles: false)
        #expect(FileManager.default.fileExists(atPath: keptGame.rom.path))

        library.remove([managedGame.id, legacyID], deletingFiles: true)
        #expect(!FileManager.default.fileExists(atPath: managedGame.rom.path))
        #expect(FileManager.default.fileExists(atPath: externalROM.path))
    }
}

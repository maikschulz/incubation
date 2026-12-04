import Foundation
import Testing
@testable import IncubationKit

/// A throwaway game folder with mixed-case names, like the real install.
private func makeFakeInstall() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("incubation-test-\(UUID().uuidString)")
    let fm = FileManager.default
    try fm.createDirectory(at: root.appendingPathComponent("DATA"), withIntermediateDirectories: true)
    try fm.createDirectory(at: root.appendingPathComponent("Graphics/GUI"), withIntermediateDirectories: true)
    for path in ["DATA/Version.gcl", "Graphics/Title.bmp", "Graphics/GUI/Panel.BMP", "Graphics/GUI/notes.txt"] {
        try Data([1]).write(to: root.appendingPathComponent(path))
    }
    return root
}

@Suite struct GameDataTests {
    @Test func resolvesPathsIgnoringLetterCase() throws {
        let root = try makeFakeInstall()
        defer { try? FileManager.default.removeItem(at: root) }
        let data = try GameData(root: root)

        #expect(try data.url(for: "graphics/title.BMP").lastPathComponent == "Title.bmp")
        #expect(try data.url(for: "GRAPHICS/gui/panel.bmp").lastPathComponent == "Panel.BMP")
    }

    @Test func listsFilesByExtensionRecursively() throws {
        let root = try makeFakeInstall()
        defer { try? FileManager.default.removeItem(at: root) }
        let data = try GameData(root: root)

        #expect(try data.files(under: "Graphics", extensions: ["bmp"]) == ["Graphics/GUI/Panel.BMP", "Graphics/Title.bmp"])
    }

    @Test func listsFilesFromTheRootWithDot() throws {
        let root = try makeFakeInstall()
        defer { try? FileManager.default.removeItem(at: root) }
        let data = try GameData(root: root)

        #expect(try data.files(under: ".", extensions: ["bmp"]).count == 2)
    }

    @Test func reportsMissingFiles() throws {
        let root = try makeFakeInstall()
        defer { try? FileManager.default.removeItem(at: root) }
        let data = try GameData(root: root)

        #expect(throws: GameDataError.self) { try data.url(for: "Graphics/missing.bmp") }
    }

    @Test func rejectsFoldersThatAreNotAnInstall() throws {
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("incubation-empty-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }

        #expect(throws: GameDataError.self) { try GameData(root: empty) }
        #expect(throws: GameDataError.self) { try GameData(root: empty.appendingPathComponent("nope")) }
    }
}

/// Runs against the real install when it is present, and is skipped everywhere else (CI, fresh clones).
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalDataTests {
    @Test func everyShippedBitmapDecodes() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let paths = try data.files(under: ".", extensions: ["bmp", "pal"])

        #expect(paths.count > 100)
        for path in paths {
            let image = try data.loadImage(path)
            #expect(image.palette.colors.count == 256, "\(path)")
        }
    }
}

@Suite struct ThreeDfxSplashTests {
    @Test func theSplashDllHoldsNinetyFramesAtThirtyAndTheLogo() throws {
        let root = GameData.defaultRoot
        guard let data = try? Data(contentsOf: root.appendingPathComponent("3DfxSpl.dll")) else { return }
        let splash = try #require(ThreeDfxSplash(dll: data))
        #expect(splash.frames == 90 && splash.framesPerSecond == 30 && splash.duration == 3)
        let logo = try #require(splash.logo)
        #expect(logo.width == 180 && logo.height == 90 && logo.rgba.count == 180 * 90 * 4)
    }
}

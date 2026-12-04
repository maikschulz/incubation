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
        #expect(splash.frames == 90 && splash.framesPerSecond == 30)
        // 92 frames shown, then 60 fade-out steps, at 30 a second
        #expect(splash.duration == Double(92 + 60) / 30)
        let logo = try #require(splash.logo)
        #expect(logo.width == 180 && logo.height == 90 && logo.rgba.count == 180 * 90 * 4)
    }
}

@Suite struct SplashAnimationTests {
    private func animation() throws -> SplashAnimation? {
        guard let data = try? Data(contentsOf: GameData.defaultRoot.appendingPathComponent("3DfxSpl.dll")) else { return nil }
        return try #require(ThreeDfxSplash(dll: data)?.animation)
    }

    @Test func theDllsOwnFramesAreReproduced() throws {
        // The numbers are what the DLL's Glide calls were in an emulator (tools/reverse/splash_emulator.py): polygons, edges, and the black quad of the first 32 frames.
        guard let animation = try animation() else { return }
        func counts(_ frame: Int) -> (polygons: Int, lines: Int, fades: Int) {
            var c = (polygons: 0, lines: 0, fades: 0)
            for p in animation.primitives(frame: frame) {
                switch p { case .polygon: c.polygons += 1; case .line: c.lines += 1; case .fade: c.fades += 1 }
            }
            return c
        }
        #expect(counts(0) == (399, 350, 1))
        #expect(counts(32) == (402, 353, 0))
        #expect(counts(40) == (421, 369, 0))
        #expect(counts(60) == (558, 461, 0))
        #expect(counts(89) == (562, 467, 0))
        // the first polygon of frame 0 and the black quad's alpha
        let first = animation.primitives(frame: 0).compactMap { p -> [SplashAnimation.Vertex]? in if case .polygon(_, let v) = p { return v } else { return nil } }[0]
        #expect(first.map(\.x) == [302.3125, 274.125, 275.3125] && first.map(\.y) == [267.875, 266, 264.3125])
        #expect(zip(first.map(\.shade), [203.88, 210.33, 196.88]).allSatisfy { abs($0 - $1) < 0.5 })
        let fades = [0, 23, 24, 28, 31].map { frame in animation.primitives(frame: frame).compactMap { p -> Float? in if case .fade(let a) = p { return a } else { return nil } }.first }
        #expect(fades == [1, 1, 1, 0.5, 0.125])
    }

    @Test func theLogoShowsAndFadesOut() throws {
        guard let animation = try animation() else { return }
        let player = SplashPlayer(animation: animation)
        func brightness(_ bytes: [UInt8]) -> Int { stride(from: 0, to: bytes.count, by: 4).reduce(0) { $0 + Int(bytes[$1]) + Int(bytes[$1 + 1]) + Int(bytes[$1 + 2]) } }
        let black = try #require(player.picture(at: 0.0))
        #expect(brightness(black) == 0, "the first 24 frames are under the black quad")
        let shown = try #require(player.picture(at: 80.5 / 30))
        let fading = try #require(player.picture(at: Double(92 + 50) / 30 + 0.01))
        #expect(brightness(shown) > 100_000 && brightness(fading) < brightness(shown) / 2)
        #expect(player.picture(at: animation.duration + 0.1) == nil)
    }
}

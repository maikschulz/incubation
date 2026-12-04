import Foundation

/// A reader for the resources of a Windows DLL or program (`.rsrc` of a PE file), enough to take out a named resource such as the `ANIM` and `PLUG` of the 3dfx splash DLLs.
public struct PEResources {
    private let bytes: [UInt8]
    private let sections: [(virtualAddress: Int, size: Int, rawOffset: Int)]
    private let resourceRoot: Int?

    public init(data: Data) {
        let bytes = [UInt8](data)
        self.bytes = bytes
        func u16(_ o: Int) -> Int { o + 2 <= bytes.count ? Int(bytes[o]) | Int(bytes[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        var list: [(virtualAddress: Int, size: Int, rawOffset: Int)] = []
        var root: Int?
        if bytes.count > 0x40, bytes[0] == 0x4D, bytes[1] == 0x5A {
            let pe = u32(0x3C)
            if pe + 0x18 < bytes.count, bytes[pe] == 0x50, bytes[pe + 1] == 0x45 {
                let sectionCount = u16(pe + 6), optionalSize = u16(pe + 20)
                let optional = pe + 24
                let directoryBase = optional + (u16(optional) == 0x20B ? 112 : 96)
                let resourceRVA = u32(directoryBase + 2 * 8)
                for i in 0..<sectionCount {
                    let s = optional + optionalSize + i * 40
                    list.append((u32(s + 12), max(u32(s + 8), u32(s + 16)), u32(s + 20)))
                }
                root = resourceRVA == 0 ? nil : Self.offset(of: resourceRVA, in: list)
            }
        }
        sections = list
        resourceRoot = root
    }

    private static func offset(of rva: Int, in sections: [(virtualAddress: Int, size: Int, rawOffset: Int)]) -> Int? {
        sections.first { rva >= $0.virtualAddress && rva < $0.virtualAddress + $0.size }.map { rva - $0.virtualAddress + $0.rawOffset }
    }

    private func u16(_ o: Int) -> Int { o + 2 <= bytes.count ? Int(bytes[o]) | Int(bytes[o + 1]) << 8 : 0 }
    private func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }

    /// The entries of a resource directory at `offset` (relative to the resource root): (name or nil, id, offset of what it points to, whether that is another directory).
    private func entries(at offset: Int) -> [(name: String?, id: Int, target: Int, isDirectory: Bool)] {
        guard let root = resourceRoot else { return [] }
        let base = root + offset
        let named = u16(base + 12), ided = u16(base + 14)
        var result: [(String?, Int, Int, Bool)] = []
        for i in 0..<(named + ided) {
            let entry = base + 16 + i * 8
            let name = u32(entry), target = u32(entry + 4)
            var text: String?
            if name & 0x8000_0000 != 0 {
                let at = root + (name & 0x7FFF_FFFF), length = u16(at)
                text = String((0..<length).map { Character(UnicodeScalar(UInt8(truncatingIfNeeded: u16(at + 2 + $0 * 2)))) })
            }
            result.append((text, name, target & 0x7FFF_FFFF, target & 0x8000_0000 != 0))
        }
        return result
    }

    /// The first resource of the type called `type` (such as "PLUG").
    public func resource(type: String) -> Data? {
        guard let root = resourceRoot else { return nil }
        guard let typeEntry = entries(at: 0).first(where: { $0.name == type && $0.isDirectory }) else { return nil }
        guard let nameEntry = entries(at: typeEntry.target).first, nameEntry.isDirectory else { return nil }
        guard let languageEntry = entries(at: nameEntry.target).first, !languageEntry.isDirectory else { return nil }
        let data = root + languageEntry.target
        let rva = u32(data), size = u32(data + 4)
        guard let offset = Self.offset(of: rva, in: sections), offset + size <= bytes.count else { return nil }
        return Data(bytes[offset..<(offset + size)])
    }
}

/// The 3dfx splash of the Glide driver (`3DfxSpl*.dll`), what the first screen of the game is: an animation `ANIM` (header "3Dfx Splash Version 1.2", then the number of frames and the
/// frames a second) and the logo `PLUG` (a header of 44 bytes, 180 x 90 pixels of 24 bits, bottom row first, blue first).
public struct ThreeDfxSplash {
    public let frames: Int
    public let framesPerSecond: Int
    /// The animation itself, drawn as the DLL draws it (`SplashAnimation`); nil if the resource is not what was expected.
    public let animation: SplashAnimation?
    /// The logo as top-down RGBA bytes.
    public let logo: (rgba: [UInt8], width: Int, height: Int)?

    /// How long the splash runs.
    public var duration: Double { animation?.duration ?? (framesPerSecond > 0 ? Double(frames) / Double(framesPerSecond) : 3) }

    public init?(dll: Data) {
        let resources = PEResources(data: dll)
        guard let animation = resources.resource(type: "ANIM"), animation.count > 32 else { return nil }
        func u32(_ data: Data, _ o: Int) -> Int { (0..<4).reduce(0) { $0 | Int(data[data.startIndex + o + $1]) << (8 * $1) } }
        let header = "3Dfx Splash Version 1.2\n".utf8.count
        frames = u32(animation, header)
        framesPerSecond = u32(animation, header + 4)
        self.animation = SplashAnimation(data: animation)
        if let plug = resources.resource(type: "PLUG"), plug.count >= 44 + 180 * 90 * 3 {
            let (width, height) = (180, 90)
            var rgba = [UInt8](repeating: 255, count: width * height * 4)
            for y in 0..<height {
                for x in 0..<width {
                    let source = plug.startIndex + 44 + ((height - 1 - y) * width + x) * 3
                    let target = (y * width + x) * 4
                    rgba[target] = plug[source + 2]; rgba[target + 1] = plug[source + 1]; rgba[target + 2] = plug[source]
                }
            }
            logo = (rgba, width, height)
        } else {
            logo = nil
        }
    }
}

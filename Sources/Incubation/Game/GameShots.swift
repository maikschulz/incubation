import CoreGraphics
import Foundation
import simd
import IncubationKit

/// Headless pictures of the game's screens (`--screen`), for checking them without a window.
@MainActor
enum GameShots {
    static func write(screen name: String, to output: String, data: GameData) throws {
        let assets = GameAssets(data: data), painter = ScreenPainter(assets: assets), canvas = Canvas()
        switch name.split(separator: ":").first.map(String.init) ?? name {
        case "unittypes":
            // unittypes prints every unit type with its special, species and size (the rules of `Info.lcl`).
            let rules = try data.loadRules()
            for (id, t) in rules.unitTypes.sorted(by: { $0.key < $1.key }) { print(id, t.name, "special", t.special, "species", t.species, "size", t.size, "hp", t.hitPoints, "weapon", t.defaultWeapon) }
        case "textwidth":
            // textwidth:<font>:<text> prints the width of a text in a font of the game.
            let parts = name.split(separator: ":", maxSplits: 2).map(String.init)
            if parts.count > 2, let font = assets.font(Int(parts[1]) ?? 0) { print(parts[2], "->", Canvas.width(of: parts[2], font: font)) }
        case "protoinfo":
            let library = try data.loadObjectLibrary(worldSet: name.split(separator: ":").dropFirst().first.map(String.init) ?? "A00")   // protoinfo[:<world set>]
            for name in ["A_BLUT1.3DI", "A_BLUT2.3DI", "A_BLUT3.3DI", "A_BLUT4.3DI", "A_BLUT5.3DI", "A_BLUT6.3DI", "A_SPLAT1.3DI", "A_SPLAT2.3DI", "A_SPLAT3.3DI", "A_SPLAT4.3DI", "A_SPLAT5.3DI", "A_HIT2.3DI", "A_LINE5.3DI", "A_CASE.3DI", "A_LINE1.3DI", "A_LINE2.3DI", "A_LINE3.3DI", "A_LINE4.3DI", "A_CROSS.3DI", "A_CROSS1.3DI", "A_CROSS2.3DI", "A_CROSS3.3DI", "GLOW1.3DI", "GLOW2.3DI", "A_LIGHT.3DI", "A_FLIGHT.3DI", "A_SHILD.3DI", "A_PANEL.3DI", "A_MK_0A.3DI", "A_MK_0B.3DI", "A_MK_1A.3DI", "A_MK_1B.3DI", "A_MK_4A.3DI", "A_BOX.3DI", "A_BLIP.3DI", "A_BLIB.3DI", "A_ARROW.3DI", "A_SKULL.3DI", "A_SHILD.3DI", "A_LASERG.3DI", "A_BLASER.3DI", "A_PLSMA1.3DI", "A_MINE1.3DI", "A_MINE2.3DI", "A_BLIZ02.3DI", "A_BLIZ03.3DI", "A_FIRE1.3DI", "A_FIRE2.3DI", "A_FIRE3.3DI"] {
                if let p = try? library.prototype(named: name) { print(name, "polys", p.polygons.count, "verts", p.vertices.count, "min", p.boundsMin, "max", p.boundsMax); if name == "A_CROSS.3DI" { print(p.vertices) }; if name.hasPrefix("GLOW") || name.hasPrefix("A_FIRE") || name == "A_ARROW.3DI" || name == "A_LIGHT.3DI" || name == "A_FLIGHT.3DI" || name == "A_SHILD.3DI" || name == "A_PANEL.3DI" { print("  uvs", p.polygons.map { $0.textureCoordinates.map { c in "(\(Int(c.u) * 256 / 32768),\(Int(c.v) * 256 / 32768))" }.joined() }); print("  materials", p.polygons.map { $0.material }, "colors", p.polygons.map { $0.color }) } } else { print(name, "missing") }
            }
        case "modelinfo":
            // modelinfo:<world>:<model>[:<model>...] prints the polygon count and bounds of models of a world's object library.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts.count > 1 ? parts[1] : "A00")
            for model in parts.dropFirst(2) { if let p = try? library.prototype(named: model) {
                let glow = p.polygons.filter { $0.kind == 28 }.flatMap { $0.vertexIndices.map { p.vertices[$0] } }
                if !glow.isEmpty { print("  glow polygons: centroid", glow.reduce(SIMD3<Int>.zero) { $0 &+ SIMD3(Int($1.x), Int($1.y), Int($1.z)) } / glow.count, "count", glow.count) }
                let uvs = p.polygons.filter { $0.kind == 16 }.flatMap { $0.textureCoordinates.map { (Int($0.u) * 256 / 32768, Int($0.v) * 256 / 32768) } }
                print("  kind 16 uv range u", uvs.map(\.0).min() as Any, uvs.map(\.0).max() as Any, "v", uvs.map(\.1).min() as Any, uvs.map(\.1).max() as Any)
                print("  materials", Dictionary(grouping: p.polygons, by: { "kind \($0.kind) material \($0.material) colour \($0.color)" }).mapValues(\.count))
            } }
            for model in parts.dropFirst(2) { if let p = try? library.prototype(named: model) { print(model, "polys", p.polygons.count, "verts", p.vertices.count, "min", p.boundsMin, "max", p.boundsMax)
                if p.vertices.count <= 32 { print("  vertices", p.vertices); print("  kinds", p.polygons.map { $0.kind }); print("  polygons", p.polygons.map { ($0.vertexIndices, $0.material, $0.color, $0.textureCoordinates.map { c in "(\(Int(c.u) * 256 / 32768),\(Int(c.v) * 256 / 32768))" }) }) } } else { print(model, "missing") } }
        case "objnames":
            // objnames:<world>[:<regex>] lists the names in a world's object library.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts.count > 1 ? parts[1] : "A00")
            let pattern = parts.count > 2 ? parts[2] : "."
            for n in library.names where n.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil { print(n) }
        case "fxtex":
            // The effect pictures: the textures named fx_* and anim of a world's texture library, side by side.
            let library = try data.loadTextureLibrary(worldSet: "A00")
            var x = 0, y = 0, rowHeight = 0
            let only = name.split(separator: ":").dropFirst().first.map(String.init)
            for name in library.names where only.map({ $0 == name }) ?? (name.lowercased().hasPrefix("fx") || name.lowercased() == "anim") {
                let texture = try library.texture(named: name)
                print(name, texture.width, "x", texture.height)
                if x + texture.width > 640 { x = 0; y += rowHeight + 2; rowHeight = 0 }
                var bytes = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
                let rgba = texture.rgba8()
                for i in 0..<(texture.width * texture.height) { bytes[i * 4] = rgba[i * 4 + 2]; bytes[i * 4 + 1] = rgba[i * 4 + 1]; bytes[i * 4 + 2] = rgba[i * 4]; bytes[i * 4 + 3] = 255 }
                if y + texture.height <= 480 { canvas.draw(bgra: bytes, width: texture.width, height: texture.height, x: x, y: y) }
                x += texture.width + 2; rowHeight = max(rowHeight, texture.height)
            }
        case "cursor":
            // cursor:<scale> draws the pointer's hand as the system cursor made for that scale (backing 1), on a grey ground.
            let scale = CGFloat(name.split(separator: ":").dropFirst().first.flatMap { Double($0) } ?? 2.6)
            if let pointer = PointerSprites(assets: assets), let image = pointer.cursor(0, scale: scale, backing: 1).image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                canvas.fill(x: 0, y: 0, width: 640, height: 480, RGBA8(r: 90, g: 90, b: 90))
                var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
                if let context = CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                }
                for y in 0..<min(image.height, 200) { for x in 0..<min(image.width, 200) {
                    let i = (y * image.width + x) * 4
                    let a = Int(bytes[i + 3])
                    canvas.fill(x: 20 + x, y: 20 + y, width: 1, height: 1, RGBA8(r: UInt8((Int(bytes[i]) + 90 * (255 - a) / 255)), g: UInt8((Int(bytes[i + 1]) + 90 * (255 - a) / 255)), b: UInt8((Int(bytes[i + 2]) + 90 * (255 - a) / 255))))
                } }
            }
        case "libdump":
            // libdump:<library>:<first>:<last> draws sprites of a library side by side on a grey ground, numbered in the log.
            let parts = name.split(separator: ":").map(String.init)
            if parts.count >= 4, let (library, palette) = assets.library(parts[1]), let first = Int(parts[2]), let last = Int(parts[3]) {
                canvas.fill(x: 0, y: 0, width: 640, height: 480, RGBA8(r: 90, g: 90, b: 90))
                var x = 4, y = 4, rowHeight = 0
                for index in first...min(last, library.sprites.count - 1) {
                    let sprite = library.sprites[index]
                    if x + sprite.width > 636 { x = 4; y += rowHeight + 6; rowHeight = 0 }
                    canvas.draw(sprite, palette: palette, x: x, y: y)
                    let corner = sprite.pixels[0], c = palette.colors[Int(corner)]
                    print(index, "\(sprite.width)x\(sprite.height)", "at", x, y, "corner index", corner, "colour", c.r, c.g, c.b, "indices at edge", Set(sprite.pixels.prefix(sprite.width)).sorted(), "zero count", sprite.pixels.filter { $0 == 0 }.count)
                    x += sprite.width + 6; rowHeight = max(rowHeight, sprite.height)
                }
            }
        case "cellinfo":
            // cellinfo:<mission>:x,y prints a cell's record and the model the catalogue gives its object number.
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts[1]).lev")
            if parts[2] == "boxes" {
                // cellinfo:<mission>:boxes lists the supply boxes (cell action points 10...18, 38...42) with their content code.
                for y in 0..<map.height { for x in 0..<map.width where Battlefield.isSupplyBox(map.cell(x: x, y: y)) { print("box at", x, y, "code", map.cell(x: x, y: y).actionPoints) } }
                return
            }
            let c = parts[2].split(separator: ",").compactMap { Int($0) }
            let cell = map.cell(x: c[0], y: c[1])
            print("cell", c, "object", cell.objectNumber, "word", cell.objectWord, "points", cell.actionPoints, "terrain", cell.terrainClass)
            if let catalogue = try? data.loadCatalogue(worldSet: map.worldSet), catalogue.entries.indices.contains(cell.objectNumber) { let e = catalogue.entries[cell.objectNumber]; print("catalogue", e.fileName, e.type, e.description) }
        case "heightmap":
            // heightmap:<mission>[:x,y,w,h] prints the object word of every cell in hundreds (the height the line of sight compares with; `.` none), with the units' cells marked: `A` aliens, `S` the squad's start cells.
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts[1]).lev")
            let box = (parts.count > 2 ? parts[2].split(separator: ",").compactMap { Int($0) } : []).count == 4 ? parts[2].split(separator: ",").compactMap { Int($0) } : [0, 0, map.width, map.height]
            let alive = Dictionary(map.units.filter { $0.owner == .computer }.map { (map.width * $0.y + $0.x, "A") }, uniquingKeysWith: { a, _ in a })
            print("     " + (box[0]..<min(box[0] + box[2], map.width)).map { String(format: "%4d", $0) }.joined())
            for y in box[1]..<min(box[1] + box[3], map.height) {
                var line = String(format: "%3d: ", y)
                for x in box[0]..<min(box[0] + box[2], map.width) {
                    let h = map.objectHeights.indices.contains(y * map.width + x) ? map.objectHeights[y * map.width + x] : 0
                    let mark = alive[y * map.width + x]
                    line += h > 0 ? String(format: "%3d%@", min(h / 100, 999), mark ?? " ") : (mark.map { "  \($0) " } ?? "  . ")
                }
                print(line)
            }
        case "scenepolys":
            // scenepolys:<mission>:x,y[:half width in units] lists the scene polygons with a corner within that horizontal distance of a cell's centre and below 1,500.
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts[1]).lev")
            let c = parts[2].split(separator: ",").compactMap { Int($0) }
            let half = (parts.count > 3 ? Int(parts[3]) : nil) ?? 1700
            let scene = try data.loadScene(map.scenePath)
            let library = try data.loadObjectLibrary(worldSet: map.worldSet)
            let centre = SIMD2(c[0] * 3200 + 1600, c[1] * 3200 + 1600)
            _ = centre
            if parts.count > 4 { for instance in scene.instances.prefix(6) { print("instance", instance.name, instance.prototype, instance.position, instance.rotation, Scene3DW.positionScale) } }
            for instance in scene.instances {
                guard let prototype = try? library.prototype(named: instance.prototype) else { continue }
                let offset = instance.position &* Scene3DW.positionScale
                for (i, polygon) in prototype.polygons.enumerated() {
                    let points = polygon.vertexIndices.map { prototype.vertices[$0] }
                    let world = points.map { SIMD3(Int($0.x) + offset.x, Int($0.z) - offset.y, Int($0.y) + offset.z) }
                    guard world.contains(where: { abs($0.x - c[0] * 3200) <= half && abs($0.z - c[1] * 3200) <= half && $0.y < 1500 }) else { continue }
                    print(instance.name, "poly", i, "material", polygon.material, "kind", polygon.kind, "colour", polygon.color, "corners", points.count, "z", world.map(\.y).min()!, world.map(\.y).max()!, "uv", polygon.textureCoordinates.prefix(3).map { "(\(Int($0.u) * 256 / 32768),\(Int($0.v) * 256 / 32768))" }.joined())
                }
            }
        case "octagons":
            // octagons:<world> lists the models with a polygon of eight or more corners.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts.count > 1 ? parts[1] : "A00")
            for n in library.names {
                guard let p = try? library.prototype(named: n) else { continue }
                let big = p.polygons.filter { $0.vertexIndices.count >= 8 }
                if !big.isEmpty { print(n, "polys", p.polygons.count, "verts", p.vertices.count, "octagons", big.count, "materials", Set(big.map(\.material)).sorted(), "bounds", p.boundsMin, p.boundsMax, "part", p.part != nil) }
            }
        case "texidx":
            // texidx:<world>:<i>[:<j>...] shows textures of a world's library by index (the polygons' material numbers), side by side.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadTextureLibrary(worldSet: parts.count > 1 ? parts[1] : "A00")
            var x = 0
            for text in parts.dropFirst(2) {
                guard let i = Int(text), library.names.indices.contains(i) else { continue }
                let texture = try library.texture(named: library.names[i])
                print(i, library.names[i], texture.width, "x", texture.height)
                var bytes = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
                let rgba = texture.rgba8()
                for k in 0..<(texture.width * texture.height) { bytes[k * 4] = rgba[k * 4 + 2]; bytes[k * 4 + 1] = rgba[k * 4 + 1]; bytes[k * 4 + 2] = rgba[k * 4]; bytes[k * 4 + 3] = 255 }
                canvas.draw(bgra: bytes, width: texture.width, height: texture.height, x: x, y: 0)
                x += texture.width + 4
            }
        case "protoworld":
            // protoworld:<world>:<name>,<name>... prints a world's models with their materials and picture rectangles (of 256).
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts[1])
            for n in parts[2].split(separator: ",").map(String.init) {
                guard let p = try? library.prototype(named: n) else { print(n, "missing"); continue }
                print(n, "polys", p.polygons.count, "verts", p.vertices.count, "min", p.boundsMin, "max", p.boundsMax, "materials", p.polygons.map { $0.material }, "colors", p.polygons.map { $0.color })
                print("  uvs", p.polygons.map { $0.textureCoordinates.map { c in "(\(Int(c.u) * 256 / 32768),\(Int(c.v) * 256 / 32768))" }.joined() })
            }
        case "mapprops":
            // mapprops:<mission> prints every prop of a map with its model's polygon kinds (debug).
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts.count > 1 ? parts[1] : "_C_102").lev")
            let library = try data.loadObjectLibrary(worldSet: "E00")
            for prop in map.props {
                let model = String(format: "L%03dE%@00.3DI", prop.number, String(UnicodeScalar(prop.letter)))
                guard let p = try? library.prototype(named: model) else { print(model, "cell", prop.cell.x, prop.cell.y, "z", prop.z, "yaw", prop.yaw, "missing"); continue }
                var kinds: [Int: Int] = [:]; for poly in p.polygons { kinds[poly.kind, default: 0] += 1 }
                print(model, "cell", prop.cell.x, prop.cell.y, "at", prop.x, prop.y, "z", prop.z, "yaw", prop.yaw, "polys", p.polygons.count, "part", p.part.map { "first \($0.firstVertex) at \($0.offset)" } ?? "-", "closed", p.closedVertices != nil, "kinds", kinds.sorted { $0.key < $1.key }, "materials", Set(p.polygons.map(\.material)).sorted())
            }
        case "scenelight":
            // scenelight:<world>:<scene> lists the scene's objects whose polygons are glowing (kind 28) or use picture 21 of the world.
            let parts = name.split(separator: ":").map(String.init)
            let scene = try data.loadScene("WorldSet/World_\(parts[1])/Worlds/\(parts[2]).3DW")
            let library = try data.loadObjectLibrary(worldSet: parts[1])
            for instance in scene.instances {
                guard let p = try? library.prototype(named: instance.prototype) else { print(instance.prototype, "missing"); continue }
                let lights = p.polygons.filter { $0.kind == 28 || $0.material == 21 }
                var kinds: [Int: Int] = [:]; for poly in p.polygons { kinds[poly.kind, default: 0] += 1 }
                print(instance.name, instance.prototype, "pos", instance.position, "polys", p.polygons.count, "light", lights.count, "kinds", kinds.sorted { $0.key < $1.key })
            }
        case "findtex":
            // findtex:<world>:<material>:<u0>:<v0>:<u1>:<v1> lists the library's objects with a polygon of that picture whose coordinates (of 256) fall in the rectangle; also marks the ones with a moving part.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts[1])
            let v = parts.dropFirst(2).compactMap { Int($0) }
            for n in library.names {
                guard let p = try? library.prototype(named: n) else { continue }
                let hits = p.polygons.filter { $0.material == Int32(v[0]) && $0.textureCoordinates.contains { c in Int(c.u) * 256 / 32768 >= v[1] && Int(c.u) * 256 / 32768 <= v[3] && Int(c.v) * 256 / 32768 >= v[2] && Int(c.v) * 256 / 32768 <= v[4] } }
                if !hits.isEmpty { print(n, hits.count, "of", p.polygons.count, "part", p.part != nil) }
            }
        case "partmodels":
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts[1])
            for n in library.names { if let p = try? library.prototype(named: n), let part = p.part { print(n, "polys", p.polygons.count, "first", part.firstVertex, "offset", part.offset, "materials", Set(p.polygons.map(\.material)).sorted()) } }
        case "polys":
            // polys:<world>:<model>:<material> prints the vertices of a model's polygons with that picture.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts[1])
            let p = try library.prototype(named: parts[2])
            print(parts[2], "bounds", p.boundsMin, p.boundsMax)
            for (i, poly) in p.polygons.enumerated() where parts.count < 4 || poly.material == Int32(parts[3])! {
                print(i, "kind", poly.kind, "material", poly.material, "colour", poly.color, poly.vertexIndices.map { p.vertices[$0] }, "uv", poly.textureCoordinates.map { c in "(\(Int(c.u) * 256 / 32768),\(Int(c.v) * 256 / 32768))" })
            }
        case "rawobject":
            // rawobject:<world>:<model> prints the object's bytes as s32 words (little endian), 8 to a line, with the byte offset.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts[1])
            if let bytes = library.rawBytes(named: parts[2]) {
                print(parts[2], bytes.count, "bytes")
                var o = 0
                while o + 4 <= bytes.count {
                    var line = String(format: "%04x:", o)
                    for _ in 0..<8 where o + 4 <= bytes.count { line += " " + String(Int32(bitPattern: UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 | UInt32(bytes[o + 2]) << 16 | UInt32(bytes[o + 3]) << 24)); o += 4 }
                    print(line)
                }
            }
        case "doormodels":
            // doormodels:<world> lists the models with a door (shut pose) and whether their leaves swing about a hinge.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts[1])
            for n in library.names { if let p = try? library.prototype(named: n), p.closedVertices != nil { print(n, "leaves", p.leaves.map { "\($0.range) hinge \($0.hinge)" }) } }
        case "modelshot":
            // modelshot:<world>:<model>:<pose>[:<yaw degrees>] draws one object (a door at pose 0...1) from above and in front, for checking its geometry.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts[1])
            var prototype = try library.prototype(named: parts[2])
            if parts.count > 3, let pose = Float(parts[3]) { prototype = prototype.blended(pose) }
            var mesh = RenderMesh()
            mesh.append(prototype)
            let textures = SceneLoader.textures(worldSet: parts[1], from: data, using: mesh)
            let renderer = try PaletteRenderer()
            let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
            let gpu = try scene.upload(mesh, textures: textures)
            var camera = OrbitCamera()
            camera.target = SIMD3(0, 1800, 0)
            camera.distance = 9000
            camera.pitch = 0.9
            camera.yaw = parts.count > 4 ? (Float(parts[4]) ?? 0) * .pi / 180 : 0.5
            let bytes = try scene.renderToBytes([gpu], camera: camera, width: 640, height: 480)
            canvas.draw(bgra: bytes, width: 640, height: 480, x: 0, y: 0)
        case "txtmod":
            // txtmod:<letter>:<first>:<last> prints entries of a text module (Txtmod_<letter>.lcl).
            let parts = name.split(separator: ":").map(String.init)
            if parts.count >= 4, let first = Int(parts[2]), let last = Int(parts[3]) { let texts = assets.textModule(parts[1]); for i in first...last { print(i, texts[i] ?? "-") } }
        case "rawmodel":
            // rawmodel:<world>:<model> prints the length of a model file and its last 160 bytes as signed 32-bit words.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadObjectLibrary(worldSet: parts[1])
            if let bytes = library.rawBytes(named: parts[2]) {
                print(parts[2], "bytes", bytes.count)
                try? Data(bytes).write(to: URL(fileURLWithPath: "/tmp/" + parts[2]))
                var words: [Int32] = []
                var at = max(0, bytes.count - 160)
                while at + 4 <= bytes.count { words.append(Int32(bitPattern: UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24)); at += 4 }
                print(words)
            }
        case "victorycells":
            // victorycells prints, for every mission, the cells whose action points are 80...89 (the victory points A and B).
            for file in try FileManager.default.contentsOfDirectory(atPath: data.root.appendingPathComponent("Missions").path).sorted() where file.hasSuffix(".lev") {
                guard let map = try? data.loadLevelMap("Missions/\(file)") else { continue }
                var found: [String] = []
                for y in 0..<map.height { for x in 0..<map.width { let p = map.cell(x: x, y: y).actionPoints; if (80...89).contains(Int(p)) { found.append("(\(x),\(y))=\(p)") } } }
                if !found.isEmpty { print(file, found.joined(separator: " ")) }
            }
        case "scenenear":
            // scenenear:<mission>:<x>,<y>[:<radius cells>] lists the world scene's objects near a cell, with whether their model has a moving part.
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts[1]).lev")
            let c = parts[2].split(separator: ",").compactMap { Int($0) }
            let radius = (parts.count > 3 ? Int(parts[3]) : nil) ?? 2
            let scene = try data.loadScene(map.scenePath)
            let library = try data.loadObjectLibrary(worldSet: map.worldSet)
            for instance in scene.instances {
                let p = instance.vertexSpaceOffset
                let cx = Float(p.x) / 3200, cy = Float(p.y) / 3200, cz = Float(p.z) / 3200
                guard abs(cx - Float(c[0])) <= Float(radius), abs(cy - Float(c[1])) <= Float(radius) || abs(cz - Float(c[1])) <= Float(radius) else { continue }
                let prototype = try? library.prototype(named: instance.prototype)
                print(instance.name, instance.prototype, "pos", p, "rot", instance.rotation, "part", prototype?.part != nil, "leaves", prototype?.leaves.count ?? -1, "closed", prototype?.closedVertices != nil)
            }
        case "guiscript":
            // guiscript:<script letter>:<screen> prints a window script's elements.
            let parts = name.split(separator: ":").map(String.init)
            for element in assets.script(parts[1])[parts[2]] { print(element) }
        case "texcrop":
            // texcrop:<world>:<index>[:x:y:w:h] draws a picture of a world's texture library (by its number in the directory), enlarged 4 times, with its name.
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadTextureLibrary(worldSet: parts[1])
            let index = Int(parts[2]) ?? 0
            let texture = try library.texture(named: library.names[index])
            print(library.names[index], texture.width, "x", texture.height)
            let rgba = texture.rgba8()
            let (cx, cy, cw, ch) = parts.count >= 7 ? (Int(parts[3]) ?? 0, Int(parts[4]) ?? 0, Int(parts[5]) ?? texture.width, Int(parts[6]) ?? texture.height) : (0, 0, texture.width, texture.height)
            for y in 0..<(ch * 4) { for x in 0..<(cw * 4) {
                let i = ((cy + y / 4) * texture.width + cx + x / 4) * 4
                canvas.setPixel(x: x, y: y, RGBA8(r: rgba[i], g: rgba[i + 1], b: rgba[i + 2]))
            } }
        case "props":
            // props:<mission> lists the map's props with their model and whether it has a moving part.
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts.count > 1 ? parts[1] : "_C_101").lev")
            let objects = try data.loadObjectLibrary(worldSet: map.worldSet)
            for prop in map.props {
                let model = Battlefield.propModelName(number: prop.number, worldSet: map.worldSet, objects: objects)
                let prototype = model.flatMap { try? objects.prototype(named: $0) }
                print("prop xy \(prop.x),\(prop.y) letter \(prop.letter) \(prop.number) \(model ?? "-") cell \(prop.cell) z \(prop.z) yaw \(prop.yaw) tilt \(prop.tiltX),\(prop.tiltY) part \(prototype?.part != nil) closed \(prototype?.closedVertices != nil) turning \(prototype?.turningParts.map { "\($0.vertices) \($0.pivot)" } ?? []) turns \(prop.partTurns) polys \(prototype?.polygons.count ?? 0)")
            }
            // INCUBATION_DUMPMODEL=<model file> also prints that model's polygons (type, colour word, picture, extent in z, first corners' texture coordinates).
            if let dump = ProcessInfo.processInfo.environment["INCUBATION_DUMPMODEL"], let model = try? objects.prototype(named: dump) {
                print("vertices", model.vertices.count, "leaves", model.leaves.count, "part", String(describing: model.part))
                if let closed = model.closedVertices { let moved = model.vertices.indices.filter { closed[$0] != model.vertices[$0] }; print("closed differs at", moved.first ?? -1, "...", moved.last ?? -1, "count", moved.count, "example", moved.first.map { "\(model.vertices[$0]) -> \(closed[$0])" } ?? "") }
                for (i, v) in model.vertices.enumerated() { print("v", i, v) }
                for (i, polygon) in model.polygons.enumerated() {
                    let zs = polygon.vertexIndices.map { model.vertices[$0].z }
                    let xs = polygon.vertexIndices.map { model.vertices[$0].x }, ys = polygon.vertexIndices.map { model.vertices[$0].y }
                    print("poly \(i) x \(xs.min() ?? 0)...\(xs.max() ?? 0) y \(ys.min() ?? 0)...\(ys.max() ?? 0) kind \(polygon.kind) color \(String(polygon.color, radix: 16)) material \(polygon.material) n \(polygon.vertexIndices.count) z \(zs.min() ?? 0)...\(zs.max() ?? 0) uv \(polygon.textureCoordinates.prefix(3).map { "(\($0.u),\($0.v))" }.joined())")
                }
            }
        case "raycheck":
            // raycheck:<mission>:<x>,<y>:<dx>,<dz>,<up> tests the user view's two rays (`0x453510`) from the eye at the cell's aim plus (dx, up, dz) cells/units against every prop one by one, closed and open, and names the props they meet.
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts[1]).lev")
            let objects = try data.loadObjectLibrary(worldSet: map.worldSet)
            let cell = parts[2].split(separator: ",").compactMap { Float($0) }, off = parts[3].split(separator: ",").compactMap { Float($0) }
            let aim = SIMD3(cell[0] * 3200, 2880, cell[1] * 3200), eye = aim + SIMD3(off[0], off[2], off[1])
            for targetRise in [Float(1600), 4000] {
                let target = SIMD3(aim.x, 0 + targetRise, aim.z)
                for (i, prop) in map.props.enumerated() {
                    guard let model = Battlefield.propModelName(number: prop.number, worldSet: map.worldSet, objects: objects), let proto = try? objects.prototype(named: model), !proto.polygons.isEmpty else { continue }
                    for pose in (proto.closedVertices != nil || proto.part != nil ? [Float(0), 1] : [Float(0)]) {
                        var mesh = RenderMesh(); mesh.append(pose == 0 && proto.closedVertices == nil ? proto : proto.blended(pose), mapping: Battlefield.propMapping(prop, ground: 0))
                        let direction = target - eye
                        if let t = RayScene(mesh).nearestHit(from: eye, direction: direction, within: 1) { print("rise \(targetRise) prop #\(i) \(model) cell \(prop.cell) pose \(pose) hit at t=\(t)") }
                    }
                }
            }
        case "sceneuv":
            // sceneuv:<mission> prints each scene polygon's picture, its texture-coordinate range and its extent (to look at how pictures are placed on the walls).
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts.count > 1 ? parts[1] : "_C_105").lev")
            let objects = try data.loadObjectLibrary(worldSet: map.worldSet)
            let scene = try data.loadScene(map.scenePath)
            for instance in scene.instances {
                guard let model = try? objects.prototype(named: instance.prototype) else { continue }
                for (i, q) in model.polygons.enumerated() {
                    let us = q.textureCoordinates.map { Int($0.u) }, vs = q.textureCoordinates.map { Int($0.v) }
                    let vx = q.vertexIndices.map { model.vertices[$0] }
                    let ext = { (f: (SIMD3<Int32>) -> Int32) in "\(vx.map(f).min() ?? 0)...\(vx.map(f).max() ?? 0)" }
                    print("\(instance.name) \(instance.prototype) poly \(i) kind \(q.kind) mat \(q.material) n \(q.vertexIndices.count) u \(us.min() ?? 0)...\(us.max() ?? 0) v \(vs.min() ?? 0)...\(vs.max() ?? 0) x \(ext { $0.x }) y \(ext { $0.y }) z \(ext { $0.z })")
                }
            }
        case "planecheck":
            // planecheck:<mission> compares the engine's plane test data (plane index sign, distance) with the polygons' own points and winding, for the scene's simple objects.
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts.count > 1 ? parts[1] : "_C_105").lev")
            let objects = try data.loadObjectLibrary(worldSet: map.worldSet)
            let scene = try data.loadScene(map.scenePath)
            var stats: [String: Int] = [:]
            for instance in scene.instances {
                guard let bytes = objects.rawBytes(named: instance.prototype), let model = try? objects.prototype(named: instance.prototype), bytes.count > 0x60 else { continue }
                func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }
                let count = u16(0x52), planesAt = 0x54 + 12 * count
                guard planesAt + 2 < bytes.count, model.vertices.count == count else { continue }
                let k = u16(planesAt)
                guard k < 4000, planesAt + 2 + 6 * k <= bytes.count else { continue }
                func s16(_ o: Int) -> Float { Float(Int16(bitPattern: UInt16(u16(o)))) / 16384 }
                for q in model.polygons {
                    if q.planeID == 0 { stats["plane0"] = (stats["plane0"] ?? 0) + 1; continue }
                    let idx = abs(q.planeID) - 1
                    guard idx >= 0, idx < k else { stats["badindex", default: 0] += 1; continue }
                    let o = planesAt + 2 + 6 * idx
                    let n = SIMD3<Float>(s16(o), s16(o + 2), s16(o + 4))
                    let v = model.vertices[q.vertexIndices[0]]
                    let nv = n.x * Float(v.x) + n.y * Float(v.y) + n.z * Float(v.z)
                    let sign: Float = q.planeID < 0 ? -1 : 1
                    let d = Float(q.planeDistance)
                    stats[abs(sign * nv - d) < 200 ? "d=s*n.v" : (abs(sign * nv + d) < 200 ? "d=-s*n.v" : "other"), default: 0] += 1
                    // winding normal
                    let pts = q.vertexIndices.map { model.vertices[$0] }
                    var nw = SIMD3<Float>(repeating: 0)
                    for i in 0..<pts.count { let a = pts[i], b = pts[(i + 1) % pts.count]; nw += SIMD3(Float(a.y - b.y) * Float(a.z + b.z), Float(a.z - b.z) * Float(a.x + b.x), Float(a.x - b.x) * Float(a.y + b.y)) }
                    let dot = simd_dot(simd_normalize(nw), sign * n)
                    stats[dot > 0.5 ? "winding agrees with s*n" : (dot < -0.5 ? "winding opposite s*n" : "winding unrelated"), default: 0] += 1
                }
            }
            for (key, value) in stats.sorted(by: { $0.key < $1.key }) { print(key, value) }
        case "tintstats":
            // tintstats:<mission> counts the textured (kind 16) polygons of the world's objects by their colour word: neutral 0x7BEF, none (0) or other.
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts.count > 1 ? parts[1] : "_C_102").lev")
            let objects = try data.loadObjectLibrary(worldSet: map.worldSet)
            var neutral = 0, none = 0, other = 0
            var models: [String: Int] = [:]
            for n in objects.names { if let m = try? objects.prototype(named: n) { for q in m.polygons where q.kind == 16 { if q.color == 0x7BEF { neutral += 1 } else if q.color == 0 { none += 1 } else { other += 1; models[n, default: 0] += 1 } } } }
            print("world", map.worldSet, "neutral", neutral, "none", none, "other", other, "models with other:", models.count)
        case "texinfo":
            // texinfo:<world>[:<index>] prints how many pictures the world's texture library lists and whether they decode (all of them, or the one).
            let parts = name.split(separator: ":").map(String.init)
            let library = try data.loadTextureLibrary(worldSet: parts.count > 1 ? parts[1] : "E00")
            print("entries", library.entries.count)
            for index in library.entries.indices where parts.count < 3 || Int(parts[2]) == index {
                if let t = try? library.texture(at: index) { print(index, "ok", t.width, "x", t.height, "mean", t.pixels.reduce(0) { $0 + Int($1) } / max(t.pixels.count, 1)) } else { print(index, "FAILED to decode") }
            }
        case "occupants":
            // occupants:<mission> prints the units of the map record against the unit index each cell record holds.
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts.count > 1 ? parts[1] : "_C_100").lev")
            for (index, unit) in map.units.enumerated() { print("unit", index, "type", unit.typeID, unit.name, unit.owner, "at", unit.x, unit.y, "hp", unit.hitPoints, "cell says", map.cell(x: unit.x, y: unit.y).unitIndex.map(String.init) ?? "none") }
            for y in 0..<map.height { for x in 0..<map.width { if let u = map.cell(x: x, y: y).unitIndex { print("cell", x, y, "holds unit", u) } } }
        case "cellpoints":
            // cellpoints:<mission>[:x,y] prints the action-point byte of the cells round (x, y) (default the map's corner).
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts.count > 1 ? parts[1] : "_C_100").lev")
            let c = (parts.count > 2 ? parts[2] : "0,0").split(separator: ",").compactMap { Int($0) }
            print("cell (0,0):", map.cell(x: 0, y: 0).actionPoints)
            for y in max(0, c[1] - 4)...min(map.height - 1, c[1] + 4) {
                print(String(format: "%2d", y), (max(0, c[0] - 4)...min(map.width - 1, c[0] + 4)).map { String(format: "%3d", map.cell(x: $0, y: y).actionPoints) }.joined(separator: " "))
            }
        case "squads":
            // squads: for every mission, its deployment cells and the human units the map places itself.
            for file in try FileManager.default.contentsOfDirectory(atPath: data.root.appendingPathComponent("Missions").path).sorted() where file.hasSuffix(".lev") {
                guard let map = try? data.loadLevelMap("Missions/\(file)") else { continue }
                let humans = map.units.filter { if case .human = $0.owner { true } else { false } }
                let state0 = GameState(map: map, rules: try data.loadRules())
                let placed = state0.units.filter { $0.isHuman }.compactMap(\.position)
                let onCells = placed.filter { p in map.deploymentCells.contains { $0.x == p.x && $0.y == p.y } }.count
                print(file, "cells", map.deploymentCells.count, "own humans", humans.count, "on cells", onCells, placed.prefix(6).map { "@\($0.x),\($0.y)" })
            }
        case "terrain":
            // terrain:<mission> prints the terrain classes of the rules and a grid of the map's class numbers (hex), with the count of each.
            let id = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_100"
            let rules = try data.loadRules()
            let map = try data.loadLevelMap("Missions/\(id).lev")
            for (k, c) in rules.terrainClasses.sorted(by: { $0.key < $1.key }) { print("class", k, "type", c.type, "delay", c.delay, "cover", c.cover, c.name) }
            var count: [UInt8: Int] = [:]
            for y in 0..<map.height { var row = ""; for x in 0..<map.width { let t = map.cell(x: x, y: y).terrainClass; count[t, default: 0] += 1; row += String(t, radix: 16) }; print(String(format: "%2d", y), row) }
            print("counts", count.sorted { $0.key < $1.key })
        case "unitmodels":
            // unitmodels:<from>:<to> lists unit types with their model files.
            let parts = name.split(separator: ":").map(String.init)
            let rules = try data.loadRules()
            for id in (Int(parts[1]) ?? 0)...(Int(parts[2]) ?? 99) { if let t = rules.unitTypes[id] { print(id, t.name, "model", t.modelFile, "species", t.species, "height", t.height) } }
        case "heightmatch":
            // heightmatch:<mission>: for each distinct object word of the map, the models of its world whose top is that high.
            let id = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_100"
            let map = try data.loadLevelMap("Missions/\(id).lev")
            let library = try data.loadObjectLibrary(worldSet: map.worldSet)
            var tops: [Int: [String]] = [:]
            for n in library.names { if let p = try? library.prototype(named: n), !p.polygons.isEmpty { tops[Int(p.boundsMax.z), default: []].append(n) } }
            var words: [UInt32: Int] = [:]
            for c in map.cells where c.objectWord != 0 { words[c.objectWord, default: 0] += 1 }
            for (w, count) in words.sorted(by: { $0.key < $1.key }) {
                let near = (-1...1).flatMap { tops[Int(w) + $0] ?? [] }
                print("word", w, "number", w >> 8, "cells", count, "models with that top:", near.prefix(6))
            }
        case "aisim":
            // aisim:<mission>:<turns> ends that many turns of an idle squad and prints what the computer's side did each turn.
            let parts = name.split(separator: ":").map(String.init)
            let id = parts.count > 1 ? parts[1] : "_C_100", turns = parts.count > 2 ? Int(parts[2]) ?? 3 : 3
            let map = try data.loadLevelMap("Missions/\(id).lev")
            var state = GameState(map: map, rules: try data.loadRules(), script: try? data.loadMissionScript(forMap: "Missions/\(id).lev"))
            for (index, soldier) in state.squad.enumerated() where index < state.deploymentCells.count { try? state.place(soldier.id, at: state.deploymentCells[index]) }
            try? state.startMission()
            var random = SystemRandomNumberGenerator()
            for turn in 1...turns where state.phase == .playing {
                let before = state.units.map(\.position)
                let started = CFAbsoluteTimeGetCurrent()
                try? state.endTurn(using: &random)
                let moved = state.units.indices.filter { $0 < before.count && before[$0] != state.units[$0].position && !state.units[$0].isHuman }.count
                let orders = Dictionary(grouping: state.units.filter { !$0.isHuman && $0.isAlive }, by: { $0.orders.order }).mapValues(\.count).sorted { $0.key < $1.key }
                print("turn", turn, String(format: "%.0f ms", (CFAbsoluteTimeGetCurrent() - started) * 1000), "aliens moved", moved, "orders", orders,
                      "soldiers", state.squad.map { "\($0.hitPoints)" }.joined(separator: "/"), "log", state.eventLog.count, state.eventLog.prefix(3))
            }
        case "recbyte":
            // recbyte:<mission>:<offset hex>: that byte of every unit record of the map (which units carry what).
            let parts = name.split(separator: ":").map(String.init)
            let map = try data.loadLevelMap("Missions/\(parts[1]).lev")
            let offset = Int(parts[2].replacingOccurrences(of: "0x", with: ""), radix: 16) ?? 0
            for unit in map.units where unit.record.count > offset { print(unit.name, unit.x, unit.y, unit.owner, String(unit.record[offset], radix: 16)) }
        case "cells":
            let id = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_100"
            print(try data.loadLevelMap("Missions/\(id).lev").deploymentCells)
        case "movecheck":
            // movecheck: how often a computer unit's record movement differs from its type's.
            let rules = try data.loadRules()
            var same = 0, differ: [String: Int] = [:]
            for file in try FileManager.default.contentsOfDirectory(atPath: data.root.appendingPathComponent("Missions").path).sorted() where file.hasSuffix(".lev") {
                let map = try data.loadLevelMap("Missions/\(file)")
                for u in map.units where u.owner == .computer {
                    guard let t = rules.unitTypes[u.typeID] else { continue }
                    if t.movementPoints == u.movementPoints { same += 1 } else { differ["type \(u.typeID) \(t.name): record \(u.movementPoints) type \(t.movementPoints)", default: 0] += 1 }
                }
            }
            print("same", same); for (k, v) in differ.sorted(by: { $0.value > $1.value }).prefix(15) { print(v, k) }
        case "survey":
            // survey: every mission's units of other owners than the computer, and the script commands that insert or change units.
            for file in try FileManager.default.contentsOfDirectory(atPath: data.root.appendingPathComponent("Missions").path).sorted() where file.hasSuffix(".lev") {
                let map = try data.loadLevelMap("Missions/\(file)")
                let odd = map.units.filter { $0.owner != .computer }
                var line = "\(file) [\(map.levelName)]: "
                line += Dictionary(grouping: odd, by: { "\($0.owner)" }).mapValues(\.count).sorted { $0.key < $1.key }.map { "\($0.key) x\($0.value)" }.joined(separator: ", ")
                if let script = try? data.loadMissionScript(forMap: "Missions/\(file)") {
                    let inserts = script.allActions.filter { $0.name.hasPrefix("InsertUnit") }.map { $0.source }
                    if !inserts.isEmpty { line += " | " + inserts.joined(separator: "; ") }
                }
                print(line)
                for u in odd where u.owner != .equipment { print("    ", u.name, "type", u.typeID, "owner", u.owner, "at", u.x, u.y, "group", u.group, "rec", u.record.map { String(format: "%02x", $0) }.joined()) }
            }
        case "script":
            let id = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_103"
            let script = try data.loadMissionScript(forMap: "Missions/\(id).lev")
            for section in script.sections {
                print("[\(section.name)]")
                for item in section.items {
                    switch item {
                    case .rule(let rule):
                        print("  IF", rule.conditions.map { $0.command.source }.joined(separator: " & "))
                        for a in rule.actions { print("     ->", a.source) }
                        for a in rule.elseActions { print("     else", a.source) }
                    case .command(let c): print("  ", c.source)
                    }
                }
            }
        case "aliencells":
            // aliencells:<mission>: the object word, terrain class and action points of the cell under each unit, and the object's name.
            let id = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_100"
            let map = try data.loadLevelMap("Missions/\(id).lev")
            let catalogue = try? data.loadCatalogue(worldSet: map.worldSet)
            let objects = try? data.loadObjectLibrary(worldSet: map.worldSet)
            for unit in map.units {
                let cell = map.cells[unit.y * map.width + unit.x]
                let object = cell.objectNumber == 0 ? "-" : (Battlefield.resolveObjectName(number: cell.objectNumber, worldSet: map.worldSet, catalogue: catalogue, objects: objects) ?? "?")
                print(id, "unit type", unit.typeID, "at", unit.x, unit.y, "terrain", cell.terrainClass, "object", String(cell.objectWord, radix: 16), object, "ap", cell.actionPoints)
            }
        case "visinfo":
            // visinfo:<mission>: how the height table and the walls line up, and what the squad sees at the start.
            let id = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_100"
            let map = try data.loadLevelMap("Missions/\(id).lev")
            var state = GameState(map: map, rules: try data.loadRules(), script: try? data.loadMissionScript(forMap: "Missions/\(id).lev"))
            for (index, soldier) in state.squad.enumerated() where index < state.deploymentCells.count { try? state.place(soldier.id, at: state.deploymentCells[index]) }
            try? state.startMission()
            let walls = map.cells.indices.filter { map.cells[$0].terrainClass == 2 }
            let withHeight = walls.filter { (map.objectHeights.indices.contains($0) ? map.objectHeights[$0] : 0) > 0 }
            let objects = map.cells.indices.filter { map.cells[$0].objectNumber != 0 }
            let objectsWithHeight = objects.filter { (map.objectHeights.indices.contains($0) ? map.objectHeights[$0] : 0) > 0 }
            let aliens = state.units.filter { !$0.isHuman && $0.position != nil }
            print(id, "size", map.width, "x", map.height, "heights", map.objectHeights.count, "walls", walls.count, "walls with height", withHeight.count, "object cells", objects.count, "with height", objectsWithHeight.count,
                  "aliens", aliens.count, "unseen", state.unseenUnits.count)
            var same = 0, differ = 0, wordOnly = 0, tableOnly = 0
            for i in map.cells.indices {
                let word = Int(map.cells[i].objectWord), table = map.objectHeights.indices.contains(i) ? map.objectHeights[i] : 0
                if word == table { same += 1 } else { differ += 1 }
                if word != 0 && table == 0 { wordOnly += 1 }
                if word == 0 && table != 0 { tableOnly += 1 }
            }
            let sample = map.cells.indices.filter { map.cells[$0].objectWord != 0 }.prefix(6).map { "(\($0 % map.width),\($0 / map.width)) word \(map.cells[$0].objectWord) table \(map.objectHeights.indices.contains($0) ? map.objectHeights[$0] : -1) terrain \(map.cells[$0].terrainClass)" }
            print("  all units of the map:", state.units.map { "\($0.name)#\($0.typeID)/\($0.owner)@\($0.position.map { "\($0.x),\($0.y)" } ?? "-")/hp\($0.hitPoints)" }.joined(separator: " "))
            print("  aliens (pos group awake):", aliens.map { "\($0.position!.x),\($0.position!.y) g\($0.group) \($0.awake ? "awake" : "waits")" }.joined(separator: " | "))
            var codes: [Int: [String]] = [:]
            for i in map.cells.indices where map.cells[i].actionPoints != 0 { codes[Int(map.cells[i].actionPoints), default: []].append("\(i % map.width),\(i / map.width)") }
            print("  action point codes:", codes.sorted { $0.key < $1.key }.map { "\($0.key)x\($0.value.count)\($0.value.count < 6 ? $0.value.description : "")" }.joined(separator: " "))
            var numbers: [Int: [String]] = [:]
            for i in map.cells.indices where map.cells[i].objectNumber != 0 { numbers[map.cells[i].objectNumber, default: []].append("\(i % map.width),\(i / map.width)") }
            print("  object numbers:", numbers.sorted { $0.key < $1.key }.map { "\($0.key)x\($0.value.count)\($0.value.count < 10 ? $0.value.description : "")" }.joined(separator: " "))
            if let catalogue = try? data.loadCatalogue(worldSet: map.worldSet) {
                for n in (18...34) where n < catalogue.entries.count {
                    let e = catalogue.entries[n]
                    var info = ""
                    if let library = try? data.loadObjectLibrary(worldSet: map.worldSet), let p = try? library.prototype(named: e.fileName) { info = "polys \(p.polygons.count) verts \(p.vertices.count) min \(p.boundsMin) max \(p.boundsMax)" }
                    print("  catalogue \(n): \(e.fileName) / \(e.type) / \(e.description) \(info)")
                }
            }
            for number in [25, 29, 12, 11, 15] {
                let cells = map.cells.indices.filter { map.cells[$0].objectNumber == number }
                print("  object \(number): (x,y) word byte0 /", cells.prefix(20).map { "(\($0 % map.width),\($0 / map.width)) \(map.cells[$0].objectWord & 0xff)" }.joined(separator: " "))
            }
            let others = state.units.filter { !$0.isHuman && $0.owner != .computer && $0.position != nil }
            print("  non-computer, non-human units:", others.count, Dictionary(grouping: others, by: { "\($0.name)/type \($0.typeID)/\($0.owner)" }).mapValues(\.count))
            print("  those at:", others.prefix(12).map { "\($0.position!.x),\($0.position!.y)" })
            print("  soldiers' equipment:", state.units.filter { $0.isHuman }.map { "\($0.name): \($0.equipment.sorted())" }.joined(separator: "; "))
            print("  marked by a scanner:", state.markedUnits.sorted().map { "\(state.units[$0].position!.x),\(state.units[$0].position!.y)" })
            let lineSeen = Set(aliens.filter { a in state.units.contains { $0.isHuman && $0.position != nil && state.canSee($0.id, a.id) } }.map(\.id))
            print("  visible by scan only:", aliens.filter { !state.unseenUnits.contains($0.id) && !lineSeen.contains($0.id) }.map { "\($0.name)@\($0.position!.x),\($0.position!.y)" })
            for alien in aliens where !state.unseenUnits.contains(alien.id) {
                for soldier in state.units where soldier.isHuman && soldier.position != nil && state.canSee(soldier.id, alien.id) {
                    let a = soldier.position!, b = alien.position!
                    let crossed = state.debugCellsBetween(a, b).map { c in "(\(c.x),\(c.y)) t\(map.cells[c.y * map.width + c.x].terrainClass) h\(map.objectHeights.indices.contains(c.y * map.width + c.x) ? map.objectHeights[c.y * map.width + c.x] : -1)" }
                    print("  \(soldier.name)@\(a.x),\(a.y) sees \(alien.name)@\(b.x),\(b.y) through", crossed.joined(separator: " "))
                }
            }
            print("  same", same, "differ", differ, "word only", wordOnly, "table only", tableOnly, sample)
        case "losprobe":
            // losprobe:<mission>:<soldier x>,<y>:<alien x>,<y> asks the squad's line of sight between two cells and lists the cells the line passes with their heights.
            let parts = name.split(separator: ":").map(String.init)
            let id = parts[1]
            let map = try data.loadLevelMap("Missions/\(id).lev")
            var state = GameState(map: map, rules: try data.loadRules(), script: try? data.loadMissionScript(forMap: "Missions/\(id).lev"))
            for (index, soldier) in state.squad.enumerated() where index < state.deploymentCells.count { try? state.place(soldier.id, at: state.deploymentCells[index]) }
            try? state.startMission()
            let a = parts[2].split(separator: ",").compactMap { Int($0) }, b = parts[3].split(separator: ",").compactMap { Int($0) }
            if let soldier = state.units.first(where: { $0.isHuman && $0.position != nil })?.id, let alien = state.units.first(where: { !$0.isHuman && $0.position != nil && $0.isAlive })?.id {
                state.debugMove(soldier, to: GridPoint(a[0], a[1])); state.debugMove(alien, to: GridPoint(b[0], b[1]))
                print(state.debugLine(soldier, alien))
            }
        case "seqinfo":
            for folder in ["Seq_1", "Seq_3", "Seq_4", "Seq_5", "Dialog_02", "Dialog_03", "Dialog_07", "Dialog_09", "Dialog_14", "Dialog_15", "Dialog_16", "Extro"] {
                if let scene = try? data.loadCutScene(folder) { for (i, shot) in scene.shots.enumerated() { for event in shot.animation.events where event.name.contains("Switch") || event.name.contains("Sound") || event.name.contains("Fade") || !event.name.hasPrefix("Focus") { print("  ", folder, "shot", i + 1, "frame", event.frame, "of", Int(shot.duration), event.name.replacingOccurrences(of: "\r\n", with: " | ")) } }
                print(folder, "shots", scene.shots.count, "frames", scene.shots.map { Int($0.duration) }, "seconds", scene.shots.reduce(0) { $0 + Double($1.duration) } / Double(CutScene.framesPerSecond)) }
            }
        case "title": painter.title(on: canvas)
        case "menu": painter.mainMenu(on: canvas)
        case "briefing":
            let parts = name.split(separator: ":").map(String.init)
            let page: ScreenPainter.BriefingPage = parts.count > 2 && !parts[2].hasPrefix("words=") ? (parts[2] == "tips" ? .tips : .short) : .full
            // briefing:<mission>[:tips|short][:words=<n>] shows the first n words only (the typing).
            let words = parts.first { $0.hasPrefix("words=") }.flatMap { Int($0.dropFirst(6)) }
            painter.briefing(on: canvas, mission: parts.count > 1 ? parts[1] : "_C_100", page: page, words: words)
        case "control":
            let mission = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_100"
            let map = try data.loadLevelMap("Missions/\(mission).lev")
            painter.missionControl(on: canvas, mission: mission, placeFields: map.deploymentCells.count, squad: min(map.deploymentCells.count, 4), equipmentPoints: 0)
        case "upgrade":
            let mission = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_100"
            let rules = try data.loadRules()
            let map = try data.loadLevelMap("Missions/\(mission).lev")
            let renderer = try PaletteRenderer()
            let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
            var roster = Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 3)
            _ = map
            // upgrade:<mission>:exp=<n>[:skill=<n>] sets every soldier's experience (and skill points to spend)
            if let e = name.split(separator: ":").first(where: { $0.hasPrefix("exp=") }), let n = Int(e.dropFirst(4)) { roster.experienceList = roster.types.map { _ in n } }
            if let e = name.split(separator: ":").first(where: { $0.hasPrefix("skill=") }), let n = Int(e.dropFirst(6)) { roster.skillPoints = roster.types.map { _ in n } }
            if let e = name.split(separator: ":").first(where: { $0.hasPrefix("dec=") }), let n = Int(e.dropFirst(4)) { roster.record.commendations = n }
            if let e = name.split(separator: ":").first(where: { $0.hasPrefix("commended=") }), let n = Int(e.dropFirst(10)) { roster.commendationList = roster.types.map { _ in n } }
            let techLevel = name.split(separator: ":").first(where: { $0.hasPrefix("tech=") }).flatMap { Int($0.dropFirst(5)) } ?? 0   // upgrade:<mission>:tech=<n> offers the items up to that tech level
            let screen = UpgradeScreen(roster: roster, rules: rules, assets: assets, renderer: scene, tech: 0...techLevel)
            roster.points = 100
            // upgrade:<mission>:equipment shows the equipment list
            if name.hasSuffix("equipment") { _ = screen.click(x: 240, y: 416) }
            // upgrade:<mission>:steps=<letters>: n / p the item arrows, b Buy Item, u Undo, c Commend Unit, e Select Equipment (the window's state is printed after each)
            if let e = name.split(separator: ":").first(where: { $0.hasPrefix("steps=") }) {
                func centre(_ id: Int) -> (Int, Int)? {
                    for element in assets.script("b")["UpGrade"] { if case .button(let bid, _, _, _, let x, let y, let width) = element, bid == id { let size = ScreenPainter.buttonSize(width: width); return (x + size.width / 2, y + size.height / 2) } }
                    return nil
                }
                for letter in e.dropFirst(6) {
                    switch letter {
                    case "n": _ = screen.click(x: 575, y: 244)
                    case "p": _ = screen.click(x: 575, y: 231)
                    case "b": if let c = centre(0) { _ = screen.click(x: c.0, y: c.1) }
                    case "u": if let c = centre(18) { _ = screen.click(x: c.0, y: c.1) }
                    case "c": if let c = centre(5) { _ = screen.click(x: c.0, y: c.1) }
                    case "r": if let c = centre(21) { _ = screen.click(x: c.0, y: c.1) }   // the next soldier
                    default: break
                    }
                    print(letter, screen.debugState)
                }
            }
            // upgrade:<mission>:hover=<x>,<y> puts the pointer there
            if let h = name.split(separator: ":").first(where: { $0.hasPrefix("hover=") }) {
                let c = h.dropFirst(6).split(separator: ",").compactMap { Int($0) }
                if c.count == 2 { screen.hover(x: c[0], y: c[1]) }
            }
            screen.draw(on: canvas, now: 0.2, painter: painter)
        case "campaign": CampaignScreen(assets: assets).draw(on: canvas, now: 0)
        case "arena": ArenaScreen(assets: assets).draw(on: canvas, now: 0)
        case "leveloptions":
            let map = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_O_002"
            LevelOptionsScreen(assets: assets, options: InstantAction(map: map)).draw(on: canvas, now: 0)
        case "credits": CreditsScreen(assets: assets, now: 0).draw(on: canvas, now: 6)
        case "slideshow": SlideShowScreen(assets: assets).draw(on: canvas, now: 0)
        case "map":
            let mission = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_101"
            let renderer = try PaletteRenderer()
            let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
            MapScreen(assets: assets, mission: mission, renderer: scene).draw(on: canvas, now: 0)
        case "recruit":
            let rules = try data.loadRules()
            RecruitScreen(assets: assets, roster: Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 3), rules: rules, places: 4).draw(on: canvas, now: 0)
        case "itemlist":
            let rules = try data.loadRules()
            let renderer = try PaletteRenderer()
            let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
            let roster = Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 3)
            ItemListScreen(assets: assets, rules: rules, roster: roster, tech: name.contains(":all") ? 0...98 : 0...0, weapons: name.hasSuffix("weapons"), backdrop: BriefingBackdrop.make(mission: "upgrade_1", data: data, renderer: scene)).draw(on: canvas, now: 0.3)
        case "unitmenu":
            let placeParts = name.split(separator: ":").map(String.init)
            let place = placeParts.count > 1 ? placeParts[1] : "upgrade_1"
            let rules = try data.loadRules()
            let renderer = try PaletteRenderer()
            let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
            let roster = Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 3)
            UnitMenuScreen(assets: assets, rules: rules, roster: roster, selected: 0, backdrop: BriefingBackdrop.make(mission: place, data: data, renderer: scene), canSell: placeParts.contains("sell")).draw(on: canvas, now: 0.3)
        case "flight":
            // flight:<place>:<draw> shows one picture of a supply place's cut-scene (draw 0 is the first).
            let parts = name.split(separator: ":").map(String.init)
            let place = parts.count > 1 ? parts[1] : "upgrade_1", draw = parts.count > 2 ? Int(parts[2]) ?? 0 : 0
            let renderer = try PaletteRenderer()
            let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
            if let image = assets.image("Graphics/GUI/plate_7.bmp") { canvas.draw(image) }
            let started = CFAbsoluteTimeGetCurrent()
            if let player = BackdropScene(mission: place, data: data, renderer: scene), let bytes = player.render(draw: draw) {
                print("flight \(place): \(player.frameCount) draws, picture \(draw) in \(Int((CFAbsoluteTimeGetCurrent() - started) * 1000)) ms with the loading")
                canvas.draw(bgra: bytes, width: BriefingBackdrop.width, height: BriefingBackdrop.height, x: BriefingBackdrop.x, y: BriefingBackdrop.y)
            }
        case "commendation":
            // commendation[:<seconds>] shows the screen that long after it opened (the medal turns).
            let screen = CommendationScreen(assets: assets)
            screen.draw(on: canvas, now: 0)
            if let seconds = name.split(separator: ":").dropFirst().first.flatMap({ Double($0) }) { screen.draw(on: canvas, now: seconds) }
        case "mainmap":
            let renderer = try PaletteRenderer()
            let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
            let parts = name.split(separator: ":").map(String.init)
            let screen = try MainMapScreen(assets: assets, renderer: scene, campaign: parts.count > 1 ? Int(parts[1]) ?? 1 : 1, step: parts.count > 2 ? Int(parts[2]) ?? 1 : 1, done: [],
                                         current: parts.first(where: { $0.hasPrefix("current=") }).flatMap { Int($0.dropFirst(8)) })
            // mainmap:<campaign>:<step>:current=<place>:select=<place> draws the place the squad is at, then clicks another one.
            if let place = parts.first(where: { $0.hasPrefix("select=") }).flatMap({ Int($0.dropFirst(7)) }), let at = screen.screenPoint(of: place) { _ = screen.click(x: at.x, y: at.y) }
            // mainmap:<campaign>:<step>:drag=<dx>,<dy> holds the right button and moves the pointer that far in the first frame, then lets go and runs `frames=<n>` more (default 20).
            screen.draw(on: canvas, now: 0)
            // mainmap:<campaign>:<step>:run=<n> lets n frames (25 a second) pass, so the flames have burned for a while.
            if let run = parts.first(where: { $0.hasPrefix("run=") }).flatMap({ Int($0.dropFirst(4)) }) { for frame in 1...max(run, 1) { screen.draw(on: canvas, now: Double(frame) / 25) } }
            if let drag = parts.first(where: { $0.hasPrefix("drag=") }) {
                let v = drag.dropFirst(5).split(separator: ",").compactMap { Float($0) }
                screen.rightDrag(dx: v.first ?? 0, dy: v.count > 1 ? v[1] : 0)
                let frames = parts.first(where: { $0.hasPrefix("frames=") }).flatMap { Int($0.dropFirst(7)) } ?? 20
                for frame in 1...frames { screen.draw(on: canvas, now: Double(frame) / 25) }
            }
        case "loadsave":
            // loadsave:load|save[:hover=<slot>] shows the window over the main menu (with an empty folder of saves).
            let parts = name.split(separator: ":").map(String.init)
            painter.mainMenu(on: canvas)
            let store = SaveStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("incubation-empty-saves", isDirectory: true))
            let window = LoadSaveScreen(assets: assets, mode: parts.contains("save") ? .save : .load, store: store, current: nil)
            window.backdrop = canvas.pixels
            if let h = parts.first(where: { $0.hasPrefix("hover=") }).flatMap({ Int($0.dropFirst(6)) }) { _ = window.hover(x: 320, y: 127 + h * 15 + 4) }
            window.draw(on: canvas, now: 0)
        case "texture":
            // texture:<world set>:<first>[:<count>]: the world's pictures from number first, side by side (to find what a polygon shows).
            let parts = name.split(separator: ":").map(String.init)
            if parts.count >= 3, let first = Int(parts[2]), let library = try? data.loadTextureLibrary(worldSet: parts[1]) {
                canvas.clear(RGBA8(r: 40, g: 40, b: 50))
                let count = parts.count > 3 ? Int(parts[3]) ?? 1 : 1
                for k in 0..<count {
                    guard library.entries.indices.contains(first + k), let picture = try? library.texture(at: first + k) else { continue }
                    var bytes = [UInt8](repeating: 255, count: picture.width * picture.height * 4)
                    for i in 0..<(picture.width * picture.height) {
                        let v = picture.pixels[i]
                        bytes[i * 4] = UInt8((v & 31) * 255 / 31); bytes[i * 4 + 1] = UInt8(((v >> 5) & 63) * 255 / 63); bytes[i * 4 + 2] = UInt8((v >> 11) * 255 / 31)
                    }
                    let x = (k % 2) * 300, y = (k / 2) * 240
                    canvas.draw(bgra: bytes, width: min(picture.width, 256), height: min(picture.height, 240), x: x, y: y)
                    if let font = assets.font(0) { canvas.draw(text: String(first + k), font: font, x: x + 260, y: y + 4, style: .amber) }
                }
            }
        case "libinfo":
            // libinfo:<name> prints the size of every sprite of Libs/<name>.LIB.
            let lib = name.split(separator: ":").dropFirst().first.map(String.init) ?? "map"
            if let (library, _) = assets.library(lib) { for (index, sprite) in library.sprites.enumerated() { print(lib, index, sprite.width, sprite.height, "anchor", sprite.anchorX, sprite.anchorY) } }
        case "libsheet":
            // libsheet:<name>: every sprite of Libs/<name>.LIB with its number, for finding the one a screen draws.
            let lib = name.split(separator: ":").dropFirst().first.map(String.init) ?? "map"
            canvas.clear(RGBA8(r: 40, g: 40, b: 50))
            if let (library, palette) = assets.library(lib), let font = assets.font(0) {
                var x = 6, y = 6, rowHeight = 0
                for (index, sprite) in library.sprites.enumerated() {
                    if x + max(sprite.width, 24) > 634 { x = 6; y += rowHeight + 16; rowHeight = 0 }
                    canvas.draw(sprite, palette: palette, x: x, y: y + 12)
                    canvas.draw(text: String(index), font: font, x: x, y: y, style: .amber)
                    x += max(sprite.width, 24) + 6; rowHeight = max(rowHeight, sprite.height)
                }
            }
        case "loading": painter.loading(on: canvas)
        case "end":
            // The numbers of a real report: 10 kills by Bratt (7) and Maxon (3), nothing lost, 90 equipment points.
            let soldiers = [MissionReport.Soldier(name: "Bratt", kills: 7, experience: 7, survived: true), MissionReport.Soldier(name: "West", kills: 0, experience: 0, survived: true),
                            MissionReport.Soldier(name: "Maxon", kills: 3, experience: 3, survived: true)]
            let report = MissionReport(soldiers: soldiers, equipmentGained: 0)
            var record = CampaignRecord(); record.kills = 10; record.result = 120
            painter.missionEnd(on: canvas, won: !name.hasSuffix("lost"), report: report, record: record, points: Roster.startingPoints)
        case "battle":
            let parts = name.split(separator: ":").map(String.init)
            let mission = parts.count > 1 ? parts[1] : "_C_100"
            let renderer = try PaletteRenderer()
            let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
            // battle:<m>:pool deploys the first campaign's three soldiers from the pool, as the game does (the map's own records of 0 hit points stay free)
            let pool = parts.contains("pool")
            let screen = pool ? try BattleScreen(mapPath: "Missions/\(mission).lev", assets: assets, renderer: scene, squad: [23, 0, 0], loadouts: [Loadout(), Loadout(), Loadout()], names: ["Bratt", "West", "Maxon"])
                              : try BattleScreen(mapPath: "Missions/\(mission).lev", assets: assets, renderer: scene)
            // Deploy the squad and start, as a player would.
            // battle:<mission>:deploy stays in the deployment phase.
            // battle:<mission>:deploy:placed=<n> places the first n soldiers and stays in the deployment.
            if let n = parts.first(where: { $0.hasPrefix("placed=") }).flatMap({ Int($0.dropFirst(7)) }) {
                for spot in screen.session.state.deploymentCells.prefix(n) { screen.session.click(cell: spot) }
            }
            // battle:<mission>:deploy:nextunit=<n> presses "next unit" n times in the deployment and prints the selected soldier after each press.
            if let n = parts.first(where: { $0.hasPrefix("nextunit=") }).flatMap({ Int($0.dropFirst(9)) }) {
                print("selected", screen.session.selected.map { screen.session.state.units[$0].name } as Any)
                for _ in 0..<n { screen.session.nextUnit(); print("next ->", screen.session.selected.map { screen.session.state.units[$0].name } as Any) }
            }
            if !parts.contains("deploy") {
                // A click on a placed soldier takes him back, so only the free cells are clicked (a map that places some of its soldiers itself would otherwise be undone).
                for spot in screen.session.state.deploymentCells where screen.session.state.unit(at: spot) == nil { screen.session.click(cell: spot) }
                screen.session.confirm()
                screen.advance(now: 0)   // the battle begins: the user view's glide starts, and is run to its end before the picture's own camera options apply
                // battle:<mission>:start=<seconds> plays the battle's start (the script's first `NextTurn`: a platform's slide, tubes, cameras) that long in draws of 0.05 s instead, and shows the picture there.
                if let seconds = parts.first(where: { $0.hasPrefix("start=") }).flatMap({ Double($0.dropFirst(6)) }) {
                    var now = 0.05
                    while now <= seconds + 1e-9 {
                        screen.advance(now: now)
                        // `campath` prints the camera's heading and pitch each draw: the glide to a platform turns the view, and the turns are what the real game's were compared with.
                        if parts.contains("campath") { print(String(format: "t %.2f yaw %.1f deg pitch %.1f deg eye (%.0f, %.0f, %.0f) target z %.0f", now, Double(screen.camera.yaw) * 180 / .pi, Double(screen.camera.pitch) * 180 / .pi, screen.camera.eye.x, screen.camera.eye.y, screen.camera.eye.z, screen.camera.target.z)) }
                        now += 0.05
                    }
                } else { screen.finishGlide() }
            }
            // battle:<mission>:camcheck prints how often the user view's corner is walled off and how often the wall test (`UserView`) frees it, for every soldier and direction.
            if parts.contains("unitlist") {
                for unit in screen.session.state.units where unit.owner == .computer || unit.owner == .equipment || unit.group != 0 {
                    let type = screen.session.state.rules.unitTypes[unit.typeID]
                    print("unit \(unit.id) armour \(unit.frontArmour)/\(unit.rearArmour) weapon \(unit.weaponID) ammo \(unit.ammunition) fire \(unit.firePoints) type \(unit.typeID) \(type?.name ?? "?") key \(type?.key ?? "?") special \(type?.special ?? -1) size \(type?.size ?? -1) height \(type?.height ?? -1) at \(String(describing: unit.position)) order \(unit.orders.order)/\(unit.orders.arg) alert \(unit.orders.alertOrder)/\(unit.orders.alertArg) group \(unit.group) awake \(unit.awake) hp \(unit.hitPoints) facing \(unit.facing) object \(unit.position.map { screen.session.state.debugObjectWord(at: $0) } ?? -9) terrain \(unit.position.map { Int(screen.session.state.terrain[$0.y * screen.session.state.width + $0.x]) } ?? -9) points \(unit.position.map { Int(screen.session.state.cellPoints[$0.y * screen.session.state.width + $0.x]) } ?? -9)")
                }
            }
            if parts.contains("doorlist") { for line in screen.session.doorList { print(line) } }
            if parts.contains("camcheck") {
                screen.finishGlide()
                print("selected", screen.session.selected.map { "\($0) at \(String(describing: screen.session.state.units[$0].position))" } ?? "none", "eye", screen.camera.eye, "target", screen.camera.target, "yaw", screen.camera.yaw, "pitch", screen.camera.pitch, "distance", screen.camera.distance)
                let state = screen.session.state
                var corners = 0, blocked = 0, freed = 0, turned = 0
                let started = Date()
                for unit in state.units where unit.isHuman && unit.isAlive {
                    guard let cell = unit.position else { continue }
                    let floor = screen.session.floorHeight(at: cell)
                    let aim = SIMD3(Float(cell.x) * Battlefield.cellSize, floor + screen.session.bodyHeight(of: unit.id), Float(cell.y) * Battlefield.cellSize)
                    let target = SIMD3(aim.x, floor + 1600, aim.z)
                    for direction in 0..<4 {
                        corners += 1
                        let plain = UserView.clamp(aim + UserView.offset(direction: direction), width: state.width, height: state.height, highest: state.cameraHeight)
                        let wasBlocked = !(screen.session.scene.isClear(from: plain, to: target) && screen.session.scene.isClear(from: plain, to: target + SIMD3(0, 2400, 0)))
                        let eye = UserView.eye(aim: aim, floor: floor, direction: direction, width: state.width, height: state.height, highest: state.cameraHeight, scene: screen.session.scene)
                        let clear = screen.session.scene.isClear(from: eye, to: target) && screen.session.scene.isClear(from: eye, to: target + SIMD3(0, 2400, 0))
                        if wasBlocked { blocked += 1; if clear { freed += 1 }; print("  unit \(unit.id) cell \(cell) dir \(direction): aim \(aim) corner \(plain) eye \(eye) clear \(clear)")
                            let d = target - plain, length = (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
                            if let t = screen.session.scene.nearestHit(from: plain, direction: d / length, within: length) { print("    first hit at \(plain + d / length * t) of \(length)") }
                        }
                        if eye != UserView.clamp(aim + UserView.offset(direction: direction), width: state.width, height: state.height, highest: state.cameraHeight) { turned += 1 }
                    }
                }
                print("camcheck \(mission): \(corners) corners, \(blocked) walled off, \(freed) freed by the wall test, \(turned) moved, \(String(format: "%.2f", Date().timeIntervalSince(started))) s")
            }
            // battle:<mission>:yaw=<rad>:pitch=<rad>:dist=<cells>:sel=<n> sets the camera by hand (to compare with screenshots).
            for part in parts {
                let pair = part.split(separator: "=").map(String.init)
                guard pair.count == 2, let value = Float(pair[1]) else { continue }
                switch pair[0] {
                case "yaw": screen.camera.yaw = value
                case "pitch": screen.camera.pitch = value
                case "dist": screen.camera.distance = value * Battlefield.cellSize
                case "sel": screen.session.select(unit: Int(value))
                case "dir":
                    screen.setViewDirection(Int(value))
                case "left", "right":   // left=<n> / right=<n>: the cursor key pressed n times (the view turns and its glide is run to the end)
                    for _ in 0..<Int(value) { screen.advance(now: 0); screen.key(pair[0] == "left" ? "\u{F702}" : "\u{F703}"); screen.finishGlide() }
                default: break
                }
            }
            if parts.contains(where: { $0.hasPrefix("sel=") }) { screen.focusOnSelection() }
            // battle:<mission>:look=<x>,<y> points the camera at a cell's middle at height 0 (with dist= and pitch= to look at one thing).
            if let look = parts.first(where: { $0.hasPrefix("look=") }).map({ $0.dropFirst(5).split(separator: ",").compactMap { Float($0) } }), look.count == 2 {
                screen.camera.target = SIMD3(look[0] * Battlefield.cellSize, 0, look[1] * Battlefield.cellSize)
                screen.cancelGlides()
            }
            // battle:<mission>:pull=<alien>[:by=<dx>,<dy>] puts that alien's record beside the selected soldier (headless pictures of a target mark; the figure is not redrawn there).
            if let id = parts.first(where: { $0.hasPrefix("pull=") }).flatMap({ Int($0.dropFirst(5)) }), let selected = screen.session.selected, let at = screen.session.state.units[selected].position {
                let by = parts.first(where: { $0.hasPrefix("by=") }).map { $0.dropFirst(3).split(separator: ",").compactMap { Int($0) } } ?? [2, 1]
                screen.session.placeForPicture(id, at: GridPoint(at.x + by[0], at.y + by[1]))
                screen.refreshCamera()
                screen.finishGlide()
            }
            // battle:<mission>:shoot=<weapon>@<unit index> gives the selected soldier that weapon, stands him within sight of that unit and fires (to be played with `animate=`).
            if let part = parts.first(where: { $0.hasPrefix("shoot=") }) {
                let spec = part.dropFirst(6).split(separator: "@").compactMap { Int($0) }
                if spec.count == 2 { screen.session.debugShoot(weapon: spec[0], at: spec[1]); screen.refreshCamera(); screen.finishGlide(); for line in screen.session.debugUnfigured { print("unfigured:", line) }; print("models", screen.session.debugModelNames) }
            }
            // battle:<mission>:aliencells prints where every alien's cell is on the screen.
            if let part = parts.first(where: { $0.hasPrefix("nearcells=") }) {
                let n = part.dropFirst(10).split(separator: ",").compactMap { Int($0) }
                if n.count == 2 {
                    for y in 0..<screen.session.state.height { for x in 0..<screen.session.state.width {
                        if let p = screen.spotPosition(GridPoint(x, y)), abs(p.x - n[0]) <= 14, abs(p.y - n[1]) <= 14 { print("cell", x, y, "at", p.x, p.y) }
                    } }
                }
            }
            if parts.contains("aliencells") {
                for unit in screen.session.state.units where !unit.isHuman && unit.position != nil {
                    let c = unit.position!
                    print("alien", unit.id, "cell", c.x, c.y, "screen", screen.spotPosition(c).map { "\($0.x),\($0.y)" } ?? "-", "unseen", screen.session.state.unseenUnits.contains(unit.id), "marked", screen.session.state.markedUnits.contains(unit.id))
                }
            }
            // battle:<mission>:floor=<x>,<y>,<w>,<h> prints the floor height of every cell of that block (what units stand on and the pointer picks), in hundreds.
            for part in parts where part.hasPrefix("floor=") {
                let n = part.dropFirst(6).split(separator: ",").compactMap { Int($0) }
                if n.count == 4 {
                    for y in n[1]..<(n[1] + n[3]) { print(String(format: "%3d:", y) + (n[0]..<(n[0] + n[2])).map { String(format: "%7.0f", screen.session.floorHeight(at: GridPoint($0, y)) / 100) }.joined()) }
                }
            }
            // battle:<mission>:at=<x>,<y> aims the orbit camera at a cell.
            for part in parts where part.hasPrefix("at=") {
                let n = part.dropFirst(3).split(separator: ",").compactMap { Int($0) }
                if n.count == 2 { screen.camera.target = SIMD3(Float(n[0]) * Battlefield.cellSize, screen.session.floorHeight(at: GridPoint(n[0], n[1])), Float(n[1]) * Battlefield.cellSize) }
            }
            // battle:<mission>:burn=<x>,<y> makes that cell a destroyed entry point (code 71), so its fire stands there; `entrylist` prints the entry points' cells.
            for part in parts where part.hasPrefix("burn=") {
                let n = part.dropFirst(5).split(separator: ",").compactMap { Int($0) }
                if n.count == 2 { screen.session.setCellPoints(GridPoint(n[0], n[1]), to: GameState.destroyedEntryPoint) }
            }
            if parts.contains("entrylist") {
                let state = screen.session.state
                for index in state.cellPoints.indices where Int(state.cellPoints[index]) == GameState.entryPoint { print("entry point at", index % state.width, index / state.width) }
            }
            for part in parts where part.hasPrefix("hover=") || part.hasPrefix("press=") {
                var nums = part.dropFirst(6).split(separator: ",").compactMap { Int($0) }
                if part.hasSuffix("=first"), let selected = screen.session.selected,
                   let cell = screen.session.state.reachableCells(for: selected).filter({ $0.value == 1 }).keys.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }).first { nums = [cell.x, cell.y] }
                guard nums.count == 2, let p = screen.spotPosition(GridPoint(nums[0], nums[1])) else { continue }
                if part.hasPrefix("press=") { screen.click(x: p.x, y: p.y, now: 0); screen.hover(x: p.x + 24, y: p.y - 10) } else { screen.hover(x: p.x, y: p.y) }
            }
            // battle:<mission>:heat=<n>:ammo=<n>:alert=hot|ammo@<seconds> sets the selected soldier's weapon and plays its alert.
            let heatArg = parts.first { $0.hasPrefix("heat=") }.flatMap { Int($0.dropFirst(5)) }
            let ammoArg = parts.first { $0.hasPrefix("ammo=") }.flatMap { Int($0.dropFirst(5)) }
            let alertArg = parts.first { $0.hasPrefix("alert=") }.map { $0.dropFirst(6).split(separator: "@") }
            if heatArg != nil || ammoArg != nil || alertArg != nil {
                screen.session.debugWeapon(heat: heatArg, ammunition: ammoArg, alert: alertArg.map { $0.first == "hot" }, later: alertArg.flatMap { $0.count > 1 ? Double($0[1]) : nil } ?? 0.5)
                screen.advance(now: 100.5)
            }
            // battle:<mission>:fx=hit|death@<seconds>[@<weapon id>] shows the effect of a hit or a kill next to the selected soldier.
            for part in parts where part.hasPrefix("fx=") {
                let spec = part.dropFirst(3).split(separator: "@")
                if let selected = screen.session.selected, let at = screen.session.state.units[selected].position {
                    screen.session.viewEye = screen.camera.eye
                    screen.session.showEffects(atCell: GridPoint(at.x + 1, at.y), killed: spec.first == "death", later: spec.count > 1 ? Double(spec[1]) ?? 0.2 : 0.2, weapon: spec.count > 2 ? Int(spec[2]) : nil)
                }
            }
            // battle:<mission>:skill@<seconds> shows the camera circling the selected soldier with "increased skill level 1".
            for part in parts where part.hasPrefix("skill") {
                let later = part.split(separator: "@").dropFirst().first.flatMap { Double($0) } ?? 0.5
                screen.session.debugSkillUp(levels: 1, later: later)
                screen.advance(now: 100 + later)
            }
            // battle:<mission>:mines=<x>,<y>,<w>,<h>[,<shield x>,<shield y>] lays the mines of a `ParaBombs` over the w x h area (and a shield).
            for part in parts where part.hasPrefix("mines=") {
                let n = part.dropFirst(6).split(separator: ",").compactMap { Int($0) }
                if n.count >= 4 { screen.session.debugMines(x: n[0], y: n[1], w: n[2], h: n[3], shield: n.count >= 6 ? GridPoint(n[4], n[5]) : nil) }
            }
            // battle:<mission>:open=<x>,<y> has the box at that cell opened (its points 0); `look=` aims the camera.
            for part in parts where part.hasPrefix("open=") {
                let nums = part.dropFirst(5).split(separator: ",").compactMap { Int($0) }
                if nums.count == 2 { screen.session.debugOpenBox(GridPoint(nums[0], nums[1])) }
            }
            // battle:<mission>:found=<n>@<seconds> shows the window of box message E<n> for the selected soldier.
            if let pose = parts.first(where: { $0.hasPrefix("doors=") }).flatMap({ Float($0.dropFirst(6)) }) { screen.session.debugDoorPose(pose) }
            if let later = parts.first(where: { $0.hasPrefix("box@") }).flatMap({ Double($0.dropFirst(4)) }) {
                screen.session.debugFoundAtBox(later: later)
                // In steps of a draw, so the camera's glides run as they do on the screen.
                var clock = 100.0
                while clock < 100 + later { clock = min(clock + 0.05, 100 + later); screen.advance(now: clock) }
            }
            for part in parts where part.hasPrefix("found=") {
                let spec = part.dropFirst(6).split(separator: "@")
                screen.session.debugFound(message: spec.first.flatMap { Int($0) } ?? 2, later: spec.count > 1 ? Double(spec[1]) ?? 0.5 : 0.5)
                screen.advance(now: 100 + (spec.count > 1 ? Double(spec[1]) ?? 0.5 : 0.5))
            }
            // battle:<mission>:info=<unit index> turns the magnifier on and opens the information window of that unit (the pointer at (330, 440)).
            if let part = parts.first(where: { $0.hasPrefix("info=") }), let index = Int(part.dropFirst(5)), screen.session.state.units.indices.contains(index) {
                screen.openInfo(for: screen.session.state.units[index], at: (330, 440))
            }
            // battle:<mission>:heal@<seconds> shows the cross circle, the message and the camera of a heal for the selected soldier.
            for part in parts where part.hasPrefix("heal") {
                let later = part.split(separator: "@").dropFirst().first.flatMap { Double($0) } ?? 0.5
                screen.session.debugHeal(amount: 1, later: later)
                screen.advance(now: 100 + later)
            }
            // battle:<mission>:poison@<seconds> shows the skulls, the message and the camera of the poison effect for the selected soldier.
            for part in parts where part.hasPrefix("poison") {
                let later = part.split(separator: "@").dropFirst().first.flatMap { Double($0) } ?? 0.5
                screen.session.debugPoison(later: later)
                screen.advance(now: 100 + later)
            }
            // battle:<mission>:moveworld@<seconds> shows the script's `MoveWorld` of `_C_132`.
            for part in parts where part.hasPrefix("moveworld") {
                let later = part.split(separator: "@").dropFirst().first.flatMap { Double($0) } ?? 0.5
                screen.session.debugMoveWorld(later: later)
                screen.advance(now: 100 + later)
            }
            // battle:<mission>:fire=<weapon id>@<seconds> shows a weapon's shot effect from the selected soldier four cells along the map's x.
            // battle:<mission>:defend=<n>: soldier n goes into defence mode (and stays selected), to see its marker.
            for part in parts where part.hasPrefix("defend=") { if let n = Int(part.dropFirst(7)) { screen.session.select(unit: n); screen.session.defend() } }
            for part in parts where part.hasPrefix("fp=") { if let n = Int(part.dropFirst(3)) { screen.session.debugFirePoints(n) } }
            for part in parts where part.hasPrefix("fire=") {
                let spec = part.dropFirst(5).split(separator: "@")
                if let id = spec.first.flatMap({ Int($0) }), let selected = screen.session.selected, let at = screen.session.state.units[selected].position {
                    screen.session.viewEye = screen.camera.eye
                    screen.session.showShot(weapon: id, from: at, to: GridPoint(at.x + 4, at.y), later: spec.count > 1 ? Double(spec[1]) ?? 0.2 : 0.2)
                }
            }
            // battle:<mission>:tracer@<seconds> fires a burst of tracers from the selected soldier four cells along the map's x.
            for part in parts where part.hasPrefix("tracer") {
                if let selected = screen.session.selected, let at = screen.session.state.units[selected].position {
                    screen.session.viewEye = screen.camera.eye
                    screen.session.showTracers(from: at, to: GridPoint(at.x + 4, at.y), later: part.split(separator: "@").dropFirst().first.flatMap { Double($0) } ?? 0.1)
                }
            }
            // battle:<mission>:view=unit|user|free picks one of the three views.
            if let v = parts.first(where: { $0.hasPrefix("view=") })?.dropFirst(5) {
                screen.advance(now: 0)   // the battle begins: the user view takes over
                switch v { case "unit": screen.viewMode = .firstPerson; case "user": screen.enterFollowView(); default: screen.enterFreeView() }
                screen.advance(now: 0)
            }
            // battle:<mission>:look=<x>,<y>[,<distance>] points the camera at a cell.
            if let look = parts.first(where: { $0.hasPrefix("look=") })?.dropFirst(5).split(separator: ",").compactMap({ Float($0) }), look.count >= 2 {
                screen.viewMode = .free
                screen.camera.target = SIMD3(look[0] * Battlefield.cellSize, 0, look[1] * Battlefield.cellSize)
                if look.count > 2 { screen.camera.distance = look[2] }
                if let h = parts.first(where: { $0.hasPrefix("height=") }).flatMap({ Float($0.dropFirst(7)) }) { screen.camera.target.y = h }   // the point's height above the zero plane
                if let d = parts.first(where: { $0.hasPrefix("dist=") }).flatMap({ Float($0.dropFirst(5)) }) { screen.camera.distance = d }
                if let p = parts.first(where: { $0.hasPrefix("pitch=") }).flatMap({ Float($0.dropFirst(6)) }) { screen.camera.pitch = p }
                if let y = parts.first(where: { $0.hasPrefix("yaw=") }).flatMap({ Float($0.dropFirst(4)) }) { screen.camera.yaw = y }
            }
            // battle:<mission>:defendat=<x>,<y>,<tx>,<ty> puts the first soldier on (x, y) facing (tx, ty) in defence; with `defendtest` the turn then ends and the log is printed.
            if let part = parts.first(where: { $0.hasPrefix("defendat=") }) {
                let n = part.dropFirst(9).split(separator: ",").compactMap { Int($0) }
                var settle = 500.0   // what the start of the battle is still playing (a platform's slide) would swallow the orders
                while screen.session.isAnimating, settle < 500 + 600 { screen.advance(now: settle); settle += 0.04 }
                screen.finishGlide()
                if n.count == 4 { screen.session.debugDefendAt(GridPoint(n[0], n[1]), facing: GridPoint(n[2], n[3])) }
            }
            // battle:<mission>:defendtest ends the turn with every soldier in defence and prints the turn's happenings and, every 0.1 s, the figures that play a clip.
            if let dt = parts.first(where: { $0.hasPrefix("defendtest") }) {
                let until = dt.split(separator: "=").dropFirst().first.flatMap { Double($0) } ?? 20
                if !parts.contains(where: { $0.hasPrefix("defendat=") }) { screen.session.debugDefendAll() }
                if let tough = parts.first(where: { $0.hasPrefix("tough=") }).flatMap({ Int($0.dropFirst(6)) }) { screen.session.debugToughAliens(tough) }
                screen.session.confirm()
                for line in screen.session.debugEventLog { print("log:", line) }
                for line in screen.session.debugHappenings.filter({ $0.contains("shot") || $0.contains("defence") || $0.contains("moved") || $0.contains("progress") }).prefix(60) { print(line) }
                var now = 1000.0
                defer { print("stale figures of dead units:", screen.session.debugStaleFigures, "dead aliens:", screen.session.state.units.filter { !$0.isAlive && !$0.isHuman && $0.hitPoints == 0 }.count) }
                for step in 0..<Int(until / 0.05) { screen.advance(now: now); now += 0.05; if step % 2 == 0 { let c = screen.session.debugClips(now: now); if !c.isEmpty { print(String(format: "%5.2f", now - 1000), "clips", c) } } }
            }
            // battle:<mission>:turns=<n> ends n turns (the soldiers in defence), playing each to its end, and shows the picture after the last.
            if let turns = parts.first(where: { $0.hasPrefix("turns=") }).flatMap({ Int($0.dropFirst(6)) }) {
                var now = 1000.0
                for _ in 0..<turns {
                    screen.session.debugDefendAll()
                    screen.session.confirm()
                    var guardSteps = 0
                    while screen.session.isAnimating, guardSteps < 2400 { screen.advance(now: now); now += 0.05; guardSteps += 1 }
                    screen.advance(now: now); now += 0.05
                    for line in screen.session.debugUnfigured { print("unfigured:", line) }
                    let state = screen.session.state
                    print("turn", state.turn, "glows", state.glows.map { "\($0.cell.x),\($0.cell.y):\($0.kind)" }.joined(separator: " "), "fires", state.fires.count, "fields", state.fields.count)
                    if !screen.session.debugUnfigured.isEmpty { print("models", screen.session.debugModelNames); screen.session.debugRefresh(); print("after refresh", screen.session.debugUnfigured) }
                }
            }
            // battle:<mission>:endturn=<seconds> ends the turn and shows the picture that long after the playback began. What the battle's start is still playing (the script's first `NextTurn`: tubes, cameras) is played to its end first, or the order would only skip it.
            if let seconds = parts.first(where: { $0.hasPrefix("endturn=") }).flatMap({ Double($0.dropFirst(8)) }) {
                var settle = 500.0
                while screen.session.isAnimating, settle < 500 + 600 { screen.advance(now: settle); settle += 0.04 }
                screen.finishGlide()
                screen.session.confirm()
                var now = 1000.0
                var step = 0
                if parts.contains("blobs") { print("after confirm: turn", screen.session.state.turn, "phase", screen.session.state.phase, "happenings", screen.session.state.happenings.map { "\($0)".prefix(40) }.prefix(8), "animating", screen.session.isAnimating) }
                while now < 1000 + seconds { screen.advance(now: now); now += 0.05; step += 1; if parts.contains("blobs"), step % 10 == 0 { print(String(format: "%5.2f", now - 1000), "blobs", screen.session.blobSummary) }; if parts.contains("poses"), step % 10 == 0 { print(String(format: "%5.2f", now - 1000), screen.session.doorPoseSummary) }; if parts.contains("figs"), step % 5 == 0 { print(String(format: "%5.2f", now - 1000), screen.session.debugAlienFigures) } }
            }
            // battle:<mission>:use=<x>,<y> stands a soldier beside that cell and uses it, which runs the script's `Use` handler (a lever, a terminal, a door).
            // battle:<mission>:animate=<seconds> then plays the animation that long (0.04 s per draw) and shows the picture there.
            if parts.contains("sounds") { screen.session.onSound = { print("sound:", $0) } }
            // battle:<mission>:go=<x>,<y> (or go=far: the farthest reachable cell) orders the selected soldier to walk there, to be played with `animate=`.
            if let part = parts.first(where: { $0.hasPrefix("go=") }) {
                let n = part.dropFirst(3).split(separator: ",").compactMap { Int($0) }
                // `kind2` is the release far from a mark (`BattleScreen.carryOutOrder`): the walk is shown from the soldier's eyes.
                let kind2 = parts.contains("kind2")
                if n.count == 2 { screen.carryOutOrder(to: GridPoint(n[0], n[1]), facing: nil, kind2: kind2) }
                else if part == "go=far", let selected = screen.session.selected, let far = screen.session.state.reachableCells(for: selected).max(by: { ($0.value, $0.key.x, $0.key.y) < ($1.value, $1.key.x, $1.key.y) }) { screen.carryOutOrder(to: far.key, facing: nil, kind2: kind2) }
            }
            // battle:<mission>:collapse=<x>,<y> puts two soldiers on the bridge centred there and runs the script's move handler (a `FootBridge` collapses); to be played with `animate=`.
            if let part = parts.first(where: { $0.hasPrefix("collapse=") }) {
                var settle = 500.0
                while screen.session.isAnimating, settle < 500 + 600 { screen.advance(now: settle); settle += 0.04 }
                screen.finishGlide()
                let n = part.dropFirst(9).split(separator: ",").compactMap { Int($0) }
                if n.count == 2 { screen.session.debugCollapse(centre: GridPoint(n[0], n[1])) }
            }
            if let part = parts.first(where: { $0.hasPrefix("moveposition=") }) {
                let n = part.dropFirst(13).split(separator: ",").compactMap { Int($0) }
                if n.count == 3 { screen.session.debugMovePosition(x: n[0], y: n[1], height: n[2]) }
            }
            if let part = parts.first(where: { $0.hasPrefix("ground=") }) {
                let n = part.dropFirst(7).split(separator: ",").compactMap { Int($0) }
                if n.count == 5 { screen.session.debugGroundUnit(hole: GridPoint(n[0], n[1]), spot: GridPoint(n[2], n[3]), type: n[4]) }
            }
            // battle:<mission>:roof=<x>,<y>,<height>,<type> runs `RoofUnit` on the cell.
            if let part = parts.first(where: { $0.hasPrefix("roof=") }) {
                let n = part.dropFirst(5).split(separator: ",").compactMap { Int($0) }
                if n.count == 4 { screen.session.debugRoofUnit(spot: GridPoint(n[0], n[1]), height: n[2], type: n[3]) }
            }
            // battle:<mission>:crush=<x>,<y> runs `CrushWall` on the cell.
            if let part = parts.first(where: { $0.hasPrefix("crush=") }) {
                let n = part.dropFirst(6).split(separator: ",").compactMap { Int($0) }
                if n.count == 2 { screen.session.debugCrushWall(GridPoint(n[0], n[1])) }
            }
            if let part = parts.first(where: { $0.hasPrefix("use=") }) {
                var settle = 500.0   // what the start of the battle is still playing would swallow the order
                while screen.session.isAnimating, settle < 500 + 600 { screen.advance(now: settle); settle += 0.04 }
                screen.finishGlide()
                let n = part.dropFirst(4).split(separator: ",").compactMap { Int($0) }
                if n.count == 2 {
                    if parts.contains("sounds") { print("cell points", screen.session.state.cellPoints[n[1] * screen.session.state.width + n[0]]) }
                    screen.session.debugUse(cell: GridPoint(n[0], n[1]))
                }
            }
            var clock = 1000.0
            // battle:<mission>:turns=<n> ends the turn n times, playing each one's animations (the computer's turn, the script's `NextTurn`) to their end before the next.
            if let turns = parts.first(where: { $0.hasPrefix("turns=") }).flatMap({ Int($0.dropFirst(6)) }) {
                for _ in 0..<turns {
                    let settled = clock
                    while screen.session.isAnimating, clock - settled < 600 { screen.advance(now: clock); clock += 0.04 }
                    screen.finishGlide()
                    screen.session.confirm()
                    if parts.contains("happenings") { print("turn", screen.session.state.turn, "happenings:", screen.session.state.happenings.map { "\($0)".prefix(60) }.joined(separator: "\n   ")) }
                    let started = clock
                    repeat { screen.advance(now: clock); clock += 0.04 } while (screen.session.isAnimating || screen.session.computerProgress != nil) && clock - started < 600
                    screen.finishGlide()
                }
            }
            // battle:<mission>:cam=<yaw>,<pitch>,<dist in cells>,<x>,<y> sets the orbit camera after the turns (they move it themselves).
            if let cam = parts.first(where: { $0.hasPrefix("cam=") }).map({ $0.dropFirst(4).split(separator: ",").compactMap { Float($0) } }), cam.count == 5 {
                screen.cancelGlides()
                screen.camera.yaw = cam[0]; screen.camera.pitch = cam[1]; screen.camera.distance = cam[2] * Battlefield.cellSize
                screen.camera.target = SIMD3(cam[3] * Battlefield.cellSize, 0, cam[4] * Battlefield.cellSize)
            }
            // battle:<mission>:log prints the whole event log after the turns and orders above.
            if parts.contains("log") { for line in screen.session.state.eventLog { print("log:", line) } }
            // battle:<mission>:campos prints the camera after the turns and orders above (before `animate=`).
            if parts.contains("campos") { print("camera eye", screen.camera.eye, "target", screen.camera.target, "yaw", screen.camera.yaw, "pitch", screen.camera.pitch, "view", screen.viewMode, "selected at", screen.session.selected.flatMap { screen.session.state.units[$0].position }.map { "\($0.x),\($0.y) = \($0.x * 3200),\($0.y * 3200)" } ?? "-") }
            if let seconds = parts.first(where: { $0.hasPrefix("animate=") }).flatMap({ Double($0.dropFirst(8)) }) {
                var now = clock
                while now < clock + seconds {
                    screen.advance(now: now); now += 0.04
                    if parts.contains("eyes") { print(String(format: "%5.2f", now - 1000), "eye", screen.camera.eye, "target", screen.camera.target, "fixed", screen.camera.fixed.map { "\($0.eye) -> \($0.target)" } ?? "-", "busy", screen.session.isAnimating) }
                    if parts.contains("blobtypes"), Int(((now - 1000) * 100).rounded()) % 20 == 4 { print(String(format: "%5.2f", now - 1000), "blob types:\n" + screen.session.debugBlobTypes) }
                    if parts.contains("figures"), Int(((now - 1000) * 100).rounded()) % 20 == 4 { print(String(format: "%5.2f", now - 1000), "alien figures", screen.session.debugAlienFigures) }
                    if parts.contains("blobs") { print(String(format: "%5.2f", now - 1000), "sprite blobs", screen.session.spriteBlobs.count, "lag", screen.session.platformLagSummary) }
                }
            }
            // battle:<mission>:ap prints the turn, the side and every soldier's action points after the other options have run.
            if parts.contains("ap") { print("turn", screen.session.state.turn, "side", screen.session.state.side, "squad", screen.session.state.squad.map { "\($0.id):\($0.actionPoints)" }, "animating", screen.session.isAnimating, "progress", String(describing: screen.session.computerProgress)) }
            // battle:<mission>:zoom=<cells> puts the camera that close to the walking soldier (or the selected one) after the animation, at the pitch `pitch2=<rad>` (default 0.3), for a look at the figure.
            if let zoom = parts.first(where: { $0.hasPrefix("zoom=") }).flatMap({ Float($0.dropFirst(5)) }) {
                let pitch = parts.first(where: { $0.hasPrefix("pitch2=") }).flatMap { Float($0.dropFirst(7)) } ?? 0.3
                if let focus = screen.session.walkFocus ?? screen.session.selected.flatMap({ id in screen.session.state.units[id].position.map { SIMD3(Float($0.x) * Battlefield.cellSize, screen.session.floorHeight(at: $0) + 1200, Float($0.y) * Battlefield.cellSize) } }) {
                    screen.camera.target = focus
                    screen.camera.distance = zoom * Battlefield.cellSize
                    screen.camera.pitch = pitch
                    if let yaw = parts.first(where: { $0.hasPrefix("yaw2=") }).flatMap({ Float($0.dropFirst(5)) }) { screen.camera.yaw += yaw }   // turns the view round the soldier (`yaw2=3.14` looks at his front)
                    screen.cancelGlides()
                }
            }
            // battle:<mission>:look=<cellx>,<celly>,<height>,<distance>,<pitch>,<yaw> puts the camera that far from a point (a look at a prop).
            if let part = parts.first(where: { $0.hasPrefix("look=") }) {
                let n = part.dropFirst(5).split(separator: ",").compactMap { Float($0) }
                if n.count == 6 {
                    screen.camera.target = SIMD3(n[0] * Battlefield.cellSize, n[2], n[1] * Battlefield.cellSize)
                    screen.camera.distance = n[3]; screen.camera.pitch = n[4]; screen.camera.yaw = n[5]
                    screen.cancelGlides()
                }
            }
            // battle:<mission>:deploy:hover puts the pointer on the last deployment cell.
            // battle:<mission>:verdict=won|lost shows the screen after the last move.
            if let v = parts.first(where: { $0.hasPrefix("verdict=") }) { screen.verdict = v.hasSuffix("won") }
            if parts.contains("overview") { screen.key("1"); screen.hover(x: 600, y: 70) }
            // battle:<mission>:sight prints, for every soldier and every unit of the computer, whether the soldier has a clear line to it, and which units are unseen or marked.
            if parts.contains("sight") {
                let st = screen.session.state
                for o in st.units.indices where st.units[o].isAlive && st.units[o].isHuman {
                    for t in st.units.indices where st.units[t].isAlive && st.units[t].owner == .computer {
                        print("soldier", o, st.units[o].name, st.units[o].position as Any, "->", t, st.units[t].name, st.units[t].position as Any, st.canSee(o, t) ? "sees" : "blind")
                    }
                }
                print("unseen", st.unseenUnits.sorted(), "marked", st.markedUnits.sorted())
            }
            // battle:<mission>:rayat=<x>,<y> prints what lies along the ray through that pixel of the 640 x 480 picture: the points where it crosses a few heights.
            if let part = parts.first(where: { $0.hasPrefix("rayat=") }) {
                let n = part.dropFirst(6).split(separator: ",").compactMap { Float($0) }
                let v = BattleView.window
                let ndc = SIMD2((n[0] - Float(v.x)) / Float(v.width) * 2 - 1, 1 - (n[1] - Float(v.y)) / Float(v.height) * 2)
                let (origin, direction) = screen.camera.ray(ndc: ndc, aspect: Float(v.width) / Float(v.height), sceneRadius: screen.session.field.radius)
                print("eye", screen.camera.eye, "ray from", origin, "direction", simd_normalize(direction))
                for height in [Float(5000), 1280, 0, -10000, -50000] {
                    if let t = Optional((height - origin.y) / direction.y), t > 0 { let p = origin + direction * t; print("at height", height, "x", Int(p.x), "z", Int(p.z), "cell", Int(p.x / 3200), Int(p.z / 3200)) }
                }
            }
            // battle:<mission>:cells=<x0>,<y0>,<x1>,<y1> prints the cells' object words (hex), terrain and action points.
            if let part = parts.first(where: { $0.hasPrefix("cells=") }) {
                let n = part.dropFirst(6).split(separator: ",").compactMap { Int($0) }
                let st = screen.session.state
                for y in n[1]...n[3] { print("y", y, (n[0]...n[2]).map { x in String(format: "%x/%d/%d", st.debugObjectWord(at: GridPoint(x, y)), Int(st.terrain[y * st.width + x]), Int(st.cellPoints[y * st.width + x])) }.joined(separator: " ")) }
            }
            // battle:<mission>:clickxy=<x>,<y> presses the left button at a screen position (after the camera options; use with `overview`).
            for part in parts where part.hasPrefix("clickxy=") {
                let n = part.dropFirst(8).split(separator: ",").compactMap { Int($0) }
                if n.count == 2 { screen.click(x: n[0], y: n[1], now: 0); screen.hover(x: n[0], y: n[1]) }
            }
            if parts.contains("hover"), let spot = screen.session.state.deploymentCells.last, let p = screen.spotPosition(spot) { screen.hover(x: p.x, y: p.y) }
            screen.finishGlide()
            screen.draw(on: canvas, now: 0)
        case "splash":
            // splash:<step>  (a step is 1/30 s: 0...91 the animation, 92...151 the fade-out)
            let parts = name.split(separator: ":").map(String.init)
            let step = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
            guard let dll = ["3DfxSpl.dll", "3DfxSpl2.dll", "3DfxSpl3.dll"].lazy.compactMap({ try? data.data(for: $0) }).first,
                  let splash = ThreeDfxSplash(dll: dll), let animation = splash.animation,
                  let bytes = SplashPlayer(animation: animation).picture(at: (Double(step) + 0.5) / Double(animation.framesPerSecond))
            else { throw UsageError(description: "no splash picture at step \(step)") }
            canvas.draw(bgra: bytes, width: SplashAnimation.width, height: SplashAnimation.height, x: 0, y: 0)
        case "seq":
            // seq:<folder>:<shot>:<frame>, e.g. seq:Seq_1:1:0
            let parts = name.split(separator: ":").map(String.init)
            let scene = try data.loadCutScene(parts.count > 1 ? parts[1] : "Seq_1")
            let shotNumber = parts.count > 2 ? Int(parts[2]) ?? 1 : 1
            // A list of frames (`seq:Seq_3:22:0,60`) draws them in order with one player, as playback does, and keeps the last picture.
            let frames = (parts.count > 3 ? parts[3] : "0").split(separator: ",").map { Float($0) ?? 0 }
            let frame = frames.last ?? 0
            let renderer = try PaletteRenderer()
            let player = SequencePlayer(scene: scene, renderer: try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat))
            if scene.shots.indices.contains(shotNumber - 1) { for earlier in frames.dropLast() { _ = player.render(shot: scene.shots[shotNumber - 1], frame: earlier, width: Canvas.width, height: Canvas.height) } }
            // A fifth part `framed` draws it in the dialogues' window (518 x 306 on `plate_7`).
            let framed = parts.count > 4 && parts[4] == "framed"
            let (width, height) = framed ? (518, 306) : (Canvas.width, Canvas.height)
            guard scene.shots.indices.contains(shotNumber - 1),
                  let bytes = player.render(shot: scene.shots[shotNumber - 1], frame: frame, width: width, height: height)
            else { throw UsageError(description: "nothing to draw in \(name)") }
            if framed, let image = assets.image("Graphics/GUI/plate_7.bmp") { canvas.draw(image) }
            canvas.draw(bgra: bytes, width: width, height: height, x: framed ? 65 : 0, y: framed ? 57 : 0)
        case "viewseq":
            // viewseq:<folder>:<seconds> draws what the viewer's cut-scene section shows that many seconds into the folder (the sequence's earlier parts' lens carried), and prints the text the viewer puts on the picture.
            let parts = name.split(separator: ":").map(String.init)
            let renderer = try PaletteRenderer()
            let browser = SequenceBrowser(data: data, renderer: try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat))
            guard let at = browser.names.firstIndex(of: parts.count > 1 ? parts[1] : "Seq_1") else { throw UsageError(description: "no such cut-scene; there are \(browser.names.joined(separator: ", "))") }
            browser.load(at)
            browser.seek(by: parts.count > 2 ? Double(parts[2]) ?? 0 : 0)
            print(browser.info)
            canvas.draw(bgra: browser.frameBytes, width: Canvas.width, height: Canvas.height, x: 0, y: 0)
        default: throw UsageError(description: "unknown screen \(name): title, menu, briefing:<mission>[:short|tips], battle:<mission>")
        }
        try Snapshot.writePNG(bgra: canvas.pixels, width: Canvas.width, height: Canvas.height, to: URL(fileURLWithPath: output))
        print("\(name) -> \(output)")
    }
}

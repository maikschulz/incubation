import Foundation
import simd
import Testing
@testable import IncubationKit

private func le32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * $0)) & 0xFF) } }
private func le16(_ value: Int) -> [UInt8] { [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)] }

/// A polygon record in the original layout (length 18 + 6n).
private func polygonRecord(indices: [Int], color: Int = 0x7BEF, plane: Int = -1, distance: Int = -48, material: Int = 30) -> [UInt8] {
    let n = indices.count
    var bytes = le16(16) + le16(plane) + le32(distance) + le16(18 + 6 * n) + le16(color) + le16(n)
    for index in indices { bytes += le16(index) }
    for i in 0..<n { bytes += le16(100 * i) + le16(200 * i + 1) }
    bytes += le32(material)
    return bytes
}

/// A whole object: header, vertices, planes, polygons and the 38-byte BSP tail.
private func makeObject(vertices: [SIMD3<Int>], polygons: [[UInt8]], polygonCount: Int? = nil, junkBeforePolygons: [UInt8] = []) -> [UInt8] {
    let low = vertices.reduce(vertices[0]) { SIMD3(min($0.x, $1.x), min($0.y, $1.y), min($0.z, $1.z)) }
    let high = vertices.reduce(vertices[0]) { SIMD3(max($0.x, $1.x), max($0.y, $1.y), max($0.z, $1.z)) }
    var bytes = le32(500) + le32(low.x) + le32(high.x) + le32(low.y) + le32(high.y) + le32(low.z) + le32(high.z)
    bytes += [UInt8](repeating: 0, count: 0x52 - bytes.count)
    bytes += le16(vertices.count)
    for v in vertices { bytes += le32(v.x) + le32(v.y) + le32(v.z) }
    bytes += le16(1) + le16(0) + le16(0) + le16(0x3FFF)      // one plane, normal (0, 0, 1)
    bytes += le16(polygonCount ?? polygons.count)
    bytes += junkBeforePolygons
    for polygon in polygons { bytes += polygon }
    bytes += [UInt8](repeating: 0xAB, count: 38)
    return bytes
}

private func makeLibrary(_ objects: [(name: String, bytes: [UInt8])]) -> (directory: Data, payload: Data) {
    var directory: [UInt8] = []
    var payload: [UInt8] = []
    for object in objects {
        directory += le32(object.name.utf8.count) + Array(object.name.utf8) + [0] + le32(payload.count)
        payload += object.bytes
    }
    return (Data(directory), Data(payload))
}

private let square: [SIMD3<Int>] = [SIMD3(-160, 112, -48), SIMD3(160, -48, 32), SIMD3(-160, -48, 32), SIMD3(160, 112, 32)]

@Suite struct ObjectLibraryTests {
    @Test func readsVerticesBoundsAndPolygonFields() throws {
        let object = makeObject(vertices: square, polygons: [polygonRecord(indices: [0, 2, 1, 3], color: 0x3186, plane: -2, distance: 77, material: 12)])
        let (directory, payload) = makeLibrary([("QUAD.3DI", object)])
        let prototype = try ObjectLibrary(directory: directory, payload: payload).prototype(named: "QUAD.3DI")

        #expect(prototype.radius == 500)
        #expect(prototype.boundsMin == SIMD3(-160, -48, -48) && prototype.boundsMax == SIMD3(160, 112, 32))
        #expect(prototype.vertices.count == 4)
        #expect(prototype.vertices[1] == SIMD3(160, -48, 32))

        let polygon = try #require(prototype.polygons.first)
        #expect(polygon.vertexIndices == [0, 2, 1, 3])
        #expect(polygon.planeID == -2 && polygon.planeDistance == 77 && polygon.kind == 16)
        #expect(polygon.color == 0x3186 && polygon.material == 12)
        #expect(polygon.textureCoordinates.count == 4)
        #expect(polygon.textureCoordinates[2] == TextureCoordinate(u: 200, v: 401))
    }

    @Test func findsPolygonsEvenWhenTreeNodesSitBetweenThem() throws {
        // Terrain chunks interleave BSP nodes with polygon lists; the scan must step over them.
        let junk: [UInt8] = [0xFF, 0xFF, 0x02, 0x00] + le32(1232) + le16(400) + [0xFF, 0xFF, 0xFF, 0xFF] + le16(220)
        let object = makeObject(
            vertices: square,
            polygons: [polygonRecord(indices: [0, 1, 2]), junk + polygonRecord(indices: [0, 2, 3])].flatMap { [$0] },
            polygonCount: 0)
        let (directory, payload) = makeLibrary([("TREE.3DI", object)])
        let prototype = try ObjectLibrary(directory: directory, payload: payload).prototype(named: "TREE.3DI")

        #expect(prototype.polygons.map(\.vertexIndices) == [[0, 1, 2], [0, 2, 3]])
    }

    @Test func ignoresRecordsWhoseLengthOrIndicesDoNotAddUp() throws {
        var wrongLength = polygonRecord(indices: [0, 1, 2])
        wrongLength[8] = 99
        let outOfRange = polygonRecord(indices: [0, 1, 9])
        let object = makeObject(vertices: square, polygons: [wrongLength, outOfRange, polygonRecord(indices: [1, 2, 3])])
        let (directory, payload) = makeLibrary([("MIXED.3DI", object)])

        #expect(try ObjectLibrary(directory: directory, payload: payload).prototype(named: "MIXED.3DI").polygons.map(\.vertexIndices) == [[1, 2, 3]])
    }

    @Test func separatesObjectsAtTheirDirectoryOffsets() throws {
        let first = makeObject(vertices: square, polygons: [polygonRecord(indices: [0, 1, 2])])
        let second = makeObject(vertices: square, polygons: [polygonRecord(indices: [1, 2, 3]), polygonRecord(indices: [0, 1, 3])])
        let (directory, payload) = makeLibrary([("A.3DI", first), ("B.3DI", second)])
        let library = try ObjectLibrary(directory: directory, payload: payload)

        #expect(library.names == ["A.3DI", "B.3DI"])
        #expect(library.contains("B.3DI") && !library.contains("C.3DI"))
        #expect(try library.prototype(named: "A.3DI").polygons.count == 1)
        #expect(try library.prototype(named: "B.3DI").polygons.count == 2)
        #expect(throws: ObjectLibraryError.notFound("C.3DI")) { try library.prototype(named: "C.3DI") }
    }

    @Test func rejectsVerticesOutsideTheBoundingBoxAsAnotherLayout() throws {
        var object = makeObject(vertices: square, polygons: [polygonRecord(indices: [0, 1, 2])])
        object[0x54] = 0x7F; object[0x55] = 0x7F  // push the first vertex far outside the bounds
        let (directory, payload) = makeLibrary([("BILLBOARD.3DI", object)])
        #expect(throws: ObjectLibraryError.unsupportedLayout("BILLBOARD.3DI")) {
            try ObjectLibrary(directory: directory, payload: payload).prototype(named: "BILLBOARD.3DI")
        }
    }

    @Test func rejectsABrokenDirectory() {
        #expect(throws: ObjectLibraryError.self) { try ObjectLibrary(directory: Data([9, 0, 0]), payload: Data(count: 10)) }
        // Offsets must increase.
        let object = makeObject(vertices: square, polygons: [])
        var directory = Data()
        for (name, offset) in [("A", 5), ("B", 2)] { directory += Data(le32(1) + Array(name.utf8) + [0] + le32(offset)) }
        #expect(throws: ObjectLibraryError.self) { try ObjectLibrary(directory: directory, payload: Data(object)) }
    }
}

@Suite struct Scene3DWTests {
    private let text = """
        3DW
        [COORD_SYSTEM] X_RIGHT_Z_INFRONT_Y_DOWN

        [GRP] OBJECTE_V:\\ANB\\MARKO\\WORLDD\\OBJECTS\\LEVEL04C.3DW
         LEVEL04C.000
         LEVEL04C.001
        ENDGRP

        [CLO] LEVEL04C.000
        PROTOTYP LEVEL04C.000
        ROTATION 0 0 0
        POSITION 8633 -1967 4833
        TYP OBJECT
        EDITORDETAIL 0
        ENDCLO

        [CLO] LEVEL04C.001
        PROTOTYP LEVEL04C.001
        ROTATION 0 90 0
        POSITION -4648 609 6556
        TYP OBJECT
        EDITORDETAIL 0
        ENDCLO
        [END3DW]
        """

    @Test func readsInstancesWithPositionsAndRotations() throws {
        let scene = try Scene3DW(text: text)
        #expect(scene.coordinateSystem == "X_RIGHT_Z_INFRONT_Y_DOWN")
        #expect(scene.instances.count == 2)
        #expect(scene.instances[0] == Scene3DW.Instance(name: "LEVEL04C.000", prototype: "LEVEL04C.000", rotation: SIMD3(0, 0, 0), position: SIMD3(8633, -1967, 4833)))
        #expect(scene.instances[1].position == SIMD3(-4648, 609, 6556))
        #expect(scene.instances[1].rotation == SIMD3(0, 90, 0))
    }

    @Test func positionsAreSixteenTimesCoarserThanVertices() throws {
        let instance = try #require(try Scene3DW(text: text).instances.first)
        #expect(Scene3DW.positionScale == 16)
        #expect(instance.vertexSpaceOffset == SIMD3(8633 * 16, -1967 * 16, 4833 * 16))
    }

    @Test func rejectsFilesThatAreNotScenes() {
        #expect(throws: SceneError.notAScene) { try Scene3DW(text: "[LCL]\nSetX (1);") }
    }

    @Test func rejectsAnInstanceWithoutAPrototype() {
        #expect(throws: SceneError.self) { try Scene3DW(text: "3DW\n[CLO] A\nPOSITION 1 2 3\nENDCLO") }
    }

    @Test func groupMembersAreNotInstances() throws {
        // The names listed inside [GRP] ... ENDGRP are members, not placements.
        #expect(try Scene3DW(text: "3DW\n[GRP] x\n NAME.000\nENDGRP\n[END3DW]").instances.isEmpty)
    }
}

@Suite struct RenderMeshTests {
    private func prototype(vertices: [SIMD3<Int32>], polygon: [Int], color: UInt16 = 0xFFFF) -> Prototype {
        Prototype(name: "T", radius: 1, boundsMin: .zero, boundsMax: .zero, vertices: vertices,
                  polygons: [Polygon(planeID: 1, planeDistance: 0, kind: 16, color: color, material: 0, vertexIndices: polygon,
                                     textureCoordinates: polygon.map { _ in TextureCoordinate(u: 0, v: 0) })])
    }

    @Test func fansAQuadIntoTwoTriangles() {
        var mesh = RenderMesh()
        mesh.append(prototype(vertices: [SIMD3(0, 0, 0), SIMD3(10, 0, 0), SIMD3(10, 0, 10), SIMD3(0, 0, 10)], polygon: [0, 1, 2, 3]))

        #expect(mesh.vertices.count == 4)
        #expect(mesh.indices == [0, 1, 2, 0, 2, 3])
    }

    @Test func flipsTheSceneYAxisSoUpIsUp() {
        var mesh = RenderMesh()
        mesh.append(prototype(vertices: [SIMD3(0, -100, 0), SIMD3(10, -100, 0), SIMD3(0, -100, 10)], polygon: [0, 1, 2]))
        #expect(mesh.vertices[0].position.y == 100, "scene y is down, so y = -100 is 100 up")
    }

    @Test func appliesTheInstancePosition() {
        var mesh = RenderMesh()
        mesh.append(prototype(vertices: [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 0, 1)], polygon: [0, 1, 2]), at: SIMD3(1000, 20, -300))
        #expect(mesh.vertices[0].position == SIMD3(1000, -20, -300))
        #expect(mesh.boundsMin.x == 1000 && mesh.boundsMax.x == 1001)
    }

    @Test func normalsAreUnitLengthAndFollowThePlane() {
        var mesh = RenderMesh()
        mesh.append(prototype(vertices: [SIMD3(0, 0, 0), SIMD3(10, 0, 0), SIMD3(0, 0, 10)], polygon: [0, 1, 2]))
        let normal = mesh.vertices[0].normal
        #expect(abs(simd_length(normal) - 1) < 1e-5)
        #expect(abs(normal.y) > 0.99, "a polygon lying flat has a vertical normal")
    }

    @Test func drawsTexturedPolygonsInAPlaceholderGrey() {
        var mesh = RenderMesh()
        mesh.append(prototype(vertices: [SIMD3(0, 0, 0), SIMD3(10, 0, 0), SIMD3(0, 0, 10)], polygon: [0, 1, 2], color: 0))
        #expect(mesh.vertices.allSatisfy { $0.color == RenderMesh.texturedPlaceholder })
        #expect(RenderMesh.texturedPlaceholder != SIMD3<Float>(repeating: 0), "never black")
    }

    @Test func convertsRGB565ToUnitColours() {
        #expect(RenderMesh.color(fromRGB565: 0xFFFF) == SIMD3(1, 1, 1))
        #expect(RenderMesh.color(fromRGB565: 0x0000) == SIMD3(0, 0, 0))
        #expect(RenderMesh.color(fromRGB565: 0xF800) == SIMD3(1, 0, 0))
        let grey = RenderMesh.color(fromRGB565: 0x7BEF)
        #expect(abs(grey.x - grey.z) < 1e-6 && abs(grey.y - grey.x) < 0.05, "0x7BEF is a mid grey")
    }
}

/// Runs against the real install when it is present.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalObjectTests {
    private let worlds = ["A", "B", "C", "D", "E", "F", "G", "H", "I"].map { "\($0)00" }

    @Test func everyWorldLibraryParsesAndMostObjectsAreMeshes() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var total = 0, parsed = 0, withPolygons = 0
        for world in worlds {
            let library = try data.loadObjectLibrary(worldSet: world)
            #expect(library.names.count > 2000, "\(world)")
            for name in library.names {
                total += 1
                guard let prototype = try? library.prototype(named: name) else { continue }
                parsed += 1
                if !prototype.polygons.isEmpty { withPolygons += 1 }
                for polygon in prototype.polygons { #expect(polygon.vertexIndices.allSatisfy { $0 < prototype.vertices.count }) }
            }
        }
        // Measured: 19,449 objects; billboards and effects use another layout (about 1%) and a further
        // few percent have no textured polygons.
        #expect(total == 19_449)
        #expect(Double(parsed) / Double(total) > 0.98, "\(parsed) of \(total)")
        #expect(Double(withPolygons) / Double(total) > 0.9, "\(withPolygons) of \(total)")
    }

    @Test func everyScenePlacesObjectsItsWorldCanSupply() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let allWorlds = try worlds.map { try data.loadObjectLibrary(worldSet: $0) }
        let paths = try data.scenePaths()
        var instances = 0
        #expect(paths.count == 42)
        for path in paths {
            let scene = try data.loadScene(path)
            #expect(scene.coordinateSystem == "X_RIGHT_Z_INFRONT_Y_DOWN", "\(path)")
            for instance in scene.instances {
                instances += 1
                #expect(allWorlds.contains { $0.contains(instance.prototype) }, "\(path): \(instance.prototype)")
            }
        }
        #expect(instances == 1125)
    }

    @Test func everyMapNamesASceneWhoseObjectsLiveInItsWorld() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var libraries: [String: ObjectLibrary] = [:]
        for path in try data.missionPaths() {
            let map = try data.loadLevelMap(path)
            guard (try? data.url(for: map.scenePath)) != nil else { continue }  // _I_001's world is not shipped
            let library = try libraries[map.worldSet] ?? data.loadObjectLibrary(worldSet: map.worldSet)
            libraries[map.worldSet] = library
            for instance in try data.loadScene(map.scenePath).instances {
                #expect(library.contains(instance.prototype), "\(map.id): \(instance.prototype) is not in World_\(map.worldSet)")
            }
        }
    }
}

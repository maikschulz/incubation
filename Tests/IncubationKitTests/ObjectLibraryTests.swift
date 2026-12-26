import Foundation
import simd
import Testing
@testable import IncubationKit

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

    @Test func findsTheVerticesBehindALongerChunkTable() throws {
        // Doors, hatches and bridges have a chunk record per moving part; the table ends in 0xFFFF and the vertex count.
        let standard = makeObject(vertices: square, polygons: [polygonRecord(indices: [0, 1, 2])])
        let longTable = Array(standard[0..<0x50]) + [UInt8](repeating: 0x11, count: 20) + [0xFF, 0xFF] + Array(standard[0x52...])
        let (directory, payload) = makeLibrary([("DOOR.3DI", longTable)])
        let prototype = try ObjectLibrary(directory: directory, payload: payload).prototype(named: "DOOR.3DI")

        #expect(prototype.vertices == square.map { SIMD3(Int32($0.x), Int32($0.y), Int32($0.z)) })
        #expect(prototype.polygons.map(\.vertexIndices) == [[0, 1, 2]])
    }

    @Test func aModelWithoutACollisionOffsetLetsTheRayThrough() throws {
        // `_E3D_check_collision` answers no hit when the word at 0x2a is 0.
        let bare = makeObject(vertices: square, polygons: [polygonRecord(indices: [0, 1, 2])])
        var door = bare, crate = bare
        for i in 0x2a..<0x2e { door[i] = 0; crate[i] = 0 }
        crate[0x2a] = 0x74
        let (directory, payload) = makeLibrary([("DOOR.3DI", door), ("CRATE.3DI", crate)])
        let library = try ObjectLibrary(directory: directory, payload: payload)
        #expect(try library.prototype(named: "DOOR.3DI").blocksSight == false)
        #expect(try library.prototype(named: "CRATE.3DI").blocksSight)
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

    @Test func theRaySceneLeavesOutModelsTheRayPassesThrough() {
        let wall = prototype(vertices: [SIMD3(-100, 0, -100), SIMD3(100, 0, -100), SIMD3(0, 0, 100)], polygon: [0, 1, 2])
        var passed = wall
        passed.blocksSight = false
        var mesh = RenderMesh()
        mesh.append(passed)
        var rest = RenderMesh()
        rest.append(passed)
        rest.append(wall, at: SIMD3(0, 0, 500))
        mesh.append(rest)
        #expect(mesh.unseen == [0..<3, 3..<6])
        let scene = RayScene(mesh)
        #expect(scene.isClear(from: SIMD3(0, 0, -50), to: SIMD3(0, 0, 50), forward: true), "through the two that are passed")
        #expect(!scene.isClear(from: SIMD3(0, 0, 450), to: SIMD3(0, 0, 550), forward: true))
    }

    @Test func objectSpaceIsXRightYForwardZUp() {
        var mesh = RenderMesh()
        // Object vertex (x, y, z) = (5, 20, 100): 5 right, 20 forward, 100 up.
        mesh.append(prototype(vertices: [SIMD3(5, 20, 100), SIMD3(15, 20, 100), SIMD3(5, 30, 100)], polygon: [0, 1, 2]))
        #expect(mesh.vertices[0].position == SIMD3(5, 100, 20))
    }

    @Test func sceneOffsetsPointDown() {
        var mesh = RenderMesh()
        mesh.append(prototype(vertices: [SIMD3(0, 0, 0), SIMD3(10, 0, 0), SIMD3(0, 10, 0)], polygon: [0, 1, 2]), at: SIMD3(0, -500, 0))
        #expect(mesh.vertices[0].position.y == 500, "scene y is down, so -500 is 500 up")
    }

    @Test func appliesTheInstancePosition() {
        var mesh = RenderMesh()
        mesh.append(prototype(vertices: [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 0, 1)], polygon: [0, 1, 2]), at: SIMD3(1000, 20, -300))
        #expect(mesh.vertices[0].position == SIMD3(1000, -20, -300))
        #expect(mesh.boundsMin.x == 1000 && mesh.boundsMax.x == 1001)
    }

    @Test func normalsAreUnitLengthAndFollowThePlane() {
        var mesh = RenderMesh()
        mesh.append(prototype(vertices: [SIMD3(0, 0, 0), SIMD3(10, 0, 0), SIMD3(0, 10, 0)], polygon: [0, 1, 2]))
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

    @Test func carriesTheTextureIndexAndScalesCoordinatesToUnits() {
        let polygon = Polygon(planeID: 1, planeDistance: 0, kind: 16, color: 0x7BEF, material: 17, vertexIndices: [0, 1, 2],
                              textureCoordinates: [TextureCoordinate(u: 0, v: 0), TextureCoordinate(u: 16384, v: 32768), TextureCoordinate(u: 32766, v: 8192)])
        var mesh = RenderMesh()
        mesh.append(Prototype(name: "T", radius: 1, boundsMin: .zero, boundsMax: .zero,
                              vertices: [SIMD3(0, 0, 0), SIMD3(10, 0, 0), SIMD3(0, 0, 10)], polygons: [polygon]))
        #expect(mesh.vertices.map(\.texture) == [17, 17, 17], "tinted polygons are textured too")
        #expect(mesh.vertices.map(\.uv) == [SIMD2(0, 0), SIMD2(0.5, 1), SIMD2(32766 / 32768, 0.25)])
    }

    @Test func vertexLayoutMatchesTheShader() {
        #expect(MemoryLayout<MeshVertex>.stride == 64)
        #expect(MemoryLayout<MeshVertex>.offset(of: \.uv) == 48)
        #expect(MemoryLayout<MeshVertex>.offset(of: \.texture) == 56)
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

    @Test func doorsHatchesAndBridgesAreMeshes() throws {
        let data = try GameData(root: GameData.defaultRoot)
        // The vertices of these objects come in blocks (the door's frame, then the leaf's parts); the polygons span all of them.
        for (world, name, polygons, vertices) in [("A00", "L100EA00.3DI", 16, 28), ("D00", "L004ED00.3DI", 11, 16), ("D00", "L026ED00.3DI", 30, 56)] {
            let prototype = try data.loadObjectLibrary(worldSet: world).prototype(named: name)
            #expect(prototype.polygons.count == polygons && prototype.vertices.count == vertices, "\(name): \(prototype.polygons.count) polygons, \(prototype.vertices.count) vertices")
        }
    }

    /// `L109EX00`, the wall lever: its handle is the one moving part (`0x416ad0` turns the word +0x26 by 80 a draw for 10 draws), not a retracted door leaf.
    @Test func theWallLeverHasAHandleThatTurnsAboutItsHinge() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let lever = try data.loadObjectLibrary(worldSet: "E00").prototype(named: "L109EX00.3DI")
        #expect(lever.isLever && lever.closedVertices == nil && lever.leaves.isEmpty)
        let part = try #require(lever.part)
        #expect(part.firstVertex == 16 && part.offset == SIMD3<Int32>(0, -400, 2400))
        let up = lever.leverPose(0), down = lever.leverPose(1)
        #expect(Array(up.vertices[..<16]) == Array(lever.vertices[..<16]) && Array(down.vertices[..<16]) == Array(lever.vertices[..<16]), "the console stands still")
        #expect(up.vertices[16...] != down.vertices[16...], "the handle moves")
        #expect(lever.blended(0.5).vertices != up.vertices && lever.blended(0.5).vertices != down.vertices)
    }

    @Test func doorsHaveAClosedPoseWhoseLeavesFillTheBoundingBox() throws {
        let data = try GameData(root: GameData.defaultRoot)
        for (world, name) in [("A00", "L100EA00.3DI"), ("A00", "L100EX00.3DI"), ("D00", "L108EX00.3DI")] {
            let prototype = try data.loadObjectLibrary(worldSet: world).prototype(named: name)
            let closed = try #require(prototype.closedVertices, "\(name)")
            #expect(closed.map(\.z).max()! <= prototype.boundsMax.z + 1, "\(name): the raised leaves end at the top of the box")
            #expect(closed.map(\.z).min()! >= prototype.boundsMin.z - 1, "\(name): nothing hangs below the floor when closed")
            if prototype.leaves.isEmpty {
                #expect(prototype.vertices.map(\.z).min()! < prototype.boundsMin.z - 200, "\(name): the stored pose has the leaves retracted")
            } else {
                // The leaves swing about hinges at the outer edges (`0x410a20`: the two parts' angles change by +-100 a draw for 10 draws): open, the leaves stand across the doorway, nothing sinks into the floor.
                #expect(prototype.leaves.count == 2, "\(name)")
                #expect(prototype.vertices.map(\.z).min()! >= prototype.boundsMin.z - 1, "\(name): the open leaves still hang at their height")
                #expect(prototype.vertices.map(\.y).map(abs).max()! > 1000, "\(name): the open leaves swing out of the doorway's plane")
                let half = prototype.blended(0.5)
                #expect(half.vertices != prototype.vertices && half.vertices != closed, "\(name): half open is between")
            }
        }
        let wall = try data.loadObjectLibrary(worldSet: "A00").prototype(named: "L040EA00.3DI")
        #expect(wall.closedVertices == nil)
    }

    /// Which way the leaves swing: the engine's matrix builder (`Eng3d.dll` `0x411bf6`) negates the three angle words before it looks up the sines, so a part's word -A turns it by +A about the vertical (as a prop's own yaw and the crate's lid).
    /// The door sequence (`0x410a20`) opening (the odd code's branch, `ebx` = -100) subtracts 100 a draw from the first part's word (`+0x2a`) and adds it to the second's (`+0x30`): the leaves, hinged at opposite edges, turn in opposite senses and so both go out to the same side: -y when the first part is hinged at +x (`L100EX00`).
    @Test func doorLeavesSwingToOneSide() throws {
        let data = try GameData(root: GameData.defaultRoot)
        for (world, name) in [("A00", "L100EX00.3DI"), ("D00", "L108EX00.3DI")] {
            let prototype = try data.loadObjectLibrary(worldSet: world).prototype(named: name)
            let closed = try #require(prototype.closedVertices, "\(name)")
            #expect(prototype.leaves[0].hinge.x > 0, "\(name)")
            for leaf in prototype.leaves {
                let farthest = leaf.range.max { abs(closed[$0].x - leaf.hinge.x) < abs(closed[$1].x - leaf.hinge.x) }!
                #expect(abs(closed[farthest].x - leaf.hinge.x) > 1000, "\(name): shut, the leaf reaches across the doorway")
                #expect(leaf.hinge.y - prototype.vertices[farthest].y > 1000, "\(name): open, the leaf's free edge is out on the -y side")
            }
        }
        // `L106EX00`'s leaves lie along y, the first hinged at -x: turned the same way its free edge (at -y) goes to +x, the second's to -x.
        let side = try data.loadObjectLibrary(worldSet: "A00").prototype(named: "L106EX00.3DI")
        let shut = try #require(side.closedVertices)
        let (first, second) = (side.leaves[0], side.leaves[1])
        #expect(first.hinge.x < 0 && second.hinge.x > 0)
        #expect(side.vertices[first.range.lowerBound + 4].x > shut[first.range.lowerBound + 4].x + 1000)
        #expect(side.vertices[second.range.lowerBound + 4].x < shut[second.range.lowerBound + 4].x - 1000)
    }

    /// `OpenTube` (`0x410f10`): the lid (the part, stored relative to its hinge) turns about x by 51 x 19 words; shut it lies at the hinge's offset, open it stands up.
    @Test func aTubeLidTurnsAboutItsHinge() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let tube = try data.loadObjectLibrary(worldSet: "E00").prototype(named: "L081EE00.3DI")
        let part = try #require(tube.part)
        let shut = tube.lidPose(0), open = tube.lidPose(1)
        let lid = part.firstVertex..<tube.vertices.count
        #expect(lid.allSatisfy { shut.vertices[$0].x == tube.vertices[$0].x + part.offset.x })
        let rise = { (p: Prototype) in lid.map { p.vertices[$0].z }.max()! }
        #expect(rise(open) != rise(shut) && open.vertices[0] == tube.vertices[0], "only the lid moves")
        #expect(tube.blended(0.5).vertices != shut.vertices && tube.blended(0.5).vertices != open.vertices)
    }

    /// Pins the object axes: with y forward and z up, the first mission's level hall (`Level01e`) is a
    /// closed box whose floor, roof and walls span the 20 x 20 cell grid (cell 0 centred on the origin)
    /// exactly; read the other way round it is a jumble of slabs.
    @Test func levelSceneIsABoxOverTheTwentyCellGrid() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let library = try data.loadObjectLibrary(worldSet: "A00")
        var mesh = RenderMesh()
        for instance in try data.loadScene("WorldSet/World_A00/Worlds/LEVEL01E.3DW").instances {
            mesh.append(try library.prototype(named: instance.prototype), at: instance.vertexSpaceOffset)
        }
        #expect(abs(mesh.boundsMin.x - -1600) <= 1 && abs(mesh.boundsMax.x - 62400) <= 1)
        #expect(abs(mesh.boundsMin.z - -1600) <= 1 && abs(mesh.boundsMax.z - 62400) <= 1)
        #expect(abs(mesh.boundsMin.y) <= 1, "the floor is height 0")
        #expect(abs(mesh.boundsMax.y - 32000) <= 1, "the roof is 40 m up")
    }

    @Test func everyPolygonNamesAPictureOfItsWorld() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var polygons = 0
        for world in worlds {
            let pictures = try data.loadTextureLibrary(worldSet: world).entries.count
            let library = try data.loadObjectLibrary(worldSet: world)
            for name in library.names {
                guard let prototype = try? library.prototype(named: name) else { continue }
                for polygon in prototype.polygons {
                    polygons += 1
                    // A flat polygon (a colour word, no picture) has material -1; every other one names a picture of its world.
                    #expect((polygon.material == -1 && polygon.color != 0) || (polygon.material >= 0 && Int(polygon.material) < pictures), "\(world) \(name): material \(polygon.material) of \(pictures)")
                    #expect(polygon.textureCoordinates.allSatisfy { $0.u < 32768 && $0.v < 32768 }, "\(world) \(name)")
                }
            }
        }
        #expect(polygons > 100_000)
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

@Suite struct GrowthMeshTests {
    @Test func aGrownPieceOfLandIsASlabOnItsCell() throws {
        guard FileManager.default.fileExists(atPath: GameData.defaultRoot.path) else { return }
        let objects = try GameData(root: GameData.defaultRoot).loadObjectLibrary(worldSet: "H00")
        let mesh = Battlefield.growthMesh([GameState.Growth(cell: GridPoint(2, 3), model: "L022EH00.3DI")], objects: objects)
        #expect(!mesh.vertices.isEmpty)
        let xs = mesh.vertices.map(\.position.x)
        #expect((xs.min() ?? 0) >= 2 * 3200 - 1600 - 1 && (xs.max() ?? 0) <= 2 * 3200 + 1600 + 1, "the slab fills exactly the cell, whose centre is at 3,200 a cell (as the figures and the floor have it)")
    }
}

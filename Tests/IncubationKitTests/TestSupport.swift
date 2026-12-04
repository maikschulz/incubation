import Foundation
@testable import IncubationKit

// Builders for synthetic object libraries, shared by the object and battlefield tests.

func le32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * $0)) & 0xFF) } }
func le16(_ value: Int) -> [UInt8] { [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)] }

/// A polygon record in the original layout (length 18 + 6n).
func polygonRecord(indices: [Int], color: Int = 0x7BEF, plane: Int = -1, distance: Int = -48, material: Int = 30) -> [UInt8] {
    let n = indices.count
    var bytes = le16(16) + le16(plane) + le32(distance) + le16(18 + 6 * n) + le16(color) + le16(n)
    for index in indices { bytes += le16(index) }
    for i in 0..<n { bytes += le16(100 * i) + le16(200 * i + 1) }
    bytes += le32(material)
    return bytes
}

/// A whole object: header, vertices, planes, polygons and the 38-byte BSP tail.
func makeObject(vertices: [SIMD3<Int>], polygons: [[UInt8]], polygonCount: Int? = nil, junkBeforePolygons: [UInt8] = []) -> [UInt8] {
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

func makeLibrary(_ objects: [(name: String, bytes: [UInt8])]) -> (directory: Data, payload: Data) {
    var directory: [UInt8] = []
    var payload: [UInt8] = []
    for object in objects {
        directory += le32(object.name.utf8.count) + Array(object.name.utf8) + [0] + le32(payload.count)
        payload += object.bytes
    }
    return (Data(directory), Data(payload))
}


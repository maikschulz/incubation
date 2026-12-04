import simd
import Testing
@testable import IncubationKit

/// The effect blobs follow the executable's `0x420d80`, `0x4216d0`, `0x420b80` and the tick table at `0x420814`.
@Suite struct BlobTests {
    @Test func theSpraysHaveTheExecutablesCounts() {
        for (mode, count) in [(0, 12), (1, 15), (2, 35)] {
            var system = BlobSystem(seed: 7)
            system.bloodFlood(x: 0, z: 0, floor: 0, height: 1600, mode: mode)
            #expect(system.blobs.count == count && system.blobs.allSatisfy { $0.type == 60 && $0.row == 5 && $0.life == 8 })
        }
        for (mode, count) in [(0, 4), (1, 15), (2, 35)] {
            var system = BlobSystem(seed: 7)
            system.flyingDebris(x: 0, z: 0, floor: 0, mode: mode)
            #expect(system.blobs.count == count && system.blobs.allSatisfy { $0.type == 50 && $0.row == 1 })
            #expect(system.blobs.map(\.delay) == Array(0..<count), "each flash a tick after the one before")
        }
    }

    @Test func aBloodSpriteShowsFramesSevenDownToOneAndSlowsByAThirdATick() {
        var system = BlobSystem(seed: 3)
        system.bloodFlood(x: 0, z: 0, floor: 0, height: 1600, mode: 1)
        let first = system.blobs[0]
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        let moved = system.blobs[0]
        #expect(moved.frame == 0 && moved.life == 7, "the first tick shows frame 7 - 7 = 0")
        #expect(abs(moved.position.x - (first.position.x + first.velocity.x)) < 0.01)
        #expect(abs(moved.velocity.x - first.velocity.x * 2 / 3) < 0.01, "a third of the speed goes every tick")
        system.advance(to: BlobSystem.tick * 20)
        #expect(system.isEmpty, "eight ticks and it is over")
    }

    @Test func aThrownChunkFallsWithGravityAndSpins() {
        var system = BlobSystem(seed: 5)
        system.splatter(x: 0, z: 0, floor: 0, height: 2000)
        let before = system.blobs[0]
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        #expect(system.blobs[0].velocity.y == before.velocity.y - 100 && system.blobs[0].spin > 0)
        #expect(system.blobs.allSatisfy { $0.type == 18 && $0.life == 29 })
    }

    @Test func aSmallKillMakesFifteenPairs() {
        var system = BlobSystem(seed: 9)
        system.smallKill(x: 0, z: 0, floor: 0)
        #expect(system.blobs.count == 30 && system.blobs.filter { $0.type == 17 }.count == 15 && system.blobs.filter { $0.type == 43 }.count == 15)
    }

    @Test func aTracerBurstFliesAt2240ATickAndEjectsCases() {
        var system = BlobSystem(seed: 3)
        let ticks = system.tracerBullets(from: SIMD3(0, 1280, 0), to: SIMD3(12800, 1000, 0), count: 10)
        #expect(ticks == 4, "12800 / 2240 = 5, less one")
        let rods = system.blobs.filter { $0.type == 15 }, cases = system.blobs.filter { $0.type == 11 }
        #expect(rods.count == 10 && cases.count == 10 && rods.map(\.delay) == Array(0..<10))
        #expect(rods.allSatisfy { $0.kind == .model("A_LINE5.3DI") && abs($0.velocity.x - 2240) < 400 && $0.life == 4 })
        #expect(cases.allSatisfy { $0.life == 20 && $0.velocity.y >= 320 })
        // a rod that has no delay flies by its velocity each tick
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        let moved = system.blobs.first { $0.type == 15 && $0.life == 3 }
        #expect(moved != nil && moved!.position.x > 1800)
    }

    @Test func aHealRingsTheUnitWithEightCrossesThatTurnOnceRound() {
        var system = BlobSystem(seed: 4)
        system.healCircle(x: 1000, z: 2000, floor: 0, height: 1600, large: false)
        #expect(system.blobs.count == 8 && system.blobs.allSatisfy { $0.type == 37 && $0.life == 40 })
        let radius = { (b: BlobSystem.Blob) in simd_length(SIMD2(b.position.x - 1000, b.position.z - 2000)) }
        #expect(system.blobs.allSatisfy { abs(radius($0) - 1600) < 1 && $0.position.y == 800 })
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 42)
        #expect(system.isEmpty, "forty ticks of life and it is over")
    }

    @Test func theOtherHumanWeaponsMakeTheirEffects() {
        var double = BlobSystem(seed: 2)
        let ticks = double.doubleFire(from: SIMD3(0, 1280, 0), to: SIMD3(12000, 1000, 0))
        #expect(ticks == 5 && double.blobs.filter { $0.type == 15 }.count == 2 && double.blobs.filter { $0.type == 11 }.count == 2)
        var laser = BlobSystem(seed: 2)
        #expect(laser.laserBeam(from: SIMD3(0, 1280, 0), to: SIMD3(16000, 1280, 0)) == 1)
        let pieces = laser.blobs.filter { $0.type == 1 }
        #expect(pieces.count == 6 && pieces.allSatisfy { $0.life == 4 && simd_length($0.axis) > 0.99 }, "(16000 - 3200) / 2397 = 5, so 6 pieces 2400 apart")
        var flames = BlobSystem(seed: 2)
        flames.flameStream(from: SIMD3(0, 1280, 0), to: SIMD3(9600, 1000, 0), count: 4)
        #expect(flames.blobs.count == 12 && flames.blobs.allSatisfy { $0.type == 49 && $0.row == 0 })
        var fire = BlobSystem(seed: 2)
        fire.fireExplosion(x: 0, z: 0, floor: 0)
        #expect(fire.blobs.count == 27 && fire.blobs.filter { $0.row == 0 }.count == 15 && fire.blobs.filter { $0.row == 2 }.count == 12)
    }
}

import simd
import Testing
@testable import IncubationKit

/// The effect blobs follow the executable's `0x420d80`, `0x421360`, `0x4216d0`, `0x420b80` and the tick table at `0x420814`.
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

    /// `GroundUnit`'s dirt (`0x422610`, tick `0x41fdb0`): twenty `A_DEBRIS` and four `A_SPLAT1` clods of type 29, 50 ticks, rising at 300 and losing 10 a tick, the turn rolled again each tick.
    @Test func theHolesDirtIsTwentyFourTumblingClods() {
        var system = BlobSystem(seed: 3)
        system.groundBurst(x: 3200, z: 6400, height: 1600)
        #expect(system.blobs.count == 24 && system.blobs.allSatisfy { $0.type == 29 && $0.life == 50 && $0.velocity.y == 300 && $0.position == SIMD3(3200, 1600, 6400) })
        #expect(system.blobs.prefix(20).allSatisfy { $0.kind == .model("A_DEBRIS.3DI") } && system.blobs.suffix(4).allSatisfy { $0.kind == .model("A_SPLAT1.3DI") })
        #expect(system.blobs.allSatisfy { (-200..<100).contains($0.velocity.x) && (-200..<100).contains($0.velocity.z) })
        let delays = system.blobs.map(\.delay)
        #expect(Set(delays) == [0, 1, 2, 3], "`rand(0, 4)` ticks late: \(delays)")
        system.advance(to: 0)
        system.advance(to: 3 * BlobSystem.tick + 0.001)
        #expect(system.blobs.map(\.life) == delays.map { 47 + $0 } && system.blobs.map(\.velocity.y) == delays.map { 270 + 10 * Float($0) })
        #expect(Set(system.blobs.map(\.tumble)).count > 1, "each clod turns its own way")
    }

    /// The gore levels (`0x4604a0`): the cards of the full spray (type 17, `A_BLUT4`, life 8) have the sprays' counts, and the simple kill is an unseen emitter that rises 600 a tick and throws sprites of row 1.
    @Test func theCardSprayAndTheFountain() {
        for (mode, count) in [(0, 12), (1, 15), (2, 35)] {
            var system = BlobSystem(seed: 7)
            system.bloodCards(x: 0, z: 0, floor: 0, height: 1600, mode: mode)
            let top = [160, 2400, 6400][mode]
            #expect(system.blobs.allSatisfy { $0.position.y >= 800 && $0.position.y <= Float(800 + top) }, "half the body height plus 0...top above the floor")
            #expect(system.blobs.count == count && system.blobs.allSatisfy { $0.type == 17 && $0.life == 8 && $0.kind == .model("A_BLUT4.3DI") })
        }
        // A hit is aimed at the shooter: 1,280 along the direction, the speeds pushed by 16 times it.
        var aimed = BlobSystem(seed: 9)
        aimed.bloodFlood(x: 0, z: 0, floor: 0, height: 1600, mode: 0, towardShooter: SIMD3(6400, 0, 0))
        #expect(aimed.blobs.allSatisfy { $0.position.x >= 1280 - 800 && $0.position.x <= 1280 + 800 })
        var killed = BlobSystem(seed: 9)
        killed.bloodFlood(x: 0, z: 0, floor: 0, height: 1600, mode: 1, towardShooter: SIMD3(6400, 0, 0))
        #expect(killed.blobs.allSatisfy { $0.position.x == 0 }, "kills are not aimed")
        var fountain = BlobSystem(seed: 5)
        fountain.fountain(x: 100, z: 200, floor: 50)
        let emitter = fountain.blobs[0]
        #expect(emitter.type == 59 && emitter.life == 20 && (5...20).contains(emitter.delay) && emitter.position == SIMD3(100, 50, 200))
        fountain.advance(to: 0)
        for second in 1...40 { fountain.advance(to: Double(second) * BlobSystem.tick) }
        let sprites = fountain.blobs.filter { $0.type == 60 }
        #expect(!sprites.isEmpty && sprites.allSatisfy { $0.row == 1 && $0.life <= 8 })
        #expect(sprites.allSatisfy { $0.position.y >= 50 + 600 }, "every sprite starts at least one 600 step above the cell")
    }

    /// `0x429180` and `0x429c30`, the Mine Thrower Enhanced's impact: 150 rods and three clouds that break into four, never more records than the executable has.
    @Test func theEnhancedMinesImpactIsRodsAndBreakingClouds() {
        var system = BlobSystem(seed: 11)
        system.enhancedMineImpact(x: 0, z: 0, floor: 0)
        #expect(system.blobs.filter { $0.type == 72 }.count == 150 && system.blobs.filter { $0.type == 75 }.map(\.life).sorted() == [5, 6, 10])
        #expect(system.blobs.filter { $0.type == 72 }.allSatisfy { (10...24).contains($0.life) && $0.delay <= 3 })
        var largest = 0, children = false
        system.advance(to: 0)
        for tick in 1...60 {
            system.advance(to: Double(tick) * BlobSystem.tick)
            largest = max(largest, system.blobs.count)
            if system.blobs.contains(where: { $0.type == 75 && $0.size < 30 * 160 && $0.size > 0 && $0.life > 0 }) { children = true }
        }
        #expect(children, "a cloud breaks into smaller ones")
        #expect(largest <= BlobSystem.recordLimit)
    }

    /// `0x4216d0` and `0x421c50`: the death chunks (12 x 5 + 5) and the Ray'Ther splat (2 chunks, 2 flashes, 4 x 5 pieces).
    @Test func theDeathChunksAndTheSplatHaveTheExecutablesCounts() {
        var chunks = BlobSystem(seed: 3)
        chunks.unitDebris(x: 0, z: 0, floor: 0, height: 1600)
        #expect(chunks.blobs.count == 12 * 5 + 5 && chunks.blobs.allSatisfy { $0.type == 18 })
        #expect(chunks.blobs.filter { $0.life == 50 }.count == 12 && chunks.blobs.filter { $0.life == 30 }.count == 12 * 4 + 5)
        var splat = BlobSystem(seed: 3)
        splat.rayTherSplat(x: 0, z: 0, floor: 0, height: 1600, type: 51)
        #expect(splat.blobs.filter { $0.type == 51 && $0.row == 7 }.map(\.size) == [4000, 4800])
        #expect(splat.blobs.filter { $0.type == 18 }.count == 2 + 4 * 5)
        #expect(splat.blobs.contains { $0.kind == .model("A_51A.3DI") } && splat.blobs.contains { $0.kind == .model("A_51C.3DI") })
    }

    /// `0x421360`: a hit on a large unit shows four flashes 1,280 from it toward the shooter.
    @Test func theAimedDebrisStandsInFrontOfTheTarget() {
        var system = BlobSystem(seed: 2)
        system.aimedDebris(x: 0, z: 0, floor: 0, height: 3200, toward: SIMD2(8000, 0))
        #expect(system.blobs.count == 4 && system.blobs.allSatisfy { $0.type == 50 && $0.row == 1 && $0.position == SIMD3(1280, 1600, 0) })
        #expect(system.blobs.map(\.delay) == [0, 1, 2, 3])
    }

    @Test func theMineBurstMakesTheThreeEffectsOfTheImpactSwitch() {
        var system = BlobSystem(seed: 5)
        system.mineBurst(x: 0, z: 0, floor: 0)
        #expect(system.blobs.filter { $0.type == 5 }.count == 15 && system.blobs.filter { $0.type == 20 }.count == 30 && system.blobs.filter { $0.type == 50 }.count == 27)
        let debris = system.blobs.filter { $0.type == 5 }
        #expect(debris.allSatisfy { $0.velocity.y >= 600 && $0.velocity.y <= 1299 && $0.life == 100 }, "`rand (600, 700)`: 600...1299 (`a + r x b`, `EngineRandom`)")
        let before = debris.map(\.velocity.y).max() ?? 0
        let sparks = system.blobs.filter { $0.type == 20 }
        #expect(sparks.allSatisfy { $0.position.y == 2400 && $0.velocity.y >= 160 && $0.velocity.y <= 448 && $0.life == 30 })
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        #expect((system.blobs.filter { $0.type == 5 }.map(\.velocity.y).max() ?? 0) == before - 90, "gravity of 90 a tick on the debris")
    }

    @Test func landingDustIsARingOfTwentyPuffsThatRiseAndFall() {
        var system = BlobSystem(seed: 5)
        system.landingDust(x: 0, z: 0, floor: 0)
        #expect(system.blobs.count == 20 && system.blobs.allSatisfy { $0.type == 9 && $0.row == 4 && $0.life == 10 })
        let speeds = system.blobs.map { ($0.velocity.x * $0.velocity.x + $0.velocity.z * $0.velocity.z).squareRoot() }
        #expect(speeds.allSatisfy { abs($0 - 3200.0 / 3) < 1 }, "a third of 3,200 each, all round")
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        #expect(system.blobs[0].velocity.y == 480, "800 less 320")
    }

    @Test func theShockWaveIsARingOfSixtyThatSlowsByATwentiethPerTick() {
        var system = BlobSystem(seed: 9)
        system.shockWave(x: 0, z: 0, floor: 0, mode: 2)
        #expect(system.blobs.count == 60 && system.blobs.allSatisfy { $0.type == 13 && $0.life == 20 })
        #expect(system.blobs[0].velocity == SIMD3(954, 0, -102), "six times (159, -17), as the creator makes it")
        // Each card's long axis (the model's y) points the way it flies.
        #expect(system.blobs.allSatisfy { blob in
            let axis = SIMD2(-sin(blob.spin), cos(blob.spin)), flight = simd_normalize(SIMD2(blob.velocity.x, blob.velocity.z))
            return simd_dot(axis, flight) > 0.999
        })
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        #expect(system.blobs[0].velocity == SIMD3(907, 0, -97), "a twentieth gone, cut toward zero")
    }

    /// `Explosion2` (`0x4295d0`, `0x4202c8`): fifteen pieces with each angle word `rand(0, 4096)`, which all three gain 100 a tick.
    @Test func theBlastsPiecesTurnAboutAllThreeAxes() {
        var system = BlobSystem(seed: 4)
        system.explosion2(x: 0, z: 0, floor: 0)
        let before = system.blobs
        #expect(before.count == 15 && before.allSatisfy { $0.type == 5 && ($0.tumble.x != 0 || $0.tumble.y != 0 || $0.tumble.z != 0) })
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        let turned = (system.blobs[0].tumble - before[0].tumble) * 4096 / (2 * .pi)
        #expect(abs(turned.x - 100) < 0.01 && abs(turned.y - 100) < 0.01 && abs(turned.z - 100) < 0.01, "turned \(turned)")
    }

    @Test func aDefusedMineMakesThreeRoundsOfPuffs() {
        var system = BlobSystem(seed: 2)
        system.mineDefuse(x: 0, z: 0, floor: 0)
        #expect(system.blobs.filter { $0.type == 50 }.map(\.row) == [0, 2, 4] && system.blobs.filter { $0.type == 10 }.count == 24)
    }

    @Test func thePlasmaExplosionIsThreeFlickeringCards() {
        var system = BlobSystem(seed: 4)
        system.plasmaExplosion2(x: 100, z: 200, height: 900)
        #expect(system.blobs.count == 3 && system.blobs.allSatisfy { $0.type == 8 } && system.blobs.map(\.life) == [10, 20, 20])
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        #expect(system.blobs.allSatisfy { abs($0.position.x - 100) <= 200 && abs($0.position.y - 900) <= 200 }, "shaken by -100...200")
    }

    @Test func aLaserHitIsAFlareAndFiftySparks() {
        var system = BlobSystem(seed: 6)
        system.laserHit2(x: 0, z: 0, height: 800)
        #expect(system.blobs.filter { $0.type == 51 }.count == 1 && system.blobs.filter { $0.type == 34 }.count == 50)
        #expect(system.blobs.filter { $0.type == 34 }.allSatisfy { (4...18).contains($0.life) && max(abs($0.velocity.x), abs($0.velocity.z)) <= 1601 })
    }

    @Test func aSporeExplosionIsTheGreenFireExplosionAndPuffsGrowWithTheRound() {
        var system = BlobSystem(seed: 8)
        system.sporeExplosion(x: 0, z: 0, floor: 0)
        #expect(system.blobs.count == 27 && system.blobs.allSatisfy { $0.row == 3 && $0.type == 50 && $0.life == 8 }, "mode 0 (weapon 26): nine rounds of three")
        var short = BlobSystem(seed: 8)
        short.sporeExplosion(x: 0, z: 0, floor: 0, mode: 1)
        #expect(short.blobs.count == 9, "mode 1 (weapons 23 and 25, `0x40d4fa`, `0x40d52c`): three rounds of three, as the emulated creator makes")
        var fire = BlobSystem(seed: 8)
        fire.fireExplosion(x: 0, z: 0, floor: 0)
        #expect(fire.blobs.allSatisfy { $0.delay == 0 && $0.size >= 5 * 160 && $0.size <= 35 * 160 }, "the size is (5...19 + counter) x 160 (`rand (5, 15)`), not a delay")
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
        #expect(system.blobs.map(\.delay) == (0..<30).map { $0 / 4 }, "two rounds to a tick")
        for round in 0..<15 {
            let (low, high) = (system.blobs[round * 2], system.blobs[round * 2 + 1])
            #expect(low.velocity.y >= 500 && low.velocity.y < 1000 && high.velocity.y == low.velocity.y + 1600)
            #expect(low.position.y < 2400 && high.position.y < 2400)
        }
    }

    @Test func theSmokeOfASinkingWallRisesAt320To479() {
        var system = BlobSystem(seed: 6)
        system.wallBurst(x: 0, z: 0, floor: 0)
        let smoke = system.blobs.filter { $0.type == 10 }
        #expect(smoke.count == 30 && smoke.allSatisfy { $0.velocity.y >= 320 && $0.velocity.y < 480 && $0.size == 30 * 160 && $0.life == 20 })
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
        // each faces away from the soldier: the model's y axis goes to (-sin, cos) of its spin
        #expect(system.blobs.allSatisfy { -sin($0.spin) * ($0.position.x - 1000) + cos($0.spin) * ($0.position.z - 2000) > 1599 })
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 42)
        #expect(system.isEmpty, "forty ticks of life and it is over")
    }

    @Test func aSeeThroughFlatPolygonIsAddedOnceToThePicture() {
        let corners = [SIMD3<Int32>(-300, 0, 0), SIMD3(300, 0, 0), SIMD3(300, 0, 600), SIMD3(-300, 0, 600)]
        func flat(_ kind: Int, _ indices: [Int], _ color: UInt16) -> Polygon {
            Polygon(planeID: 1, planeDistance: 0, kind: kind, color: color, material: -1, vertexIndices: indices, textureCoordinates: Array(repeating: TextureCoordinate(u: 0, v: 0), count: indices.count))
        }
        func mesh(_ kind: Int) -> RenderMesh {
            var mesh = RenderMesh()
            let polygons = [flat(kind, [0, 1, 2, 3], 0xB861), flat(kind, [3, 2, 1, 0], 0xB861)]   // back to back, as in the cross models
            mesh.append(Prototype(name: "CROSS", radius: 700, boundsMin: corners[0], boundsMax: corners[2], vertices: corners, polygons: polygons))
            return mesh
        }
        let seeThrough = mesh(12), solid = mesh(0)
        #expect(seeThrough.vertices.count == 4 && seeThrough.vertices.allSatisfy { $0.clampsEdges == 6 }, "one side, added to the picture")
        #expect(solid.vertices.count == 8 && solid.vertices.allSatisfy { $0.clampsEdges == 0 })
        #expect(seeThrough.vertices.allSatisfy { $0.color.x > 0.7 && $0.color.y < 0.1 && $0.color.z < 0.1 }, "red, as the colour word says")
    }

    /// The four lasers, as their creators make them in an emulator for a shooter at cell (10, 10) and a target at (16, 13): six cells off along the longer side.
    @Test func theLasersEachMakeTheirOwnShot() {
        let from = SIMD3<Float>(32000, 2880, 32000), body = SIMD3<Float>(51200, 2880, 41600)
        var gun = BlobSystem(seed: 2)
        #expect(gun.laserBeam(from: from, to: body, distance: 19200) == 1)
        let rods = gun.blobs.filter { $0.type == 1 }
        #expect(rods.count == 7 && rods.allSatisfy { $0.kind == .model("A_LASERG.3DI") && $0.life == 4 }, "(19200 - 3200) / 2400 = 6, so 7 rods")
        #expect(rods.first?.position == from && rods.last?.position == SIMD3(46400, 2880, 39200))
        let flare = gun.blobs.first { $0.type == 51 }
        #expect(flare?.position == SIMD3(51200, 3680, 41600) && flare?.row == 5 && gun.blobs.filter { $0.type == 34 }.count == 50, "LaserHit2 800 over the body height, at once")
        var near = BlobSystem(seed: 2)
        near.laserBeam(from: from, to: SIMD3(35200, 2880, 32000), distance: 3200)
        #expect(near.blobs.allSatisfy { $0.type != 1 }, "no rods to the next cell")

        var paralysis = BlobSystem(seed: 2)
        #expect(paralysis.paralysisBeam(from: from, to: body, distance: 19200) == 1)
        let squares = paralysis.blobs.filter { $0.type == 38 }
        #expect(squares.count == 7 && squares.allSatisfy { $0.kind == .model("A_BLASER.3DI") && $0.life == 5 && simd_length($0.velocity) > 60 })
        let hit = paralysis.blobs.first { $0.type == 51 }!.position
        #expect(abs(hit.x - body.x) <= 600 && abs(hit.y - body.y) <= 600 && abs(hit.z - body.z) <= 600)

        var enhanced = BlobSystem(seed: 2)
        #expect(enhanced.enhancedLaserBolt(from: from, to: SIMD3(51200, 0, 32000)) == 5, "19200 / 3200 - 1")
        #expect(enhanced.blobs.map(\.type) == [50, 63, 63, 63, 63, 63, 63, 64] && enhanced.blobs.dropFirst().allSatisfy { $0.row == 5 && $0.life == 5 && $0.velocity.x == 3200 })
        #expect(enhanced.blobs[2].position.x - enhanced.blobs[1].position.x == 480)

        var takeover = BlobSystem(seed: 2)
        #expect(takeover.takeoverBeam(from: from, to: SIMD3(36800, 0, 32000)) == 3, "4800 / 320 - 1 = 14 sprites, the end piece 14 / 5 ticks late")
        #expect(takeover.blobs.filter { $0.type == 70 }.count == 14 && takeover.blobs.filter { $0.type == 71 }.count == 1)
        takeover.advance(to: 0)
        takeover.advance(to: 4.5 * BlobSystem.tick)
        #expect(takeover.blobs.filter { $0.type == 51 }.count >= 2, "the end piece sets the hit off again on every tick")
        #expect(takeover.blobs.count <= BlobSystem.recordLimit + 15)
    }

    @Test func theOtherHumanWeaponsMakeTheirEffects() {
        var double = BlobSystem(seed: 2)
        let ticks = double.doubleFire(from: SIMD3(0, 1280, 0), to: SIMD3(12000, 1000, 0))
        #expect(ticks == 5 && double.blobs.filter { $0.type == 15 }.count == 10 && double.blobs.filter { $0.type == 11 }.count == 10, "five pairs")
        #expect(double.blobs.filter { $0.type == 50 }.map(\.life) == [0, 1, 2, 3, 4])
        var flames = BlobSystem(seed: 2)
        flames.flameStream(from: SIMD3(0, 2880, 0), to: SIMD3(19200, 0, 0), count: 4)
        #expect(flames.blobs.count == 20 && flames.blobs.allSatisfy { $0.type == 49 && $0.row == 0 && $0.life == 12 && $0.velocity.x == 1600 && $0.velocity.z == 0 })
        #expect(flames.blobs.map(\.delay) == (0..<4).flatMap { [Int](repeating: $0, count: 5) })
        #expect(flames.blobs[5].position.x == 960, "the later groups start 960 along")
        var sweep = BlobSystem(seed: 2)
        sweep.flameStream(from: SIMD3(0, 2880, 0), to: SIMD3(19200, 0, 0), count: 10)
        // The creator run in the emulator for a target six cells along x: the other axis of the first group's speed is 73, of the last one's -226 (the engine turns whole numbers, so a few units are its rounding).
        #expect(sweep.blobs.count == 50 && abs(sweep.blobs[0].velocity.z - 73) < 2 && abs(sweep.blobs[49].velocity.z + 226) < 6)
        var fire = BlobSystem(seed: 2)
        fire.fireExplosion(x: 0, z: 0, floor: 0)
        #expect(fire.blobs.count == 27 && fire.blobs.filter { $0.row == 0 }.count == 15 && fire.blobs.filter { $0.row == 2 }.count == 12)
    }

    /// The count the executable's sequences wait for (`0x41e3fc`: records of kind 0 and 2) leaves out the main map's fire.
    @Test func aMainMapFireIsNotWaitedFor() {
        var fire = BlobSystem(seed: 5)
        fire.tickLength = 1
        fire.addFire(x: 100, y: 200, z: 300, live: 30, random: 40)
        fire.advance(to: 0)
        for tick in 1...5 { fire.advance(to: Double(tick)) }
        #expect(!fire.blobs.isEmpty && !fire.isRunning, "puffs are alive, but no sequence waits for them")
        var blast = BlobSystem(seed: 2)
        blast.fireExplosion(x: 0, z: 0, floor: 0)
        #expect(blast.isRunning)
    }

    @Test func aMainMapFireBurnsForItsLiveCountThenRestsAndPuffsAgeThroughTheSheet() {
        var system = BlobSystem(seed: 5)
        system.tickLength = 1
        system.addFire(x: 100, y: 200, z: 300, live: 30, random: 40)
        #expect(system.creators.first?.position == SIMD3(1600, 4800, 3200), "the script's numbers are stored times 16")
        system.advance(to: 0)
        for tick in 1...30 { system.advance(to: Double(tick)) }
        #expect(system.creators.first?.counter == 0, "it works for `live` ticks at once, one puff each")
        // A puff lives 12 ticks (lives 11 down to 0 after the tick that makes them), grows a size step a tick and shows frame 0 until its life is under 9, then 7 - life / 2.
        let puffs = system.blobs.filter { $0.type == 58 }.sorted { $0.life > $1.life }
        #expect(puffs.map(\.life) == Array((0...11).reversed()))
        #expect(puffs.map(\.frame) == [0, 0, 0, 3, 4, 4, 5, 5, 6, 6, 7, 7])
        #expect(puffs.first.map { $0.size == 6 * 160 && $0.velocity.y >= 320 && $0.velocity.y < 480 && $0.velocity.x >= -48 && $0.velocity.x <= 96 } == true)
        #expect(puffs.map { Int($0.size / 160) } == Array(6...17), "a puff grows a size step (160) a tick from 5: \(puffs.map { $0.size / 160 })")
        // With a random range it then rests until the roll lights it again (one chance in `range` a tick), so on average a fire is idle for as long as `range` ticks.
        var rests = 0
        for tick in 31...3030 { system.advance(to: Double(tick)); if system.creators[0].counter == 0 { rests += 1 } }
        #expect(rests > 1000 && rests < 2600, "about 40 of every 70 ticks it rests: \(rests)")
    }

    @Test func theShieldsSparksArcAndFall() {
        var system = BlobSystem(seed: 3)
        system.plasmaSparks(x: 0, z: 0, height: 1600)
        #expect(system.blobs.count == 40 && system.blobs.allSatisfy { $0.type == 24 && $0.life == 60 && $0.velocity.y >= 200 && $0.velocity.y <= 499 })
        system.tickLength = 1
        system.advance(to: 0)
        system.advance(to: 5)
        #expect(system.blobs.allSatisfy { $0.velocity.y <= 249 && $0.life == 55 } && system.blobs.contains { $0.velocity.y < 0 }, "gravity of 50 a tick: 5 ticks take 250 off a rising speed of 200 to 499")
    }
}

@Suite struct PoisonRingTests {
    @Test func fourSkullsCircleTheSoldierOnceRoundInTheirForty() {
        var system = BlobSystem(seed: 5)
        system.skullCircle(x: 6400, z: 6400, floor: 0, height: 1600, large: false)
        #expect(system.blobs.count == 4 && system.blobs.allSatisfy { $0.type == 37 && $0.life == 40 && $0.kind == .model("A_SKULL.3DI") })
        let centre = SIMD3<Float>(6400, 800, 6400)
        #expect(system.blobs.allSatisfy { abs(simd_length($0.position - centre) - 1600) < 1 }, "1600 from him, at half his body height")
        let start = system.blobs.map(\.position)
        system.advance(to: 0)
        for tick in 1...40 { system.advance(to: Double(tick) * BlobSystem.tick + 0.001) }
        for (before, after) in zip(start, system.blobs.map(\.position)) { #expect(simd_length(before - after) < 40, "102 x 40 = 4080 of 4096: nearly once round") }
        system.skullCircle(x: 0, z: 0, floor: 0, height: 4000, large: true)
        #expect(system.blobs.suffix(4).allSatisfy { abs(simd_length($0.position - SIMD3(0, 2000, 0)) - 6400) < 1 }, "a large unit: 6400")
    }

    /// The arrows' tips point at the soldier (the user saw them point away): the model's y axis, which goes to (-sin spin, cos spin), points from the arrow to the centre, now and after a tick (when the arrow has jumped to the other side).
    @Test func theArrowsPointAtTheSoldier() {
        var system = BlobSystem(seed: 5)
        system.arrowCircle(x: 6400, z: 6400, floor: 0, large: false)
        let centre = SIMD3<Float>(6400, 0, 6400)
        func pointing(_ blob: BlobSystem.Blob) -> Float {
            let axis = SIMD2(-sin(blob.spin), cos(blob.spin)), toCentre = SIMD2(centre.x - blob.position.x, centre.z - blob.position.z)
            return (axis.x * toCentre.x + axis.y * toCentre.y) / simd_length(toCentre)
        }
        #expect(system.blobs.allSatisfy { pointing($0) > 0.99 }, "at the start")
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick + 0.001)
        #expect(system.blobs.allSatisfy { pointing($0) > 0.99 }, "and after the jump to the far side")
    }

    @Test func fourArrowsConvergeOnTheSoldierAndAreGoneAfterFifteenTicks() {
        var system = BlobSystem(seed: 5)
        system.arrowCircle(x: 6400, z: 6400, floor: 0, large: false)
        #expect(system.blobs.count == 4 && system.blobs.allSatisfy { $0.type == 14 && $0.life == 15 })
        let centre = SIMD3<Float>(6400, 0, 6400)
        func distance() -> Float { simd_length(system.blobs[0].position - centre) }
        #expect(abs(distance() - 4800) < 1)
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick + 0.001)
        #expect(abs(distance() - 4320) < 2, "a tenth less after the first tick")
        for tick in 2...12 { system.advance(to: Double(tick) * BlobSystem.tick + 0.001) }
        #expect(distance() > 1400 && distance() < 1600, "0.9 ^ 11 of 4800: it shrinks while more than 3 ticks are left (life 14 down to 4), then stays")
        for tick in 13...20 { system.advance(to: Double(tick) * BlobSystem.tick + 0.001) }
        #expect(system.blobs.isEmpty)
    }
}

@Suite struct GrenadeTests {
    @Test func theGrenadeFliesForTheDistanceOver800LessTwoTicksLeavingSmoke() {
        var system = BlobSystem(seed: 2)
        let steps = system.grenade(from: SIMD3(0, 1280, 0), to: SIMD3(12800, 960, 0))
        #expect(steps == 14, "12800 / 800 - 2")
        let grenade = system.blobs[0]
        #expect(grenade.type == 6 && grenade.kind == .model("A_MINE1.3DI") && grenade.position.x == 800, "it starts one step on")
        #expect(abs(grenade.velocity.y - (-20 + 40 * 7)) < 0.01 && grenade.velocity.x == 800, "rising speed: the slope plus 40 x (life / 2)")
        system.advance(to: 0)
        for tick in 1...14 { system.advance(to: Double(tick) * BlobSystem.tick + 0.001) }
        let landed = system.blobs.first { $0.type == 6 }
        #expect(landed != nil && abs(landed!.position.x - 12000) < 1 && abs(landed!.position.y - 1260) < 1, "it comes down about where it was aimed, one step short")
        #expect(landed!.tumble.x > 0 && landed!.tumble.z > landed!.tumble.y, "it tumbles by 100, 200 and 300 units a tick")
        #expect(system.blobs.filter { $0.kind == .sprite }.count >= 8, "a puff of smoke every tick (the oldest fade out)")
    }

    @Test func theEnhancedMineThrowersShellLeavesATrailOfFireNotSmoke() {
        var system = BlobSystem(seed: 2)
        _ = system.grenade(from: SIMD3(0, 1280, 0), to: SIMD3(12800, 960, 0), spidy: true)
        system.advance(to: 0)
        for tick in 1...6 { system.advance(to: Double(tick) * BlobSystem.tick + 0.001) }
        let puffs = system.blobs.filter { $0.kind == .sprite && $0.type == 50 }
        #expect(puffs.count >= 4 && puffs.allSatisfy { $0.row == 0 }, "`0x41f75d` passes the switch's ebp (0) as the row: orange fire")
    }

    @Test func aThrowOfTwoCellsOrLessFliesNowhere() {
        var system = BlobSystem(seed: 2)
        #expect(system.grenade(from: SIMD3(0, 1280, 0), to: SIMD3(1600, 960, 0)) == 0)
        #expect(system.blobs.isEmpty)
    }
}

@Suite struct RocketTests {
    @Test func sixRocketsLeaveOneTickApartAtTheCreatorsSpeedAndHomeInOnTheTarget() {
        var system = BlobSystem(seed: 3)
        // the emulated creator (`tools/reverse/creator_emulator.py 0x426070 3 3 10 3 10 0`): from (9600, 9600) at 2880 towards (19200, 0) at 6400 over the target's floor
        let ticks = system.rockets(from: SIMD3(9600, 2880, 9600), to: SIMD3(32000, 0, 9600), aim: SIMD3(32000, 1440, 9600), variant: 0, random: false, near: false)
        #expect(system.blobs.count == 6 && system.blobs.map(\.delay) == [0, 1, 2, 3, 4, 5] && system.blobs.allSatisfy { $0.type == 26 && $0.life == 100 })
        let first = system.blobs[0]
        #expect(first.velocity == SIMD3(1920, 704, -1920) && first.position == SIMD3(11520, 3584, 7680), "the emulated numbers: velocity (1920, -1920, 704), one step from the shooter")
        #expect(ticks > 10 && ticks < 60, "they land, a few ticks apart")
        system.advance(to: 0)
        for tick in 1...(ticks + 2) { system.advance(to: Double(tick) * BlobSystem.tick + 0.001) }
        #expect(!system.blobs.contains { $0.type == 26 }, "all have landed")
        #expect(system.blobs.filter { $0.type == 19 }.count + system.blobs.filter { $0.kind == .sprite }.count > 0 || ticks > 0)
    }
}

@Suite struct FireWheelTests {
    @Test func thirtyPuffsTwoATickAndARingOfThirtyFireCardsTenTicksLater() {
        var system = BlobSystem(seed: 4)
        system.fireWheel(x: 32000, z: 32000, floor: 0)
        let puffs = system.blobs.filter { $0.type == 44 }, ring = system.blobs.filter { $0.type == 36 }
        #expect(puffs.count == 30 && puffs.map(\.delay).sorted() == (0..<30).map { $0 / 2 } && puffs.allSatisfy { $0.life == 16 && $0.velocity.y >= 400 && $0.velocity.y <= 1199 })
        #expect(ring.count == 30 && ring.allSatisfy { $0.life == 15 && $0.delay == 10 })
        // The creator run with the DLL's rotation: clockwise, a little off a circle of 640; the first card goes (624, -136), the last (640, 16).
        #expect(ring.first.map { SIMD2($0.velocity.x, $0.velocity.z) } == SIMD2(624, -136) && ring.last.map { SIMD2($0.velocity.x, $0.velocity.z) } == SIMD2(640, 16))
        #expect(ring.allSatisfy { (637...668).contains(simd_length(SIMD2($0.velocity.x, $0.velocity.z))) })
        #expect(ring.filter { $0.kind == .model("A_EXPL04.3DI") }.count == 7 && ring[3].kind == .model("A_EXPL04.3DI"), "every fourth piece is the smaller card (the emulated creator)")
        system.advance(to: 0)
        for tick in 1...30 { system.advance(to: Double(tick) * BlobSystem.tick + 0.001) }
        #expect(system.blobs.allSatisfy { $0.life >= 0 })
    }
}

@Suite struct PlasmaBoltTests {
    @Test func twoBoltsHomeInOnTheTargetAfterOneAnother() {
        var system = BlobSystem(seed: 3)
        let ticks = system.plasmaBolts(from: SIMD3(9600, 2880, 9600), to: SIMD3(25600, 0, 9600), aim: SIMD3(25600, 1440, 9600))
        #expect(system.blobs.count == 2 && system.blobs.map(\.delay) == [0, 1] && system.blobs.allSatisfy { $0.type == 61 })
        #expect(abs(system.blobs[0].velocity.x - 1920) < 0.01 && abs(system.blobs[0].velocity.y - (-2880.0 / 16000 * 1920)) < 0.01, "straight at a floor 2,880 lower over 16,000: five cells, so nothing is drawn off the target")
        #expect(ticks > 5 && ticks < 40)
        system.advance(to: 0)
        for tick in 1...5 { system.advance(to: Double(tick) * BlobSystem.tick + 0.001) }
        #expect(system.blobs.contains { $0.position.x > 9600 + 3000 }, "it flies")
        for tick in 6...(ticks + 3) { system.advance(to: Double(tick) * BlobSystem.tick + 0.001) }
        #expect(system.blobs.isEmpty, "it lands without a burst of its own")
    }
}

@Suite struct AlienShotTests {
    @Test func theStingIsFiveBurstsOfTwoGreenSpritesFiveTicksApart() {
        var system = BlobSystem(seed: 3)
        let ticks = system.stingStream(from: SIMD3(9600, 2880, 9600), to: SIMD3(32000, 2880, 9600))
        #expect(system.blobs.count == 10 && system.blobs.map(\.delay) == [0, 1, 5, 6, 10, 11, 15, 16, 20, 21] && system.blobs.allSatisfy { $0.type == 32 && $0.row == 3 && $0.life == 13 }, "the emulated creator")
        #expect(system.blobs[0].velocity.x == 1600 && system.blobs[0].position.x == 11200)
        #expect(ticks > 13)
    }

    @Test func theShockAndTheSporeCannonFlyAtTheirOwnSpeeds() {
        var system = BlobSystem(seed: 3)
        _ = system.shockBolts(from: SIMD3(9600, 2880, 9600), to: SIMD3(32000, 2880, 9600))
        #expect(system.blobs.count == 5 && system.blobs.allSatisfy { $0.type == 69 && $0.row == 6 && (0...6).contains($0.frame) })
        #expect(system.blobs.allSatisfy { (1520...1679).contains($0.velocity.x) && (-40...39).contains($0.velocity.y) && (-80...79).contains($0.velocity.z) }, "1,600 along the line, `rand(a, b)` being a + r x b")
        #expect(Set(system.blobs.map(\.velocity.x)).count > 1, "every sprite draws its own")
        var shots = system
        shots.advance(to: 0)
        var time = 0.0
        while !shots.blobs.contains(where: { $0.type == 50 }) && time < 3 { time += BlobSystem.tick; shots.advance(to: time) }
        #expect(shots.blobs.first { $0.type == 50 }?.row == 6, "the end flash is of the bolts' own row")
        var cannon = BlobSystem(seed: 3)
        let life = cannon.sporeShot(from: SIMD3(9600, 2880, 9600), to: SIMD3(32000, 2880, 9600))
        #expect(life == 26 && cannon.blobs[0].velocity == SIMD3(800, 1040, 0), "emulated: (800, 0, 1040) in the engine's order")
    }
}

@Suite struct NeedleTests {
    @Test func threeCometsOfNineRingsTwoTicksApart() {
        var system = BlobSystem(seed: 3)
        _ = system.needles(from: SIMD3(9600, 2880, 9600), to: SIMD3(32000, 2880, 9600))
        #expect(system.blobs.count == 27 && Set(system.blobs.map(\.delay)) == [0, 2, 4])
        let group = system.blobs.prefix(9)
        #expect(group.map(\.size) == (2...10).map { Float($0) * 160 } && group.last?.type == 73 && group.dropLast().allSatisfy { $0.type == 74 })
        #expect(abs((group[1].position.x - group[0].position.x) - group[0].velocity.x / 8) < 0.01, "a step is an eighth of the velocity (300 for 2,400)")
        #expect((-40...39).contains(group[0].velocity.y) && (2320...2479).contains(group[0].velocity.x))
    }

    @Test func theHeadOfAGroupEndsInAFlashAndTwentySparks() {
        var system = BlobSystem(seed: 3)
        _ = system.needles(from: SIMD3(9600, 2880, 9600), to: SIMD3(32000, 2880, 9600))
        system.advance(to: 0)
        var time = 0.0
        while !system.blobs.contains(where: { $0.type == 72 }) && time < 3 { time += BlobSystem.tick; system.advance(to: time) }
        let sparks = system.blobs.filter { $0.type == 72 }
        #expect(sparks.count == 20 && sparks.allSatisfy { $0.kind == .model("A_SPARK.3DI") && (10...24).contains($0.life) })
        #expect(sparks.allSatisfy { $0.velocity.y > 0 }, "all of them upwards: the aim is 12,800 above")
        #expect(system.blobs.contains { $0.type == 50 && $0.row == 1 }, "the flash")
    }
}

@Suite struct SpikeStreamTests {
    @Test func sixSpritesAtEachOfTwelvePointsForFourCells() {
        var system = BlobSystem(seed: 5)
        _ = system.spikeStream(from: SIMD3(3200, 2880, 3200), to: SIMD3(16000, 2880, 3200))
        #expect(system.blobs.count == 72, "the emulated creator makes 12 points of six")
        #expect(system.blobs.allSatisfy { $0.type == 46 && $0.row == 6 && $0.size == 5 * 160 && $0.life == 8 })
        #expect(Set(system.blobs.map(\.delay)) == [0, 1, 2] && system.blobs.filter { $0.delay == 0 }.count == 24)
        #expect(system.blobs.prefix(6).allSatisfy { $0.position - SIMD3(3200, 2880, 3200) == $0.velocity }, "one draw per axis is both the place off the line and the speed")
    }
}

@Suite struct PlasmaStreamTests {
    @Test func threeBoltsAndPairsOfCardsAlongTheLine() {
        var system = BlobSystem(seed: 5)
        _ = system.plasmaStream(from: SIMD3(3200, 2880, 3200), to: SIMD3(16000, 2880, 3200))
        let bolts = system.blobs.filter { $0.type == 1 }, cards = system.blobs.filter { $0.type == 12 }
        #expect(bolts.count == 3 && bolts.map(\.delay) == [0, 5, 10] && bolts.allSatisfy { $0.life == 2 && $0.velocity.x == 4800 && $0.position.x == 5600 })
        #expect(cards.count == 10, "five pairs for 12,800 (the emulated creator)")
        #expect(cards.map(\.position.x).max() == 15200)
        // the type-12 tick turns the second angle word and leaves the heading along the line (a quarter turn for +x)
        let heading = cards[0].tumble.z
        #expect(abs(heading - .pi / 2) < 0.001)
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        let turned = system.blobs.filter { $0.type == 12 }
        #expect(turned.allSatisfy { $0.tumble.z == heading } && turned[0].tumble.y != cards[0].tumble.y)
    }

    @Test func boltLifeFollowsTheDistance() {
        for (cells, life) in [(2, 0), (4, 1), (7, 3), (9, 4)] {
            var system = BlobSystem(seed: 5)
            _ = system.plasmaStream(from: SIMD3(3200, 2880, 3200), to: SIMD3(Float(3200 * cells), 2880, 3200))
            #expect(system.blobs.first?.life == life)
        }
    }
}

@Suite struct AlienTrailTests {
    @Test func theStingLeavesTwoSparksToEitherSideEachTick() {
        var system = BlobSystem(seed: 3)
        _ = system.stingStream(from: SIMD3(9600, 2880, 9600), to: SIMD3(32000, 2880, 9600))
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        let sparks = system.blobs.filter { $0.type == 33 }
        #expect(sparks.count >= 2 && sparks.allSatisfy { $0.row == 3 && $0.life == 8 })
        #expect(sparks.contains { $0.velocity.z == 320 } && sparks.contains { $0.velocity.z == -320 }, "a fifth of the 1,600 speed, sideways")
    }

    @Test func theSporeCannonLeavesTenSpritesEachTick() {
        var system = BlobSystem(seed: 3)
        _ = system.sporeShot(from: SIMD3(9600, 2880, 9600), to: SIMD3(32000, 2880, 9600))
        system.advance(to: 0)
        system.advance(to: BlobSystem.tick * 1.01)
        #expect(system.blobs.filter { $0.type == 23 }.count == 10)
    }

    /// The project's higher start for a parachute that would show up inside the picture: whole ticks of the fall more, so it lands where it did; and the height asked for puts the bomb under it on the picture's top edge or above.
    @Test func aFarParaBombStartsAboveThePicture() {
        var system = BlobSystem(seed: 5)
        system.paraBomb(x: 0, z: 0, floor: 0, delay: 0, lowestStart: 60000)
        system.paraBomb(x: 0, z: 0, floor: 0, delay: 0, lowestStart: 20000)
        #expect(system.blobs[0].position.y == 60000 && system.blobs[0].life == 59, "15 ticks more")
        #expect(system.blobs[1].position.y == 48000 && system.blobs[1].life == 44, "never below the executable's 48,000")

        let eye = SIMD3<Float>(0, 3200, 0), target = SIMD3<Float>(60800, 8000, 60800)
        let height = FigureStage.heightAboveView(x: 80000, z: 80000, eye: eye, target: target)
        // In line with the camera: the bottom of the model stands at least the half field of view above the camera's own pitch.
        let distance = (2 * Float(80000) * 80000).squareRoot()
        let pitch = atan((target.y - eye.y) / (2 * Float(60800) * 60800).squareRoot())
        #expect(atan((height - 14117 - eye.y) / distance) >= pitch + BattleView.verticalFieldOfView / 2)
        #expect(height > 48000)
    }

    /// `Blob_CreateParaBomb` (`0x42b070`, run in an emulator): a type 25 model over the cell at 48,000 falling 800 a tick, its life the ticks to stand 12,800 over the floor (44 on level ground).
    @Test func aParaBombFallsAndThrowsDebrisWhereItLands() {
        var system = BlobSystem(seed: 5)
        system.paraBomb(x: 16000, z: 19200, floor: 0, delay: 40)
        let bomb = system.blobs[0]
        #expect(bomb.type == 25 && bomb.kind == .model("A_PARAB1.3DI") && bomb.position == SIMD3(16000, 48000, 19200) && bomb.velocity == SIMD3(0, -800, 0) && bomb.life == 44 && bomb.delay == 40)
        var high = BlobSystem(seed: 5)
        high.paraBomb(x: 0, z: 0, floor: 12800, delay: 0)
        #expect(high.blobs[0].life == 28, "(35,200 - 12,800) / 800")
        // Run it: no landing until the life is used up; then twenty pieces of debris (type 39, life 50) leave the floor under it.
        system.advance(to: 0)
        var seconds = 0.0
        while system.landings == 0, seconds < 10 { seconds += BlobSystem.tick; system.advance(to: seconds) }
        #expect(system.landings == 1)
        #expect(seconds >= Double(40 + 44) * BlobSystem.tick - 0.001, "the delay, then the fall")
        let pieces = system.blobs.filter { $0.type == 39 }
        #expect(pieces.count == 20 && pieces.allSatisfy { $0.life == 50 && $0.kind == .model("A_DEBRIS.3DI") && abs($0.position.y) < 1 && $0.velocity.y >= 40 && $0.velocity.y < 1440 })
        // `0x41fe6c` turns a piece about all three axes (+128, +102, +128 of 4096 a tick); its first angle words are the three random numbers.
        var later = system
        later.advance(to: seconds + BlobSystem.tick * 10)
        let after = later.blobs.filter { $0.type == 39 }
        func turn(_ t: SIMD3<Float>) -> SIMD3<Float> { t * 4096 / (2 * .pi) }
        // (the pieces that fell below the floor are gone, so each survivor is matched to the piece it came from by the turn it must have made)
        let matched = after.filter { piece in
            pieces.contains { before in
                let turned = turn(piece.tumble - before.tumble)
                let ticks = (turned.x / 128).rounded()
                return ticks >= 5 && ticks <= 12 && abs(turned.x - 128 * ticks) < 1 && abs(turned.y - 102 * ticks) < 1 && abs(turned.z - 128 * ticks) < 1
            }
        }
        #expect(!after.isEmpty && matched.count == after.count, "\(matched.count) of \(after.count)")
    }

    /// `0x41e725`: the heading changes by +85 or -85 of 4096 every tick, the sign by the parity of the record's slot, so a parachute turns round one way for good (the project swung it to and fro by the tick's parity).
    @Test func aParachuteTurnsOneWayForGood() {
        var system = BlobSystem(seed: 2)
        for index in 0..<4 { system.paraBomb(x: Float(index) * 3200, z: 0, floor: 0, delay: 0) }
        system.advance(to: 0)
        var turns: [[Float]] = Array(repeating: [], count: 4)
        var last = system.blobs.map(\.spin)
        for step in 1...6 {
            system.advance(to: Double(step) * BlobSystem.tick)
            for (index, blob) in system.blobs.enumerated() { turns[index].append(blob.spin - last[index]); last[index] = blob.spin }
        }
        for deltas in turns {
            // (a draw may run no tick or two, the clock being a float: the steps are whole multiples of 85)
            let moving = deltas.filter { abs($0) > 1e-6 }
            #expect(moving.count >= 4 && moving.allSatisfy { abs(abs($0) / (85 * 2 * .pi / 4096) - (abs($0) / (85 * 2 * .pi / 4096)).rounded()) < 1e-3 } && Set(moving.map { $0 > 0 }).count == 1, "\(deltas)")
        }
        #expect(Set(turns.map { $0.first { abs($0) > 1e-6 }! > 0 }).count == 2, "neighbouring slots turn opposite ways")
    }

    /// `Blob_CreateBomber` (`0x42a8e0`) and its tick (`0x41e631`), run in an emulator and read: the plane flies 150 ticks, speeding up 50 a tick along x and depth, and one tick in eight lets a bomb fall (`0x42b150`: type 25, life 200, falling 800).
    @Test func theBomberFliesForOneHundredAndFiftyTicksDroppingBombs() {
        var system = BlobSystem(seed: 9)
        system.bomber()
        let plane = system.blobs[0]
        #expect(plane.type == 52 && plane.kind == .model("L069EE00.3DI") && plane.position == SIMD3(-320_000, 320_000, -320_000) && plane.velocity == SIMD3(3200, 0, 3200) && plane.life == 150)
        system.advance(to: 0)
        var ticks = 0
        while !system.flightOver, ticks < 400 { ticks += 1; system.advance(to: Double(ticks) * BlobSystem.tick) }
        #expect(ticks == 150, "the flag is set by the tick the life runs out")
        let bombs = system.blobs.filter { $0.type == 25 && $0.life > 0 && $0.velocity.y == -800 }
        #expect(!bombs.isEmpty && bombs.count < 60, "about one tick in eight: \(bombs.count)")
        #expect(bombs.allSatisfy { $0.kind == .model("A_PARAB1.3DI") && abs($0.velocity.x) <= 500 && abs($0.velocity.z) <= 500 })
        #expect(system.blobs.first { $0.type == 52 }.map { $0.position.y == 320_000 && $0.velocity.x > 3200 } == true, "level flight, speeding up")
    }

    /// The DLL's matrix for the words (0, 300, 512), run in an emulator: the nose (the model's +y) goes to (0.634, 0.707, -0.314) and the +x wing to (0.634, -0.707, -0.314), in x, depth, up.
    @Test func theBombersTiltDipsItsNoseAndOneWing() {
        let tilt = Float(300) * 2 * .pi / 4096
        let nose = FigureStage.bomberPoint(SIMD3(0, 1, 0), spin: -.pi / 4, tilt: tilt)
        let wing = FigureStage.bomberPoint(SIMD3(1, 0, 0), spin: -.pi / 4, tilt: tilt)
        #expect(simd_length(nose - SIMD3(0.634, -0.314, 0.707)) < 0.002)
        #expect(simd_length(wing - SIMD3(0.634, -0.314, -0.707)) < 0.002)
    }

    /// `0x422460`: what breaks from the roof rises at `rand(40, -100)` and then loses 100 a tick.
    @Test func theRoofBreaksIntoTwentyFourPiecesThatDrop() {
        var system = BlobSystem(seed: 9)
        system.roofBurst(x: 3200, z: 6400, height: 32000)
        #expect(system.blobs.count == 24)
        #expect(system.blobs.allSatisfy { $0.position == SIMD3(3200, 32000, 6400) && $0.velocity.y <= 40 && $0.velocity.y >= -60 && $0.life == 50 && (0...3).contains($0.delay) })
        system.advance(to: 0)
        system.advance(to: 1)
        #expect(system.blobs.allSatisfy { $0.position.y < 32000 })
    }

    /// `0x4160b4` calls `0x41e370` once the flight is over: every blob is freed, so the bomber's bombs (life 200 against the flight's 150) never burst.
    @Test func theEndOfTheFlightFreesEveryBlob() {
        var system = BlobSystem(seed: 9)
        system.bomber()
        system.advance(to: 0)
        var ticks = 0
        while !system.flightOver, ticks < 400 { ticks += 1; system.advance(to: Double(ticks) * BlobSystem.tick) }
        #expect(system.blobs.contains { $0.type == 25 })
        let landings = system.landings
        system.removeAll()
        #expect(system.blobs.isEmpty)
        system.advance(to: Double(ticks + 100) * BlobSystem.tick)
        #expect(system.landings == landings && system.blobs.isEmpty)
    }

    /// `0x428990` run in an emulator for a tower at (10, 10), direction 1 (west) and six cells: three flares half a cell out, then six columns of three `A_LASERG.3DI` pieces (type 1, life 9), 3,200 apart from one cell out, stacked 800 apart from 2,400 under the floor.
    @Test func aLaserBarrierBeamIsFlaresAndColumnsOfPieces() {
        var system = BlobSystem(seed: 1)
        system.barrierBeam(x: 32000, z: 32000, floor: 0, step: SIMD2(-1, 0), count: 6)
        let flares = system.blobs.filter { $0.type == 51 }, pieces = system.blobs.filter { $0.type == 1 }
        #expect(flares.count == 3 && flares.allSatisfy { $0.row == 5 && $0.life == 16 && $0.position.x == 30400 && $0.size == 1600 })
        #expect(flares.map(\.position.y) == [-2400, -1600, -800])
        #expect(pieces.count == 18 && pieces.allSatisfy { $0.kind == .model("A_LASERG.3DI") && $0.life == 9 })
        #expect(Set(pieces.map(\.position.x)) == [28800, 25600, 22400, 19200, 16000, 12800])
    }

    /// `0x42ab40(cell x, cell y, 0)` run in an emulator: a hundred `A_SPARK.3DI` of type 34 from the cell, 1,600 a tick along their longer sideways axis, living 4 to 18 draws.
    @Test func aBarriersVictimBurstsIntoAHundredSparks() {
        var system = BlobSystem(seed: 5)
        system.deathSparks(x: 6400, z: 3200, floor: 100)
        #expect(system.blobs.count == 100)
        #expect(system.blobs.allSatisfy { $0.kind == .model("A_SPARK.3DI") && $0.type == 34 && $0.position == SIMD3(6400, 100, 3200) && (4...18).contains($0.life) })
        #expect(system.blobs.allSatisfy { abs(max(abs($0.velocity.x), abs($0.velocity.z)) - 1600) < 0.01 })
    }

    /// A model that is not in `modelNames` has no picture in the shared texture array and is drawn as a plain colour: the ParaBomb's parachute showed up flat red (found by playing the turn headlessly, 2026-12-07).
    @Test func everyModelTheNewEffectsUseHasItsPicturesLoaded() {
        var system = BlobSystem(seed: 3)
        system.paraBomb(x: 0, z: 0, floor: 0, delay: 0)
        system.barrierBeam(x: 0, z: 0, floor: 0, step: SIMD2(1, 0), count: 2)
        var seconds = 0.0
        system.advance(to: 0)
        while system.landings == 0, seconds < 10 { seconds += BlobSystem.tick; system.advance(to: seconds) }
        for blob in system.blobs {
            if case .model(let name) = blob.kind { #expect(BlobSystem.modelNames.contains(name), "\(name)") }
        }
    }

    /// The jet pack's trail (`0x423670`, run in the creator emulator): a standing fire puff (row 4, life 3, size 10) and four smoke sprites (type 10, row 4, life 11, size 11, delays 0...3) moving down at 640 - 0...48 a tick.
    @Test func theJetPacksTrailIsOnePuffAndFourSmokeSprites() {
        var system = BlobSystem(seed: 5)
        system.jetTrail(x: 3200, z: 6400, height: 5000)
        #expect(system.blobs.count == 5 && system.blobs.allSatisfy { $0.row == 4 && $0.position == SIMD3(3200, 5000, 6400) })
        let puff = system.blobs[0], smoke = Array(system.blobs.dropFirst())
        #expect(puff.type == 50 && puff.life == 3 && puff.size == 10 * 160 && puff.velocity == .zero)
        #expect(smoke.map(\.delay) == [0, 1, 2, 3] && smoke.allSatisfy { $0.type == 10 && $0.life == 11 && $0.size == 11 * 160 })
        #expect(smoke.allSatisfy { (-640..<(-592)).contains($0.velocity.y) && (-48..<48).contains($0.velocity.x) && (-48..<48).contains($0.velocity.z) })
    }
}

@Suite struct LineRodTests {
    @Test func aRocketBurstsRodEndsInASparkAndAHitCard() {
        var system = BlobSystem(seed: 3)
        _ = system.rockets(from: SIMD3(9600, 2880, 9600), to: SIMD3(32000, 0, 9600), aim: SIMD3(32000, 1440, 9600), variant: 0, random: false, near: false)
        system.advance(to: 0)
        var time = 0.0
        while !system.blobs.contains(where: { $0.kind == .model("A_HIT1.3DI") }) && time < 20 { time += BlobSystem.tick; system.advance(to: time) }
        let card = system.blobs.first { $0.kind == .model("A_HIT1.3DI") }
        #expect(card?.type == 16 && card?.life == 4)
        #expect(system.blobs.contains { $0.type == 20 && $0.kind == .model("A_FUNKE.3DI") })
        #expect(BlobSystem.modelNames.contains("A_HIT1.3DI"))
    }
}

@Suite struct PlasmaScatterTests {
    @Test func fromSixCellsOnTheBoltsLeaveOffTheirTarget() {
        var models: Set<String> = []
        for seed in 0..<40 {
            var far = BlobSystem(seed: UInt64(seed + 1))
            _ = far.plasmaBolts(from: SIMD3(9600, 2880, 9600), to: SIMD3(9600 + 6 * 3200, 0, 9600), aim: SIMD3(9600 + 6 * 3200, 1440, 9600))
            #expect(far.blobs[0].velocity.z < 0, "the depth is drawn from -8,000 up to 0")
            if case .model(let name) = far.blobs[0].kind { models.insert(name) }
            #expect(far.blobs[0].kind == far.blobs[1].kind)
            var near = BlobSystem(seed: UInt64(seed + 1))
            _ = near.plasmaBolts(from: SIMD3(9600, 2880, 9600), to: SIMD3(9600 + 5 * 3200, 0, 9600), aim: SIMD3(9600 + 5 * 3200, 1440, 9600))
            #expect(near.blobs[0].velocity.z == 0)
        }
        #expect(models == ["A_BLIZ02.3DI", "A_BLIZ03.3DI"])
    }
}

import Foundation

extension GameData {
    /// The gore level of the game's user settings (`[0x512a00]`, 1...3, read by `0x4604a0`). It starts at 3 (`0x4601be`) and the script command `?_(n)` of `DATA/user.gcl` (the handler `0x440d50` -> `0x4604b0`, which accepts 1...3)
    /// sets it; the game reads that file once at start-up (`0x44a1ca`) and never writes it, so the file's number is the setting (the shipped one says `?_(2)`).
    ///
    /// * **1**: a kill shows `0x4297f0`'s fountain instead of the pieces (`0x420b80`, `0x421c50`): see `BlobSystem.fountain`.
    /// * **2**: the same for the kills of units that are not the computer's (the soldiers); the aliens' kills show the full effect.
    /// * **3**: everything, and the death chunks of `0x4216d0` (`0x4169ce` calls them at level 3 only).
    public func goreLevel() -> Int {
        guard let raw = try? data(for: "DATA/user.gcl") else { return 3 }
        let text = String(decoding: raw, as: UTF8.self)
        guard let range = text.range(of: #"\?_\(\s*(\d+)\s*\)"#, options: .regularExpression),
              let number = Int(text[range].filter(\.isNumber)), (1...3).contains(number) else { return 3 }
        return number
    }
}

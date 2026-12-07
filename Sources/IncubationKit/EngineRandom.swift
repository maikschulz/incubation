import Foundation

/// The executable's `rand (a, b)` (`0x463870`, with the line and file for its assertions; the double-valued `0x4638e0` is the same and its callers truncate): **`a + r x b`** with `r` in [0, 1) (the generator's state times 62,089,911 modulo
/// 2,147,483,647, over 2,147,483,647), truncated towards zero. **The second number is a width, not a limit:** `rand (0, 40)` is 0...39, `rand (5, 15)` 5...19, `rand (-300, 600)` -299...299 (and 0 twice as often as the others of
/// the same sign, the truncation). Checked by running the routine in an emulator (`Incubation.exe` `0x463870`, `0x4638e0`): the range of 3,000 draws of (0, 40) was 0...39, of (5, 15) 5...19, of (-300, 600) -299...299, of (320, 1600) 321...1919.
/// An earlier reading took the two numbers as limits (`low...high`, "either way round"); the damage roll (`random (a / 2, a)`) and the hit roll (`random (0, 100)`) already used the right one.
public enum EngineRandom {
    public static func value<G: RandomNumberGenerator>(_ a: Int, _ b: Int, using generator: inout G) -> Int {
        Int(Double(a) + Double.random(in: 0..<1, using: &generator) * Double(b))
    }
    public static func value(_ a: Int, _ b: Int) -> Int {
        var generator = SystemRandomNumberGenerator()
        return value(a, b, using: &generator)
    }
}

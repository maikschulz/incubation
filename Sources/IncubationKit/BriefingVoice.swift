import Foundation

/// Which `Briefing/MB<nnn>AIF.WAV` a mission's briefing plays.
///
/// **From the executable** (`0x456e4a`...`0x456e98`, the mission page): the file is `"%smb%daif.wav"` with the number **`[0x510c3c]` + 0x31**, where `[0x510c3c]` is the campaign *place* (the same number `0x45c200` turns into the
/// mission name with its table at `0x45c538`) and 0x31 becomes 0x32 when `0x43bee0` is not 0 (`[0x509a40]`: the game was found on a fixed drive as `<drive>:\Incubation\Incubation.exe`, the developers' layout; the reduced menu this project shows is
/// the 0 case). The place table runs 51 `_C_100`, 52 `_C_101`, 53 `_C_102`, 54 `_C_103`, **55 `_C_105`, 56 `_C_106`, 57 `_C_107`, 58 `_C_104`**, 59 `_C_108` ... 87 `_C_136`, 90 `_C_140` ... 129 `_C_179`. So the voice of a mission is
/// its place + 49: the same as the mission's number up to `_C_103` and from `_C_108` on, but **`_C_105` plays `MB104`, `_C_106` `MB105`, `_C_107` `MB106` and `_C_104` `MB107`** (the files `Mb104`...`Mb107` carry the odd lower-case name).
/// The project had played the voice with the mission's own number and so read "Enter the Power Station" (`_C_105`) with the voice of the next-but-one level's order.
///
/// *Assumed:* from place 90 (`_C_140`) on the same formula would name `MB139`..., which does not exist (the files are `MB140`...`MB179`, one number higher); those keep the mission's own number.
public enum BriefingVoice {
    /// The number of the voice file of a mission (`_C_105` gives 104), nil for a mission without one (not `_C_<nnn>`).
    public static func number(mission: String) -> Int? {
        guard mission.hasPrefix("_C_"), let number = Int(mission.dropFirst(3)) else { return nil }
        switch number {
        case 104: return 107
        case 105: return 104
        case 106: return 105
        case 107: return 106
        default: return number
        }
    }
}

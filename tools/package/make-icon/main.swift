// Writes the app icon (`Sources/Incubation/AppIcon.swift`, compiled in with this file by `scripts/package`) into an .iconset folder: make-icon <out.iconset>
import AppKit

guard CommandLine.arguments.count == 2 else { FileHandle.standardError.write(Data("usage: make-icon <out.iconset>\n".utf8)); exit(1) }
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        guard let png = AppIcon.png(size: base * scale) else { exit(1) }
        try png.write(to: out.appendingPathComponent(scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"))
    }
}

// Builds Resources/AppIcon.png and Resources/AppIcon.icns from assets/icon.svg.
// Usage: swift scripts/make-icon.swift   (run from the repository root)
// Quick Look renders the SVG; this clips it to the rounded tile so the corners are clear.
import AppKit

let root = FileManager.default.currentDirectoryPath
let work = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bolt-icon-\(getpid())")
try? FileManager.default.removeItem(at: work)
try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

func run(_ path: String, _ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try! p.run()
    p.waitUntilExit()
}

run("/usr/bin/qlmanage", ["-t", "-s", "1024", "-o", work.path, root + "/assets/icon.svg"])
let rendered = NSImage(contentsOf: work.appendingPathComponent("icon.svg.png"))!

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.clear.set()
NSRect(x: 0, y: 0, width: size, height: size).fill()
NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).addClip()
rendered.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
NSGraphicsContext.restoreGraphicsState()
let png = rep.representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: root + "/Resources/AppIcon.png"))

let iconset = work.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        run("/usr/bin/sips", ["-z", "\(px)", "\(px)", root + "/Resources/AppIcon.png", "--out", iconset.appendingPathComponent(name).path])
    }
}
run("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", root + "/Resources/AppIcon.icns"])
try? FileManager.default.removeItem(at: work)
print("Wrote Resources/AppIcon.png and Resources/AppIcon.icns")

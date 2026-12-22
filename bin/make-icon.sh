#!/usr/bin/env bash
# Generates Resources/LLMUsage.icns — the same chart.bar.fill symbol as the
# menu bar, on a blue rounded-rect background. Re-run after changing the symbol
# or colors, then rebuild the app (./bin/bundle.sh --install).
set -euo pipefail

cd "$(dirname "$0")/.."
OUT="Resources/LLMUsage.icns"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/icon.swift" <<'SWIFT'
import AppKit

let size = 1024.0
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()

// Background: rounded-rect with a blue gradient.
let rect = NSRect(x: 0, y: 0, width: size, height: size)
NSBezierPath(roundedRect: rect, xRadius: 200, yRadius: 200).addClip()
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.35, green: 0.62, blue: 0.98, alpha: 1),
    NSColor(calibratedRed: 0.12, green: 0.35, blue: 0.85, alpha: 1),
])!
gradient.draw(in: rect, angle: -90)

// The menu bar symbol, white, centered.
let config = NSImage.SymbolConfiguration(pointSize: 620, weight: .semibold)
if let symbol = NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) {
    let s = symbol.size
    let r = NSRect(x: (size - s.width) / 2, y: (size - s.height) / 2, width: s.width, height: s.height)
    NSColor.white.set()
    symbol.draw(in: r)
}
img.unlockFocus()

guard let tiff = img.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("failed to render PNG")
}
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
SWIFT

swift "$TMP/icon.swift" "$TMP/icon_1024.png"

ICONSET="$TMP/LLMUsage.iconset"
mkdir -p "$ICONSET"
sips -z 16 16     "$TMP/icon_1024.png" --out "$ICONSET/icon_16x16.png"      >/dev/null
sips -z 32 32     "$TMP/icon_1024.png" --out "$ICONSET/icon_16x16@2x.png"   >/dev/null
sips -z 32 32     "$TMP/icon_1024.png" --out "$ICONSET/icon_32x32.png"      >/dev/null
sips -z 64 64     "$TMP/icon_1024.png" --out "$ICONSET/icon_32x32@2x.png"   >/dev/null
sips -z 128 128   "$TMP/icon_1024.png" --out "$ICONSET/icon_128x128.png"    >/dev/null
sips -z 256 256   "$TMP/icon_1024.png" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$TMP/icon_1024.png" --out "$ICONSET/icon_256x256.png"    >/dev/null
sips -z 512 512   "$TMP/icon_1024.png" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$TMP/icon_1024.png" --out "$ICONSET/icon_512x512.png"    >/dev/null
cp "$TMP/icon_1024.png" "$ICONSET/icon_512x512@2x.png"

iconutil -c icns "$ICONSET" -o "$OUT"
echo "Wrote $OUT"

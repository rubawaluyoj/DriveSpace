import AppKit
import CoreGraphics
import Foundation

let fileManager = FileManager.default
let projectRoot = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
let assetCatalog = projectRoot.appendingPathComponent("Sources/Assets.xcassets", isDirectory: true)
let appIconSet = assetCatalog.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
let logoSet = assetCatalog.appendingPathComponent("DriveSpaceLogo.imageset", isDirectory: true)

try fileManager.createDirectory(at: appIconSet, withIntermediateDirectories: true)
try fileManager.createDirectory(at: logoSet, withIntermediateDirectories: true)

let size = 1024
guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else {
    fatalError("Unable to create app icon drawing context.")
}

// Use one shared artwork for the Home Screen icon and the in-app logo.
let colors = [
    CGColor(red: 0.025, green: 0.12, blue: 0.94, alpha: 1),
    CGColor(red: 0.015, green: 0.42, blue: 0.98, alpha: 1),
    CGColor(red: 0.00, green: 0.86, blue: 0.82, alpha: 1)
] as CFArray
guard let gradient = CGGradient(
    colorsSpace: colorSpace,
    colors: colors,
    locations: [0.0, 0.56, 1.0]
) else {
    fatalError("Unable to create app icon gradient.")
}

context.drawLinearGradient(
    gradient,
    start: CGPoint(x: 0, y: size),
    end: CGPoint(x: size, y: 0),
    options: []
)

context.setStrokeColor(CGColor(gray: 1, alpha: 1))
context.setLineWidth(66)
context.setLineCap(.round)
context.setLineJoin(.round)

// Main external-drive enclosure.
let enclosure = CGPath(
    roundedRect: CGRect(x: 165, y: 360, width: 694, height: 390),
    cornerWidth: 126,
    cornerHeight: 126,
    transform: nil
)
context.addPath(enclosure)
context.strokePath()

// Front-panel divider.
context.beginPath()
context.move(to: CGPoint(x: 208, y: 507))
context.addLine(to: CGPoint(x: 816, y: 507))
context.strokePath()

// Drive activity indicator.
context.setFillColor(CGColor(gray: 1, alpha: 1))
context.fillEllipse(in: CGRect(x: 696, y: 390, width: 70, height: 70))

// Connected line below the drive.
context.beginPath()
context.move(to: CGPoint(x: 512, y: 360))
context.addLine(to: CGPoint(x: 512, y: 300))
context.addQuadCurve(
    to: CGPoint(x: 790, y: 265),
    control: CGPoint(x: 585, y: 265)
)
context.strokePath()
context.fillEllipse(in: CGRect(x: 740, y: 215, width: 100, height: 100))

guard let cgImage = context.makeImage() else {
    fatalError("Unable to render app icon image.")
}
let bitmap = NSBitmapImageRep(cgImage: cgImage)
guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Unable to encode app icon as PNG.")
}

let iconURL = appIconSet.appendingPathComponent("AppIcon.png")
let logoURL = logoSet.appendingPathComponent("DriveSpaceLogo.png")
try pngData.write(to: iconURL, options: .atomic)
try pngData.write(to: logoURL, options: .atomic)

print("Generated 1024x1024 AppIcon.png and DriveSpaceLogo.png.")

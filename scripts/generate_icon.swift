#!/usr/bin/env swift
import AppKit
import Foundation

let size = CGSize(width: 1024, height: 1024)
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size.width),
    pixelsHigh: Int(size.height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let ctx = NSGraphicsContext.current!.cgContext

// macOS Squircle Background (inset 100px for standard macOS icon grid)
let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
let bgPath = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
bgPath.addClip()

// Deep Slate-Obsidian Gradient
let bgGrad = NSGradient(colors: [
    NSColor(red: 0.07, green: 0.11, blue: 0.17, alpha: 1.0),
    NSColor(red: 0.04, green: 0.06, blue: 0.10, alpha: 1.0)
])!
bgGrad.draw(in: rect, angle: -90)

// Subtle Ambient Emerald/Cyan Glow behind box
let glowCenter = CGPoint(x: 512, y: 530)
let glowColors = [
    NSColor(red: 0.06, green: 0.73, blue: 0.51, alpha: 0.35).cgColor,
    NSColor(red: 0.02, green: 0.71, blue: 0.83, alpha: 0.0).cgColor
] as CFArray
if let cgGlow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0, 1]) {
    ctx.drawRadialGradient(cgGlow, startCenter: glowCenter, startRadius: 20, endCenter: glowCenter, endRadius: 340, options: [])
}

// Inner Specular Border
NSColor.white.withAlphaComponent(0.16).setStroke()
bgPath.lineWidth = 6
bgPath.stroke()

// Isometric 3D Parcel Box
let cx: CGFloat = 512
let cy: CGFloat = 512
let dx: CGFloat = 210
let dy: CGFloat = 115
let h: CGFloat = 230

let topCenter = CGPoint(x: cx, y: cy + h * 0.55)
let topLeft = CGPoint(x: cx - dx, y: topCenter.y - dy)
let topRight = CGPoint(x: cx + dx, y: topCenter.y - dy)
let midCenter = CGPoint(x: cx, y: topCenter.y - dy * 2)
let botCenter = CGPoint(x: cx, y: midCenter.y - h)
let botLeft = CGPoint(x: cx - dx, y: topLeft.y - h)
let botRight = CGPoint(x: cx + dx, y: topRight.y - h)

// Top Face (Bright Emerald-Cyan Gradient)
let topFace = NSBezierPath()
topFace.move(to: topCenter)
topFace.line(to: topRight)
topFace.line(to: midCenter)
topFace.line(to: topLeft)
topFace.close()
NSGradient(colors: [
    NSColor(red: 0.20, green: 0.88, blue: 0.68, alpha: 1.0),
    NSColor(red: 0.06, green: 0.75, blue: 0.85, alpha: 1.0)
])!.draw(in: topFace, angle: -35)

// Left Face (Medium Teal)
let leftFace = NSBezierPath()
leftFace.move(to: topLeft)
leftFace.line(to: midCenter)
leftFace.line(to: botCenter)
leftFace.line(to: botLeft)
leftFace.close()
NSColor(red: 0.07, green: 0.52, blue: 0.48, alpha: 1.0).setFill()
leftFace.fill()

// Right Face (Deep Slate-Teal)
let rightFace = NSBezierPath()
rightFace.move(to: midCenter)
rightFace.line(to: topRight)
rightFace.line(to: botRight)
rightFace.line(to: botCenter)
rightFace.close()
NSColor(red: 0.05, green: 0.36, blue: 0.42, alpha: 1.0).setFill()
rightFace.fill()

// Crisp Tape Strip on Top Face
let tape = NSBezierPath()
tape.move(to: CGPoint(x: cx - dx * 0.45, y: topCenter.y - dy * 0.45))
tape.line(to: CGPoint(x: cx + dx * 0.45, y: topCenter.y - dy * 1.45))
tape.lineWidth = 22
tape.lineCapStyle = .round
NSColor.white.withAlphaComponent(0.35).setStroke()
tape.stroke()

NSGraphicsContext.restoreGraphicsState()

let pngData = rep.representation(using: .png, properties: [:])!
let outPath = CommandLine.arguments.dropFirst().first ?? "AppIcon_1024.png"
try pngData.write(to: URL(fileURLWithPath: outPath))
print("Generated \(outPath)")

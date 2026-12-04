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

// macOS Squircle Background
let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
let bgPath = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
bgPath.addClip()

NSGradient(colors: [
    NSColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 1.0),
    NSColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1.0)
])!.draw(in: rect, angle: -90)

// Ambient Aurora Glow
let glowCenter = CGPoint(x: 512, y: 560)
let glowColors = [
    NSColor(red: 0.06, green: 0.73, blue: 0.85, alpha: 0.30).cgColor,
    NSColor(red: 0.06, green: 0.73, blue: 0.51, alpha: 0.0).cgColor
] as CFArray
if let cgGlow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0, 1]) {
    ctx.drawRadialGradient(cgGlow, startCenter: glowCenter, startRadius: 20, endCenter: glowCenter, endRadius: 360, options: [])
}

NSColor.white.withAlphaComponent(0.14).setStroke()
bgPath.lineWidth = 6
bgPath.stroke()

// Back Card (Amber - Meetings / Birthdays)
let backCard = NSBezierPath(roundedRect: CGRect(x: 310, y: 430, width: 404, height: 260), xRadius: 56, yRadius: 56)
NSGradient(colors: [
    NSColor(red: 0.96, green: 0.62, blue: 0.12, alpha: 0.92),
    NSColor(red: 0.85, green: 0.45, blue: 0.08, alpha: 0.92)
])!.draw(in: backCard, angle: -45)

// Middle Card (Cobalt/Cyan - Notes / Reminders)
let midCard = NSBezierPath(roundedRect: CGRect(x: 280, y: 365, width: 464, height: 270), xRadius: 60, yRadius: 60)
NSGradient(colors: [
    NSColor(red: 0.18, green: 0.58, blue: 0.96, alpha: 0.96),
    NSColor(red: 0.04, green: 0.72, blue: 0.85, alpha: 0.96)
])!.draw(in: midCard, angle: -45)

// Front Pocket Shell (Deep Frosted Emerald-Teal)
let pocket = NSBezierPath(roundedRect: CGRect(x: 245, y: 245, width: 534, height: 320), xRadius: 72, yRadius: 72)
NSGradient(colors: [
    NSColor(red: 0.10, green: 0.82, blue: 0.60, alpha: 1.0),
    NSColor(red: 0.05, green: 0.48, blue: 0.46, alpha: 1.0)
])!.draw(in: pocket, angle: -90)
NSColor.white.withAlphaComponent(0.32).setStroke()
pocket.lineWidth = 5
pocket.stroke()

// Subtle Pocket Stitch / Notch Line
let stitch = NSBezierPath()
stitch.move(to: CGPoint(x: 330, y: 495))
stitch.line(to: CGPoint(x: 694, y: 495))
stitch.lineWidth = 10
stitch.lineCapStyle = .round
NSColor.white.withAlphaComponent(0.35).setStroke()
stitch.stroke()

NSGraphicsContext.restoreGraphicsState()

let pngData = rep.representation(using: .png, properties: [:])!
let outPath = CommandLine.arguments.dropFirst().first ?? "AppIcon_1024.png"
try pngData.write(to: URL(fileURLWithPath: outPath))
print("Generated \(outPath)")

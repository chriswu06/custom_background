// Draws Underlay's app icon: two panes of frosted glass over a desktop at dusk, the front one with the day's plan.
// swift scripts/icon.swift OUTPUT_FOLDER   writes icon_1024.png, a sheet with all sizes, and Underlay.iconset for iconutil.
// Sizes of 32 points and less are drawn without the plan and with firmer edges, so that they still read in lists and the Dock.
import AppKit
import SwiftUI

func rgb(_ hex: UInt32, _ alpha: Double = 1) -> Color {
    Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: alpha)
}

/// Apple's grid: the shape is 824 of 1024, with room for the shadow.
let side = 824.0
let tile = RoundedRectangle(cornerRadius: 186, style: .continuous)
let paneShape = RoundedRectangle(cornerRadius: 92, style: .continuous)

/// The desktop behind the glass: dusk, a low sun, and a cool light from below.
struct Sky: View {
    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: rgb(0x121A5E), location: 0), .init(color: rgb(0x3A2FA8), location: 0.4),
                                   .init(color: rgb(0x9A3FB0), location: 0.72), .init(color: rgb(0xFF6A7E), location: 1)],
                           startPoint: UnitPoint(x: 0.15, y: 0), endPoint: UnitPoint(x: 0.85, y: 1))
            // The sun, its warm glow, and its light on the sky.
            RadialGradient(colors: [rgb(0xFF9A6B, 0.5), rgb(0xFF6F8A, 0.12), .clear], center: UnitPoint(x: 0.8, y: 0.2), startRadius: 0, endRadius: 400)
            Circle().fill(RadialGradient(colors: [rgb(0xFFF8E2), rgb(0xFFD58C), rgb(0xFF9F55)], center: UnitPoint(x: 0.38, y: 0.32), startRadius: 0, endRadius: 140))
                .frame(width: 236, height: 236).position(x: 660, y: 196)
                .shadow(color: rgb(0xFFB070, 0.8), radius: 36)
            // Cool light from the lower left, like a screen's glow.
            Ellipse().fill(rgb(0x35D0F5, 0.6)).frame(width: 520, height: 400).blur(radius: 100).position(x: 90, y: 790)
        }
        .frame(width: side, height: side)
    }
}

/// A pane of glass over `behind`: blurred and brightened what lies under it, a sheen, a bright rim where the light falls on it and a
/// darker one opposite, and a shadow that takes the color of the sky.
struct Pane<Behind: View, Content: View>: View {
    let rect: CGRect
    let behind: Behind
    var blur = 30.0
    var isSmall = false
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            // A soft shadow in the sky's own color.
            paneShape.fill(rgb(0x120A3A, isSmall ? 0.55 : 0.42)).frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY + (isSmall ? 14 : 22)).blur(radius: isSmall ? 18 : 34)
            ZStack {
                behind.blur(radius: blur).saturation(1.35).brightness(0.1)
                // Frost.
                LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.12), .white.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)
                // The sheen of glass, across the top.
                LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.42))
                    .mask { paneShape.inset(by: 10).frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY) }
            }
            .frame(width: side, height: side)
            .mask { paneShape.frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY) }
            Group {
                // Light falls from the upper left: a bright rim there, a darker one at the lower right.
                paneShape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(1), location: 0), .init(color: .white.opacity(isSmall ? 0.75 : 0.35), location: 0.45),
                                                              .init(color: .white.opacity(isSmall ? 0.4 : 0.08), location: 0.7), .init(color: .white.opacity(isSmall ? 0.7 : 0.4), location: 1)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: isSmall ? 22 : 6)
                paneShape.inset(by: isSmall ? 14 : 6).strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .clear, rgb(0x1A1040, 0.25)],
                                                                                    startPoint: .top, endPoint: .bottom), lineWidth: 3)
                content
            }
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
        }
        .frame(width: side, height: side)
    }
}

/// The day's plan on the front pane: three events and a line for now.
struct Plan: View {
    let width: Double

    var body: some View {
        let margin = 50.0, full = width - 2 * margin
        let events: [(top: Double, height: Double, color: UInt32, title: Double)] = [(62, 92, 0x4F9DFF, 0.62), (172, 112, 0xFF7E6E, 0.5), (316, 72, 0x34C99A, 0.56)]
        ZStack(alignment: .topLeading) {
            ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                let chip = RoundedRectangle(cornerRadius: 24, style: .continuous)
                chip.fill(LinearGradient(colors: [rgb(event.color), rgb(event.color, 0.82)], startPoint: .top, endPoint: .bottom))
                    .overlay { chip.fill(LinearGradient(colors: [.white.opacity(0.3), .clear], startPoint: .top, endPoint: .center)) }
                    .overlay { chip.strokeBorder(.white.opacity(0.45), lineWidth: 2.5) }
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 11) {
                            Capsule().fill(.white).frame(width: full * event.title, height: 15)
                            if event.height > 80 { Capsule().fill(.white.opacity(0.55)).frame(width: full * 0.28, height: 11) }
                        }
                        .padding(.leading, 26).padding(.top, event.height > 80 ? 24 : 28)
                    }
                    .frame(width: full, height: event.height)
                    .shadow(color: rgb(0x1A0E4A, 0.3), radius: 8, y: 5)
                    .offset(x: margin, y: event.top)
            }
            // Now: between the second event and the third.
            Capsule().fill(rgb(0xFF4D6A)).frame(width: full + 10, height: 7).offset(x: margin - 2, y: 297)
            Circle().fill(rgb(0xFF4D6A)).frame(width: 24, height: 24).overlay(Circle().strokeBorder(.white, lineWidth: 4.5)).offset(x: margin - 16, y: 288.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

func icon(small: Bool) -> some View {
    let back = CGRect(x: 288, y: 128, width: 418, height: 418), front = CGRect(x: 118, y: 268, width: 480, height: 444)
    let underBack = Sky()
    let underFront = ZStack { Sky(); Pane(rect: back, behind: Sky(), blur: 26, isSmall: small) { EmptyView() } }
    return ZStack {
        underBack
        Pane(rect: back, behind: Sky(), blur: 26, isSmall: small) { EmptyView() }
        Pane(rect: front, behind: underFront, blur: 34, isSmall: small) { if !small { Plan(width: front.width) } }
        // The tile's own glass edge, lit from above.
        // Small, it would only be a pale fringe.
        if !small {
            tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08), .white.opacity(0.22)], startPoint: .top, endPoint: .bottom), lineWidth: 5)
        }
    }
    .frame(width: side, height: side)
    .clipShape(tile)
    .background { if !small { tile.fill(.black.opacity(0.35)).blur(radius: 18).offset(y: 12) } }
    .frame(width: 1024, height: 1024)
}

@MainActor func render(_ view: some View, size: Int) -> CGImage {
    let renderer = ImageRenderer(content: view.frame(width: 1024, height: 1024).scaleEffect(Double(size) / 1024).frame(width: Double(size), height: Double(size)))
    renderer.scale = 1
    return renderer.cgImage!
}

func write(_ image: CGImage, to url: URL) {
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
}

MainActor.assumeIsolated {
    let folder = URL(filePath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
    let set = folder.appending(path: "Underlay.iconset")
    try? FileManager.default.removeItem(at: set)
    try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    var images: [Int: CGImage] = [:]
    for size in [16, 32, 64, 128, 256, 512, 1024] { images[size] = render(icon(small: size <= 32), size: size) }
    for (name, size) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                         ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
        write(images[size]!, to: set.appending(path: "icon_\(name).png"))
    }
    write(images[1024]!, to: folder.appending(path: "icon_1024.png"))
    // How it looks at each size, on light and dark.
    let sheet = VStack(spacing: 0) {
        ForEach([false, true], id: \.self) { dark in
            HStack(alignment: .bottom, spacing: 22) {
                ForEach([512, 128, 64, 32, 16], id: \.self) { size in
                    Image(decorative: images[size]!, scale: 1).frame(width: Double(size), height: Double(size))
                }
            }
            .padding(40).background(dark ? rgb(0x1E1E1E) : rgb(0xECECEC))
        }
    }
    let renderer = ImageRenderer(content: sheet)
    renderer.scale = 1
    write(renderer.cgImage!, to: folder.appending(path: "sheet.png"))
}

import AppKit
import SwiftUI
import XCTest
@testable import Nova
@testable import NovaCore

@MainActor
final class OverlayTests: XCTestCase {
    private func export(_ bitmap: NSBitmapImageRep, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["NOVA_RENDER"] else { return }
        let file = URL(fileURLWithPath: path).appending(path: name + ".png")
        try bitmap.representation(using: .png, properties: [:])?.write(to: file)
    }

    func testWindowAndCard() async throws {
        _ = NSApp ?? NSApplication.shared
        let overlay = Overlay()
        defer { overlay.clear() }
        let display = try XCTUnwrap(Overlay.display)
        let rect = CGRect(x: display.frame.midX - 75, y: display.frame.midY, width: 150, height: 30)
        let marks = Mark.pointer(rect, screen: display.frame)
        overlay.annotate(marks, append: false)
        let layers = NSApp.windows.filter { $0.contentView is InkView && $0.isVisible }
        XCTAssertEqual(layers.count, NSScreen.screens.count)
        for panel in layers {
            XCTAssertEqual(panel.level, .statusBar)
            XCTAssertTrue(panel.ignoresMouseEvents)
            XCTAssertFalse(panel.canBecomeKey)
            XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
            XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        }
        let ink = try XCTUnwrap(layers.first(where: { $0.frame.intersects(rect) })?.contentView)
        let cropped = rect.insetBy(dx: -150, dy: -100).offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        let actual = try XCTUnwrap(ink.bitmapImageRepForCachingDisplay(in: cropped))
        ink.cacheDisplay(in: cropped, to: actual)
        try export(actual, name: "arrow")
        let sample = "In the top right, choose the gear to open Nova’s settings."
        overlay.show(sample)
        try await Task.sleep(for: .milliseconds(180))
        let bubble = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0 is NSPanel && String(describing: type(of: $0)).contains("InkPanel") && !($0.contentView is InkView) })
        XCTAssertEqual(bubble.level, .statusBar)
        XCTAssertTrue(bubble.ignoresMouseEvents)
        XCTAssertFalse(bubble.canBecomeKey)
        XCTAssertTrue(display.visibleFrame.contains(bubble.frame))
        let card = try XCTUnwrap(bubble.contentView)
        let bitmap = try XCTUnwrap(card.bitmapImageRepForCachingDisplay(in: card.bounds))
        card.cacheDisplay(in: card.bounds, to: bitmap)
        try export(bitmap, name: "answer")
        XCTAssertGreaterThan(card.bounds.height, 85)
        XCTAssertLessThan(card.bounds.height, 260)
        overlay.clear()
        XCTAssertFalse(bubble.isVisible)
        XCTAssertFalse(layers.contains(where: \.isVisible))
        XCTAssertTrue(overlay.marks.isEmpty)
        overlay.togglePen()
        XCTAssertTrue(overlay.drawing)
        let pen = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.contentView is InkView })
        XCTAssertFalse(pen.ignoresMouseEvents)
        XCTAssertTrue(pen.canBecomeKey)
        overlay.togglePen()
        XCTAssertFalse(overlay.drawing)
        XCTAssertFalse(pen.isVisible)
    }

    func testInkAndOCR() throws {
        _ = NSApp ?? NSApplication.shared
        let rect = CGRect(x: 0, y: 0, width: 720, height: 360)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 720, pixelsHigh: 360,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        let before = NSGraphicsContext.current
        defer { NSGraphicsContext.current = before }
        NSGraphicsContext.current = context
        NSColor(white: 0.97, alpha: 1).setFill()
        rect.fill()
        let label: NSString = "Headphones"
        label.draw(at: CGPoint(x: 100, y: 90), withAttributes: [.font: NSFont.systemFont(ofSize: 30, weight: .medium),
                                                             .foregroundColor: NSColor.black])
        context.flushGraphics()
        let image = try XCTUnwrap(bitmap.cgImage)
        let box = try ScreenText.recognize("Headphones", in: image, on: rect)
        XCTAssertEqual(box.midX, 190, accuracy: 20)
        XCTAssertEqual(box.midY, 110, accuracy: 12)
        XCTAssertThrowsError(try ScreenText.recognize("Nonexistent", in: image, on: rect))
        let final = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 720, pixelsHigh: 360,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let finalContext = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: final))
        NSGraphicsContext.current = finalContext
        finalContext.cgContext.draw(image, in: rect)
        let marks = Mark.pointer(box, screen: rect)
        XCTAssertEqual(marks.count, 2)
        for mark in marks { mark.draw(at: .zero) }
        Mark.outline(CGRect(x: 480, y: 200, width: 125, height: 64), circle: true).draw(at: .zero)
        Mark.path([CGPoint(x: 440,y: 55), CGPoint(x: 642, y: 140)], arrow: false).draw(at: .zero)
        finalContext.flushGraphics()
        try export(final, name: "marks")
        let pixel = try XCTUnwrap(final.colorAt(x: 541, y: 262)?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(pixel.redComponent, pixel.greenComponent + 0.2)
    }
}

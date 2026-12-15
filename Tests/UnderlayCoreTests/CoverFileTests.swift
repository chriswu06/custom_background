import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import UnderlayCore

struct CoverFileTests {
    private func picture(_ type: UTType) throws -> Data {
        let context = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.8, green: 0.3, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func aCoverKeepsItsBytesAndGetsItsKindsEnding() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "CoverFileTests-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (type, ending) in [(UTType.jpeg, "jpeg"), (.png, "png")] {
            let data = try picture(type)
            let file = try #require(CoverFile.write(data, in: folder))
            #expect(file.pathExtension == ending)
            #expect(try Data(contentsOf: file) == data)
        }
    }

    @Test func whatIsntAPictureIsLeftOut() {
        let folder = FileManager.default.temporaryDirectory
        #expect(CoverFile.write(Data("<html>not a cover</html>".utf8), in: folder) == nil)
        #expect(CoverFile.write(Data(), in: folder) == nil)
    }
}

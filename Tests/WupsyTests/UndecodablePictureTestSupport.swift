import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import Wupsy

/// A synthetic HEIC picture that passes every file check and gets no picture from
/// the decoder: 32,768 × 1 pixels is inside the limits, but ImageIO returns no
/// scaled picture for it at any desktop size.
func undecodablePictureData() throws -> Data {
    let width = 32_768
    let pixels = Data(repeating: 90, count: width * 4)
    let provider = try XCTUnwrap(CGDataProvider(data: pixels as CFData))
    let image = try XCTUnwrap(
        CGImage(
            width: width, height: 1, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    let encoded = NSMutableData()
    let destination = try XCTUnwrap(
        CGImageDestinationCreateWithData(encoded, UTType.heic.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    return encoded as Data
}

/// Both stages of the picture path, checked so that a test cannot silently reach
/// another one: the header and integrity checks accept the file, the decoder
/// returns no picture.
func assertFailsOnlyInDecoder(
    _ url: URL, file: StaticString = #filePath, line: UInt = #line
) async {
    XCTAssertNoThrow(try MediaResourceCheck.inspect(url), file: file, line: line)
    XCTAssertNoThrow(try MediaResourceCheck.inspectImport(url), file: file, line: line)
    // The smallest and the largest limit a quality profile can ask for.
    for maxPixel in [480, 8192] {
        let image = await ImageLoader.shared.image(url, maxPixel: maxPixel)
        XCTAssertNil(image, file: file, line: line)
    }
}

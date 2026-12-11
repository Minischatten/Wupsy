import Foundation
import XCTest

@testable import Wupsy

final class WSSImageRotationTests: XCTestCase {
    func testStrictManifestAndStaticDefault() throws {
        var document = WSSNativeSceneTests().document(clouds: false)
        var layer = try XCTUnwrap((document["layers"] as? [[String: Any]])?.first)
        func decode(_ animation: Any?) throws -> WSSSceneDocumentV1 {
            layer["animation"] = animation
            document["layers"] = [layer]
            return try WSSSceneDocumentV1.decode(
                data: JSONSerialization.data(withJSONObject: document))
        }

        let old = try decode(nil)
        XCTAssertNil(try old.scene().imageLayers[0].animation)
        XCTAssertFalse(String(decoding: try old.encoded(), as: UTF8.self).contains("\"animation\""))

        let valid: [String: Any] = [
            "axis": "x", "mode": "pendulum", "periodSeconds": 0.25, "direction": "negative",
            "startAngleDegrees": -180, "halfRangeDegrees": 180,
        ]
        let active = try decode(valid)
        let roundTrip = try WSSSceneDocumentV1.decode(data: active.encoded())
        XCTAssertEqual(roundTrip, active)
        XCTAssertTrue(try active.scene().isAnimated)
        XCTAssertThrowsError(try decode(NSNull()))
        for (field, invalid): (String, Any?) in [
            ("extra", true), ("axis", "Y"), ("periodSeconds", 0.249), ("periodSeconds", 301),
            ("startAngleDegrees", 181), ("halfRangeDegrees", 0), ("halfRangeDegrees", nil),
            ("halfRangeDegrees", NSNull()), ("mode", "continuous"), ("direction", "reverse"),
        ] {
            var broken = valid
            broken[field] = invalid
            XCTAssertThrowsError(try decode(broken), field)
        }
    }

    func testProductionMetalProjectionAndPremultipliedAlpha() throws {
        let helper = WSSStaticTests()
        let id = WSSAssetID(value: "quarters")
        var layer = WSSImageLayer(
            asset: id, transform: .init(center: SIMD2(4, 4), size: SIMD2(8, 8)))
        let device = try helper.device()
        let assets = WSSStaticTests.Assets(values: [
            id: .init(
                width: 2, height: 2,
                payload: .rgba8(
                    Data([
                        255, 0, 0, 128, 0, 0, 0, 0,
                        0, 255, 0, 255, 255, 255, 255, 255,
                    ])), filter: .nearest)
        ])
        func make() throws -> WSSStaticResources {
            try WSSStaticResources(
                scene: .init(width: 8, height: 8, background: SIMD3(0, 0, 1), layers: [layer]),
                assets: assets, device: device)
        }

        let staticResources = try make()
        XCTAssertFalse(staticResources.isAnimated)
        let front = try helper.render(staticResources)
        XCTAssertEqual(helper.pixel(front, 1, 1), [127, 0, 128, 255])
        XCTAssertEqual(helper.pixel(front, 6, 1), [255, 0, 0, 255])

        for axis in WSSImageRotation.Axis.allCases {
            layer.animation = WSSImageRotation()
            layer.animation?.axis = axis
            let resources = try make()
            XCTAssertTrue(resources.isAnimated)
            XCTAssertEqual(try helper.render(resources), front)
            XCTAssertEqual(try helper.render(resources, time: 8), front)
            let back = try helper.render(resources, time: 4)
            if axis != .z {
                for edge in [2.0, 6] {
                    let frame = try helper.render(resources, time: edge)
                    XCTAssertEqual(
                        frame, Data(Array(repeating: [UInt8(255), 0, 0, 255], count: 64).joined()))
                }
            }
            let mirroredX = axis == .x ? 1 : 6
            let mirroredY = axis == .y ? 1 : 6
            XCTAssertEqual(helper.pixel(back, mirroredX, mirroredY), helper.pixel(front, 1, 1))
        }

        layer.animation?.mode = .pendulum
        layer.animation?.halfRangeDegrees = 90
        let pendulum = try make()
        XCTAssertNotEqual(try helper.render(pendulum, time: 2), front)
        XCTAssertEqual(try helper.render(pendulum, time: 8), front)
        layer.opacity = 0
        XCTAssertFalse(try make().isAnimated)
        layer.opacity = 1
        layer.visible = false
        XCTAssertFalse(try make().isAnimated)
    }
}

import FlutterMacOS
import Cocoa
import XCTest

class RunnerTests: XCTestCase {

  func testExample() {
    // If you add code to the Runner application, consider adding tests here.
    // See https://developer.apple.com/documentation/xctest for more information about using XCTest.
  }

}

private class ListedScreen: NSObject {
  @objc let sourceId = "2"
  @objc let sourceType = 0
}

class GetDisplayMediaDeviceIdTests: XCTestCase {
  private typealias Lookup = @convention(block) (AnyObject, NSString?) -> AnyObject?
  private typealias Start = @convention(block) (
    AnyObject, AnyObject?, NSString?, AnyObject?, Int, AnyObject?, AnyObject?, NSString,
    AnyObject?, @escaping FlutterResult
  ) -> Void

  private var restore: [() -> Void] = []

  override func tearDown() {
    restore.reversed().forEach { $0() }
    restore = []
  }

  private func replace(_ selector: String, in plugin: AnyClass, with block: Any) throws {
    let method = try XCTUnwrap(class_getInstanceMethod(plugin, NSSelectorFromString(selector)))
    let original = method_setImplementation(method, imp_implementationWithBlock(block))
    restore.append { method_setImplementation(method, original) }
  }

  private func capture(_ video: [String: Any]) throws -> Any? {
    let type = try XCTUnwrap(NSClassFromString("FlutterWebRTCPlugin") as? NSObject.Type)
    let lookup: Lookup = { _, id in id == "2" ? ListedScreen() : nil }
    let start: Start = { _, source, id, _, _, _, _, _, _, result in
      result(source == nil ? "default screen" : "source \(id ?? "nil")")
    }
    try replace("getSourceById:", in: type, with: lookup)
    try replace(
      "startDesktopCaptureOf:sourceId:capturer:fps:mediaStream:videoSource:trackId:videoProcessing:result:",
      in: type, with: start)

    let replied = expectation(description: "getDisplayMedia")
    var reply: Any?
    let plugin = try XCTUnwrap(type.init() as? FlutterPlugin)
    plugin.handle?(
      FlutterMethodCall(
        methodName: "getDisplayMedia", arguments: ["constraints": ["video": video]])
    ) {
      reply = $0
      replied.fulfill()
    }
    wait(for: [replied], timeout: 5)
    return reply
  }

  func testStringDeviceIdSelectsTheSource() throws {
    XCTAssertEqual(try capture(["deviceId": "2"]) as? String, "source 2")
  }

  func testUnknownStringDeviceIdIsAnError() throws {
    let error = try XCTUnwrap(try capture(["deviceId": "999"]) as? FlutterError)
    XCTAssertEqual(error.code, "getDisplayMediaFailed")
    XCTAssertEqual(error.message, "No source found for id: 999")
  }

  func testInvalidExactDeviceIdIsAnError() throws {
    let error = try XCTUnwrap(try capture(["deviceId": ["exact": 2]]) as? FlutterError)
    XCTAssertEqual(error.code, "getDisplayMediaFailed")
  }

  func testInvalidDeviceIdDoesNotSelectTheDefaultScreen() throws {
    let error = try XCTUnwrap(try capture(["deviceId": 2]) as? FlutterError)
    XCTAssertEqual(error.code, "getDisplayMediaFailed")
  }

  func testExactDeviceIdSelectsTheSource() throws {
    XCTAssertEqual(try capture(["deviceId": ["exact": "2"]]) as? String, "source 2")
  }

  func testMissingOrEmptyDeviceIdSelectsTheDefaultScreen() throws {
    XCTAssertEqual(try capture([:]) as? String, "default screen")
    XCTAssertEqual(try capture(["deviceId": ""]) as? String, "default screen")
  }
}

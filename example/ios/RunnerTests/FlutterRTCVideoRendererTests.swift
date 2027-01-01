import Flutter
import WebRTC
import XCTest
import flutter_webrtc

@MainActor
final class FlutterRTCVideoRendererTests: XCTestCase {
  func testQueuedFrameCallbacksAfterRendererDisposalDoNotCrash() {
    let textures = RendererTestTextures()
    let messenger = RendererTestMessenger()
    weak var releasedRenderer: FlutterRTCVideoRenderer?

    // Release the renderer before the main queue processes the pending frame callbacks.
    autoreleasepool {
      let renderer = makeRenderer(textures: textures, messenger: messenger)
      releasedRenderer = renderer
      renderer.renderFrame(makeFrame())
      renderer.videoTrack = nil
      renderer.dispose()
    }

    XCTAssertNil(releasedRenderer, "The renderer must be released before queued callbacks run")
    drainMainQueue()
  }

  func testLiveRendererReportsFirstFrameOnlyOnce() {
    let textures = RendererTestTextures()
    let messenger = RendererTestMessenger()
    let renderer = makeRenderer(textures: textures, messenger: messenger)
    var firstFrameCount = 0
    renderer.eventSink = { event in
      if let notification = event as? [String: Any],
        notification["event"] as? String == "didFirstFrameRendered"
      {
        firstFrameCount += 1
      }
    }

    renderer.renderFrame(makeFrame())
    renderer.renderFrame(makeFrame())
    drainMainQueue()

    XCTAssertEqual(firstFrameCount, 1)
    renderer.videoTrack = nil
    renderer.dispose()
  }

  private func makeRenderer(
    textures: RendererTestTextures,
    messenger: RendererTestMessenger
  ) -> FlutterRTCVideoRenderer {
    let renderer = FlutterRTCVideoRenderer(textureRegistry: textures, messenger: messenger)!
    let factory = RTCPeerConnectionFactory()
    renderer.videoTrack = factory.videoTrack(with: factory.videoSource(), trackId: "test-video")
    return renderer
  }

  private func makeFrame() -> RTCVideoFrame {
    RTCVideoFrame(buffer: RTCI420Buffer(width: 2, height: 2), rotation: ._0, timeStampNs: 0)
  }

  private func drainMainQueue() {
    let callbacksCompleted = expectation(description: "Queued frame callbacks completed")
    DispatchQueue.main.async { callbacksCompleted.fulfill() }
    wait(for: [callbacksCompleted], timeout: 2)
  }
}

private final class RendererTestTextures: NSObject, FlutterTextureRegistry {
  private var texture: FlutterTexture?

  func register(_ texture: FlutterTexture) -> Int64 {
    self.texture = texture
    return 1
  }

  func textureFrameAvailable(_ textureId: Int64) {}

  func unregisterTexture(_ textureId: Int64) {
    texture = nil
  }
}

private final class RendererTestMessenger: NSObject, FlutterBinaryMessenger {
  private var handlers: [String: FlutterBinaryMessageHandler] = [:]

  func send(onChannel channel: String, message: Data?) {}

  func send(onChannel channel: String, message: Data?, binaryReply callback: FlutterBinaryReply?) {
    callback?(nil)
  }

  func setMessageHandlerOnChannel(
    _ channel: String,
    binaryMessageHandler handler: FlutterBinaryMessageHandler?
  ) -> FlutterBinaryMessengerConnection {
    handlers[channel] = handler
    return 1
  }

  func cleanUpConnection(_ connection: FlutterBinaryMessengerConnection) {
    handlers.removeAll()
  }
}

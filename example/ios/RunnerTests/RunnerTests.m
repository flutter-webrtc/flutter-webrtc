#import <Flutter/Flutter.h>
#import <UIKit/UIKit.h>
#import <flutter_webrtc/FlutterRTCVideoRenderer.h>
#import <XCTest/XCTest.h>

@interface RunnerTests : XCTestCase

@end

@implementation RunnerTests

- (FlutterViewController*)flutterViewController {
  for (UIScene* scene in UIApplication.sharedApplication.connectedScenes) {
    if (![scene isKindOfClass:[UIWindowScene class]]) {
      continue;
    }
    for (UIWindow* window in ((UIWindowScene*)scene).windows) {
      if ([window.rootViewController isKindOfClass:[FlutterViewController class]]) {
        return (FlutterViewController*)window.rootViewController;
      }
    }
  }
  return nil;
}

- (void)testCreatePeerConnectionReportsInvalidIceServer {
  self.continueAfterFailure = NO;

  NSString* pluginKey = @"FlutterWebRTCPlugin";
  NSPredicate* ready = [NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary* bindings) {
    return [[self flutterViewController] hasPlugin:pluginKey];
  }];
  [self waitForExpectations:@[ [[XCTNSPredicateExpectation alloc] initWithPredicate:ready
                                                                             object:nil] ]
                    timeout:60];

  id<FlutterPlugin> plugin =
      (id<FlutterPlugin>)[[self flutterViewController] valuePublishedByPlugin:pluginKey];
  XCTAssertNotNil(plugin);
  XCTAssertTrue([plugin respondsToSelector:@selector(handleMethodCall:result:)]);

  NSArray* (^invoke)(NSString*, NSDictionary*) = ^(NSString* method, NSDictionary* arguments) {
    NSMutableArray* replies = [NSMutableArray new];
    [plugin handleMethodCall:[FlutterMethodCall methodCallWithMethodName:method arguments:arguments]
                      result:^(id reply) {
                        [replies addObject:reply ?: [NSNull null]];
                      }];
    return replies;
  };

  invoke(@"initialize", @{@"options" : @{}});

  NSArray* rejected = invoke(@"createPeerConnection", @{
    @"configuration" : @{@"iceServers" : @[ @{@"url" : @"stun.l.google.com:19302"} ]},
    @"constraints" : @{}
  });
  XCTAssertEqual(rejected.count, 1);
  XCTAssertTrue([rejected.firstObject isKindOfClass:[FlutterError class]], @"%@", rejected);
  XCTAssertEqualObjects(((FlutterError*)rejected.firstObject).code, @"createPeerConnectionFailed");

  NSArray* created = invoke(@"createPeerConnection", @{
    @"configuration" : @{@"iceServers" : @[]},
    @"constraints" : @{}
  });
  XCTAssertEqual(created.count, 1);
  XCTAssertTrue([created.firstObject isKindOfClass:[NSDictionary class]], @"%@", created);
  NSString* peerConnectionId = created.firstObject[@"peerConnectionId"];
  XCTAssertNotNil(peerConnectionId);
  invoke(@"peerConnectionDispose", @{@"peerConnectionId" : peerConnectionId});
}

@end

@interface TextureRegistrySpy : NSObject <FlutterTextureRegistry>

@property(nonatomic, readonly) NSMutableArray* notifications;
@property(nonatomic) BOOL calledOffMainThread;
@property(nonatomic) BOOL calledWithBufferLocked;

@end

@implementation TextureRegistrySpy {
  __weak NSObject<FlutterTexture>* _texture;
}

- (instancetype)init {
  self = [super init];
  _notifications = [NSMutableArray array];
  return self;
}

- (void)recordCall {
  self.calledOffMainThread |= !NSThread.isMainThread;
  __weak NSObject<FlutterTexture>* texture = _texture;
  dispatch_semaphore_t copied = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    CVPixelBufferRelease([texture copyPixelBuffer]);
    dispatch_semaphore_signal(copied);
  });
  self.calledWithBufferLocked |=
      dispatch_semaphore_wait(copied, dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC)) != 0;
}

- (int64_t)registerTexture:(NSObject<FlutterTexture>*)texture {
  _texture = texture;
  return 7;
}

- (void)textureFrameAvailable:(int64_t)textureId {
  [self.notifications addObject:@(textureId)];
  [self recordCall];
}

- (void)unregisterTexture:(int64_t)textureId {
  [self recordCall];
}

@end

@interface VideoRendererTests : XCTestCase

@end

@implementation VideoRendererTests {
  TextureRegistrySpy* _registry;
  FlutterRTCVideoRenderer* _renderer;
  RTCPeerConnectionFactory* _factory;
}

- (void)setUp {
  self.continueAfterFailure = NO;
  NSPredicate* ready = [NSPredicate predicateWithBlock:^BOOL(id test, NSDictionary* bindings) {
    return [test flutterViewController] != nil;
  }];
  [self waitForExpectations:@[ [[XCTNSPredicateExpectation alloc] initWithPredicate:ready
                                                                             object:self] ]
                    timeout:60];
  _registry = [TextureRegistrySpy new];
  _factory = [RTCPeerConnectionFactory new];
  _renderer = [[FlutterRTCVideoRenderer alloc]
      initWithTextureRegistry:_registry
                    messenger:[self flutterViewController].binaryMessenger];
  _renderer.videoTrack = [_factory videoTrackWithSource:[_factory videoSource] trackId:@"video"];
}

- (void)tearDown {
  _renderer.videoTrack = nil;
  [_renderer dispose];
}

- (FlutterViewController*)flutterViewController {
  UIWindowScene* scene = (UIWindowScene*)UIApplication.sharedApplication.connectedScenes.anyObject;
  UIViewController* controller = scene.windows.firstObject.rootViewController;
  return [controller isKindOfClass:[FlutterViewController class]]
             ? (FlutterViewController*)controller
             : nil;
}

- (void)renderFrameWhileMainIsBlocked {
  FlutterRTCVideoRenderer* renderer = _renderer;
  dispatch_semaphore_t returned = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    @autoreleasepool {
      RTCVideoFrame* frame =
          [[RTCVideoFrame alloc] initWithBuffer:[[RTCI420Buffer alloc] initWithWidth:16 height:16]
                                       rotation:RTCVideoRotation_0
                                    timeStampNs:0];
      [renderer setSize:CGSizeMake(16, 16)];
      [renderer renderFrame:frame];
    }
    dispatch_semaphore_signal(returned);
  });
  dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC);
  XCTAssertEqual(dispatch_semaphore_wait(returned, deadline), 0);
}

- (void)drainMainQueue {
  XCTestExpectation* drained = [self expectationWithDescription:@"main queue drained"];
  dispatch_async(dispatch_get_main_queue(), ^{
    [drained fulfill];
  });
  [self waitForExpectations:@[ drained ] timeout:5];
}

- (void)testAnnouncesAFrameOnTheMainThreadBeforeItsEvents {
  NSMutableArray* notifications = _registry.notifications;
  _renderer.eventSink = ^(NSDictionary* event) {
    [notifications addObject:event[@"event"]];
  };
  [self renderFrameWhileMainIsBlocked];
  XCTAssertEqualObjects(notifications, @[]);
  [self drainMainQueue];
  XCTAssertEqualObjects(
      notifications, (@[
        @7, @"didTextureChangeVideoSize", @"didTextureChangeRotation", @"didFirstFrameRendered"
      ]));
  XCTAssertFalse(_registry.calledOffMainThread);
}

- (void)testCallsTheRegistryWithTheBufferUnlocked {
  [self renderFrameWhileMainIsBlocked];
  [self drainMainQueue];
  XCTAssertFalse(_registry.calledWithBufferLocked);
  [_renderer dispose];
  XCTAssertFalse(_registry.calledWithBufferLocked);
}

- (void)testAnnouncesEveryFrameThatFollowsATakenOne {
  [self renderFrameWhileMainIsBlocked];
  [self renderFrameWhileMainIsBlocked];
  _renderer.videoTrack = nil;
  [self drainMainQueue];
  XCTAssertEqual(_registry.notifications.count, 1u);

  _renderer.videoTrack = [_factory videoTrackWithSource:[_factory videoSource] trackId:@"next"];
  [self renderFrameWhileMainIsBlocked];
  [self drainMainQueue];
  XCTAssertEqual(_registry.notifications.count, 2u);
}

- (void)testDoesNotAnnounceAFrameAfterDispose {
  [self renderFrameWhileMainIsBlocked];
  [_renderer dispose];
  [self drainMainQueue];
  XCTAssertEqualObjects(_registry.notifications, @[]);
}

- (void)testDoesNotAnnounceAFrameOfAReleasedRenderer {
  __weak FlutterRTCVideoRenderer* released = _renderer;
  @autoreleasepool {
    [self renderFrameWhileMainIsBlocked];
    _renderer.videoTrack = nil;
    [_renderer dispose];
    _renderer = nil;
  }
  for (int i = 0; released != nil && i < 5000; i++) {
    usleep(1000);
  }
  XCTAssertNil(released);
  [self drainMainQueue];
  XCTAssertEqualObjects(_registry.notifications, @[]);
}

@end

@interface AddCandidateTests : XCTestCase

@end

@implementation AddCandidateTests {
  NSString* _offerer;
  NSString* _answerer;
  NSObject<FlutterPlugin>* _plugin;
}

- (NSObject<FlutterPlugin>*)registeredPlugin {
  UIWindowScene* scene = (UIWindowScene*)UIApplication.sharedApplication.connectedScenes.anyObject;
  UIViewController* controller = scene.windows.firstObject.rootViewController;
  if (![controller isKindOfClass:[FlutterViewController class]]) {
    return nil;
  }
  return (NSObject<FlutterPlugin>*)[(FlutterViewController*)controller
      valuePublishedByPlugin:@"FlutterWebRTCPlugin"];
}

- (id)invoke:(NSString*)method arguments:(NSDictionary*)arguments {
  XCTestExpectation* replied = [self expectationWithDescription:method];
  __block id reply = nil;
  [_plugin handleMethodCall:[FlutterMethodCall methodCallWithMethodName:method arguments:arguments]
                     result:^(id value) {
                       reply = value;
                       [replied fulfill];
                     }];
  [self waitForExpectations:@[ replied ] timeout:10];
  return reply;
}

- (id)addCandidate:(id)candidate sdpMid:(id)sdpMid sdpMLineIndex:(id)index to:(NSString*)connection {
  return [self invoke:@"addCandidate"
            arguments:@{
              @"peerConnectionId" : connection,
              @"candidate" :
                  @{@"candidate" : candidate, @"sdpMid" : sdpMid, @"sdpMLineIndex" : index}
            }];
}

- (void)setUp {
  self.continueAfterFailure = NO;
  NSPredicate* registered = [NSPredicate predicateWithBlock:^BOOL(id test, NSDictionary* bindings) {
    return [test registeredPlugin] != nil;
  }];
  [self waitForExpectations:@[ [[XCTNSPredicateExpectation alloc] initWithPredicate:registered
                                                                             object:self] ]
                    timeout:10];
  _plugin = [self registeredPlugin];
  XCTAssertNotNil(_plugin);
  [self invoke:@"initialize" arguments:@{@"options" : @{}}];
  NSDictionary* create = @{@"configuration" : @{@"iceServers" : @[]}, @"constraints" : @{}};
  _offerer = [self invoke:@"createPeerConnection" arguments:create][@"peerConnectionId"];
  _answerer = [self invoke:@"createPeerConnection" arguments:create][@"peerConnectionId"];
  [self invoke:@"createDataChannel"
      arguments:@{@"peerConnectionId" : _offerer, @"label" : @"t", @"dataChannelDict" : @{}}];
  NSDictionary* offer = [self invoke:@"createOffer"
                           arguments:@{@"peerConnectionId" : _offerer, @"constraints" : @{}}];
  id error = [self invoke:@"setRemoteDescription"
                arguments:@{@"peerConnectionId" : _answerer, @"description" : offer}];
  XCTAssertNil(error);
}

- (void)tearDown {
  [self invoke:@"peerConnectionDispose" arguments:@{@"peerConnectionId" : _offerer}];
  [self invoke:@"peerConnectionDispose" arguments:@{@"peerConnectionId" : _answerer}];
}

static NSString* const kHost = @"candidate:1 1 udp 2130706431 127.0.0.1 50000 typ host generation 0";

- (void)testUsesTheMLineIndexWhenSdpMidIsNull {
  XCTAssertNil([self addCandidate:kHost sdpMid:[NSNull null] sdpMLineIndex:@0 to:_answerer]);
  FlutterError* error = [self addCandidate:kHost
                                    sdpMid:[NSNull null]
                             sdpMLineIndex:@5
                                        to:_answerer];
  XCTAssertEqualObjects(error.code, @"AddIceCandidateFailed");
}

- (void)testRejectsACandidateWithoutSdpMidAndMLineIndex {
  FlutterError* error = [self addCandidate:kHost
                                    sdpMid:[NSNull null]
                             sdpMLineIndex:[NSNull null]
                                        to:_answerer];
  XCTAssertEqualObjects(error.code, @"addCandidateFailed");
  XCTAssertTrue([error.message containsString:@"sdpMid"]);
  XCTAssertTrue([error.message containsString:@"sdpMLineIndex"]);
}

- (void)testAcceptsAnEndOfCandidatesIndication {
  XCTAssertNil([self addCandidate:@"" sdpMid:@"0" sdpMLineIndex:@0 to:_answerer]);
  XCTAssertNil([self addCandidate:[NSNull null]
                           sdpMid:[NSNull null]
                    sdpMLineIndex:[NSNull null]
                               to:_answerer]);
  XCTAssertNil([self addCandidate:kHost sdpMid:@"0" sdpMLineIndex:@0 to:_answerer]);
}

- (void)testReportsAnUnknownConnectionForAnEndOfCandidatesIndication {
  FlutterError* error = [self addCandidate:[NSNull null]
                                    sdpMid:[NSNull null]
                             sdpMLineIndex:[NSNull null]
                                        to:@"missing"];
  XCTAssertEqualObjects(error.code, @"addCandidateFailed");
  XCTAssertTrue([error.message containsString:@"peerConnection not found"]);
}

@end

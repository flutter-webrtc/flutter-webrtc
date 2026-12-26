#import <Flutter/Flutter.h>
#import <UIKit/UIKit.h>
#import <XCTest/XCTest.h>
#import <objc/runtime.h>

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

@interface DataChannelStateTests : XCTestCase

@end

@implementation DataChannelStateTests

static NSInteger readyStateOpenOnceDelegateIsSet(id channel, SEL _cmd) {
  return [channel valueForKey:@"delegate"] ? 1 : 0;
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

- (void)testReportsACreatedDataChannelThatIsAlreadyOpen {
  self.continueAfterFailure = NO;
  NSPredicate* registered = [NSPredicate predicateWithBlock:^BOOL(id test, NSDictionary* bindings) {
    return [test registeredPlugin] != nil;
  }];
  [self waitForExpectations:@[ [[XCTNSPredicateExpectation alloc] initWithPredicate:registered
                                                                             object:self] ]
                    timeout:10];
  NSObject<FlutterPlugin>* plugin = [self registeredPlugin];
  XCTAssertNotNil(plugin);

  id (^invoke)(NSString*, NSDictionary*) = ^(NSString* method, NSDictionary* arguments) {
    __block id reply = nil;
    [plugin handleMethodCall:[FlutterMethodCall methodCallWithMethodName:method arguments:arguments]
                      result:^(id value) {
                        reply = value;
                      }];
    return reply;
  };
  invoke(@"initialize", @{@"options" : @{}});
  NSString* connection = invoke(@"createPeerConnection", @{
    @"configuration" : @{@"iceServers" : @[]},
    @"constraints" : @{}
  })[@"peerConnectionId"];
  XCTAssertNotNil(connection);

  Method readyState = class_getInstanceMethod(NSClassFromString(@"RTCDataChannel"),
                                              NSSelectorFromString(@"readyState"));
  XCTAssert(readyState != NULL);
  IMP original = method_setImplementation(readyState, (IMP)readyStateOpenOnceDelegateIsSet);
  NSString* flutterId = invoke(@"createDataChannel", @{
    @"peerConnectionId" : connection,
    @"label" : @"data",
    @"dataChannelDict" : @{}
  })[@"flutterId"];
  method_setImplementation(readyState, original);
  XCTAssertNotNil(flutterId);

  NSObject* peerConnection = [plugin valueForKey:@"peerConnections"][connection];
  NSObject<FlutterStreamHandler>* channel = [peerConnection valueForKey:@"dataChannels"][flutterId];
  XCTAssertNotNil(channel);
  NSMutableArray<NSDictionary*>* events = [NSMutableArray new];
  [channel onListenWithArguments:nil
                       eventSink:^(id event) {
                         [events addObject:event];
                       }];
  XCTestExpectation* drained = [self expectationWithDescription:@"main queue drained"];
  dispatch_async(dispatch_get_main_queue(), ^{
    [drained fulfill];
  });
  [self waitForExpectations:@[ drained ] timeout:10];
  invoke(@"peerConnectionDispose", @{@"peerConnectionId" : connection});

  XCTAssertEqual(events.count, 1, @"%@", events);
  XCTAssertEqualObjects(events.firstObject[@"event"], @"dataChannelStateChanged");
  XCTAssertEqualObjects(events.firstObject[@"state"], @"open");
}

@end

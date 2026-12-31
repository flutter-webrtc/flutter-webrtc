#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <Flutter/Flutter.h>
#import <UIKit/UIKit.h>
#import <XCTest/XCTest.h>

@interface AudioRouteStub : NSObject

@property(nonatomic) NSArray<NSDictionary*>* inputs;
@property(nonatomic) NSArray<NSDictionary*>* outputs;

@end

@implementation AudioRouteStub

@end

typedef NS_ENUM(NSInteger, RouteNotifications) {
  RouteNotificationsNone,
  RouteNotificationsBeforeTheCallReturns,
  RouteNotificationsAfterTheCallReturned,
};

@interface DeviceChangeTests : XCTestCase

@end

@implementation DeviceChangeTests {
  NSObject<FlutterPlugin, FlutterStreamHandler>* _plugin;
  FlutterEventSink _originalSink;
  AudioRouteStub* _route;
  RouteNotifications _notifications;
  int _events;
  void (^_onDeviceChange)(void);
}

- (NSObject<FlutterPlugin, FlutterStreamHandler>*)registeredPlugin {
  UIWindowScene* scene = (UIWindowScene*)UIApplication.sharedApplication.connectedScenes.anyObject;
  UIViewController* controller = scene.windows.firstObject.rootViewController;
  if (![controller isKindOfClass:[FlutterViewController class]]) {
    return nil;
  }
  return (NSObject<FlutterPlugin, FlutterStreamHandler>*)[(FlutterViewController*)controller
      valuePublishedByPlugin:@"FlutterWebRTCPlugin"];
}

- (void)invoke:(NSString*)method arguments:(NSDictionary*)arguments {
  [_plugin handleMethodCall:[FlutterMethodCall methodCallWithMethodName:method arguments:arguments]
                     result:^(id value){
                     }];
}

- (void)setCategory:(NSString*)category {
  [self invoke:@"setAppleAudioConfiguration"
      arguments:@{@"configuration" : @{@"appleAudioCategory" : category}}];
}

- (void)enableSpeaker:(BOOL)enable {
  [self invoke:@"enableSpeakerphone" arguments:@{@"enable" : @(enable)}];
  if (_notifications == RouteNotificationsAfterTheCallReturned) {
    [self postSpeakerNotifications];
  }
}

- (void)setUp {
  self.continueAfterFailure = NO;
  NSPredicate* registered = [NSPredicate predicateWithBlock:^BOOL(id test, NSDictionary* bindings) {
    return [test registeredPlugin] != nil;
  }];
  [self waitForExpectations:@[ [[XCTNSPredicateExpectation alloc] initWithPredicate:registered
                                                                             object:self] ]
                    timeout:60];
  _plugin = [self registeredPlugin];
  _originalSink = [_plugin valueForKey:@"eventSink"];
  [self setCategory:@"playAndRecord"];
}

- (void)tearDown {
  _onDeviceChange = nil;
  [self drainMainQueue];
  [_plugin setValue:_originalSink forKey:@"eventSink"];
}

- (void)startListening {
  _events = 0;
  __weak DeviceChangeTests* weakSelf = self;
  [_plugin onListenWithArguments:nil
                       eventSink:^(NSDictionary* event) {
                         [weakSelf didReceive:event];
                       }];
}

- (void)didReceive:(NSDictionary*)event {
  if (![event[@"event"] isEqual:@"onDeviceChange"]) {
    return;
  }
  _events++;
  if (_onDeviceChange != nil && _events < 50) {
    _onDeviceChange();
  }
}

- (void)stub:(SEL)selector with:(id)block {
  Method method = class_getInstanceMethod([AVAudioSession class], selector);
  IMP original = method_setImplementation(method, imp_implementationWithBlock(block));
  [self addTeardownBlock:^{
    method_setImplementation(method, original);
  }];
}

// The simulator has no receiver and never posts a route change.
- (void)stubRouteWithOutput:(NSString*)output {
  _route = [self routeWithOutput:output];
  __weak DeviceChangeTests* weakSelf = self;
  [self stub:@selector(currentRoute)
        with:^(id session) {
          DeviceChangeTests* test = weakSelf;
          return test != nil ? test->_route : nil;
        }];
  [self stub:@selector(overrideOutputAudioPort:error:)
        with:^BOOL(id session, AVAudioSessionPortOverride port, NSError** error) {
          DeviceChangeTests* test = weakSelf;
          test->_route = [test
              routeWithOutput:port == AVAudioSessionPortOverrideSpeaker ? @"Speaker" : @"Receiver"];
          if (test->_notifications == RouteNotificationsBeforeTheCallReturns) {
            [test postSpeakerNotifications];
          }
          return YES;
        }];
}

- (AudioRouteStub*)routeWithOutput:(NSString*)output {
  AudioRouteStub* route = [AudioRouteStub new];
  route.inputs = @[ @{@"UID" : @"Microphone"} ];
  route.outputs = @[ @{@"UID" : output} ];
  return route;
}

- (void)postSpeakerNotifications {
  [self post:AVAudioSessionRouteChangeReasonCategoryChange];
  [self post:AVAudioSessionRouteChangeReasonOverride];
}

- (void)post:(AVAudioSessionRouteChangeReason)reason {
  dispatch_semaphore_t posted = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    [NSNotificationCenter.defaultCenter postNotificationName:AVAudioSessionRouteChangeNotification
                                                      object:AVAudioSession.sharedInstance
                                                    userInfo:@{
                                                      AVAudioSessionRouteChangeReasonKey : @(reason)
                                                    }];
    dispatch_semaphore_signal(posted);
  });
  dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC);
  XCTAssertEqual(dispatch_semaphore_wait(posted, deadline), 0);
}

- (void)drainMainQueue {
  // An event is posted from a block that is itself on the main queue.
  for (int i = 0; i < 2; i++) {
    XCTestExpectation* drained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{
      [drained fulfill];
    });
    [self waitForExpectations:@[ drained ] timeout:5];
  }
}

- (int)eventsAfter:(void (^)(void))action {
  _events = 0;
  action();
  [self drainMainQueue];
  return _events;
}

- (int)eventsWhileHandling:(void (^)(void))handler after:(void (^)(void))action {
  _events = 0;
  _onDeviceChange = handler;
  action();
  XCTestExpectation* settled = [self expectationWithDescription:@"settled"];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
    [settled fulfill];
  });
  [self waitForExpectations:@[ settled ] timeout:10];
  _onDeviceChange = nil;
  return _events;
}

- (void)testStaysSilentWhenTheHandlerSetsTheSpeakerAgain {
  [self startListening];
  int events = [self
      eventsWhileHandling:^{
        [self enableSpeaker:YES];
      }
      after:^{
        [self enableSpeaker:YES];
      }];
  XCTAssertEqual(events, 0);
}

- (void)verifySpeakerChangesWith:(RouteNotifications)notifications {
  [self stubRouteWithOutput:@"Receiver"];
  _notifications = notifications;
  [self startListening];
  for (NSNumber* enable in @[ @YES, @NO ]) {
    XCTAssertEqual([self eventsAfter:^{
                     [self enableSpeaker:enable.boolValue];
                   }],
                   1);
    XCTAssertEqual([self eventsAfter:^{
                     [self enableSpeaker:enable.boolValue];
                   }],
                   0);
  }
  int events = [self
      eventsWhileHandling:^{
        [self enableSpeaker:YES];
      }
      after:^{
        [self enableSpeaker:YES];
      }];
  XCTAssertEqual(events, 1);
}

- (void)testReportsASpeakerChangeOnceWithoutNotifications {
  [self verifySpeakerChangesWith:RouteNotificationsNone];
}

- (void)testReportsASpeakerChangeOnceWhenNotifiedDuringTheCall {
  [self verifySpeakerChangesWith:RouteNotificationsBeforeTheCallReturns];
}

- (void)testReportsASpeakerChangeOnceWhenNotifiedAfterTheCall {
  [self verifySpeakerChangesWith:RouteNotificationsAfterTheCallReturned];
}

- (void)testReportsACategoryChangeOnlyWhenItMovesTheRoute {
  [self setCategory:@"soloAmbient"];
  [self startListening];
  XCTAssertEqual([self eventsAfter:^{
                   [self setCategory:@"playAndRecord"];
                   [self post:AVAudioSessionRouteChangeReasonCategoryChange];
                 }],
                 1);
  XCTAssertEqual([self eventsAfter:^{
                   [self setCategory:@"playAndRecord"];
                   [self post:AVAudioSessionRouteChangeReasonCategoryChange];
                 }],
                 0);
}

- (void)testReportsOtherRouteChangesOnce {
  [self stubRouteWithOutput:@"Receiver"];
  [self startListening];
  XCTAssertEqual([self eventsAfter:^{
                   self->_route = [self routeWithOutput:@"Headphones"];
                   [self post:AVAudioSessionRouteChangeReasonNewDeviceAvailable];
                   [self post:AVAudioSessionRouteChangeReasonCategoryChange];
                 }],
                 1);
  XCTAssertEqual([self eventsAfter:^{
                   self->_route = [self routeWithOutput:@"Receiver"];
                   [self post:AVAudioSessionRouteChangeReasonOldDeviceUnavailable];
                 }],
                 1);
  XCTAssertEqual([self eventsAfter:^{
                   [self invoke:@"selectAudioOutput" arguments:@{@"deviceId" : @"Speaker"}];
                   [self post:AVAudioSessionRouteChangeReasonOverride];
                 }],
                 1);
  XCTAssertEqual([self eventsAfter:^{
                   self->_route.inputs = @[ @{@"UID" : @"Headset microphone"} ];
                   [self post:AVAudioSessionRouteChangeReasonOverride];
                 }],
                 1);
  XCTAssertEqual([self eventsAfter:^{
                   AudioRouteStub* route = self->_route;
                   self->_route = [self routeWithOutput:@"Receiver"];
                   [self post:AVAudioSessionRouteChangeReasonCategoryChange];
                   self->_route = route;
                   [self post:AVAudioSessionRouteChangeReasonCategoryChange];
                 }],
                 0);
  XCTAssertEqual([self eventsAfter:^{
                   self->_route = [self routeWithOutput:@"Receiver"];
                   [self post:AVAudioSessionRouteChangeReasonRouteConfigurationChange];
                 }],
                 0);
}

- (void)testCancelDropsAPendingSpeakerEvent {
  [self stubRouteWithOutput:@"Receiver"];
  [self startListening];
  [self enableSpeaker:YES];
  [_plugin onCancelWithArguments:nil];
  [self drainMainQueue];
  XCTAssertEqual(_events, 0);
}

- (void)testQueuedPlugNotificationDoesNotReachANewListener {
  [self startListening];
  [self post:AVAudioSessionRouteChangeReasonNewDeviceAvailable];
  [_plugin onCancelWithArguments:nil];
  [self startListening];
  [self drainMainQueue];
  XCTAssertEqual(_events, 0);
}

- (void)testReportsEveryDevicePluggedInOrOut {
  [self stubRouteWithOutput:@"Speaker"];
  [self startListening];
  XCTAssertEqual([self eventsAfter:^{
                   [self post:AVAudioSessionRouteChangeReasonNewDeviceAvailable];
                 }],
                 1);
  XCTAssertEqual([self eventsAfter:^{
                   [self post:AVAudioSessionRouteChangeReasonOldDeviceUnavailable];
                 }],
                 1);
  XCTAssertEqual([self eventsAfter:^{
                   [self post:AVAudioSessionRouteChangeReasonNewDeviceAvailable];
                   [self post:AVAudioSessionRouteChangeReasonOldDeviceUnavailable];
                 }],
                 2);
}

- (void)testStopsWhenTheHandlerSetsTheSpeakerAfterADeviceIsPluggedIn {
  [self stubRouteWithOutput:@"Receiver"];
  _notifications = RouteNotificationsBeforeTheCallReturns;
  [self startListening];
  int events = [self
      eventsWhileHandling:^{
        [self enableSpeaker:YES];
      }
      after:^{
        self->_route = [self routeWithOutput:@"Headphones"];
        [self post:AVAudioSessionRouteChangeReasonNewDeviceAvailable];
      }];
  XCTAssertEqual(events, 2);
}

- (void)testReportsAnInputThatBecomesAvailableWithoutMovingTheRoute {
  NSDictionary* microphone = @{@"UID" : @"Microphone"};
  __block NSArray* available = @[ microphone ];
  [self stubRouteWithOutput:@"Speaker"];
  [self stub:@selector(availableInputs)
        with:^(id session) {
          return available;
        }];
  [self startListening];
  for (NSArray* inputs in @[ @[ microphone, @{@"UID" : @"Headset"} ], @[ microphone ] ]) {
    XCTAssertEqual([self eventsAfter:^{
                     available = inputs;
                     [self post:AVAudioSessionRouteChangeReasonCategoryChange];
                     [self post:AVAudioSessionRouteChangeReasonCategoryChange];
                   }],
                   1);
  }
}

@end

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

#import <Flutter/Flutter.h>
#import <UIKit/UIKit.h>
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

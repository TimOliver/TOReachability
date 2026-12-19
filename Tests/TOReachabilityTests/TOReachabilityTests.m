//
//  TOReachabilityTests.m
//
//  Copyright 2019-2026 Timothy Oliver. All rights reserved.
//

#import <XCTest/XCTest.h>
@import TOReachability;

// Internal hook used to simulate network changes without relying on the machine's real network state.
@interface TOReachability (Testing)
- (void)_simulatePathUpdateWithReachable:(BOOL)reachable
                        usesLocalNetwork:(BOOL)usesLocalNetwork
                            usesCellular:(BOOL)usesCellular;
@end

// Cellular is only reported on platforms with cellular modems; elsewhere it counts as a local connection.
#if (TARGET_OS_OSX || TARGET_OS_MACCATALYST || TARGET_OS_TV || TARGET_OS_VISION)
static const BOOL TOReachabilityTestsSupportCellular = NO;
#else
static const BOOL TOReachabilityTestsSupportCellular = YES;
#endif

// -------------------------------------------------------------

/// A listener that unsubscribes itself the first time it is told about a change.
@interface TOReachabilitySelfRemovingListener : NSObject <TOReachabilityDelegate>
@property (nonatomic, assign) NSInteger callCount;
@end

@implementation TOReachabilitySelfRemovingListener
- (void)reachability:(TOReachability *)reachability didChangeStatusTo:(TOReachabilityStatus)status fromStatus:(TOReachabilityStatus)fromStatus
{
    self.callCount++;
    [reachability removeListener:self];
}
@end

// -------------------------------------------------------------

@interface TOReachabilityTests : XCTestCase <TOReachabilityDelegate>

@property (nonatomic, strong) XCTestExpectation *delegateExpectation;

@end

@implementation TOReachabilityTests

#pragma mark - Helpers

/// Lets the main queue run for the given time, so any pending callbacks have a chance to arrive.
- (void)waitForMainQueueWithTimeout:(NSTimeInterval)timeout
{
    XCTestExpectation *expectation = [[XCTestExpectation alloc] initWithDescription:@"Main queue drained"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [expectation fulfill];
    });
    [self waitForExpectations:@[expectation] timeout:timeout + 5.0];
}

- (TOReachabilityStatus)expectedCellularStatus
{
    return TOReachabilityTestsSupportCellular ? TOReachabilityStatusAvailableOnCellular : TOReachabilityStatusAvailableOnLocalNetwork;
}

#pragma mark - Starting

- (void)testSetupAndRun
{
    XCTestExpectation *expectation = [[XCTestExpectation alloc] initWithDescription:@"Set up and run"];

    TOReachability *reachability = [TOReachability new];
    XCTAssertNotNil(reachability);
    XCTAssertFalse(reachability.running);

    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        [expectation fulfill];
    };
    XCTAssertTrue([reachability start]);

    [self waitForExpectations:@[expectation] timeout:5.0];

    XCTAssertTrue(reachability.running);
}

- (void)testInitialStatusArrivesOnMainThread
{
    XCTestExpectation *expectation = [[XCTestExpectation alloc] initWithDescription:@"Initial status on main thread"];

    TOReachability *reachability = [TOReachability new];
    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        XCTAssertTrue(NSThread.isMainThread);
        XCTAssertEqual(oldStatus, TOReachabilityStatusNotAvailable);
        XCTAssertEqual(reachability.status, newStatus);
        [expectation fulfill];
    };
    [reachability start];

    [self waitForExpectations:@[expectation] timeout:5.0];
}

- (void)testStartOnQueueDeliversOnThatQueue
{
    static void *queueKey = &queueKey;
    dispatch_queue_t queue = dispatch_queue_create("dev.tim.TOReachabilityTests", DISPATCH_QUEUE_SERIAL);
    dispatch_queue_set_specific(queue, queueKey, queueKey, NULL);

    XCTestExpectation *expectation = [[XCTestExpectation alloc] initWithDescription:@"Status on custom queue"];

    TOReachability *reachability = [TOReachability new];
    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        XCTAssertEqual(dispatch_get_specific(queueKey), queueKey);
        [expectation fulfill];
    };
    XCTAssertTrue([reachability startOnQueue:queue]);

    [self waitForExpectations:@[expectation] timeout:5.0];
    [reachability stop];
}

- (void)testNotificationBroadcast
{
    TOReachability *reachability = [TOReachability new];

    reachability.broadcastsNotifications = YES;
    XCTAssertNotNil(reachability);

    XCTNSNotificationExpectation *expectation = [[XCTNSNotificationExpectation alloc] initWithName:TOReachabilityStatusChangedNotification object:reachability];
    expectation.handler = ^BOOL(NSNotification *notification) {
        XCTAssertTrue(NSThread.isMainThread);
        return YES;
    };
    [reachability start];

    [self waitForExpectations:@[expectation] timeout:5.0];
}

- (void)testNoNotificationUnlessEnabled
{
    TOReachability *reachability = [TOReachability new];
    XCTAssertFalse(reachability.broadcastsNotifications);

    XCTNSNotificationExpectation *expectation = [[XCTNSNotificationExpectation alloc] initWithName:TOReachabilityStatusChangedNotification object:reachability];
    expectation.inverted = YES;
    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:YES usesCellular:NO];

    [self waitForExpectations:@[expectation] timeout:0.2];
}

- (void)testSharedReachabilityBroadcastsNotifications
{
    TOReachability *shared = [TOReachability sharedReachability];
    XCTAssertNotNil(shared);
    XCTAssertEqual(shared, [TOReachability sharedReachability]);
    XCTAssertTrue(shared.broadcastsNotifications);
}

- (void)testVersionSymbolsAreDefined
{
    XCTAssertGreaterThan(TOReachabilityVersionNumber, 0.0);
    XCTAssertGreaterThan(strlen((const char *)TOReachabilityVersionString), 0);
}

#pragma mark - Lifecycle

- (void)testNoCallbacksAfterStop
{
    TOReachability *reachability = [TOReachability new];
    __block NSInteger callCount = 0;
    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        callCount++;
    };

    [reachability start];
    [reachability stop];
    [self waitForMainQueueWithTimeout:0.5];

    XCTAssertEqual(callCount, 0);
    XCTAssertFalse(reachability.running);
    XCTAssertEqual(reachability.status, TOReachabilityStatusNotAvailable);
}

- (void)testStartingTwiceDeliversOneInitialStatus
{
    TOReachability *reachability = [TOReachability new];
    __block NSInteger callCount = 0;
    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        callCount++;
    };

    [reachability start];
    [reachability start];
    [self waitForMainQueueWithTimeout:0.5];

    XCTAssertEqual(callCount, 1);
    XCTAssertTrue(reachability.running);
}

- (void)testRestartAfterStopDeliversStatusAgain
{
    TOReachability *reachability = [TOReachability new];
    __block XCTestExpectation *expectation = [[XCTestExpectation alloc] initWithDescription:@"First start"];
    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        [expectation fulfill];
    };

    [reachability start];
    [self waitForExpectations:@[expectation] timeout:5.0];

    [reachability stop];
    XCTAssertFalse(reachability.running);

    expectation = [[XCTestExpectation alloc] initWithDescription:@"Second start"];
    [reachability start];
    [self waitForExpectations:@[expectation] timeout:5.0];
    XCTAssertTrue(reachability.running);
}

- (void)testStopIsSafeWhenNotRunning
{
    TOReachability *reachability = [TOReachability new];
    XCTAssertNoThrow([reachability stop]);
    XCTAssertNoThrow([reachability stop]);
    XCTAssertFalse(reachability.running);
}

- (void)testRunningInstanceIsReleased
{
    __weak TOReachability *weakReachability = nil;
    @autoreleasepool {
        TOReachability *reachability = [TOReachability new];
        reachability.statusChangedHandler = ^(TOReachability *reachability,
                                              TOReachabilityStatus newStatus,
                                              TOReachabilityStatus oldStatus) {};
        [reachability start];
        weakReachability = reachability;
    }

    // Let any pending update arrive, which must not crash or keep the object alive
    [self waitForMainQueueWithTimeout:0.5];
    XCTAssertNil(weakReachability);
}

- (void)testRunningHostInstanceIsReleased
{
    __weak TOReachability *weakReachability = nil;
    @autoreleasepool {
        TOReachability *reachability = [[TOReachability alloc] initWithHostName:@"localhost"];
        [reachability start];
        weakReachability = reachability;
    }

    [self waitForMainQueueWithTimeout:0.5];
    XCTAssertNil(weakReachability);
}

#pragma mark - Status Mapping

- (void)testCellularConnection
{
    TOReachability *reachability = [TOReachability new];
    XCTAssertNotNil(reachability);

    XCTestExpectation *expectation = [[XCTestExpectation alloc] initWithDescription:@"Reachability Dedicated Stable Cellular"];

    TOReachabilityStatus expectedStatus = [self expectedCellularStatus];
    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        if (newStatus == expectedStatus) {
            [expectation fulfill];
        }
    };
    [reachability start];

    // Force trigger the internal callback method, simulating cellular
    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:NO usesCellular:YES];

    [self waitForExpectations:@[expectation] timeout:1.0f];
}

- (void)testWiFiOnlyConnection
{
    TOReachability *reachability = [TOReachability new];
    reachability.requiresLocalNetworkConnection = YES;
    XCTAssertNotNil(reachability);

    // When cellular is supported, a cellular-only connection must be reported as not available
    TOReachabilityStatus expectedStatus = TOReachabilityTestsSupportCellular ? TOReachabilityStatusNotAvailable : TOReachabilityStatusAvailableOnLocalNetwork;

    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:NO usesCellular:YES];
    XCTAssertEqual(reachability.status, expectedStatus);

    // Wi-Fi is still fine
    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:YES usesCellular:YES];
    XCTAssertEqual(reachability.status, TOReachabilityStatusAvailableOnLocalNetwork);
}

- (void)testHostNameConnection
{
    TOReachability *reachability = [[TOReachability alloc] initWithHostName:@"www.tim.dev"];
    XCTAssertNotNil(reachability);

    XCTestExpectation *expectation = [[XCTestExpectation alloc] initWithDescription:@"Reachability Host Name Only"];

    TOReachabilityStatus expectedStatus = [self expectedCellularStatus];
    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        if (newStatus == expectedStatus) {
            [expectation fulfill];
        }
    };
    [reachability start];

    // Force trigger the internal callback method, simulating cellular
    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:NO usesCellular:YES];

    [self waitForExpectations:@[expectation] timeout:1.0f];
}

- (void)testEmptyHostNameIsRejected
{
    XCTAssertNil([[TOReachability alloc] initWithHostName:@""]);
}

- (void)testHostNameDeliversStatus
{
    TOReachability *reachability = [[TOReachability alloc] initWithHostName:@"localhost"];
    XCTestExpectation *expectation = [[XCTestExpectation alloc] initWithDescription:@"Host status delivered"];
    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        XCTAssertTrue(NSThread.isMainThread);
        [expectation fulfill];
    };
    [reachability start];

    [self waitForExpectations:@[expectation] timeout:10.0];
    [reachability stop];
}

- (void)testUnresolvableHostIsNotReachable
{
    // The .invalid top-level domain is reserved and never resolves, so this holds whether or not we're online.
    TOReachability *reachability = [[TOReachability alloc] initWithHostName:@"tor-tests.invalid"];
    XCTestExpectation *expectation = [[XCTestExpectation alloc] initWithDescription:@"Unresolvable host"];
    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        XCTAssertEqual(newStatus, TOReachabilityStatusNotAvailable);
        [expectation fulfill];
    };
    [reachability start];

    [self waitForExpectations:@[expectation] timeout:10.0];
    XCTAssertFalse(reachability.reachable);
    [reachability stop];
}

- (void)testStatusMapping
{
    TOReachability *reachability = [TOReachability new];

    [reachability _simulatePathUpdateWithReachable:NO usesLocalNetwork:YES usesCellular:YES];
    XCTAssertEqual(reachability.status, TOReachabilityStatusNotAvailable);

    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:YES usesCellular:NO];
    XCTAssertEqual(reachability.status, TOReachabilityStatusAvailableOnLocalNetwork);

    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:NO usesCellular:YES];
    XCTAssertEqual(reachability.status, [self expectedCellularStatus]);

    // Wi-Fi or Ethernet wins when cellular is also available
    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:YES usesCellular:YES];
    XCTAssertEqual(reachability.status, TOReachabilityStatusAvailableOnLocalNetwork);

    // Other interfaces (eg, a VPN or loopback) count as a local connection
    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:NO usesCellular:NO];
    XCTAssertEqual(reachability.status, TOReachabilityStatusAvailableOnLocalNetwork);
}

- (void)testOnlyChangesAreDeliveredAfterInitialStatus
{
    TOReachability *reachability = [TOReachability new];
    NSMutableArray<NSArray<NSNumber *> *> *changes = [NSMutableArray array];
    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        [changes addObject:@[@(oldStatus), @(newStatus)]];
    };

    [reachability _simulatePathUpdateWithReachable:NO usesLocalNetwork:NO usesCellular:NO];
    [reachability _simulatePathUpdateWithReachable:NO usesLocalNetwork:NO usesCellular:NO];
    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:YES usesCellular:NO];
    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:YES usesCellular:NO];

    NSArray *expected = @[@[@(TOReachabilityStatusNotAvailable), @(TOReachabilityStatusNotAvailable)],
                          @[@(TOReachabilityStatusNotAvailable), @(TOReachabilityStatusAvailableOnLocalNetwork)]];
    XCTAssertEqualObjects(changes, expected);
}

- (void)testConvenienceProperties
{
    TOReachability *reachability = [TOReachability new];
    XCTAssertNotNil(reachability);
    XCTAssertFalse(reachability.reachable);

    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:NO usesCellular:YES];
    XCTAssertEqual(reachability.reachableOnCellular, TOReachabilityTestsSupportCellular);
    XCTAssertTrue(reachability.reachable);

    [reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:YES usesCellular:NO];
    XCTAssertTrue(reachability.reachableOnLocalNetwork);
    XCTAssertFalse(reachability.reachableOnCellular);
    XCTAssertTrue(reachability.reachable);

    [reachability _simulatePathUpdateWithReachable:NO usesLocalNetwork:NO usesCellular:NO];
    XCTAssertFalse(reachability.reachable);
    XCTAssertFalse(reachability.reachableOnLocalNetwork);
    XCTAssertFalse(reachability.reachableOnCellular);
}

#pragma mark - Delegates and Listeners

- (void)testDelegate
{
    TOReachability *reachability = [[TOReachability alloc] init];
    reachability.requiresLocalNetworkConnection = YES;

    XCTAssertNotNil(reachability);

    self.delegateExpectation = [[XCTestExpectation alloc] initWithDescription:@"Delegate successfully called"];

    reachability.delegate = self;
    [reachability start];

    [self waitForExpectations:@[self.delegateExpectation] timeout:5.0f];
}

- (void)testListeners
{
    TOReachability *reachability = [[TOReachability alloc] init];
    reachability.requiresLocalNetworkConnection = YES;

    XCTAssertNotNil(reachability);
    XCTAssertEqual(reachability.listeners.count, 0);

    self.delegateExpectation = [[XCTestExpectation alloc] initWithDescription:@"Listener successfully called"];

    [reachability addListener:self];
    XCTAssertEqual(reachability.listeners.count, 1);

    [reachability removeListener:self];
    XCTAssertEqual(reachability.listeners.count, 0);

    [reachability addListener:self];
    XCTAssertEqual(reachability.listeners.count, 1);

    [reachability start];

    [self waitForExpectations:@[self.delegateExpectation] timeout:5.0f];
}

- (void)testListenerCanRemoveItselfDuringCallback
{
    TOReachability *reachability = [TOReachability new];
    TOReachabilitySelfRemovingListener *listener = [TOReachabilitySelfRemovingListener new];
    [reachability addListener:listener];

    XCTAssertNoThrow([reachability _simulatePathUpdateWithReachable:YES usesLocalNetwork:YES usesCellular:NO]);
    XCTAssertEqual(listener.callCount, 1);
    XCTAssertEqual(reachability.listeners.count, 0);
}

- (void)testListenersAreHeldWeakly
{
    TOReachability *reachability = [TOReachability new];
    @autoreleasepool {
        TOReachabilitySelfRemovingListener *listener = [TOReachabilitySelfRemovingListener new];
        [reachability addListener:listener];
        XCTAssertEqual(reachability.listeners.count, 1);
    }
    XCTAssertEqual(reachability.listeners.count, 0);
}

#pragma mark - TOReachabilityDelegate

- (void)reachability:(TOReachability *)reachability didChangeStatusTo:(TOReachabilityStatus)status fromStatus:(TOReachabilityStatus)fromStatus
{
    XCTAssertTrue(NSThread.isMainThread);
    [self.delegateExpectation fulfill];
}

@end

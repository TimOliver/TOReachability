//
//  TOReachabilityTests.m
//
//  Copyright 2019-2026 Timothy Oliver. All rights reserved.
//

#import <XCTest/XCTest.h>
@import TOReachability;

// Internal hooks used to simulate network changes without relying on the machine's real network state.
@interface TOReachability (Testing)
- (void)_triggerCallbackWithCellular:(BOOL)cellular wifi:(BOOL)wifi;
@end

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

- (void)testSetupAndRun
{
    XCTestExpectation *expection = [[XCTestExpectation alloc] initWithDescription:@"Set up and run"];

    TOReachability *reachability = [TOReachability new];

    XCTAssertNotNil(reachability);

    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        [expection fulfill];
    };
    [reachability start];

    [self waitForExpectations:@[expection] timeout:1.0f];

    XCTAssertTrue(reachability.running);
}

- (void)testNotificationBroadcast
{
    TOReachability *reachability = [TOReachability new];

    reachability.broadcastsNotifications = YES;
    XCTAssertNotNil(reachability);

    XCTNSNotificationExpectation *expectation = [[XCTNSNotificationExpectation alloc] initWithName:TOReachabilityStatusChangedNotification object:reachability];
    [reachability start];

    [self waitForExpectations:@[expectation] timeout:1.0f];
}

- (void)testCellularConnection
{
    TOReachability *reachability = [TOReachability new];
    XCTAssertNotNil(reachability);

    XCTestExpectation *expection = [[XCTestExpectation alloc] initWithDescription:@"Reachability Dedicated Stable Cellular"];

    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        [expection fulfill];
    };
    [reachability start];

    // Force trigger the internal callback method, simulating cellular
    [reachability _triggerCallbackWithCellular:YES wifi:NO];

    [self waitForExpectations:@[expection] timeout:1.0f];
}

- (void)testWiFiOnlyConnection
{
    TOReachability *reachability = [TOReachability new];
    reachability.requiresLocalNetworkConnection = YES;
    XCTAssertNotNil(reachability);

    // This test will be a failure if triggering a simulated cellular signal changes the status to cellular
    XCTestExpectation *expection = [[XCTestExpectation alloc] initWithDescription:@"Reachability WiFi Only"];

    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        if (newStatus == TOReachabilityStatusNotAvailable) {
            [expection fulfill];
        }
    };
    [reachability start];

    // Force trigger the internal callback method, simulating cellular
    [reachability _triggerCallbackWithCellular:YES wifi:NO];

    [self waitForExpectations:@[expection] timeout:1.0f];
}

- (void)testHostNameConnection
{
    TOReachability *reachability = [[TOReachability alloc] initWithHostName:@"www.tim.dev"];
    XCTAssertNotNil(reachability);

    // This test will be a failure if triggering a simulated cellular signal changes the status to cellular
    XCTestExpectation *expection = [[XCTestExpectation alloc] initWithDescription:@"Reachability Host Name Only"];

    reachability.statusChangedHandler = ^(TOReachability *reachability,
                                          TOReachabilityStatus newStatus,
                                          TOReachabilityStatus oldStatus) {
        if (newStatus == TOReachabilityStatusAvailableOnCellular) {
            [expection fulfill];
        }
    };
    [reachability start];

    // Force trigger the internal callback method, simulating cellular
    [reachability _triggerCallbackWithCellular:YES wifi:NO];

    [self waitForExpectations:@[expection] timeout:1.0f];
}

- (void)testConvenienceProperties {
    TOReachability *reachability = [TOReachability new];
    XCTAssertNotNil(reachability);

    [reachability _triggerCallbackWithCellular:YES wifi:NO];
    XCTAssertTrue(reachability.reachableOnCellular);

    [reachability _triggerCallbackWithCellular:NO wifi:YES];
    XCTAssertTrue(reachability.reachableOnLocalNetwork);

    [reachability _triggerCallbackWithCellular:YES wifi:YES];
    XCTAssertTrue(reachability.reachable);
}

- (void)testDelegate
{
    TOReachability *reachability = [[TOReachability alloc] init];
    reachability.requiresLocalNetworkConnection = YES;

    XCTAssertNotNil(reachability);

    self.delegateExpectation = [[XCTestExpectation alloc] initWithDescription:@"Delegate successfully called"];

    reachability.delegate = self;
    [reachability start];

    [self waitForExpectations:@[self.delegateExpectation] timeout:1.0f];
}

- (void)testListeners
{
    TOReachability *reachability = [[TOReachability alloc] init];
    reachability.requiresLocalNetworkConnection = YES;

    XCTAssertNotNil(reachability);

    self.delegateExpectation = [[XCTestExpectation alloc] initWithDescription:@"Listener successfully called"];

    [reachability addListener:self];
    XCTAssertEqual(reachability.listeners.count, 1);

    [reachability removeListener:self];
    XCTAssertEqual(reachability.listeners.count, 0);

    [reachability addListener:self];
    XCTAssertEqual(reachability.listeners.count, 1);

    [reachability start];

    [self waitForExpectations:@[self.delegateExpectation] timeout:1.0f];
}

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

#pragma mark - Listeners

- (void)testListenerCanRemoveItselfDuringCallback
{
    TOReachability *reachability = [TOReachability new];
    TOReachabilitySelfRemovingListener *listener = [TOReachabilitySelfRemovingListener new];
    [reachability addListener:listener];

    XCTAssertNoThrow([reachability _triggerCallbackWithCellular:NO wifi:YES]);
    XCTAssertEqual(listener.callCount, 1);
    XCTAssertEqual(reachability.listeners.count, 0);
}

#pragma mark - TOReachabilityDelegate

- (void)reachability:(TOReachability *)reachability didChangeStatusTo:(TOReachabilityStatus)status fromStatus:(TOReachabilityStatus)fromStatus
{
    [self.delegateExpectation fulfill];
}

@end

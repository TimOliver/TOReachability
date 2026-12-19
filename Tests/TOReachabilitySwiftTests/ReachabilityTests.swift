//
//  ReachabilityTests.swift
//
//  Copyright 2019-2026 Timothy Oliver. All rights reserved.
//

import XCTest
import TOReachability


class ReachabilityTests: XCTestCase {

    func testSwiftSetupAndRun() throws {
        let expectation = XCTestExpectation(description: "Set up and run")
        let reachability = Reachability()

        reachability.statusChangedHandler = { _, _, _ in
            expectation.fulfill()
        }
        reachability.start()

        wait(for: [expectation], timeout: 1.0)

        XCTAssertTrue(reachability.isRunning)
    }

    func testNotificationBroadcast() throws {
        let reachability = Reachability()

        reachability.broadcastsNotifications = true
        XCTAssertNotNil(reachability)

        let expectation = XCTNSNotificationExpectation(name: NSNotification.Name(rawValue: Reachability.StatusChangedNotification), object: reachability)
        reachability.start()

        wait(for: [expectation], timeout: 1.0)
    }

    func testSwiftConvenienceProperties() throws {
        let reachability = Reachability()
        XCTAssertFalse(reachability.isRunning)
        XCTAssertFalse(reachability.isReachable)
        XCTAssertFalse(reachability.isReachableOnLocalNetwork)
        XCTAssertFalse(reachability.isReachableOnCellular)
        XCTAssertEqual(reachability.status, .notAvailable)
    }
}

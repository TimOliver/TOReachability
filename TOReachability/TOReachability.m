//
//  TOReachability.m
//
//  Copyright 2019-2024 Timothy Oliver. All rights reserved.
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to
//  deal in the Software without restriction, including without limitation the
//  rights to use, copy, modify, merge, publish, distribute, sublicense, and/or
//  sell copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS
//  OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
//  WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR
//  IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

#import <Network/Network.h>
#import <os/lock.h>

#import "TOReachability.h"

#define TO_REACHABILITY_OBJC_DIRECT __attribute__((objc_direct))

// -------------------------------------------------------------

NSString *TOReachabilityStatusChangedNotification = @"TOReachabilityStatusChangedNotification";

// Xcode generates the version symbols declared in the header for the framework target.
// Swift Package Manager doesn't, so define them here to match.
#ifdef SWIFT_PACKAGE
double TOReachabilityVersionNumber = 1.0;
const unsigned char TOReachabilityVersionString[] = "@(#)PROGRAM:TOReachability  PROJECT:TOReachability-1\n";
#endif

// -------------------------------------------------------------

@implementation TOReachability {
    BOOL _running;
    TOReachabilityStatus _status;
    BOOL _hasDeliveredStatus;
    NSHashTable *_listeners;
    NSString *_hostName;
    nw_path_monitor_t _monitor;
    nw_connection_t _hostConnection;
    os_unfair_lock _lock;
    NSUInteger _generation;
}

#pragma mark - Object Creation -

+ (instancetype)sharedReachability {
    static dispatch_once_t onceToken;
    static TOReachability *_sharedReachability;
    dispatch_once(&onceToken, ^{
        _sharedReachability = [TOReachability new];
        _sharedReachability.broadcastsNotifications = YES;
    });
    return _sharedReachability;
}

- (instancetype)init {
    if (self = [super init]) {
        _lock = OS_UNFAIR_LOCK_INIT;
        _running = NO;
        _status = TOReachabilityStatusNotAvailable;
    }
    return self;
}

- (nullable instancetype)initWithHostName:(NSString *)hostName {
    if (hostName.length == 0) { return nil; }
    if (self = [self init]) {
        _hostName = [hostName copy];
    }
    return self;
}

- (void)dealloc {
    if (_monitor) { nw_path_monitor_cancel(_monitor); }
    if (_hostConnection) { nw_connection_cancel(_hostConnection); }
}

#pragma mark - Broadcast Status Handling -

- (void)addListener:(id<TOReachabilityDelegate>)listener {
    [self _performWithLock:^(TOReachability *strongSelf) {
        if (strongSelf->_listeners == nil) {
            strongSelf->_listeners = [NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory];
        }
        [strongSelf->_listeners addObject:listener];
    }];
}

- (void)removeListener:(id<TOReachabilityDelegate>)listener {
    [self _performWithLock:^(TOReachability *strongSelf) {
        [strongSelf->_listeners removeObject:listener];
    }];
}

#pragma mark - Reachability Lifecycle -

- (BOOL)start {
    return [self startOnQueue:dispatch_get_main_queue()];
}

- (BOOL)startOnQueue:(dispatch_queue_t)queue {
    [self stop];

    // The monitor reports on the queue we were given, so every callback is delivered there.
    nw_path_monitor_t monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(monitor, queue);

    __block NSUInteger generation = 0;
    [self _performWithLock:^(TOReachability *strongSelf) {
        strongSelf->_running = YES;
        strongSelf->_hasDeliveredStatus = NO;
        strongSelf->_monitor = monitor;
        generation = ++strongSelf->_generation;
    }];

    // Capture self weakly, since the monitor (which we own) retains this handler
    __weak __typeof(self) weakSelf = self;
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
        [weakSelf _pathDidUpdate:path queue:queue generation:generation];
    });

    // The monitor always reports the current path once it starts, which is our initial update
    nw_path_monitor_start(monitor);
    return YES;
}

- (void)stop {
    __block nw_path_monitor_t monitor = nil;
    __block nw_connection_t hostConnection = nil;
    [self _performWithLock:^(TOReachability *strongSelf) {
        monitor = strongSelf->_monitor;
        hostConnection = strongSelf->_hostConnection;
        strongSelf->_monitor = nil;
        strongSelf->_hostConnection = nil;
        strongSelf->_running = NO;
        strongSelf->_status = TOReachabilityStatusNotAvailable;
        strongSelf->_generation++;
    }];

    if (monitor) { nw_path_monitor_cancel(monitor); }
    if (hostConnection) { nw_connection_cancel(hostConnection); }
}

#pragma mark - Path Handling -

- (void)_pathDidUpdate:(nw_path_t)path queue:(dispatch_queue_t)queue generation:(NSUInteger)generation TO_REACHABILITY_OBJC_DIRECT {
    // Monitoring the device in general just needs the system-wide path
    if (_hostName == nil || !TOReachabilityPathIsReachable(path)) {
        [self _cancelHostConnectionForGeneration:generation];
        [self _updateStatus:[self _statusForPath:path] generation:generation];
        return;
    }

    // For a specific host, resolve it and find the route that would be used to reach it.
    // This mirrors what SCNetworkReachability did for host names: it looks up the host, but sends no traffic to it.
    [self _checkHostReachabilityOnQueue:queue generation:generation];
}

- (void)_checkHostReachabilityOnQueue:(dispatch_queue_t)queue generation:(NSUInteger)generation TO_REACHABILITY_OBJC_DIRECT {
    // A UDP connection only resolves the host and picks a route when started; no packets are sent to the host.
    nw_endpoint_t endpoint = nw_endpoint_create_host(_hostName.UTF8String, "443");
    nw_parameters_t parameters = nw_parameters_create_secure_udp(NW_PARAMETERS_DISABLE_PROTOCOL,
                                                                 NW_PARAMETERS_DEFAULT_CONFIGURATION);
    nw_connection_t connection = nw_connection_create(endpoint, parameters);
    nw_connection_set_queue(connection, queue);

    __block BOOL isCurrent = NO;
    __block nw_connection_t previousConnection = nil;
    [self _performWithLock:^(TOReachability *strongSelf) {
        isCurrent = (strongSelf->_generation == generation);
        if (!isCurrent) { return; }
        previousConnection = strongSelf->_hostConnection;
        strongSelf->_hostConnection = connection;
    }];
    if (previousConnection) { nw_connection_cancel(previousConnection); }
    if (!isCurrent) { return; }

    // The connection retains this handler until it is cancelled, which always happens once it settles, or on stop.
    __weak __typeof(self) weakSelf = self;
    nw_connection_set_state_changed_handler(connection, ^(nw_connection_state_t state, nw_error_t error) {
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf == nil) {
            nw_connection_cancel(connection);
            return;
        }

        switch (state) {
            case nw_connection_state_ready: {
                // The host resolved and there is a route to it. Report the interface that route uses.
                nw_path_t path = nw_connection_copy_current_path(connection);
                [strongSelf _hostConnection:connection didSettleWithStatus:[strongSelf _statusForPath:path] generation:generation];
                break;
            }
            case nw_connection_state_waiting:
            case nw_connection_state_failed:
                // The host couldn't be resolved, or there is no route to it
                [strongSelf _hostConnection:connection didSettleWithStatus:TOReachabilityStatusNotAvailable generation:generation];
                break;
            default:
                break;
        }
    });
    nw_connection_start(connection);
}

- (void)_hostConnection:(nw_connection_t)connection didSettleWithStatus:(TOReachabilityStatus)status generation:(NSUInteger)generation TO_REACHABILITY_OBJC_DIRECT {
    // We only needed the connection to find the route, so it can go now.
    nw_connection_cancel(connection);

    __block BOOL isCurrent = NO;
    [self _performWithLock:^(TOReachability *strongSelf) {
        isCurrent = (strongSelf->_hostConnection == connection);
        if (isCurrent) { strongSelf->_hostConnection = nil; }
    }];
    if (!isCurrent) { return; }

    [self _updateStatus:status generation:generation];
}

- (void)_cancelHostConnectionForGeneration:(NSUInteger)generation TO_REACHABILITY_OBJC_DIRECT {
    __block nw_connection_t connection = nil;
    [self _performWithLock:^(TOReachability *strongSelf) {
        if (strongSelf->_generation != generation) { return; }
        connection = strongSelf->_hostConnection;
        strongSelf->_hostConnection = nil;
    }];
    if (connection) { nw_connection_cancel(connection); }
}

#pragma mark - Reachability State Tracking -

static BOOL TOReachabilityPathIsReachable(nw_path_t path) {
    // 'Satisfiable' means a connection attempt would bring a network up (eg, VPN On Demand),
    // which SCNetworkReachability also treated as reachable.
    const nw_path_status_t status = nw_path_get_status(path);
    return (status == nw_path_status_satisfied || status == nw_path_status_satisfiable);
}

- (TOReachabilityStatus)_statusForPath:(nw_path_t)path TO_REACHABILITY_OBJC_DIRECT {
    const BOOL isReachable = TOReachabilityPathIsReachable(path);
    const BOOL usesLocalNetwork = nw_path_uses_interface_type(path, nw_interface_type_wifi) ||
                                  nw_path_uses_interface_type(path, nw_interface_type_wired);
    const BOOL usesCellular = nw_path_uses_interface_type(path, nw_interface_type_cellular);
    return [self _statusForReachable:isReachable usesLocalNetwork:usesLocalNetwork usesCellular:usesCellular];
}

- (TOReachabilityStatus)_statusForReachable:(BOOL)isReachable
                           usesLocalNetwork:(BOOL)usesLocalNetwork
                               usesCellular:(BOOL)usesCellular TO_REACHABILITY_OBJC_DIRECT {
    if (!isReachable) { return TOReachabilityStatusNotAvailable; }

    // Only perform the cellular check on devices with embedded cellular modems (ie iPhone and iPad).
    // Wi-Fi and Ethernet take priority, since the system prefers them over cellular when both are up.
    // Other interfaces (eg, a VPN tunnel or loopback) count as a local connection, unless they run over cellular.
#if (TARGET_OS_OSX || TARGET_OS_MACCATALYST || TARGET_OS_TV || TARGET_OS_VISION)
    const BOOL isCellular = NO;
#else
    const BOOL isCellular = usesCellular && !usesLocalNetwork;
#endif

    // Check if we're on cellular, but we require a local connection
    if (isCellular && self.requiresLocalNetworkConnection) {
        return TOReachabilityStatusNotAvailable;
    }

    return isCellular ? TOReachabilityStatusAvailableOnCellular : TOReachabilityStatusAvailableOnLocalNetwork;
}

- (void)_updateStatus:(TOReachabilityStatus)toStatus generation:(NSUInteger)generation TO_REACHABILITY_OBJC_DIRECT {
    // Update our internal status state, ignoring updates from a monitor that has since been stopped or restarted.
    // The first update after starting is always delivered, and after that, only actual changes are.
    __block TOReachabilityStatus fromStatus = TOReachabilityStatusNotAvailable;
    __block BOOL shouldNotify = NO;
    [self _performWithLock:^(TOReachability *strongSelf) {
        if (strongSelf->_generation != generation) { return; }
        fromStatus = strongSelf->_status;
        shouldNotify = (!strongSelf->_hasDeliveredStatus || fromStatus != toStatus);
        strongSelf->_hasDeliveredStatus = YES;
        strongSelf->_status = toStatus;
    }];
    if (!shouldNotify) { return; }

    // Update the delegate with the status change
    [_delegate reachability:self didChangeStatusTo:toStatus fromStatus:fromStatus];

    // Update any available listeners with the status change.
    // Iterate a snapshot so listeners may add or remove listeners from inside their callback.
    for (id<TOReachabilityDelegate> listener in self.listeners) {
        [listener reachability:self didChangeStatusTo:toStatus fromStatus:fromStatus];
    }

    // Call the block if one is available
    if (_statusChangedHandler) {
        _statusChangedHandler(self, toStatus, fromStatus);
    }

    // Broadcast a notification if configured to do so
    if (_broadcastsNotifications) {
        [[NSNotificationCenter defaultCenter] postNotificationName:TOReachabilityStatusChangedNotification object:self];
    }
}

#pragma mark - Public Accessors -

- (BOOL)running {
    __block BOOL running = NO;
    [self _performWithLock:^(TOReachability *strongSelf) {
        running = strongSelf->_running;
    }];
    return running;
}

- (NSArray<id<TOReachabilityDelegate>> *)listeners {
    __block NSArray *listeners = nil;
    [self _performWithLock:^(TOReachability *strongSelf) {
        listeners = strongSelf->_listeners.allObjects;
    }];
    return listeners ?: @[];
}

- (TOReachabilityStatus)status {
    __block TOReachabilityStatus status = 0;
    [self _performWithLock:^(TOReachability *strongSelf) {
        status = strongSelf->_status;
    }];
    return status;
}

- (BOOL)reachable {
    const TOReachabilityStatus status = self.status;
    return (status == TOReachabilityStatusAvailableOnLocalNetwork ||
            status == TOReachabilityStatusAvailableOnCellular);
}

- (BOOL)reachableOnLocalNetwork {
    const TOReachabilityStatus status = self.status;
    return status == TOReachabilityStatusAvailableOnLocalNetwork;
}

- (BOOL)reachableOnLocalNetowrk {
    return self.reachableOnLocalNetwork;
}

- (BOOL)reachableOnCellular {
    const TOReachabilityStatus status = self.status;
    return status == TOReachabilityStatusAvailableOnCellular;
}

#pragma mark - Thread Safety -

- (void)_performWithLock:(void (NS_NOESCAPE ^)(TOReachability *strongSelf))block TO_REACHABILITY_OBJC_DIRECT {
    os_unfair_lock_lock(&_lock);
    block(self);
    os_unfair_lock_unlock(&_lock);
}

#pragma mark - Internal Testing -

- (void)_simulatePathUpdateWithReachable:(BOOL)reachable
                        usesLocalNetwork:(BOOL)usesLocalNetwork
                            usesCellular:(BOOL)usesCellular {
    __block NSUInteger generation = 0;
    [self _performWithLock:^(TOReachability *strongSelf) {
        generation = strongSelf->_generation;
    }];
    const TOReachabilityStatus status = [self _statusForReachable:reachable
                                                 usesLocalNetwork:usesLocalNetwork
                                                     usesCellular:usesCellular];
    [self _updateStatus:status generation:generation];
}

@end

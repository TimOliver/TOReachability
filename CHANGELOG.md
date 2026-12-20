3.0.0 Release Notes (2026-12-20)
=============================================================

### Added
* Swift Package Manager support.
* `isReachableOnLocalNetwork` in Swift. The misspelled `isReachableOnLocalNetowrk` is deprecated but still works.
* More unit tests, including Swift ones.

### Changed
* The minimum deployment target is now iOS 15.0, tvOS 15.0 and macOS 12.0.
* Removed CocoaPods support.
* Reachability is now detected with Network.framework (`nw_path_monitor`) instead of the deprecated `SCNetworkReachability`. Callbacks still arrive on the main queue, or the queue passed to `startOnQueue:`.
* After the first status following `start`, callbacks are now only made when the status actually changes.
* Wi-Fi or Ethernet is now reported as `AvailableOnLocalNetwork` even when cellular is also available.
* Objects created with `initWithHostName:` now check the host with a lookup and route check through Network.framework. An empty host name now returns `nil`.

### Fixed
* Status callbacks arriving after `stop`, and arriving twice when `start` was called twice.
* A crash when a listener added or removed listeners from inside its callback.
* A link error when using `TOReachabilityVersionNumber` or `TOReachabilityVersionString` through Swift Package Manager.
* The iOS example app having two copies of the `TOReachability` class at runtime.


2.0.0 Release Notes (2024-01-17)
=============================================================

### Enhancements
* Complete internal overhaul to be more modern and reliable.

1.2.0 Release Notes (2023-05-14)
=============================================================

### Enhancements
* Added a series of convenience properties that enable easy checking of common states (eg 'has internet', and 'has local network only').

1.1.0 Release Notes (2023-05-14)
=============================================================

### Enhancements
* Added a 'listeners' mechanism to allow multiple objects to subscribe to a single reachability object, in contrast to a single delegate.

1.0.1 Release Notes (2023-05-13)
=============================================================

### Fixed
* A typo that was causing unit tests to fail.

1.0.0 Release Notes (2023-05-13)
=============================================================

### Enhancements
* For Mac and Apple TV use cases, `TOReachabilityStatus` has been reworded from `WiFi` to `Available` to make more sense on devices that may also use Ethernet for their network connections.

### Fixed
* Fixed nullability annotation warnings.

### Compatibility
* Bumped minimum version to iOS 11.0.
* Added support for tvOS 11.0 and macOS 10.13.

0.1.0 Release Notes (2018-03-15)
=============================================================

* Initial Release! 🎉

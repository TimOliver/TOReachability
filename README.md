<img src="https://github.com/TimOliver/TOReachability/raw/main/screenshot.png" align="right" width="420" />

# TOReachability
	
[![CI](https://github.com/TimOliver/TOReachability/workflows/CI/badge.svg)](https://github.com/TimOliver/TOReachability/actions?query=workflow%3ACI)
[![SPM compatible](https://img.shields.io/badge/SPM-compatible-orange.svg?style=flat)](https://swift.org/package-manager/)
[![Carthage compatible](https://img.shields.io/badge/Carthage-compatible-4BC51D.svg?style=flat)](https://github.com/Carthage/Carthage)
[![GitHub license](https://img.shields.io/badge/license-MIT-blue.svg)](https://raw.githubusercontent.com/TimOliver/TOReachability/master/LICENSE)
[![PayPal](https://img.shields.io/badge/paypal-donate-blue.svg)](https://www.paypal.com/cgi-bin/webscr?cmd=_s-xclick&hosted_button_id=M4RKULAVKV7K8)

*A lightweight, unit-tested class that detects network status changes on iOS.*

`TOReachability` is a small Objective-C class that can be used to detect when the current device changes its network status; between Wi-Fi, cellular, or none.

It was originally based on Apple's [Reachability](https://github.com/robovm/apple-ios-samples/tree/master/Reachability) sample, but is now built on Network.framework's path monitor, since `SCNetworkReachability` has been deprecated by Apple. It keeps the same simple, properly name-spaced API, with modern Objective-C conventions.

While `TOReachability` only currently includes the most basic of functionality, it is definitely open to PRs when and if anyone has additional functionality they would like.

## Features
* Fully-unit tested.
* Integrated with Swift Package Manager and Carthage.
* Reactively executes callback logic whenever the network status of the current status changes.
* Callback choices include blocks, delegates and `NSNotification`.
* For cases where only Wi-Fi is needed, an option may be set to ignore cellular status changes.
* Fully-bridged and tested to work in Swift.

## Minimum Requirements
* iOS 15.0
* tvOS 15.0
* macOS 12.0
* Xcode 15.0

## Installation Instructions

### Swift Package Manager
In Xcode, choose **File > Add Package Dependencies…** and enter:

```
https://github.com/TimOliver/TOReachability.git
```

Or add it to your `Package.swift` (or pin it to the latest release with `from:`):

```swift
dependencies: [
    .package(url: "https://github.com/TimOliver/TOReachability.git", branch: "main")
]
```

Then import it with `import TOReachability` in Swift, or `@import TOReachability;` in Objective-C.

<details>
	<summary><strong>Carthage</strong></summary>
	<br>
	<pre>github "TimOliver/TOReachability"</pre>
</details>

<details>
	<summary><strong>Manual Installation</strong></summary>
	<br>
	Simply move the `TOReachability` folder to your Xcode project and import it.
</details>

## Sample Code

### Objective-C

```objc
TOReachability *reachability = [[TOReachability alloc] init];

reachability.statusChangedHandler = ^(TOReachability *reachability,
					TOReachabilityStatus newStatus,
					TOReachabilityStatus oldStatus) {
        NSLog(@"Network Status Changed!");
};

[reachability start];
```

### Swift

```swift
let reachability = Reachability()

reachability.statusChangedHandler = { reachability, newStatus, oldStatus in
    print("Network Status Changed!")
}

reachability.start()
```

## Notes

* Callbacks (the delegate, listeners, block and `NSNotification`) are made on the main queue, or on the queue passed to `startOnQueue:`.
* The current status is always reported once after starting. After that, callbacks are only made when the status actually changes.
* Wi-Fi and Ethernet are reported as `AvailableOnLocalNetwork`, and cellular as `AvailableOnCellular` (when both are up, the local network wins). Other interfaces, such as a VPN, count as a local connection unless they run over cellular. Cellular is only reported on iOS.
* Objects created with `initWithHostName:` look up the host and check the route to it whenever the network changes. No traffic is sent to the host itself, so this doesn't confirm the host is actually up.

## Credits

Developed by [Tim Oliver](http://twitter.com/TimOliverAU) as a component for [iComics](http://icomics.co).

Device mockup by [Mockups Design](https://mockups-design.com/).

## License

`TOReachability` is licensed under the MIT License, please see the [LICENSE](LICENSE) file.

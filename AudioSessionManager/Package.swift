// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "AudioSessionManager",
    platforms: [
        .iOS(.v18),
    ],
    products: [
        .library(
            name: "AudioSessionManager",
            targets: ["AudioSessionManager"]
        ),
        .library(
            name: "AudioSessionManagerRTC",
            targets: ["AudioSessionManagerRTC"]
        ),
        .library(
            name: "AudioSessionManagerTestHelper",
            targets: ["AudioSessionManagerTestHelper"]
        ),
        .library(
            name: "WebRTC",
            targets: ["WebRTC"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/CocoaLumberjack/CocoaLumberjack.git", exact: "3.9.1"),
    ],
    targets: [
        // Driver for everything that is not a call.
        .target(
            name: "AudioSessionManager",
            dependencies: [
                .product(name: "CocoaLumberjack", package: "CocoaLumberjack"),
                .product(name: "CocoaLumberjackSwift", package: "CocoaLumberjack"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny"),
            ]
        ),
        // The CallKit-delegated driver.
        .target(
            name: "AudioSessionManagerRTC",
            dependencies: [
                "AudioSessionManager",
                "WebRTC",
                .product(name: "CocoaLumberjack", package: "CocoaLumberjack"),
                .product(name: "CocoaLumberjackSwift", package: "CocoaLumberjack"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny"),
            ]
        ),
        .target(
            name: "AudioSessionManagerTestHelper",
            dependencies: ["AudioSessionManager"],
            path: "Tests/Helper",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny"),
            ]
        ),
        .binaryTarget(
            name: "WebRTC",
            url: "https://oss.threema.ch/ios/webrtc/149.1.1/WebRTC.xcframework.zip",
            checksum: "7999f813ae5dae39d2012f4127acb128fc51fa82266a65de689bae0ae7b1a299"
        ),
        .testTarget(
            name: "AudioSessionManagerTests",
            dependencies: [
                "AudioSessionManager",
                "AudioSessionManagerTestHelper",
            ],
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny"),
            ]
        ),
    ]
)

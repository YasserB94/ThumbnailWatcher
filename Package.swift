// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "ThumbnailWatch",
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "ThumbnailWatch",
            targets: ["ThumbnailWatch"]
        ),
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "ThumbnailWatch",
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ],
        ),
        .testTarget(
            name: "ThumbnailWatchTests",
            dependencies: ["ThumbnailWatch"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ],
        ),
    ]
)

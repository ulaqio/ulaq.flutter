// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ulaq",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        .library(name: "ulaq", targets: ["ulaq"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ulaqio/ulaq.ios.git", from: "1.1.1"),
    ],
    targets: [
        .target(
            name: "ulaq",
            dependencies: [
                .product(name: "UlaqCore", package: "ulaq.ios"),
            ]
        ),
    ]
)

// swift-tools-version:5.9
import PackageDescription

// NiteCapCore needs only Foundation, so its tests run on Linux too.
var targets: [Target] = [
    .target(name: "NiteCapCore"),
    .testTarget(name: "NiteCapCoreTests", dependencies: ["NiteCapCore"]),
]
var products: [Product] = [.library(name: "NiteCapCore", targets: ["NiteCapCore"])]

#if os(macOS)
targets += [
    // Objective-C: talks to CoreBrightness and the I/O Registry.
    .target(name: "KeyboardBridge",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("Foundation")]),
    .executableTarget(name: "NiteCapApp", dependencies: ["NiteCapCore", "KeyboardBridge"],
                      linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("ServiceManagement")]),
]
products.append(.executable(name: "NiteCapApp", targets: ["NiteCapApp"]))
#endif

let package = Package(name: "NiteCap", platforms: [.macOS(.v14)], products: products, targets: targets)

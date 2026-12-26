// swift-tools-version: 6.0
import PackageDescription

// Foundation(+Observation, CryptoKit)만 import한다. SwiftUI·UIKit·NMapsMap 금지 (scripts/test.sh가 검사).
let package = Package(
    name: "TastileCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "TastileCore", targets: ["TastileCore"])],
    targets: [
        .target(name: "TastileCore", resources: [.process("Resources")]),
        .testTarget(name: "TastileCoreTests", dependencies: ["TastileCore"]),
    ]
)

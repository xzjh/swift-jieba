// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "swift-jieba",
    products: [
        .library(name: "Jieba", targets: ["Jieba"]),
    ],
    targets: [
        .target(
            name: "Jieba",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "JiebaTests",
            dependencies: ["Jieba"],
            resources: [.process("Fixtures")]
        ),
    ]
)

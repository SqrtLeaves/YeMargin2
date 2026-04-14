// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "YeMargin2",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "YeMargin2", targets: ["YeMargin2"])
    ],
    targets: [
        .executableTarget(
            name: "YeMargin2",
            linkerSettings: [
                .linkedFramework("PDFKit")
            ]
        )
    ]
)

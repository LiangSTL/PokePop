// swift-tools-version:5.10
import PackageDescription
let package = Package(
    name: "PokePop",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "pokepop", targets: ["PokePop"])],
    targets: [
        .target(name: "PetCore"),
        .executableTarget(name: "PokePop", dependencies: ["PetCore"], resources: [.copy("Fonts")]),
        .testTarget(name: "PetCoreTests", dependencies: ["PetCore"]),
    ]
)

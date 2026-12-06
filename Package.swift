// swift-tools-version: 6.0
// Pacote SwiftPM usado pelo xtool (instala o app no iPhone sem Mac).
// O project.yml (XcodeGen) continua funcionando para o build no GitHub Actions.

import PackageDescription

let package = Package(
    name: "TVReporterSRT",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        // O xtool exige exatamente uma biblioteca: o app principal.
        .library(name: "TVReporterSRT", targets: ["TVReporterSRT"])
    ],
    dependencies: [
        .package(url: "https://github.com/HaishinKit/HaishinKit.swift.git", from: "2.2.0")
    ],
    targets: [
        .target(
            name: "TVReporterSRT",
            dependencies: [
                .product(name: "HaishinKit", package: "HaishinKit.swift"),
                .product(name: "SRTHaishinKit", package: "HaishinKit.swift")
            ],
            path: "TVReporterSRT"
        )
    ]
)

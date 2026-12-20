// swift-tools-version:5.10
import PackageDescription

// The app, with the recorder compiled into it. The recorder's own tests are built by scripts/test.sh: SwiftPM will not
// let two targets share the recorder's files, and making the recorder a library would mean marking its API public.
let package = Package(
    name: "Airchive",
    platforms: [.macOS("27.0")],
    products: [
        .executable(name: "Airchive", targets: ["Airchive"]),
    ],
    targets: [
        .executableTarget(
            name: "Airchive",
            path: "Sources",
            sources: ["Airchive", "Recorder"],
            linkerSettings: [
                .linkedFramework("Cocoa"), .linkedFramework("ApplicationServices"), .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"), .linkedLibrary("sqlite3"),
            ]
        ),
    ]
)

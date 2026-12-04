// swift-tools-version: 5.10
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription


// The C interposer and the Swift wrapper ship in a single dynamic library so
// the Swift API reads the same counters the C interposer writes. If we
// split them across two dylibs in the same package, SwiftPM statically
// embeds the C target into the Swift dylib, and the two copies of the
// counters disconnect — preloading the C-only dylib increments one set
// while the Swift API reads the other. Bundling them avoids that whole
// class of footgun.
let package = Package(
    name: "malloc-interposer",
    // macOS 13 / iOS 16 is the documented floor (see README). It also has to be
    // at least that high because the product is a *dynamic* library: ld links
    // it against the SDK's Swift runtime stubs, and current SDKs declare those
    // for macOS 13+, so a lower deployment target makes every consumer's build
    // emit "building for macOS-12.0, but linking with dylib ... built for
    // newer version 13.0" warnings. aligned_alloc (C11, macOS 10.15 / iOS 13)
    // is covered by this floor as well.
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        // The dylib to preload (DYLD_INSERT_LIBRARIES / LD_PRELOAD) and to
        // link against from Swift code. Combines the C interposer with the
        // Swift API in one image.
        .library(
            name: "MallocInterposerSwift",
            type: .dynamic,
            targets: ["MallocInterposerSwift"]
        ),
    ],
    targets: [
        // C interposer — gets statically linked into the MallocInterposerSwift
        // dylib. Public headers under `include/` are also reachable by C
        // consumers via the standard SwiftPM module path.
        .target(
            name: "MallocInterposerC",
            path: "Sources/MallocInterposerC",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedLibrary("dl", .when(platforms: [.linux])),
            ]
        ),
        .target(
            name: "MallocInterposerSwift",
            dependencies: ["MallocInterposerC"],
            path: "Sources/MallocInterposerSwift"
        ),
        // Standalone helper the death tests spawn in a clean process — the
        // guard-page fault only reproduces in a sparsely-mapped address space.
        .executableTarget(
            name: "InterposerCrashProbe",
            dependencies: ["MallocInterposerC"],
            path: "Tests/InterposerCrashProbe"
        ),
        // Standalone helper for the thread-teardown tests. Links nothing from
        // this package: it runs with the interposer dylib preloaded.
        .executableTarget(
            name: "ThreadTeardownProbe",
            path: "Tests/ThreadTeardownProbe",
            linkerSettings: [
                .linkedLibrary("dl", .when(platforms: [.linux])),
                .linkedLibrary("pthread", .when(platforms: [.linux])),
            ]
        ),
        // Non-allocating thread-local state for the reference allocation hook
        // in the tests; in C because Swift has no such thread-local.
        .target(
            name: "AllocationHookTestSupport",
            path: "Tests/AllocationHookTestSupport"
        ),
        // Unit tests exercise the C interposer's replacement_* functions and
        // pointer classifier directly, so they depend on the C target. The
        // dependency on the crash probe ensures it is built before tests run.
        .testTarget(
            name: "MallocInterposerTests",
            dependencies: ["MallocInterposerC", "InterposerCrashProbe", "ThreadTeardownProbe", "AllocationHookTestSupport"],
            path: "Tests/MallocInterposerTests"
        ),
    ]
)

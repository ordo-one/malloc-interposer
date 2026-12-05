//
// Copyright (c) 2026 Ordo One AB.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
//
// You may obtain a copy of the License at
// http://www.apache.org/licenses/LICENSE-2.0
//

import Foundation
import Testing

#if canImport(Darwin) || os(Linux)
    #if canImport(Darwin)
        private final class TeardownBundleMarker {}
    #endif

    /// Nested in `AlignedPointerSafetyTests` so it inherits `.serialized`.
    extension AlignedPointerSafetyTests {
        /// Allocations made during thread teardown, after the interposer's TSD
        /// destructor has freed the thread's counter block (other TSD
        /// destructors, the runtime's per-thread cleanup), must be counted and
        /// must not write into the freed block. Runs `ThreadTeardownProbe` with
        /// the interposer library preloaded, as package-benchmark loads it:
        /// `DYLD_INSERT_LIBRARIES` on Darwin, `LD_PRELOAD` on Linux, so each
        /// platform's interposer source is exercised.
        struct ThreadTeardownTests {
            @Test
            func lateAllocationsAreCounted() throws {
                try runProbe(threads: 1, late: 100)
            }

            @Test
            func lateAllocationsDoNotCorruptTheHeap() throws {
                try runProbe(threads: 2_000, late: 16)
            }

            #if canImport(Darwin)
                private static let libraryName = "libMallocInterposerSwift.dylib"
                private static let preloadVariable = "DYLD_INSERT_LIBRARIES"

                /// The probe and the dylib are built next to the test bundle.
                private static func buildDirectory() -> URL {
                    Bundle(for: TeardownBundleMarker.self).bundleURL.deletingLastPathComponent()
                }
            #else
                private static let libraryName = "libMallocInterposerSwift.so"
                private static let preloadVariable = "LD_PRELOAD"

                /// The probe and the shared library are built next to the test
                /// executable (`<Package>PackageTests.xctest`).
                private static func buildDirectory() -> URL {
                    URL(fileURLWithPath: "/proc/self/exe").resolvingSymlinksInPath().deletingLastPathComponent()
                }
            #endif

            private func runProbe(threads: Int, late: Int) throws {
                let buildDirectory = Self.buildDirectory()
                let probe = buildDirectory.appendingPathComponent("ThreadTeardownProbe")
                let library = buildDirectory.appendingPathComponent(Self.libraryName)
                try #require(FileManager.default.isExecutableFile(atPath: probe.path), "probe not found at \(probe.path)")
                try #require(FileManager.default.fileExists(atPath: library.path), "library not found at \(library.path)")

                let process = Process()
                process.executableURL = probe
                process.arguments = [String(threads), String(late)]
                // Inherit the environment so that, under --enable-code-coverage,
                // the preloaded library writes its profile where SwiftPM collects
                // it (LLVM_PROFILE_FILE).
                var environment = ProcessInfo.processInfo.environment
                environment[Self.preloadVariable] = library.path
                process.environment = environment
                try process.run()
                process.waitUntilExit()

                #expect(
                    process.terminationReason == .exit,
                    "probe (\(threads) threads, \(late) late allocations) was killed by signal \(process.terminationStatus)"
                )
                #expect(
                    process.terminationStatus == 0,
                    "probe (\(threads) threads, \(late) late allocations) exited with \(process.terminationStatus)"
                )
            }
        }
    }
#endif

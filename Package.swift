// swift-tools-version:6.4
import PackageDescription

// FCEUmm's libretro build settings (Makefile.common and Makefile.libretro).
let fceummDefines: [(String, String?)] = [
    ("__LIBRETRO__", nil),
    ("PATH_MAX", "1024"),
    ("FCEU_VERSION_NUMERIC", "9901"),
    ("FRONTEND_SUPPORTS_RGB888", nil),
    ("LSB_FIRST", nil),
    ("INLINE", "inline"),
    ("GIT_VERSION", "\"\""),
]

let fceummHeaderPaths = [
    "fceumm/src/drivers/libretro",
    "fceumm/src/drivers/libretro/libretro-common/include",
    "fceumm/src",
]

// FCEUmm predates clang treating these as errors, and defines globals (e.g. `sync`) that collide with Darwin modules.
let legacyFlags = ["-w", "-Wno-error=incompatible-function-pointer-types", "-fno-modules"]

let package = Package(
    name: "Hachi",
    platforms: [.macOS(.v27)],
    targets: [
        .target(
            name: "CFCEUmm",
            exclude: [
                "fceumm/Copying",
                "fceumm/Authors",
                "fceumm/src/drivers/libretro/link.T",
                // Only compiled when HAVE_HDPACK is enabled.
                "fceumm/src/drivers/libretro/libretro-common/encodings/encoding_deflate.c",
                "fceumm/src/drivers/libretro/libretro-common/formats",
                "fceumm/src/drivers/libretro/libretro-common/streams/trans_stream.c",
                "fceumm/src/drivers/libretro/libretro-common/streams/trans_stream_pipe.c",
                "fceumm/src/drivers/libretro/libretro-common/streams/trans_stream_deflate.c",
            ],
            cSettings: fceummHeaderPaths.map { .headerSearchPath($0) }
                + fceummDefines.map { .define($0.0, to: $0.1) }
                + [.unsafeFlags(legacyFlags)]
        ),
        .executableTarget(
            name: "Hachi",
            dependencies: ["CFCEUmm"]
        ),
        .testTarget(
            name: "HachiTests",
            dependencies: ["Hachi"]
        ),
    ]
)

# Build validation

December 7, 2026:
- Foundation commit 94e119f0eb6ce95c8ebf69bef07f08c6ee802c90 passed GitHub Actions Swift core run 47841711977.
- Five foundation tests passed locally with the full Xcode developer directory.
- Default xcode-select pointed to CommandLineTools, where XCTest was unavailable.
  A per-command DEVELOPER_DIR avoids changing the machine's global selection.

Local restricted-workspace command:
```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/kinlofolio-clang-cache \
SWIFTPM_MODULECACHE_OVERRIDE=/tmp/kinlofolio-swift-cache \
swift test --disable-sandbox
```

The package currently has no third-party plugins or dependencies.
These model tests do not establish device transport, encryption or archival reliability.

The transport coordinator extension passed all nine local XCTest cases with zero failures.

The isolated Noise experiment adds three passing tests; total local XCTest cases: 12, zero failures.
The nine-test coordinator commit also passed GitHub Actions run 47842778303.

The unsigned iOS development preview compiled successfully for generic iOS arm64.
This session additionally needed OTHER_SWIFT_FLAGS='-Xfrontend -disable-sandbox' because the compiler's
nested macro sandbox could not start inside the workspace sandbox. This is a local command override,
not a project setting. Simulator launch and real-device runtime have not been validated.
All 12 tests also passed GitHub Actions run 47843124580.

Tinode codec tests bring the local total to 16 XCTest cases with zero failures.
The iOS preview and 12-test predecessor passed GitHub Actions run 47843718829.

## 9 December 2026

Library and catalog tests, including Chinese search and a 100,000-row synthetic catalog, run with `swift test`. This environment is Linux and has no iOS SDK, so the Memories and Documents screens were not launched. Unsigned device compile remains:

```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/kinlofolio-ios \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

Simulator and device commands are in apps/ios/README.md. The simulators on the owner's Xcode 27.2 are named "iPhone 18 Pro" and "iPad Pro 13-inch (M5)". Simulator `xcodebuild` needs `ONLY_ACTIVE_ARCH=YES`, which the project now sets, or the x86_64 slice fails to resolve KinlofolioCore. Team ID is `997W5VQ6LA`. Deployment target stays iOS 17 so the same build runs on iOS/iPadOS 27.2.1.

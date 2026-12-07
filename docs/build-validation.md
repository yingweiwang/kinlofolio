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

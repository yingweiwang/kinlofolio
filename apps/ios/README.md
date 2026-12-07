# iOS development preview

Open Kinlofolio.xcodeproj in Xcode. Select the Kinlofolio scheme.
The project compiles the same core source files used by the Swift package, through relative file references.
It does not require network package resolution.

The preview provides sample group selection, navigation and a live routing policy inspector.
It has no accounts, private data storage, networking, photo import or document actions.
BitChatNoiseExperiment is deliberately not linked.

For a real iPhone, choose your signing team in Signing & Capabilities and use a unique bundle ID if needed.
No signing credentials are stored in the repository. BLE/LAN permissions will be added with the actual adapters.

Unsigned compile check:
```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/kinlofolio-ios-build CODE_SIGNING_ALLOWED=NO build
```

# iOS development preview

Open `Kinlofolio.xcodeproj` in Xcode. Select the Kinlofolio scheme. The app links the local Swift package (`KinlofolioCore`, `KinlofolioLibrary`, `KinlofolioCatalog`). It does not resolve remote packages.

Deployment target is iOS 17. That binary runs on iOS/iPadOS 27.2.1, including an iPhone 13 Pro Max, an iPad Pro 13-inch (M4), and an iPhone 18 simulator. Signing uses team `997W5VQ6LA` (automatic). No certificates are stored in the repo.

Memories and Documents use a sample library generated on first launch. Home, Chats and Settings are unchanged. The catalog is not encrypted. Do not import real private photos or documents.

## Run from Xcode

1. Install Xcode that includes the iOS 27 SDK (the machines under test are on 27.2.1).
2. `open apps/ios/Kinlofolio.xcodeproj`
3. Scheme **Kinlofolio**. Confirm Signing & Capabilities shows Team `997W5VQ6LA`. Change the bundle id if that team already uses `ca.kinlofolio.prototype`.
4. Pick a run destination:
   - iPhone 18 (simulator)
   - iPad Pro 13-inch (M4) (simulator)
   - Your iPhone 13 Pro Max or iPad Pro, connected
5. Run. On an iPad in full screen, Memories and Documents show a sidebar, a list or grid, and a detail column. On iPhone they stack. Rotate the iPhone 13 Pro Max to confirm the grid picks up the wider width.

If the iPhone 18 or iPad Pro 13-inch (M4) name differs, use the name from **Window > Devices and Simulators** or `xcrun simctl list devices available`.

## xcodebuild

From the repository root. Unsigned compile (what CI runs):

```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/kinlofolio-ios \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

iPhone 18 simulator:

```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -destination 'platform=iOS Simulator,name=iPhone 18' \
  -derivedDataPath /tmp/kinlofolio-iphone18 build
```

iPad Pro 13-inch (M4) simulator:

```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' \
  -derivedDataPath /tmp/kinlofolio-ipad build
```

A connected device (signing uses the team already set in the project):

```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -destination 'id=DEVICE_UDID' \
  -allowProvisioningUpdates \
  -derivedDataPath /tmp/kinlofolio-device build
```

`xcrun xctrace list devices` or `xcrun devicectl list devices` prints the UDID.

Package tests do not need the simulator:

```sh
swift test
```

BitChatNoiseExperiment is not linked into the app.

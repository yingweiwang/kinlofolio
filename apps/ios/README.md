# iOS development preview

Open `Kinlofolio.xcodeproj` in Xcode. Select the Kinlofolio scheme. The app links the local Swift package (`KinlofolioCore`, `KinlofolioLibrary`, `KinlofolioCatalog`). It does not resolve remote packages.

Deployment target is iOS 17. That binary runs on iOS/iPadOS 27.2.1, including an iPhone 13 Pro Max, an iPad Pro 13-inch (M5), and an iPhone 18 Pro simulator. There is no simulator named "iPhone 18". Signing uses team `997W5VQ6LA` (automatic). No certificates are stored in the repo.

Memories and Documents use a sample library generated on first launch. Home, Chats and Settings are unchanged. The catalog is not encrypted. Do not import real private photos or documents.

## Run from Xcode

1. Install Xcode that includes the iOS 27 SDK (the machines under test are on 27.2.1).
2. `open apps/ios/Kinlofolio.xcodeproj`
3. Scheme **Kinlofolio**. Confirm Signing & Capabilities shows Team `997W5VQ6LA`. Change the bundle id if that team already uses `ca.kinlofolio.prototype`.
4. Pick a run destination:
   - iPhone 18 Pro (simulator). There is no plain "iPhone 18" simulator.
   - iPad Pro 13-inch (M5) (simulator)
   - Your iPhone 13 Pro Max or iPad Pro, connected
5. Run. On an iPad, Memories is a sidebar plus one continuous photo grid. A small date label follows the photos you are looking at. A photo opens full screen, fitted and centered, with a details inspector you can hide. Documents keep the list beside a preview that uses the remaining width. On iPhone the grid fills each row, and the viewer hides the tab bar. The caption and tags are above the date editor; scroll if the editor is long.

If a simulator name differs, use the name from **Window > Devices and Simulators** or `xcrun simctl list devices available`.

## xcodebuild

From the repository root. Unsigned compile (what CI runs):

```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/kinlofolio-ios \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

Simulator builds need `ONLY_ACTIVE_ARCH=YES`. Without it Xcode also builds an x86_64 slice and fails with `Unable to resolve module dependency: KinlofolioCore`. The project sets this for Debug and Release. Pass it on the command line as well so an override cannot drop it.

iPhone 18 Pro simulator:

```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath /tmp/kinlofolio-iphone18 \
  ONLY_ACTIVE_ARCH=YES build
```

iPad Pro 13-inch (M5) simulator:

```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M5)' \
  -derivedDataPath /tmp/kinlofolio-ipad \
  ONLY_ACTIVE_ARCH=YES build
```

A connected device (signing uses the team already set in the project):

```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -destination 'id=DEVICE_UDID' \
  -allowProvisioningUpdates \
  -derivedDataPath /tmp/kinlofolio-device build
```

`xcrun xctrace list devices` or `xcrun devicectl list devices` prints the UDID.

## Screenshots without tapping

Launch arguments and environment variables select a tab and, optionally, open the first item. Either form works:

```sh
xcrun simctl launch booted ca.kinlofolio.prototype -KFTab memories -KFOpenFirst
```

```sh
SIMCTL_CHILD_KFTab=documents SIMCTL_CHILD_KFOpenFirst=1 xcrun simctl launch booted ca.kinlofolio.prototype
```

`simctl` forwards `SIMCTL_CHILD_` variables into the app. An Xcode scheme can set `KFTab` and `KFOpenFirst` directly.

`KFTab` is `memories`, `documents`, `chats`, `settings`, or `home`. `-KFOpenFirst` opens the first photo in the full-screen viewer, or the first document.

The Kinlofolio scheme also has a UI-test target, `KinlofolioUITests`, that launches with those arguments and checks the grid, the photo viewer, and a document. It is not part of the unsigned device compile CI runs. On a simulator:

```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -only-testing:KinlofolioUITests test
```

Package tests do not need the simulator:

```sh
swift test
```

BitChatNoiseExperiment is not linked into the app.

# iOS development preview

Open `Kinlofolio.xcodeproj` in Xcode. Select the Kinlofolio scheme. The app uses local Swift packages for the catalog and Tinode SDK. It does not resolve remote packages.

Deployment target is iOS 17. That binary runs on iOS/iPadOS 27.2.1, including an iPhone 13 Pro Max, an iPad Pro 13-inch (M5), and an iPhone 18 Pro simulator. There is no simulator named "iPhone 18". Signing uses team `997W5VQ6LA` (automatic). No certificates are stored in the repo.

Memories and Documents use a sample library generated on first launch. The catalog is not encrypted. Do not import real private photos or documents.

## Account and chats

Use **Settings → Account** for the relay username, password, and API key.
Transport options apply to the app. The update migrates previous saved conversations
and their account settings.

**Notes** is available under Chats before sign-in. It has one member, You, and
stores encrypted text and photos locally using a device-only Keychain key. Use the photo icon in Notes to attach a photo with or without text.

To add a private chat by QR code:

1. The invited person opens **Settings → Account → Show my QR code**.
2. The creator opens **Chats → + → Scan QR code** and scans that contact code.
   Confirm the fingerprint came from the intended device, enter a chat name,
   and tap **Create chat and send invitation**.
3. The invited person opens **Chats → Invitations**, reviews the invitation,
   and taps **Join chat**. The invitation is tied to their relay account and device
   key. To try again, use **Chat settings → Resend invitation**, or use
   **Show invitation QR code** to share it manually.

You can scan a QR image from Photos using **Scan QR from a photo**. Chat QR codes
contain relay identifiers and public keys. Account credentials stay in Keychain.
Set **Name** under **Settings → Account**. Invitations show the sender’s
name, and a new private chat uses that name on the recipient’s device.

Use **Chats → + → Create a group** to select two to seven peers from existing
private chats. Groups and private chats appear together in Chats. Every group
member can change the shared name in **Chat settings**. Group owners can add
peers from **Members → +**. Added peers receive only new messages.

Inside a conversation, tap the photo icon to pick an image and review its
compressed preview before sending. The relay receives encrypted previews.

Member removal controls, original-quality files, and calls
remain pending.

For Simulator, leave Xcode signing enabled. The simulator-only app identifier lets
Kinlofolio store its test account and device key in the simulator Keychain.
Use a separate relay account for simulator testing.

For a real iPhone, choose your signing team in Signing & Capabilities and use a unique bundle ID if needed.
No signing credentials are stored in the repository. BLE/LAN permissions will be added with the actual adapters.

Unsigned compile check:
```sh
xcodebuild -project apps/ios/Kinlofolio.xcodeproj -scheme Kinlofolio \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/kinlofolio-ios-build CODE_SIGNING_ALLOWED=NO build
```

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

## Native Tinode Chats preview

The separate integrated preview opens the encrypted Kinlofolio chat list and local Notes inside its own app container. Launch with the `-KFStandardTinodeTest` argument to test the standard Tinode UIKit client inside Chats. Use test conversations for that mode because standard Tinode messages are visible to the server.

Prepare a new workspace from the `tinode-ios` checkout at `ce741d04`. The preparation script needs Ruby with the `xcodeproj` gem and a local file containing the relay API key.

```sh
apps/ios/NativeTinodePreview/prepare.sh /path/to/tinode-ios /tmp/kinlofolio-native-preview /path/to/api-key.txt
cd /tmp/kinlofolio-native-preview
pod install
```

Open `Tinodios.xcworkspace` and build the Tinodios scheme. The generated workspace contains the test API key and should stay outside Git. For a simulator build, use iOS deployment target 17.0 and disable user script sandboxing for the CocoaPods build phases. The preview bundle is `ca.kinlofolio.native-chats-preview`.

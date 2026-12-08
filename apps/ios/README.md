# iOS development preview

Open Kinlofolio.xcodeproj in Xcode. Select the Kinlofolio scheme.
The project compiles the same core source files used by the Swift package, through relative file references.
It does not require network package resolution.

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

Member removal controls, original-quality files, read receipts, and calls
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

# Tinode iOS SDK

This is the SDK portion of [tinode/ios](https://github.com/tinode/ios), pinned
to commit `a4db1251549c40b7aa4f269cd79234eb4c07baff`. See [LICENSE](LICENSE)
for the upstream Apache 2.0 license.

Kinlofolio adds a local Swift package manifest and exposes the greeting and login
model initializers. It also imports UIKit explicitly in TheCard.swift for Swift Package Manager builds. The iOS app uses SDK models for greeting, sign-in, subscriptions, topic setup, invitations, publishing,
and history with Kinlofolio's relay session,
which preserves the existing encrypted payload format and connection behavior.
The publish model also accepts application-defined JSON alongside its original
Drafty initializer.

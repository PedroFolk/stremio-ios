# Stremio iOS

Native SwiftUI client for the [Stremio add-on protocol](https://github.com/Stremio/stremio-addon-sdk/blob/master/docs/protocol.md), designed after the approved **v2 Pure OLED + Liquid Glass** prototype.

- Pure OLED `#000000` UI, full-bleed hero and backdrops, no visible scroll bars.
- Liquid Glass controls (`.glassEffect()` on iOS 26+, ultra-thin material fallback on iOS 18).
- **Smart Play**: one white Play button that auto-picks the best source from your rules; other sources live behind a bottom sheet.
- **Continue Watching / Up Next** stored locally.
- **Network privacy**: HTTPS-only, Zero-P2P (no raw torrent/magnet streams), ephemeral URL session, optional SOCKS5 / Tailscale proxy.
- Add-on manifest URLs (which may embed debrid tokens) are stored in the **iOS Keychain**, never in `UserDefaults`.

## Architecture

| Area | Location |
|---|---|
| App entry | `StremioIOS/Sources/StremioIOSApp.swift` |
| Models, Keychain, privacy networking, Continue Watching | `StremioIOS/Sources/Core/` |
| Stremio add-on client + Smart Play ranking | `StremioIOS/Sources/Protocol/` |
| SwiftUI screens + Liquid Glass components | `StremioIOS/Sources/UI/` |
| AVPlayer wrapper | `StremioIOS/Sources/Player/` |
| Unit tests | `StremioIOSTests/` |
| UI tests (simulator screenshots) | `StremioIOSUITests/` |

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen); `*.xcodeproj` is git-ignored.

```bash
brew install xcodegen
xcodegen generate
open StremioIOS.xcodeproj
```

## CI

`.github/workflows/ios-ci.yml` runs on every push and pull request on a GitHub `macos-latest` runner:

1. Installs XcodeGen and generates the project.
2. Picks an available iPhone simulator dynamically.
3. Runs `StremioIOSTests` and `StremioIOSUITests`.
4. Builds an unsigned Release app for `iphoneos` and packages `StremioIOS-unsigned.ipa`.
5. Uploads the `.ipa` and `TestResults.xcresult` as workflow artifacts.

## Install on iPhone with AltStore / SideStore

1. Open the repository on GitHub → **Actions** → latest successful **iOS CI** run.
2. Under **Artifacts**, download **StremioIOS-unsigned-ipa** and unzip it to get `StremioIOS-unsigned.ipa`.
3. Send the `.ipa` to your iPhone (Files / AirDrop / iCloud Drive).
4. Open **AltStore** or **SideStore** → **My Apps** → **+** → pick `StremioIOS-unsigned.ipa`. It is re-signed locally with your Apple ID.
5. Free Apple IDs must refresh sideloaded apps every 7 days (SideStore can refresh over Wi-Fi).

The build is unsigned on purpose: signing happens on your device through AltStore / SideStore.

# VaultScope for iOS

[![Platform: iOS 18+](https://img.shields.io/badge/Platform-iOS%2018%2B-blue.svg)](https://developer.apple.com/ios/)
[![Swift: 6](https://img.shields.io/badge/Swift-6-orange.svg)](https://swift.org)
[![Build Tool: xtool](https://img.shields.io/badge/Toolchain-xtool-purple.svg)](https://xtool.org)
[![License: Noncommercial](https://img.shields.io/badge/License-PolyForm%20Noncommercial%201.0.0-green.svg)](LICENSE)

The native VaultScope app for iPhone and iPad. It manages everything in your VaultScope customer dashboard, except ordering and paying, which stay on [vaultscope.de](https://vaultscope.de).

The app is plain SwiftUI with system controls, system colors and SF Symbols, so it follows the Apple Human Interface Guidelines and picks up Dark Mode, Dynamic Type and iPad multitasking on its own.

### Layout on every device

Every tab is a list-detail split view (`AdaptiveSplitView` in `App/AdaptiveLayout.swift`):

- **iPhone, folded iPhone Duo, narrow multitasking windows:** one navigation stack.
- **iPad and wide windows:** list and detail side by side.
- **Open iPhone Duo (iOS 27.1+):** list and detail side by side, with the column boundary on the fold and content kept clear of it. The fold comes from SwiftUI's reserved regions (`GeometryProxy.reservedRegions(kind: .division)`), not from device names or screen sizes. Sign-in and the lock screen keep their content off the fold too.

## What you can do

| Area | Features |
|---|---|
| **Home** | Needs-attention list (overdue invoices, suspended or ending services, tickets waiting for you), service counts, billing summary, recent activity |
| **Cloud VPS** | Status, specs, power (start, stop, restart, force stop), root credentials, rename, reinstall, cancel and resume |
| **Dedicated servers** | Everything above plus IPMI / remote console access |
| **OCD apps and game servers** | Power, live logs, environment variables, Compose file, domains and server addresses (with DNS verification), databases, version and updates, groups, export bundle |
| **App hosting** | Groups (create, rename, start and stop together), your own nodes (add over SSH, verify, remove) |
| **SFTP storage** | Connection details and credentials, quota |
| **Support** | Tickets, live replies, photo attachments, related service |
| **Account** | Profile and VAT check, password, two-factor authentication with recovery codes, passkeys (list and remove), file access password, billing overview, invoices with PDF, billing emails, activity log, API keys with presets, Discord status, data export, account deletion |
| **Notifications** | Support replies, services that become ready, are suspended or end, new and overdue invoices. VaultScope has no push service for customers, so the app checks in a background refresh (`Core/AccountWatch.swift`) and posts local notifications; iOS decides how often. Tapping one opens the ticket, service or billing. Can be turned off in App Settings. |
| **App** | Face ID / Touch ID lock, keychain-stored session |

### Deliberately not in the app

- **Ordering and payments.** Open invoices link to the website.
- **Adding passkeys** and **linking Discord.** Both need a browser or app entitlements that sideloaded apps don't have. Use the website, then manage them in the app.
- **VPS VNC console.**

## Requirements

- iOS 18 or newer
- To build: Swift 6 and [xtool](https://xtool.org) with the Darwin SDK (see below). No Mac or Xcode installation is needed.

## Build

```bash
./xtool.sh check      # verify the toolchain
./xtool.sh build      # compile
./xtool.sh package    # produce xtool/VaultScope.ipa (unsigned)
```

The IPA is **unsigned**. Install it with [Sideloadly](https://sideloadly.io), [AltStore](https://altstore.io) / SideStore, or [TrollStore](https://github.com/opa334/TrollStore), which sign it with your own Apple ID or bypass signing.

To sign and install directly with xtool:

```bash
xtool auth login
./xtool.sh run
```

### One-time xtool setup on Linux or WSL

1. Install a Swift 6 toolchain (for example with [swiftly](https://github.com/swiftlang/swiftly)) and [xtool](https://xtool.org).
2. Install the Darwin SDK from an Xcode download: `xtool sdk install /path/to/Xcode.xip --slim`

## Project layout

```text
VaultScope-iOS/
├── Package.swift          Swift package (iOS 18, Swift 6 language mode)
├── xtool.yml              Bundle id, icon and localization folders for xtool
├── Info.plist             Display name, Face ID usage text, supported languages
├── Localization/          en.lproj and de.lproj (UI strings, permission prompts)
├── AppIcon.png            1024 px app icon
├── xtool.sh               Build and install helper
└── Sources/VaultScope/
    ├── Core/              API client, Keychain, formatting, ticket live stream
    ├── Models/            Decodable API models
    ├── App/               Entry point, root tabs, session model, theme
    └── Features/
        ├── Auth/  Home/  Services/  OCD/  Support/  Account/
```

## Languages

The app is in English and German and follows the iPhone's language (or the per-app language in Settings › VaultScope). German uses the formal "Sie", like vaultscope.de/de, and website links open the German pages.

- The English text in the code is the key. SwiftUI looks up literals in `Text`, `Button`, `Label` and the like on its own; text built in code uses `String(localized:)`.
- German strings live in `Localization/de.lproj/Localizable.strings`. A new string needs a line there, with the same placeholders (`%@` for text, `%lld` for numbers).
- Status, category and activity values from the API are translated in `String.displayText` (`Core/Format.swift`). Unknown values fall back to a readable form of the raw value.
- Server messages (for example a validation error) are shown as the API sends them.

## How it talks to VaultScope

The app uses the same customer API as the website (`https://api.vaultscope.de`). It signs in with email or username, password and, if enabled, a two-factor code. The token is kept in the Keychain, is only sent as a bearer header, and is dropped when the server says the session ended. Live ticket updates use a single-use stream ticket, so the token never appears in a URL.

Changing your password or two-factor setting ends every session on purpose, including the one in the app. It asks you to sign in again.

## Releases

`.github/workflows/release.yml` builds the IPA on a macOS runner and attaches it to a GitHub release when you push a `v*` tag. It has not been run yet, so check the first run.

## License

[PolyForm Noncommercial 1.0.0](LICENSE)

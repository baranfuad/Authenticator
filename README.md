# Authenticator for macOS

[![CI](https://github.com/baranfuad/Authenticator/actions/workflows/ci.yml/badge.svg)](https://github.com/baranfuad/Authenticator/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/baranfuad/Authenticator)](https://github.com/baranfuad/Authenticator/releases/latest)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-blue)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE.txt)

A native, free, menu-bar TOTP (2FA) authenticator for macOS. Your one-time codes live one click
away in the status bar, your secrets stay in the macOS Keychain, and nothing ever leaves your Mac.

<p align="center">
  <img src="docs/screenshots/codes.png" alt="Codes in the menu bar" width="260">
  <img src="docs/screenshots/edit.png" alt="Editing an account" width="260">
</p>
<p align="center">
  <img src="docs/screenshots/settings.png" alt="Settings" width="400">
  <img src="docs/screenshots/about.png" alt="About" width="280">
</p>
<p align="center"><sub>Screenshots use demo accounts.</sub></p>

## Why this exists

Most authenticator apps are mobile-first, and the ones that let you **import codes from other
authenticator apps' QR exports** are usually paid. This app does it for free: point it at a QR
image exported by another authenticator (including Google Authenticator migration exports) and it
imports your accounts directly. It is a small, dependency-free, auditable tool built for people who
want their 2FA on the desktop without trusting a cloud service.

## Features

- **Menu-bar native**: lives in the macOS status bar for instant access.
- **Import from anywhere**:
  - Scan QR codes from image files (PNG, JPG) via the Vision framework.
  - Import `otpauth://` URLs.
  - Import Google Authenticator backups (`otpauth-migration://`).
  - Manual entry.
- **Security-first**:
  - Secrets stored in a single, encrypted macOS Keychain item (AES-256).
  - In-memory secrets cleared when the app is backgrounded.
  - Secrets never written to logs.
  - Biometric authentication (Touch ID) with passcode fallback.
  - Configurable auto-lock (30 seconds to 1 day, or never).
- **RFC 6238 compliant** TOTP with SHA1/SHA256/SHA512 support.
- **Zero external dependencies** -- everything is built on Apple frameworks.

## Architecture

```
UI (SwiftUI + AppKit)
  ContentView . ImportView . MenuWindowController . Views/Components/*
Services
  TOTPService        - RFC 6238 code generation
  QRScannerService   - otpauth:// and otpauth-migration:// parsing
  CameraService      - camera capture for QR scanning
  QRExportService    - export accounts as QR
  LockManager        - auto-lock timeout + biometric authentication
  HapticService      - feedback
  Logger             - sanitized logging (secrets never logged)
Storage
  SecretsStore       - single Keychain item (vault) holding accounts + secrets as JSON
  AccountStore       - observable account list on top of the vault
  KeychainService    - raw Keychain operations
Models
  Account            - account metadata model
```

### Security model

**Single Keychain item.** All accounts (secrets and their metadata) are stored as one encrypted JSON
vault in a single Keychain item, rather than one item per account. macOS prompts for Keychain access once per item; with many
accounts, a per-item design would prompt endlessly. One item means one permission request, then it
just works. macOS encrypts the item at rest (AES-256).

**Nothing in preferences.** Account metadata (issuer, label, algorithm, digits, period) lives in the
same Keychain vault as the secrets and is written in the same single write, so a lost or reset
preferences file can neither expose nor orphan an account. Data from older builds that kept it in
UserDefaults is migrated once, verified by reading it back, and only then removed from preferences.

For the full TOTP algorithm, the Google migration protobuf format, and base32 decoding, see
[ARCHITECTURE.md](ARCHITECTURE.md).

## Install

Download the latest build from [Releases](https://github.com/baranfuad/Authenticator/releases) and drag the
app into your Applications folder, or build it from source (below).
See [INSTALL.md](INSTALL.md) for step-by-step instructions.

## Build from source

```bash
git clone https://github.com/baranfuad/Authenticator.git
cd Authenticator
./build.sh --release
```

See [BUILD.md](BUILD.md) for requirements and details.

## Requirements

- macOS 15.0 or later
- (To build) Xcode 16+ and Swift 6

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT. See [LICENSE.txt](LICENSE.txt).

## Author

**Baran Akter** · [GitHub](https://github.com/baranfuad) · [baranfuad@gmail.com](mailto:baranfuad@gmail.com)

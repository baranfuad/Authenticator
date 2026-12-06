# CLAUDE.md

Guidance for Claude Code (and other AI assistants) working in this repository.

## Project
Authenticator: a native macOS menu-bar TOTP (2FA) code generator.
Swift 6 (strict concurrency), SwiftUI + AppKit, macOS 15+, zero third-party dependencies.
Owner: Baran Akter (https://github.com/baranfuad).

## Layout
- `Sources/App` - entry point, AppDelegate (status item + popover), Info.plist, entitlements
- `Sources/Views` - SwiftUI views; `MenuWindowController.swift` holds About + Settings
- `Sources/Services` - TOTP, QR parsing/import, backup crypto, lock manager, logger
- `Sources/Storage` - single Keychain vault (`SecretsStore`), `AccountStore`, `KeychainService`
- `Tests/` - XCTest suite (uses a separate `.tests` Keychain service, never the live one)
- `project.yml` - XcodeGen spec; `Authenticator.xcodeproj` is generated from it

## Commands
```bash
xcodegen generate                       # after editing project.yml or adding files
./build.sh --release                    # build
xcodebuild test -project Authenticator.xcodeproj -scheme AuthenticatorTests -destination 'platform=macOS'
```
CI (`.github/workflows/ci.yml`) runs the same build and tests on every push and PR.

## Rules
- Never add third-party dependencies.
- Secrets never go to logs, UserDefaults, or plaintext files. All account data lives in the one
  Keychain item (service `com.baranfuad.authenticator`, key `com.baranfuad.authenticator.vault.v1`).
- Do not remove the popover screen-capture shield (`sharingType = .none` in AppDelegate).
- Never put real 2FA secrets in tests, docs or screenshots; use demo values like `JBSWY3DPEHPK3PXP`.
- Keep changes small, add or update tests, and keep `CHANGELOG.md` up to date.
- Open roadmap work is tracked in GitHub issues (label `roadmap`).

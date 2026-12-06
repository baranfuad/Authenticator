# Changelog

All notable changes to this project are documented here. This project adheres to
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.0] - 2026-12-06
First public release.

### Added
- Menu-bar (status bar) TOTP authenticator for macOS.
- QR code import from image files (Vision framework).
- `otpauth://` URL import.
- Google Authenticator migration import (`otpauth-migration://`).
- Manual account entry.
- RFC 6238 TOTP generation with SHA1/SHA256/SHA512.
- Biometric (Touch ID) authentication with passcode fallback.
- Configurable auto-lock (30 seconds to 1 day, or never).
- Single encrypted Keychain item for secret storage.
- Unit test suite.

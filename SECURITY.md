# Security Policy

## Reporting a Vulnerability

If you discover a security vulnerability in Authenticator, please report it
privately so it can be fixed before public disclosure.

- Use the repository's private vulnerability reporting (GitHub: Security > Report a vulnerability).
- Please do not open a public issue for security problems.

Include as much detail as you can:

- A description of the vulnerability and its impact.
- Steps to reproduce, or a proof of concept.
- The app version and macOS version you tested on.

You can expect an acknowledgement of your report, and an update once the issue
has been investigated and a fix is planned.

## Scope

Authenticator stores TOTP secrets in the macOS Keychain and keeps all data on
device. Areas of particular interest for security reports:

- Handling and storage of TOTP secrets.
- The encrypted backup format (password-based key derivation and encryption).
- Any path that could expose secrets in logs, screenshots, exports, or the UI.

## Supported Versions

Security fixes target the latest released version. Please make sure you are on
the most recent version before reporting.

# Contributing

Thanks for your interest in improving this project.

## Ground rules
- Keep it dependency-free. This is a security tool; every added dependency widens the audit surface.
  Do not add third-party packages without a strong, discussed reason.
- Never weaken the security model. Secrets stay in the Keychain, never in logs, never in plaintext
  on disk, and the single-Keychain-item design stays unless there is a better security argument.
- Match the existing style: Swift 6 strict concurrency, Apple frameworks only, small surgical changes.

## Workflow
1. Fork and branch from the default branch.
2. Make focused changes with clear commit messages.
3. Ensure the test suite passes:
   `xcodebuild test -project Authenticator.xcodeproj -scheme AuthenticatorTests -destination 'platform=macOS'`
4. Open a pull request describing what changed and why.

## Reporting security issues
If you find a security problem, please report it privately to the maintainer (Baran Akter,
[baranfuad@gmail.com](mailto:baranfuad@gmail.com)) or via GitHub private vulnerability reporting,
rather than opening a public issue.

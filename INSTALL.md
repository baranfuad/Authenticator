# Install

## Requirements
- macOS 15.0 (Sequoia) or later.

## From a release
Prebuilt downloads are published on the
[Releases page](https://github.com/baranfuad/Authenticator/releases) when a version is released.
If no release is listed yet, use **From source** below.

1. Download the latest `Authenticator.dmg` (or zipped `Authenticator.app`).
2. Open the `.dmg` and drag **Authenticator** into your **Applications** folder
   (or unzip the app and move it into **Applications** yourself).
3. Launch it. If the build is not notarized, macOS Gatekeeper blocks the first launch.
   To allow it: right-click the app -> **Open** -> confirm **Open**, or go to
   **System Settings -> Privacy & Security** and click **Open Anyway**. You only do this once.
4. The app appears in your menu bar (status bar), not the Dock. Click the menu-bar icon to use it.
5. On first launch it will ask for authentication (Touch ID or your Mac passcode).

## From source
Requires Xcode 16+ (see [BUILD.md](BUILD.md)).

```bash
git clone https://github.com/baranfuad/Authenticator.git
cd Authenticator
./build.sh --release
./install.sh          # copies Authenticator.app into /Applications
```

## First steps
- Add an account: click the menu-bar icon -> import a QR image, paste an `otpauth://` link, import
  a Google Authenticator migration export, or enter a key manually.
- Your codes refresh automatically. Click a code to copy it.

## Uninstall
- Quit the app, then move **Authenticator** from Applications to the Trash. Your accounts are stored
  in the macOS Keychain; remove the `com.baranfuad.authenticator.vault.v1` item (service `com.baranfuad.authenticator`)
  via Keychain Access if you want to erase them too.

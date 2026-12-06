# Build

## Requirements
- macOS 15.0+
- Xcode 16+
- Swift 6 (strict concurrency)

No external dependencies. The project uses only Apple frameworks, so there is nothing to fetch from
a package manager.

## Generate the Xcode project
The project is defined declaratively in `project.yml` and generated with
[XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
xcodegen generate
```

This produces `Authenticator.xcodeproj` from `project.yml`.

## Build

```bash
./build.sh            # Release build (default)
./build.sh --debug    # Debug build
./build.sh --release  # Release build (explicit)
```

Or directly with xcodebuild:

```bash
xcodebuild build -project Authenticator.xcodeproj -scheme Authenticator -configuration Release -destination 'platform=macOS'
```

## Test

```bash
xcodebuild test -project Authenticator.xcodeproj -scheme AuthenticatorTests -destination 'platform=macOS'
```

## Install a local build

```bash
./install.sh          # copies the built .app into /Applications
```

## Release builds
For distribution, enable Hardened Runtime and App Sandbox (see `project.yml`) and sign the app with
your Developer ID. These are relaxed by default for local development convenience.

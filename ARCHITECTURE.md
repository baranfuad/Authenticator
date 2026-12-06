# Architecture -- TOTP, Migration Protobuf, Base32

Technical reference for how this app generates codes and imports accounts. Everything here is
standard, framework-only, and dependency-free.

## 1. TOTP (RFC 6238)

TOTP is the time-based variant of HOTP. Two inputs: a base32 secret and a counter derived from the
clock.

### Algorithm

```
1. counter   = floor(unix_time / period)      # default period = 30
2. counter8  = big_endian_64(counter)          # 8 bytes, BIG-ENDIAN
3. hmac      = HMAC-SHA(secret, counter8)       # SHA1 default; SHA256/512 supported
4. offset    = hmac[last_byte] & 0x0F           # low nibble of the last byte
5. truncated = hmac[offset .. offset+4]         # 4 bytes
6. truncated = truncated & 0x7FFFFFFF           # clear the sign bit
7. code      = truncated % 10^digits            # default 6 digits
```

### The big-endian detail (the one that bites everyone)

Apple platforms are little-endian, and Swift's native byte views (`withUnsafeBytes`) return
little-endian bytes. If you encode the counter that way, your codes will not match any other
authenticator. The counter MUST be serialized big-endian. The reliable way is explicit shifting:

```
counter8[0] = UInt8((counter >> 56) & 0xFF)
counter8[1] = UInt8((counter >> 48) & 0xFF)
...
counter8[7] = UInt8( counter        & 0xFF)
```

### Verifying with the RFC test vector

RFC 6238 publishes a public test vector. With the ASCII secret `12345678901234567890` (base32
`GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ`), SHA1, 8 digits, at Unix time 59 (T=1), the expected code is
`94287082`. Use this to validate an implementation -- it is public and owned by no one.

## 2. Google Authenticator migration (otpauth-migration://)

Google Authenticator exports accounts as a QR encoding this URL:

```
otpauth-migration://offline?data=<base64-encoded-protobuf>
```

### Protobuf message

```
message OTPParameters {
  string    secret    = 1;   // raw bytes, base32-encode for display
  string    name      = 2;   // account label
  string    issuer    = 3;   // service name
  Algorithm algorithm = 4;   // SHA1 / SHA256 / SHA512
  int32     digits    = 5;   // 6 or 8
  int32     period    = 6;   // usually 30
}

message MigrationPayload {
  repeated OTPParameters otp_parameters = 1;
}
```

### Manual tag-based parse (no protobuf library)

To stay dependency-free, the payload is parsed by walking protobuf wire tags directly. Each tag
byte encodes `(field_number << 3) | wire_type`. The length-delimited fields we need:

- `0x0A` -> field 1, wire type 2 -> secret
- `0x12` -> field 2, wire type 2 -> name
- `0x1A` -> field 3, wire type 2 -> issuer

Each length-delimited field is followed by a length byte, then that many bytes of data. The outer
payload's `otp_parameters` (field 1) wraps each account, and the inner fields are parsed the same way.

### URL-encoding gotcha

The `data=` parameter is base64, but it arrives URL-encoded (for example `%2F` for `/`). Decode the
percent-encoding BEFORE base64-decoding, or the decode fails:

```
let decoded = raw.removingPercentEncoding ?? raw
```

## 3. Base32 decoding (RFC 4648)

Secrets are base32 text. Decoding accumulates 5 bits per character and emits a byte whenever at
least 8 bits are buffered.

- Alphabet: `ABCDEFGHIJKLMNOPQRSTUVWXYZ234567`
- Input is uppercased; padding (`=`) and spaces are stripped.
- For each character: shift the accumulator left by 5, OR in the character's index, add 5 to the
  bit count. When the bit count reaches 8, output the top 8 bits as a byte and subtract 8.

## 4. Storage model

- **Vault**: one Keychain item (service `com.baranfuad.authenticator`, account `com.baranfuad.authenticator.vault.v1`)
  holding a JSON object `{version, accounts: [Account], secrets: {uuid: base32_secret}}`. Encrypted
  at rest by macOS. One item = one access permission for all accounts. Metadata and secret of an
  account are always written in the same single write, so neither can exist without the other.
- **Nothing in UserDefaults.** Older builds kept accounts and secrets in preferences
  (`com.baranfuad.authenticator.accounts`, `com.baranfuad.authenticator.secrets`). On first launch they are copied into
  the vault, read back and compared, and only then removed from preferences.
- **Fail closed.** If the vault exists but cannot be read (access denied, corrupt data), the app
  shows an error with a retry button instead of an empty list, and never writes over the vault.

## 5. Design principles

- **No external dependencies.** Everything is Apple-framework only (SwiftUI, AppKit, Vision,
  LocalAuthentication, CryptoKit, Security). For a security tool this keeps the surface auditable.
- **Secrets never leave secure storage in plaintext.** They are not logged, and the in-memory cache
  is cleared when the app is backgrounded.

#!/usr/bin/env python3
"""Mutation testing for the data-safety and code-correctness guarantees.

Each mutation deliberately re-introduces a known bug class into a COPY of the project, runs the
full test suite there, and expects at least one test to fail ("killed"). A surviving mutation
means a guarantee is not protected by tests. The working tree is never modified.

Usage: python3 -I scripts/mutation_test.py [mutation-id ...]
Exit code: 0 if every mutation is killed, 1 otherwise.
"""
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# (id, file, original, mutated, what the bug would mean)
# Mutations that break test isolation would let tests write to the live Keychain service, so for
# those only the read-only StorageIsolationTests run (see ISOLATION_ONLY).
MUTATIONS = [
    ("M01-endian", "Sources/Services/TOTPService.swift",
     "var counterBE = counter.bigEndian", "var counterBE = counter",
     "TOTP counter fed to HMAC in host (little-endian) byte order"),
    ("M02-truncation", "Sources/Services/TOTPService.swift",
     "let b1 = UInt32(truncated[0]) << 24", "let b1 = UInt32(truncated[0]) << 16",
     "dynamic truncation assembles bytes in the wrong order"),
    ("M03-plaintext-write", "Sources/Storage/SecretsStore.swift",
     "        try storage.write(try encode(newVault))\n        cached = newVault",
     "        legacyDefaults?.set(try encode(newVault), forKey: Self.legacyDefaultsKey)\n        cached = newVault",
     "vault written to plaintext UserDefaults instead of the Keychain"),
    ("M04-migrate-delete-first", "Sources/Storage/SecretsStore.swift",
     "        try storage.write(try encode(vault))\n",
     "        defaults.removeObject(forKey: Self.legacyDefaultsKey)\n        defaults.removeObject(forKey: Self.legacyAccountsKey)\n        try storage.write(try encode(vault))\n",
     "plaintext copy deleted before the Keychain copy is safely written"),
    ("M05-no-readback-verify", "Sources/Storage/SecretsStore.swift",
     "(try? JSONDecoder().decode(Vault.self, from: readBack)) == vault",
     "!readBack.isEmpty || true",
     "migration does not verify the Keychain copy before deleting plaintext"),
    ("M06-overwrite-corrupt", "Sources/Storage/SecretsStore.swift",
     "                // Never overwrite a blob we cannot read: that would destroy the user's accounts.\n                throw SecretsStoreError.decodingFailed",
     "                cached = Vault(); isLoaded = true; return",
     "an unreadable Keychain vault is treated as empty and later overwritten"),
    ("M07-cache-before-write", "Sources/Storage/SecretsStore.swift",
     "        try storage.write(try encode(newVault))\n        cached = newVault",
     "        cached = newVault\n        try? storage.write(try encode(newVault))",
     "a failed Keychain write is ignored and memory diverges from disk"),
    ("M08-no-lock", "Sources/Storage/SecretsStore.swift",
     "    func update(_ change: (inout Vault) throws -> Void) throws -> Vault {\n        lock.lock(); defer { lock.unlock() }\n",
     "    func update(_ change: (inout Vault) throws -> Void) throws -> Vault {\n",
     "concurrent writes race and lose data"),
    ("M09-tests-hit-production", "Sources/Storage/SecretsStore.swift",
     "        if isRunningTests {\n            return SecretsStore(",
     "        if false && isRunningTests {\n            return SecretsStore(",
     "test process uses the live Keychain service"),
    ("M10-migration-drops-accounts", "Sources/Storage/SecretsStore.swift",
     "            vault.accounts = accounts\n",
     "            _ = accounts\n",
     "migration from plaintext preferences loses the account list"),
    ("M11-metadata-outside-vault", "Sources/Storage/AccountStore.swift",
     "            vault.accounts.append(account)\n",
     "",
     "account metadata not stored in the vault (accounts vanish on restart)"),
    ("M12-non-atomic-add", "Sources/Storage/AccountStore.swift",
     "        apply(try secretsStore.update { vault in\n            vault.secrets[account.id.uuidString] = secret\n            vault.accounts.append(account)\n        })",
     "        try secretsStore.setSecret(secret, for: account.id.uuidString)\n        apply(try secretsStore.update { vault in\n            vault.accounts.append(account)\n        })",
     "secret and metadata written separately (a failure leaves an orphan)"),
    ("M13-migration-base32", "Sources/Services/QRScannerService.swift",
     "            buffer = (buffer << 8) | UInt64(byte)",
     "            buffer = (buffer << 8) ^ UInt64(byte >> 1)",
     "migration secret bytes converted to the wrong base32 secret"),
    ("M14-migration-issuer", "Sources/Services/QRScannerService.swift",
     "issuer = String(data: Data(issuerData), encoding: .utf8) ?? \"\"",
     "issuer = String(data: Data(issuerData), encoding: .ascii) ?? \"\"",
     "non-ASCII issuer names corrupted on import"),
    ("M16-retry-keeps-error", "Sources/Storage/AccountStore.swift",
     "            apply(try secretsStore.snapshot())\n            loadError = nil",
     "            apply(try secretsStore.snapshot())",
     "\"Try Again\" cannot recover after access is granted"),
    ("M17-silent-empty-list", "Sources/Storage/AccountStore.swift",
     "            loadError = error.localizedDescription\n",
     "",
     "unreadable vault shown as a silent empty list (today's symptom)"),
    ("M18-plaintext-accounts-left", "Sources/Storage/SecretsStore.swift",
     "        defaults.removeObject(forKey: Self.legacyAccountsKey)\n",
     "",
     "plaintext account list left behind in preferences after migration"),
    ("M19-no-live-guard", "Sources/Storage/KeychainService.swift",
     "        if Self.isTestProcess && service == Self.liveService {",
     "        if false {",
     "second safety net removed: tests could reach the live Keychain service"),
    ("M20-duplicate-stops-import", "Sources/Services/QRExportService.swift",
     "            for account in accounts {\n                importAccount(account, into: &summary)\n            }",
     "            for account in accounts {\n                importAccount(account, into: &summary)\n                if summary.duplicates > 0 { break }\n            }",
     "one existing account silently stops the rest of an import"),
    ("M21-duplicate-as-failure", "Sources/Services/QRExportService.swift",
     "        } catch AccountError.alreadyExists {\n            summary.duplicates += 1",
     "        } catch AccountError.alreadyExists {\n            summary.failed += 1",
     "import summary misreports existing accounts"),
    ("M22-payload-in-log", "Sources/Services/QRScannerService.swift",
     'Logger.shared.log("QR code detected (\\(payload.hasPrefix("otpauth-migration") ? "migration" : "otpauth"))", level: .debug)',
     'Logger.shared.log("QR code detected: \\(payload.prefix(50))...", level: .debug)',
     "migration payload (contains secret bytes) written to the log"),
    ("M23-names-in-log", "Sources/Storage/AccountStore.swift",
     'Logger.shared.log("Account added: \\(account.issuer)", level: .info)',
     'Logger.shared.log("Account added: \\(account.issuer)/\\(account.accountName)", level: .info)',
     "account names / e-mail addresses written to the log"),
    ("M24-test-logs-in-app-folder", "Sources/Services/Logger.swift",
     '        if NSClassFromString("XCTestCase") != nil {',
     "        if false {",
     "test runs write fake events into the app's real log folder"),
    ("M15-keychain-test-service", "Sources/Storage/KeychainService.swift",
     "NSClassFromString(\"XCTestCase\") != nil ? \"com.baranfuad.authenticator.tests\" : \"com.baranfuad.authenticator\"",
     "\"com.baranfuad.authenticator\"",
     "KeychainService.shared touches the live service from tests"),
]


ISOLATION_ONLY = {"M09-tests-hit-production", "M15-keychain-test-service", "M19-no-live-guard",
                  "M24-test-logs-in-app-folder"}
# Tests that never read or write storage; the only ones run for ISOLATION_ONLY mutations.
ISOLATION_TESTS = ["StorageIsolationTests/testSharedSecretsStoreUsesTestKeychainService",
                   "StorageIsolationTests/testSharedKeychainServiceUsesTestService",
                   "StorageIsolationTests/testProductionLocationsAreFixed",
                   "StorageIsolationTests/testTestProcessIsDetected"]
LIVE_SERVICE = "com.baranfuad.authenticator"


def live_keychain_items():
    """Account names stored under the live service (metadata only, never secret values)."""
    out = subprocess.run(["security", "dump-keychain"], stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, text=True, errors="replace").stdout
    items, block = set(), []
    for line in out.splitlines() + ["keychain:"]:
        if line.startswith("keychain:") and block:
            text = "\n".join(block)
            if f'"svce"<blob>="{LIVE_SERVICE}"' in text:
                for b in block:
                    if '"acct"<blob>=' in b:
                        items.add(b.split("=", 1)[1].strip())
            block = []
        block.append(line)
    return items


def run_tests(workdir, derived, only=None):
    cmd = ["xcodebuild", "test", "-project", "Authenticator.xcodeproj", "-scheme", "AuthenticatorTests",
           "-destination", "platform=macOS", "-derivedDataPath", derived]
    for test in only or []:
        cmd.append(f"-only-testing:AuthenticatorTests/{test}")
    proc = subprocess.run(cmd, cwd=workdir, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    out = proc.stdout
    if "** TEST SUCCEEDED **" in out:
        return "survived", ""
    failing = sorted({line.split("[", 1)[1].split("]", 1)[0]
                      for line in out.splitlines() if ": error: -[" in line and "]" in line})
    if failing:
        return "killed", ", ".join(failing[:4]) + (" ..." if len(failing) > 4 else "")
    if "error:" in out:
        return "killed", "does not compile"
    return "killed", "suite failed"


def main():
    wanted = set(sys.argv[1:])
    selected = [m for m in MUTATIONS if not wanted or m[0] in wanted]
    base = tempfile.mkdtemp(prefix="auth-mutation-")
    pristine = os.path.join(base, "pristine")
    shutil.copytree(ROOT, pristine, ignore=shutil.ignore_patterns(".git", "build", "log", "*.xcresult"))
    derived = os.path.join(base, "derived")

    print("baseline ...", flush=True)
    status, _ = run_tests(pristine, derived)
    if status != "survived":
        print("BASELINE FAILS - fix the suite before mutation testing")
        return 1

    live_before = live_keychain_items()
    results = []
    for mid, rel, original, mutated, meaning in selected:
        work = os.path.join(base, mid)
        shutil.copytree(pristine, work)
        path = os.path.join(work, rel)
        src = open(path, encoding="utf-8").read()
        if src.count(original) != 1:
            results.append((mid, "INVALID", "anchor not found exactly once", meaning))
            print(f"{mid}: INVALID (anchor)", flush=True)
            continue
        open(path, "w", encoding="utf-8").write(src.replace(original, mutated))
        only = None
        if mid in ISOLATION_ONLY:
            only = ISOLATION_TESTS + (["StorageIsolationTests/testLiveKeychainServiceIsBlockedInTests"]
                                      if mid == "M19-no-live-guard" else []) \
                + (["ImportFlowTests/testTestLogsAreNotWrittenToTheAppLogFolder"]
                   if mid == "M24-test-logs-in-app-folder" else [])
        status, detail = run_tests(work, derived, only)
        results.append((mid, status.upper(), detail, meaning))
        print(f"{mid}: {status.upper()}  {detail}", flush=True)
        if live_keychain_items() != live_before:
            print(f"ABORT: {mid} changed items under the live Keychain service {LIVE_SERVICE}")
            return 2
        shutil.rmtree(work, ignore_errors=True)

    killed = sum(1 for r in results if r[1] == "KILLED")
    print(f"\n{killed}/{len(results)} mutations killed")
    for mid, status, detail, meaning in results:
        if status != "KILLED":
            print(f"  NOT PROTECTED: {mid} - {meaning} ({detail})")
    shutil.rmtree(base, ignore_errors=True)
    return 0 if killed == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())

# npm-native-audit

Block unexpected native compilation during `npm install`.

Every `npm install` gives every dependency in your tree the ability to run
`node-gyp rebuild` — compiling arbitrary native code on your machine. The
Miasma supply-chain worm (June 2026, 57 packages, 286 versions) exploited
this. This script gives you a surgical whitelist: only packages you
explicitly trust can compile native code. Everything else gets blocked.

**Does NOT break npm.** Legit native packages (bcrypt, sharp, etc.) still
compile. Unknown packages with `binding.gyp` are caught.

## Quick Start

```bash
git clone https://github.com/DevvGwardo/npm-native-audit.git
cd npm-native-audit

# Manually audit your current project
bash native-audit.sh

# Auto-audit before every npm install (add to ~/.npmrc):
# onload-script=/path/to/npm-native-audit/native-audit.sh
```

## How It Works

1. Scans `node_modules` for every `binding.gyp` file
2. Extracts the package name from each
3. Cross-references against your `TRUSTED_NATIVE` list
4. Blocks the install if any untrusted native dep is found

## Configuration

Edit `TRUSTED_NATIVE` in `native-audit.sh`:

```bash
TRUSTED_NATIVE=(
  "better-sqlite3"
  "bcrypt"
  "sharp"
  "canvas"
  # add your project's native deps here
)
```

## Warning vs Block Mode

```bash
# Default: blocks untrusted native deps (exits 1)
bash native-audit.sh

# Warning only: reports surprises but doesn't block (exits 0)
# useful for initial deployment while you build your trusted list
AUDIT_MODE=1 bash native-audit.sh
```

## Integration

**Manual (recommended for evaluation):**
```bash
bash native-audit.sh && npm install
```

**Per-project .npmrc (auto-audit before every install):**
```
onload-script=/absolute/path/to/npm-native-audit/native-audit.sh
```

**preinstall hook (block install if audit fails):**
```json
{
  "scripts": {
    "preinstall": "bash native-audit.sh"
  }
}
```

## Real-World Protection

| Threat | Caught? |
|--------|:-------:|
| Supply chain worm (Miasma v2, 286 versions) | ✅ |
| Typosquat package with native payload | ✅ |
| Compromised transitive dep with binding.gyp | ✅ |
| Legit bcrypt/sharp/etc. you already use | ✅ allowed |
| JS-only malware (no native code) | ❌ (different tool) |

## Requirements

- bash 4+
- That's it. No node, no npm, no Python needed.

## License

MIT

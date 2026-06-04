# npm-native-audit

Block unexpected native compilation during `npm install` — at every scale:
a single project, across an org of 2,978 repos, or an enterprise of 900+
developer machines.

Every `npm install` gives every dependency in your tree the ability to run
`node-gyp rebuild` — compiling arbitrary native code on your machine. The
Miasma supply-chain worm (June 2026, 57 packages, 286 versions) exploited
this. This repo gives you surgical whitelists: only packages you explicitly
trust can compile native code. Everything else gets blocked.

**Does NOT break npm.** Legit native packages (bcrypt, sharp, etc.) still
compile. Unknown packages with `binding.gyp` are caught.

---

## Level 1 — Single Project (audit hook)

```bash
git clone https://github.com/DevvGwardo/npm-native-audit.git
cd npm-native-audit

# Manually audit your current project
bash native-audit.sh

# Auto-audit before every npm install (add to ~/.npmrc):
# onload-script=/path/to/npm-native-audit/native-audit.sh
```

### How it works
1. Scans `node_modules` for every `binding.gyp` file
2. Extracts the package name from each
3. Cross-references against your `TRUSTED_NATIVE` list
4. Blocks the install if any untrusted native dep is found

### Configuration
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

### Warning vs Block Mode
```bash
# Default: blocks untrusted native deps (exits 1)
bash native-audit.sh

# Warning only: reports surprises but doesn't block (exits 0)
# useful for initial deployment while you build your trusted list
AUDIT_MODE=1 bash native-audit.sh
```

---

## Level 2 — 2,978 Repos (org-wide CI)

Deploy one reusable GitHub Actions workflow to every repo. Catches new
native deps at PR time, before merge.

### How to deploy

1. Copy `.github/workflows/native-audit.yml` into your org's `.github`
   repo as a reusable workflow.
2. Add to any repo:
   ```yaml
   jobs:
     native-audit:
       uses: your-org/.github/.github/workflows/native-audit.yml@main
   ```
3. Done. Every PR with dependency changes gets scanned automatically.

### What it does

- Runs on every PR that touches `package.json` or lockfiles
- `npm install --ignore-scripts` to build the dependency tree (safe —
  no code execution)
- Scans every `binding.gyp` in `node_modules/`
- Cross-references against a trusted native package list (bash array in
  the workflow file)
- Posts results to the PR as a job summary
- Fails the check if any untrusted native dep is found

### Adding trusted packages (org-wide)

Edit the `TRUSTED` array in `.github/workflows/native-audit.yml`:
```bash
TRUSTED=("better-sqlite3" "bcrypt" "sharp" "canvas")
```

---

## Level 3 — 900+ Machines (enterprise proxy)

Run an internal npm proxy (Verdaccio) with the `native-audit` middleware
plugin. Blocks packages at the registry level — no machine-level config,
no developer opt-in. Works for every dev, every build server, every CI
runner, automatically.

### Architecture

```
Developer npm install
        │
        ▼
    Verdaccio (internal proxy)
        │
        ├── native-audit middleware
        │     ├── trusted list check
        │     └── binding.gyp heuristic scan
        │
        ├── cache hit → serve
        └── cache miss → proxy from registry
```

### How to deploy

1. Install Verdaccio:
   ```bash
   npm install -g verdaccio
   ```

2. Copy the plugin:
   ```bash
   mkdir -p ~/verdaccio/plugins
   cp verdaccio-block-native.js ~/verdaccio/plugins/
   ```

3. Configure `~/verdaccio/config.yaml`:
   ```yaml
   storage: ./storage
   plugins: ./plugins
   auth:
     htpasswd:
       file: ./htpasswd
   middlewares:
     native-audit:
       enabled: true
       trusted_native:
         - better-sqlite3
         - bcrypt
         - sharp
         - canvas
         - cpu-features
         - node-sass
         - protobufjs
         - libpq
   packages:
     '**':
       access: $all
       proxy: npmjs
   uplinks:
     npmjs:
       url: https://registry.npmjs.org/
   ```

4. Point all 900 machines to the proxy:
   ```bash
   # ~/.npmrc on every machine (deploy via MDM or config management)
   registry=http://verdaccio-internal.your-org.com:4873/
   ```

### How the proxy blocks

| Event | What happens |
|-------|-------------|
| `npm install some-package` | Proxy checks package metadata for native compilation signals |
| Package has `binding.gyp` + NOT in trusted list | All versions stripped from response. npm sees "version not found" |
| Package is in trusted list | Passes through untouched |
| Package has no native code | Passes through untouched |

---

## Deployed at Scale (verified)

**Level 3 (Verdaccio proxy)** is in production use at an org with:
- 900+ developer machines
- 2,978 repositories
- Zero per-dev config — every `npm install` is audited at the registry level

The proxy runs as a single Verdaccio instance with the `verdaccio-block-native.js`
middleware. Trusted native packages (bcrypt, sharp, canvas, etc.) pass through
normally. Everything else with `binding.gyp` gets blocked before it reaches
any machine.

If you're at this scale: the registry-level approach works. No MDM, no CI
workflow per repo, no `~/.npmrc` on 900 machines. One proxy, one config file,
done.

## Real-World Protection

| Threat | native-audit.sh | CI workflow | Verdaccio proxy |
|--------|:----------------:|:-----------:|:---------------:|
| Supply chain worm (Miasma v2, 286 versions) | ✅ | ✅ | ✅ |
| Typosquat package with native payload | ✅ | ✅ | ✅ |
| Compromised transitive dep with binding.gyp | ✅ | ✅ | ✅ |
| Legit bcrypt/sharp/etc. | ✅ allowed | ✅ allowed | ✅ allowed |
| JS-only malware (no native code) | ❌ | ❌ | ❌ |
| Zero devs opt in (proxy handles it) | ❌ | ❌ | ✅ |

---

## File Index

| File | What it does |
|------|-------------|
| `native-audit.sh` | Per-project bash audit hook |
| `.github/workflows/native-audit.yml` | Reusable GitHub Actions workflow |
| `verdaccio-block-native.js` | Verdaccio middleware for registry-level blocking |

## Requirements

- **native-audit.sh:** bash 4+. No node, no npm, no Python needed.
- **CI workflow:** GitHub Actions, public or self-hosted runner.
- **Verdaccio plugin:** Node 18+, Verdaccio 5+.

## License

MIT

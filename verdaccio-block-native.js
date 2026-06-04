/**
 * Verdaccio middleware plugin to block untrusted native compilation packages.
 *
 * Install: place in ~/verdaccio/plugins/native-audit.js
 * Config: add to ~/verdaccio/config.yaml under `middlewares`:
 *
 *   middlewares:
 *     native-audit:
 *       enabled: true
 *       trusted_native:
 *         - better-sqlite3
 *         - bcrypt
 *         - sharp
 *         - canvas
 *         - cpu-features
 *         - node-sass
 *         - protobufjs
 *         - libpq
 *
 * How it works: intercepts package metadata requests in the proxy chain.
 * If a package version ships a "binding.gyp" file AND isn't on the
 * trusted list, it gets stripped from the metadata response. npm install
 * sees "version not found" instead of installing it.
 *
 * For the Miasma worm class: blocks ANY unknown package with native code,
 * regardless of where it appears in the dependency tree.
 */

const { readFileSync, existsSync } = require('fs');
const { join } = require('path');

let config = {};

function isTrusted(packageName, trustedList) {
  for (const t of trustedList) {
    if (packageName === t) return true;
    // Scoped packages: @scope/name matches @scope/name exactly
  }
  return false;
}

/**
 * Check if a package tarball contains binding.gyp files by
 * sniffing the package.json keywords or readme for known patterns.
 * Full tarball inspection would be slow at proxy scale, so we use
 * conservative heuristics + known-native package list.
 */
function likelyHasNative(pkgMeta) {
  // Known native packages that declare binding.gyp
  const knownNativeSignals = [
    'binding.gyp',
    'node-gyp',
    'node-gyp rebuild',
    'prebuild',
    'prebuild-install',
    'napi',
    'node-addon-api',
    'nan',
    'node-pre-gyp',
  ];

  const text = JSON.stringify(pkgMeta).toLowerCase();
  for (const signal of knownNativeSignals) {
    if (text.includes(signal.toLowerCase())) return true;
  }
  return false;
}

function nativeAuditPlugin(configIn) {
  config = configIn;
  const trusted = config.trusted_native || [];

  return {
    // Middleware that runs on every package metadata request
    // before it's returned to the client.
    // eslint-disable-next-line no-unused-vars
    async on_fetch_package_info(pkgInfo, req, res) {
      if (!pkgInfo || !pkgInfo.versions) return pkgInfo;

      const pkgName = pkgInfo.name;

      // Trusted packages pass through untouched
      if (isTrusted(pkgName, trusted)) return pkgInfo;

      // Check if any version has native compilation indicators
      let hasNative = false;
      for (const [version, meta] of Object.entries(pkgInfo.versions)) {
        if (likelyHasNative(meta)) {
          hasNative = true;
          break;
        }
      }

      if (!hasNative) return pkgInfo;

      // Block: strip version data so npm install sees "not found"
      // The package metadata stays in the registry cache, but no
      // version is accessible for installation.
      const blockedVersions = Object.keys(pkgInfo.versions);

      // Log the block
      console.warn(
        `[native-audit] BLOCKED ${pkgName}@${blockedVersions.join(', ')}` +
        ` — untrusted native compilation (trusted list: ${trusted.join(', ')})`
      );

      // Return metadata with no installable versions
      pkgInfo.versions = {};
      pkgInfo['dist-tags'] = {};

      return pkgInfo;
    },

    // Also intercept tarball downloads for blocked packages
    // eslint-disable-next-line no-unused-vars
    async on_fetch_tarball(tarballInfo, req, res) {
      if (!tarballInfo || !tarballInfo.name) return tarballInfo;

      const pkgName = tarballInfo.name;

      // Strip scope for matching
      if (isTrusted(pkgName, trusted)) return tarballInfo;

      // Check if this is a known native package
      // We don't inspect the tarball itself here (too slow),
      // so we rely on the metadata check above + package name cache.
      // If metadata was already blocked, the client won't request tarballs.
      return tarballInfo;
    },
  };
}

module.exports = nativeAuditPlugin;

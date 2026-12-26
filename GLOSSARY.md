# Glossary

Canonical terminology for this repository.

## Release Channel
A tracked upstream stream of T3 Code releases: **stable** (non-prerelease `vX.Y.Z` tags) or **nightly** (prerelease `vX.Y.Z-nightly.YYYYMMDD.N` tags). Each channel tracks a single version across all supported platforms and both artifact kinds.

## Desktop Artifact
The GUI application bundle published upstream for a platform (`.AppImage` on Linux, `.zip` containing a signed `.app` bundle on macOS). The Nix package installs both the `t3code` desktop launcher and the Electron-mode `t3` CLI wrapper.

## AppImage Fallback
The unmodified upstream Linux AppImage wrapped with `appimageTools.wrapType2`. Provided as a safety valve if the `autoPatchelf`-patched native extraction regresses. Exposes only `t3code`.

## Standalone CLI Artifact
The lightweight upstream `t3-<version>-<os>-<arch>.tar.gz` headless server archive. Packaged separately as `t3` / `t3-nightly` so headless hosts and the NixOS service do not need the full Electron/GTK closure.

## Supported Platform
A Nix system tuple built and checked by this flake: `x86_64-linux`, `aarch64-linux`, and `aarch64-darwin`. Intel macOS (`x86_64-darwin`) is excluded.

## Source Manifest
`sources.json` — the single committed record of the pinned version, asset filename, download URL, and SRI `sha256-...` hash for every Release Channel, artifact kind, and Supported Platform.

## Rollback Release Tag
A Git tag and GitHub Release created on `main` when a Release Channel updates (`stable-<version>` or `nightly-<version>`), allowing consumers to pin or roll back to any previously published version.

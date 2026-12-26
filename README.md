# t3-flake

A Nix flake for [T3 Code](https://github.com/pingdotgg/t3code) combining the best of [ominit/t3code-flake](https://github.com/ominit/t3code-flake) and [omarcresp/t3code-flake](https://github.com/omarcresp/t3code-flake):

- **Stable & nightly channels** tracked atomically in [sources.json](./sources.json) with SRI `sha256-...` hashes.
- **Cross-platform & multi-arch**: `x86_64-linux`, `aarch64-linux`, and `aarch64-darwin`.
- **Desktop app + AppImage fallback + standalone headless CLI** (lightweight `t3` / `t3-nightly` packages without Electron/GTK).
- **Hardened NixOS module** (`services.t3code`) with `channel`, `extraPackages`, `tailscaleServe`, and safe systemd defaults.
- **GitHub-only automation**: hourly release checks, offline unit tests, multi-platform CI builds, build-verified update PRs, Dependabot for `flake.lock`, rollback-friendly GitHub Releases, and optional Cachix push.

No self-hosted build servers required — everything builds on GitHub-hosted runners.

## Packages

| Package | Platforms | Description |
| --- | --- | --- |
| `default` / `t3code` | Linux, macOS | Stable desktop app (`t3code`) + Electron-bundled CLI (`t3`). On Linux, extracted from AppImage with `autoPatchelfHook`, `wrapGAppsHook3`, `appendRunpaths`, `LD_LIBRARY_PATH` forwarding for headless Chrome, and automatic Wayland flags when `NIXOS_OZONE_WL` is set. On macOS, keeps the signed `.app` bundle unmodified. |
| `t3code-nightly` | Linux, macOS | Nightly desktop app with distinct `.desktop` entry and icon on Linux. |
| `t3code-appimage` | Linux | Unmodified upstream stable AppImage wrapped with `appimageTools.wrapType2` (fallback if native extraction regresses). Provides `t3code` only. |
| `t3code-nightly-appimage` | Linux | Unmodified upstream nightly AppImage fallback. |
| `t3` | Linux, macOS | Stable **standalone** headless CLI (`t3-<ver>-<os>-<arch>.tar.gz`), avoiding the Electron/GTK closure. |
| `t3-nightly` | Linux, macOS | Nightly **standalone** headless CLI. |

> **Note:** Stable and nightly share the same `~/.t3` state directory. Install one channel at a time; nightly may migrate state forward in a way stable cannot read yet.

## Quick Start (`nix run` / `nix build`)

```sh
# Desktop app (stable / nightly)
nix run github:rezwanahmedratul/t3-flake
nix run github:rezwanahmedratul/t3-flake#t3code-nightly
nix run github:rezwanahmedratul/t3-flake#t3-code           # alias

# Standalone headless CLI (stable / nightly)
nix run github:rezwanahmedratul/t3-flake#t3 -- serve --help
nix run github:rezwanahmedratul/t3-flake#t3-nightly -- serve --help

# Electron-bundled CLI from desktop package
nix run github:rezwanahmedratul/t3-flake#t3-desktop-cli -- serve --help

# Build locally
nix build .#t3code
nix build .#t3
nix build .#t3code-appimage
```

## Flake Input & Version Pinning

Track the latest updates:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    t3code = {
      url = "github:rezwanahmedratul/t3-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
}
```

### Rollback & Version Pinning

Every time `sources.json` updates on `main`, the `Cut Rollback Releases` workflow creates a Git tag and GitHub Release:

- Stable: `stable-<version>` (e.g. `stable-0.1.18`)
- Nightly (marked as prerelease): `nightly-<version>` (e.g. `nightly-0.1.19-nightly.20261226.6833`)

Pin or roll back directly in `flake.nix`:

```nix
t3code.url = "github:rezwanahmedratul/t3-flake/stable-0.1.18";
```

## NixOS Module (`services.t3code`)

Import `inputs.t3code.nixosModules.default` and enable the headless server (defaults to the lightweight standalone `t3` package):

```nix
{pkgs, ...}: {
  services.t3code = {
    enable = true;
    channel = "stable"; # or "nightly"
    extraPackages = with pkgs; [
      git
      openssh
      # add your coding agent harnesses here
    ];
  };
}
```

View the pairing URL in the journal:

```sh
journalctl -u t3code
```

### Options

| Option | Default | Description |
| --- | --- | --- |
| `enable` | `false` | Enable the `t3code` systemd service. |
| `channel` | `"stable"` | Default channel (`"stable"` or `"nightly"`) when `package` is not overridden. |
| `package` | `t3` / `t3-nightly` | Package providing the `t3` executable. |
| `user` | `"t3code"` | User running the service. |
| `group` | `"t3code"` | Group running the service. |
| `createUser` | `true` | Create `user` and `group` as system accounts. |
| `dataDir` | `"/var/lib/t3code"` | State, logs, secrets, and worktrees directory. |
| `host` | `"127.0.0.1"` | Listen address. |
| `port` | `3773` | Listen port. |
| `openFirewall` | `false` | Open `port` in the firewall. |
| `tailscaleServe` | `false` | Pass `--tailscale-serve` and add `pkgs.tailscale` to PATH (also orders after `tailscaled.service`). |
| `extraPackages` | `[]` | Extra packages added to the service `PATH` (e.g. `git`, `openssh`, agent CLIs). |
| `environment` | `{}` | Extra environment variables (`T3CODE_DISABLE_AUTO_UPDATE=1` is set by default). |
| `environmentFile` | `null` | Optional systemd `EnvironmentFile` path for secrets/API keys. |
| `extraArgs` | `[]` | Extra flags appended to `t3 serve`. |

### Running with Tailscale Serve

```nix
{pkgs, ...}: {
  services.tailscale.enable = true;

  services.t3code = {
    enable = true;
    tailscaleServe = true;
    extraPackages = with pkgs; [git openssh];
  };
}
```

### Running as Your Own User

```nix
{pkgs, ...}: {
  services.t3code = {
    enable = true;
    user = "alice";
    group = "users";
    createUser = false;
    dataDir = "/home/alice/t3code";
    environment.HOME = "/home/alice";
    extraPackages = with pkgs; [git openssh];
  };

  systemd.tmpfiles.rules = ["d /home/alice/t3code 0700 alice users -"];
}
```

The module only creates `/var/lib/t3code` via `StateDirectory`. Custom `dataDir` paths must exist with the right ownership before the service starts.

## Automation & Checks

- **Updater ([scripts/update.sh](./scripts/update.sh))**: Queries `pingdotgg/t3code` releases, enforces completeness (all 3 platforms × desktop + CLI with valid `sha256:` digests), converts hashes to SRI, supports legacy versioned AppImage names, and writes release notes for PRs.
- **Offline tests ([tests/test_update.py](./tests/test_update.py))**: `python3 -B -m unittest discover -s tests`
- **Automated updates ([update-t3code.yml](./.github/workflows/update-t3code.yml))**: Runs hourly (and on manual `workflow_dispatch` with optional `channel` selection: `all`, `stable`, or `nightly`), builds affected packages on `ubuntu-latest`, `ubuntu-24.04-arm`, and `macos-latest`, and opens a PR with upstream release notes.
- **Optional auto-merge**: Set repository variable `AUTO_MERGE=true` and enable auto-merge in GitHub repo settings.
- **Dependabot ([dependabot.yml](./.github/dependabot.yml))**: Daily `flake.lock` updates and weekly GitHub Actions updates (both with a 7-day cooldown).
- **CI ([ci.yml](./.github/workflows/ci.yml))**: Runs offline tests, `nix flake check --all-systems --no-build`, and native builds/checks on Linux x86_64, Linux arm64, and macOS arm64.
- **Rollback releases ([release.yml](./.github/workflows/release.yml))**: Creates `stable-<version>` and `nightly-<version>` GitHub Releases whenever `sources.json` changes on `main`.

### Manual Update Workflow

Update both channels locally:

```sh
bash scripts/update.sh > sources.json.new && mv sources.json.new sources.json
```

Update a single channel (preserving the other):

```sh
CHANNEL=stable SOURCES_FILE=sources.json bash scripts/update.sh > sources.json.new && mv sources.json.new sources.json
```

Or trigger **Actions → Update T3 Code → Run workflow** on GitHub and pick `all`, `stable`, or `nightly`.

### Formatting & Linting

```sh
nix fmt
```

Configured via `treefmt-nix` with `alejandra`, `nixf-diagnose`, `deadnix`, `yamlfmt`, and `beautysh`.

## Cachix Binary Cache (Optional Setup)

CI automatically pushes/pulls Cachix once configured — and skips it cleanly until then.

1. Create a cache at [cachix.org](https://www.cachix.org/) (e.g. `my-t3code`).
2. In your GitHub repo **Settings → Secrets and variables → Actions**:
   - Add **Variable** `CACHIX_CACHE` = your cache name.
   - Add **Secret** `CACHIX_AUTH_TOKEN` = your Cachix auth token.
3. Consumers can then add the substituter:

```nix
nix.settings = {
  extra-substituters = ["https://<your-cache>.cachix.org"];
  extra-trusted-public-keys = ["<your-cache>.cachix.org-1:<public-key>"];
};
```

## License

The Nix code and scripts in this repository are MIT licensed (incorporating work from [ominit/t3code-flake](https://github.com/ominit/t3code-flake) and [omarcresp/t3code-flake](https://github.com/omarcresp/t3code-flake)). T3 Code itself is distributed under its own license.

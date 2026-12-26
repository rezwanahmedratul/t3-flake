# t3-flake

[![Nix Flake](https://img.shields.io/badge/Nix-flake-5277C3?logo=nixos&logoColor=white)](https://nixos.org/)
[![Platforms](https://img.shields.io/badge/platforms-x86__64--linux%20%7C%20aarch64--linux%20%7C%20aarch64--darwin-6b7280)](https://github.com/rezwanahmedratul/t3-flake)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](./LICENSE)

A Nix flake for [T3 Code](https://github.com/pingdotgg/t3code) with **stable** and **nightly** releases, desktop and lightweight headless CLI packages, AppImage fallback, and a ready-to-use NixOS module.

## Quick Start

```sh
# Desktop app
nix run github:rezwanahmedratul/t3-flake
nix run github:rezwanahmedratul/t3-flake#t3code-nightly

# Headless CLI (lightweight, no Electron)
nix run github:rezwanahmedratul/t3-flake#t3 -- serve --help
nix run github:rezwanahmedratul/t3-flake#t3-nightly -- serve --help

# Build locally
nix build github:rezwanahmedratul/t3-flake#t3code
nix build github:rezwanahmedratul/t3-flake#t3
```

## Packages

| Package | Platforms | Description |
| --- | --- | --- |
| `default` / `t3code` | Linux, macOS | Stable desktop app (`t3code`) + bundled CLI (`t3`) |
| `t3code-nightly` | Linux, macOS | Nightly desktop app (`t3code`) + bundled CLI (`t3`) |
| `t3code-appimage` | Linux | Unmodified upstream stable AppImage fallback (`t3code` only) |
| `t3code-nightly-appimage` | Linux | Unmodified upstream nightly AppImage fallback (`t3code` only) |
| `t3` | Linux, macOS | Standalone stable headless CLI (no Electron/GTK) |
| `t3-nightly` | Linux, macOS | Standalone nightly headless CLI (no Electron/GTK) |

> **Tip:** On Linux, set `NIXOS_OZONE_WL=1` for native Wayland support in the desktop app.
>
> **Note:** Stable and nightly share `~/.t3`. Install one channel at a time — nightly may migrate state to a format stable cannot read yet.

## Install as a Flake Input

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

Then install a package (for example in `environment.systemPackages` or `home.packages`):

```nix
inputs.t3code.packages.${pkgs.stdenv.hostPlatform.system}.t3code
```

To update later, run:

```sh
nix flake update t3code
```

### Version Pinning & Rollback

Every stable and nightly update is tagged as a GitHub Release (`stable-<version>` or `nightly-<version>`). Pin or roll back directly in `flake.nix`:

```nix
t3code.url = "github:rezwanahmedratul/t3-flake/stable-0.1.18";
```

## NixOS Module (Headless Server)

Import `inputs.t3code.nixosModules.default` and enable the service (uses the lightweight standalone `t3` package by default):

```nix
{pkgs, ...}: {
  services.t3code = {
    enable = true;
    channel = "stable"; # or "nightly"
    extraPackages = with pkgs; [
      git
      openssh
      # your coding agent CLIs
    ];
  };
}
```

Find the pairing URL in the service logs:

```sh
journalctl -u t3code
```

### Common Setups

<details>
<summary><b>Expose over Tailscale Serve</b></summary>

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

</details>

<details>
<summary><b>Run as your own user</b></summary>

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

Custom `dataDir` paths are not created automatically — ensure the directory exists with the right owner before starting the service.

</details>

### Options

| Option | Default | Description |
| --- | --- | --- |
| `enable` | `false` | Enable the `t3code` systemd service |
| `channel` | `"stable"` | Default channel (`"stable"` or `"nightly"`) |
| `package` | `t3` / `t3-nightly` | Override the package providing `t3` |
| `user` / `group` | `"t3code"` | Account running the service |
| `createUser` | `true` | Create the system user and group |
| `dataDir` | `"/var/lib/t3code"` | Directory for state, logs, secrets, and worktrees |
| `host` | `"127.0.0.1"` | Listen address |
| `port` | `3773` | Listen port |
| `openFirewall` | `false` | Open `port` in the firewall |
| `tailscaleServe` | `false` | Enable `--tailscale-serve` and add `tailscale` to `PATH` |
| `extraPackages` | `[]` | Extra tools on the service `PATH` (e.g. `git`, `openssh`, agents) |
| `environment` | `{}` | Extra environment variables |
| `environmentFile` | `null` | Path to a systemd `EnvironmentFile` for credentials |
| `extraArgs` | `[]` | Extra flags passed to `t3 serve` |

## License

MIT — based on [ominit/t3code-flake](https://github.com/ominit/t3code-flake) and [omarcresp/t3code-flake](https://github.com/omarcresp/t3code-flake). T3 Code itself is distributed under its own license.

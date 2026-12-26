{
  inputs,
  lib,
  self,
  ...
}: {
  perSystem = {
    pkgs,
    self',
    system,
    ...
  }: let
    isLinux = pkgs.stdenv.hostPlatform.isLinux;

    packageChecks = lib.mapAttrs' (n: lib.nameValuePair "package-${n}") self'.packages;

    cliHelpCheck = name: package: expected:
      pkgs.runCommand "${name}-cli-check" {nativeBuildInputs = [pkgs.coreutils];} ''
        version_out="$(timeout 30 "${package}/bin/t3" --version 2>&1)"
        echo "$version_out"
        grep -F "t3" <<<"$version_out"

        help_out="$(timeout 30 "${package}/bin/t3" serve --help 2>&1)"
        echo "$help_out"
        grep -F "t3 serve" <<<"$help_out"
        grep -F ${lib.escapeShellArg expected} <<<"$help_out"
        touch "$out"
      '';

    mkNixosCheck = name: moduleConfig: let
      evalSystem = inputs.nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          self.nixosModules.default
          moduleConfig
        ];
      };
    in
      pkgs.writeText "t3code-nixos-module-${name}.json" (builtins.toJSON {
        inherit
          (evalSystem.config.systemd.services.t3code.serviceConfig)
          ExecStart
          User
          Group
          NoNewPrivileges
          PrivateTmp
          ;
        inherit
          (evalSystem.config.systemd.services.t3code.environment)
          T3CODE_HOME
          T3CODE_DISABLE_AUTO_UPDATE
          ;
        hasStateDirectory = evalSystem.config.systemd.services.t3code.serviceConfig ? StateDirectory;
        allowedTCPPorts = evalSystem.config.networking.firewall.allowedTCPPorts;
        after = evalSystem.config.systemd.services.t3code.after;
      });
  in {
    checks =
      packageChecks
      // {
        desktop-cli = cliHelpCheck "desktop-stable" self'.packages.t3code "without opening a browser";
        desktop-cli-nightly = cliHelpCheck "desktop-nightly" self'.packages.t3code-nightly "without opening a browser";
        standalone-cli = cliHelpCheck "standalone-stable" self'.packages.t3 "without opening a browser";
        standalone-cli-nightly = cliHelpCheck "standalone-nightly" self'.packages.t3-nightly "without opening a browser";
      }
      // lib.optionalAttrs isLinux {
        nixos-module = mkNixosCheck "default" {
          services.t3code.enable = true;
        };

        nixos-module-nightly = mkNixosCheck "nightly" {
          services.t3code = {
            enable = true;
            channel = "nightly";
            host = "0.0.0.0";
            port = 4000;
            openFirewall = true;
            tailscaleServe = true;
            extraPackages = [pkgs.git pkgs.openssh];
          };
        };

        nixos-module-custom-user = mkNixosCheck "custom-user" {
          services.t3code = {
            enable = true;
            user = "alice";
            group = "users";
            createUser = false;
            dataDir = "/home/alice/t3code";
            environment.HOME = "/home/alice";
          };
        };
      };
  };
}

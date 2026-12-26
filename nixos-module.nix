{self}: {
  config,
  lib,
  pkgs,
  utils,
  ...
}: let
  cfg = config.services.t3code;
  system = pkgs.stdenv.hostPlatform.system;
  channelPackageName =
    if cfg.channel == "nightly"
    then "t3-nightly"
    else "t3";
  defaultPackage = self.packages.${system}.${channelPackageName};
  isDefaultDataDir = cfg.dataDir == "/var/lib/t3code";
  effectiveArgs =
    [
      "serve"
      "--host"
      cfg.host
      "--port"
      (toString cfg.port)
    ]
    ++ lib.optional cfg.tailscaleServe "--tailscale-serve"
    ++ cfg.extraArgs;
in {
  options.services.t3code = {
    enable = lib.mkEnableOption "the T3 Code headless server";

    channel = lib.mkOption {
      type = lib.types.enum ["stable" "nightly"];
      default = "stable";
      description = ''
        Release channel used for the default package when `package` is not explicitly overridden.
        Nightly shares the same state directory format and may migrate it forward.
      '';
    };

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      defaultText = lib.literalExpression ''
        inputs.t3code.packages.''${pkgs.stdenv.hostPlatform.system}.''${if config.services.t3code.channel == "nightly" then "t3-nightly" else "t3"}
      '';
      description = "T3 Code package providing the `t3` headless executable.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "t3code";
      description = "User under which the T3 Code server runs.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "t3code";
      description = "Group under which the T3 Code server runs.";
    };

    createUser = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to create the configured service user and group as system accounts.";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/t3code";
      description = "Directory containing T3 Code state, logs, secrets, and worktrees.";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Address on which the HTTP and WebSocket server listens.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3773;
      description = "Port on which the HTTP and WebSocket server listens.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to open the configured port in the firewall.";
    };

    tailscaleServe = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to pass `--tailscale-serve` to `t3 serve` so T3 Code publishes itself on your tailnet.
        Automatically adds `pkgs.tailscale` to the service PATH.
      '';
    };

    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [];
      example = lib.literalExpression "with pkgs; [ git openssh ]";
      description = "Extra packages added to the T3 Code service PATH (for example git, openssh, and coding agent harnesses).";
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {};
      description = "Additional environment variables for the T3 Code server.";
    };

    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/run/secrets/t3code.env";
      description = "Optional systemd environment file containing provider credentials.";
    };

    extraArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      example = ["--no-browser"];
      description = "Additional arguments appended to the `t3 serve` command.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups = lib.mkIf cfg.createUser {
      ${cfg.group} = {};
    };

    users.users = lib.mkIf cfg.createUser {
      ${cfg.user} = {
        isSystemUser = true;
        group = cfg.group;
        home = cfg.dataDir;
        shell = pkgs.bashInteractive;
      };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [cfg.port];

    systemd.services.t3code = {
      description = "T3 Code headless server";
      wantedBy = ["multi-user.target"];
      after =
        ["network.target"]
        ++ lib.optional cfg.tailscaleServe "tailscaled.service";

      path =
        cfg.extraPackages
        ++ lib.optional cfg.tailscaleServe pkgs.tailscale;

      environment =
        {
          HOME = cfg.dataDir;
          T3CODE_HOME = cfg.dataDir;
          T3CODE_DISABLE_AUTO_UPDATE = "1";
        }
        // cfg.environment;

      serviceConfig =
        {
          User = cfg.user;
          Group = cfg.group;
          WorkingDirectory = cfg.dataDir;
          ExecStart = utils.escapeSystemdExecArgs (
            [(lib.getExe' cfg.package "t3")]
            ++ effectiveArgs
          );
          EnvironmentFile = lib.optional (cfg.environmentFile != null) cfg.environmentFile;
          KillMode = "mixed";
          OOMPolicy = "continue";
          Restart = "always";
          RestartSec = 5;
          TimeoutStopSec = 90;
          UMask = "0077";

          # Safe baseline hardening that still allows coding agents to work
          # with git repositories and user-owned directories.
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectControlGroups = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          RestrictSUIDSGID = true;
        }
        // lib.optionalAttrs isDefaultDataDir {
          StateDirectory = "t3code";
          StateDirectoryMode = "0750";
        };
    };
  };
}

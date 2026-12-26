{
  description = "Nix flake for T3 Code (desktop, AppImage fallback, standalone CLI, and NixOS module)";

  outputs = inputs:
    inputs.flake-parts.lib.mkFlake {inherit inputs;} {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      flake.nixosModules = rec {
        t3code = import ./nixos-module.nix {self = inputs.self;};
        default = t3code;
      };

      imports = [
        ./ci.nix
        ./package.nix
        ./treefmt.nix
      ];
    };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
}

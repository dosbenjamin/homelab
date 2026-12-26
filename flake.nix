{
  description = "Personal, declarative and modular homelab";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    nixflix = {
      url = "github:kiriwalawren/nixflix/0806252ef6240012edcdbbe673993e6810b6e607";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.treefmt-nix.follows = "treefmt-nix";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nixflix,
      sops-nix,
      treefmt-nix,
    }:
    let
      systems = [
        "aarch64-linux"
        "x86_64-linux"
      ];

      forAllSystems =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          f {
            inherit system;
            pkgs = import nixpkgs {
              inherit system;
            };
          }
        );

      treefmtFor =
        pkgs:
        treefmt-nix.lib.evalModule pkgs {
          projectRootFile = "flake.nix";

          programs = {
            deadnix.enable = true;
            nixfmt.enable = true;
            statix.enable = true;
          };
        };
    in
    {
      nixosConfigurations.homelab-pi = nixpkgs.lib.nixosSystem {
        system = "aarch64-linux";
        modules = [
          self.nixosModules.base
          sops-nix.nixosModules.sops
          ./hosts/homelab-pi
        ];
      };

      nixosConfigurations.homelab-pi-nixflix-test = self.nixosConfigurations.homelab-pi.extendModules {
        modules = [
          nixflix.nixosModules.default
          ./hosts/homelab-pi/nixflix-test.nix
        ];
      };

      nixosConfigurations.homelab-pi-jellyfin-pilot = self.nixosConfigurations.homelab-pi.extendModules {
        modules = [
          nixflix.nixosModules.default
          ./hosts/homelab-pi/jellyfin-pilot.nix
        ];
      };

      nixosConfigurations.homelab-pi-media =
        self.nixosConfigurations.homelab-pi-jellyfin-pilot.extendModules
          {
            modules = [ ./hosts/homelab-pi/media.nix ];
          };

      nixosConfigurations.homelab-pi-nixflix-acquisition-test =
        self.nixosConfigurations.homelab-pi-nixflix-test.extendModules
          {
            modules = [ ./hosts/homelab-pi/nixflix-acquisition-test.nix ];
          };

      nixosConfigurations.homelab-pi-jellyfin-usb =
        self.nixosConfigurations.homelab-pi-jellyfin-pilot.extendModules
          {
            modules = [ ./hosts/homelab-pi/jellyfin-usb.nix ];
          };

      nixosModules.base = ./modules/base/default.nix;

      formatter = forAllSystems (
        { pkgs, ... }:
        (treefmtFor pkgs).config.build.wrapper
      );

      checks = forAllSystems (
        {
          pkgs,
          system,
          ...
        }:
        let
          treefmt = treefmtFor pkgs;
          base = import ./tests/base-eval.nix {
            inherit nixpkgs system;
            module = self.nixosModules.base;
          };
        in
        {
          formatting = treefmt.config.build.check self;

          base-module-eval = builtins.seq base.config.system.build.toplevel.drvPath (
            pkgs.runCommand "base-module-eval" { } ''
              echo "base module evaluated successfully" > "$out"
            ''
          );
        }
      );

      devShells = forAllSystems (
        { pkgs, ... }:
        let
          treefmt = treefmtFor pkgs;
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.git
              treefmt.config.build.wrapper
            ];
          };
        }
      );
    };
}

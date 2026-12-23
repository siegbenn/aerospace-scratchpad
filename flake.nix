{
  description = "Omarchy-style scratchpad for the AeroSpace window manager";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-26.11";

  outputs =
    { self, nixpkgs }:
    let
      system = "aarch64-darwin";
      pkgs = nixpkgs.legacyPackages.${system};
    in
    {
      packages.${system} = {
        default = pkgs.callPackage ./package.nix { };
        on-screen = pkgs.callPackage ./tests/on-screen/package.nix { };
      };

      # For Home Manager, next to `programs.aerospace`.
      homeModules.default = ./module.nix;

      # AeroSpace commands, for keys of your own.
      lib = import ./commands.nix;

      checks.${system} = self.packages.${system};
      formatter.${system} = pkgs.nixfmt-tree;
    };
}

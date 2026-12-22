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
      packages.${system}.default = pkgs.callPackage ./package.nix { };

      # For Home Manager, next to `programs.aerospace`.
      homeModules.default = ./module.nix;

      # The AeroSpace commands that split windows.
      lib = import ./splitting.nix;

      checks.${system}.default = self.packages.${system}.default;
      formatter.${system} = pkgs.nixfmt-tree;
    };
}

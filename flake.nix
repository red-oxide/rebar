# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

{
  description = "rebar: Steel plugins and config for Helix on Nix (a wrapper, a plugin builder, NixOS and Home Manager modules)";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    devfmt = {
      url = "github:red-oxide/devfmt";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The `tack` CLI for the dev shell, which manages the plugin pins in
    # .tack. It pins its own nixpkgs (it has no flake inputs to follow).
    tack.url = "github:manic-systems/tack";
    # Only for checking the Home Manager module; nothing else uses it.
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs:
    inputs.devfmt.lib.mkFlake { inherit inputs; } {
      imports = [
        (inputs.devfmt.lib.importTree ./nix)
      ];
    };
}

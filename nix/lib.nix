# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# The builders and the plugin set, three ways: an overlay (pkgs.wrapHelix,
# pkgs.mkSteelPlugin, pkgs.steelPlugins), per system
# (legacyPackages.<system>.*), and as functions of pkgs (lib.*).
{ lib, ... }:
let
  builders =
    pkgs:
    let
      mkSteelPlugin = pkgs.callPackage ../lib/plugin.nix { };
    in
    {
      inherit mkSteelPlugin;
      wrapHelix = pkgs.callPackage ../lib/wrap.nix { };
      steelPlugins = import ../lib/steel-plugins.nix {
        inherit (pkgs) lib;
        inherit mkSteelPlugin;
      };
    };
in
{
  flake = {
    lib = {
      wrapHelix = pkgs: (builders pkgs).wrapHelix;
      mkSteelPlugin = pkgs: (builders pkgs).mkSteelPlugin;
      steelPlugins = pkgs: (builders pkgs).steelPlugins;
    };
    overlays.default = final: _: builders final;
  };

  perSystem =
    { pkgs, ... }:
    {
      legacyPackages = builders pkgs;
    };
}

# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# The builders, three ways: an overlay (pkgs.wrapHelix, pkgs.mkSteelPlugin),
# per system (legacyPackages.<system>.*), and as functions of pkgs (lib.*).
{ lib, ... }:
let
  builders = pkgs: {
    wrapHelix = pkgs.callPackage ../lib/wrap.nix { };
    mkSteelPlugin = pkgs.callPackage ../lib/plugin.nix { };
  };
in
{
  flake = {
    lib = {
      wrapHelix = pkgs: (builders pkgs).wrapHelix;
      mkSteelPlugin = pkgs: (builders pkgs).mkSteelPlugin;
    };
    overlays.default = final: _: builders final;
  };

  perSystem =
    { pkgs, ... }:
    {
      legacyPackages = builders pkgs;
    };
}

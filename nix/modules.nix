# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# Exports the modules. They live in ../modules because devfmt loads every file
# in this directory as a flake-parts module.
_: {
  flake = {
    nixosModules = rec {
      steelix = ../modules/nixos.nix;
      default = steelix;
    };
    homeManagerModules = rec {
      steelix = ../modules/home-manager.nix;
      default = steelix;
    };
  };
}

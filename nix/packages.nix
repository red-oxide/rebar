# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# `nix run` gives plain steelix from this flake's nixpkgs, so trying it out
# needs no configuration; `example` shows the wrapper with a little of each.
_: {
  perSystem =
    { pkgs, config, ... }:
    {
      packages = {
        default = pkgs.steelix;
        example = config.legacyPackages.wrapSteelix {
          settings.editor.line-number = "relative";
          init = ''
            (require "helix/editor.scm")
          '';
          extraPackages = [ pkgs.nil ];
        };
      };
    };
}

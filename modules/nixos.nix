# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# programs.rebar: a system-wide, wrapped Steel-enabled Helix.
#
# Everything is baked into the wrapper (see ../lib/wrap.nix), so it works for
# every user without touching their home directory. Per-user configuration
# still works for whatever is left unset here.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.rebar;
  toml = pkgs.formats.toml { };
  scm = lib.types.nullOr (lib.types.either lib.types.lines lib.types.path);
in
{
  options.programs.rebar = {
    enable = lib.mkEnableOption "Helix with Steel plugins";

    package = lib.mkPackageOption pkgs "steelix" {
      extraDescription = ''
        Any Helix built with the `steel` feature works. When Steel is in
        upstream Helix, set this to `pkgs.helix`.
      '';
    };

    settings = lib.mkOption {
      inherit (toml) type;
      default = { };
      example = {
        theme = "base16_transparent";
        editor.line-number = "relative";
      };
      description = ''
        config.toml, passed with `--config`. When set, users' own
        ~/.config/helix/config.toml is ignored; leave it empty to keep theirs.
      '';
    };

    init = lib.mkOption {
      type = scm;
      default = null;
      example = ''(require "oil/oil.scm")'';
      description = ''
        init.scm, run on start with access to the editor. Setting this or
        `module` points HELIX_STEEL_CONFIG at the store, so users' own
        init.scm/helix.scm and workspace .helix/*.scm are ignored.
      '';
    };

    module = lib.mkOption {
      type = scm;
      default = null;
      description = "helix.scm, whose `provide`d functions become typable commands.";
    };

    plugins = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = ''
        Steel plugins: `steelPlugins.*` from this flake, or your own made with
        `mkSteelPlugin`. Their dependencies come along. Each still needs a
        `require` in `init`.
      '';
    };

    themes = lib.mkOption {
      type = lib.types.attrsOf (lib.types.either toml.type lib.types.path);
      default = { };
      description = "Extra themes, by name.";
    };

    languages = lib.mkOption {
      inherit (toml) type;
      default = { };
      example = {
        language = [
          {
            name = "nix";
            auto-format = true;
          }
        ];
      };
      description = ''
        languages.toml, merged over Helix's built-in languages. Helix only
        reads it from $XDG_CONFIG_HOME/helix, so hx points XDG_CONFIG_HOME at
        a per-user shadow of the real one, where this replaces the user's own
        languages.toml and everything else is linked through.
      '';
    };

    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      example = lib.literalExpression "[ pkgs.nil pkgs.rust-analyzer ]";
      description = "Language servers and other tools put on hx's PATH.";
    };

    steelHome = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "$HOME/.local/share/steel";
      description = ''
        Default STEEL_HOME (must be writable; Helix generates files there).
        Shell variables are expanded at launch. null leaves Steel's default.
      '';
    };

    defaultEditor = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Make hx the default EDITOR and VISUAL.";
    };

    finalPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = "The wrapped package that gets installed.";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.rebar.finalPackage = pkgs.callPackage ../lib/wrap.nix { } {
      inherit (cfg)
        package
        settings
        init
        module
        plugins
        themes
        languages
        extraPackages
        steelHome
        ;
    };

    environment.systemPackages = [ cfg.finalPackage ];

    environment.variables = lib.mkIf cfg.defaultEditor {
      EDITOR = lib.mkOverride 900 "hx";
      VISUAL = lib.mkOverride 900 "hx";
    };
  };
}

# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# programs.rebar: Steel on top of Home Manager's programs.helix.
#
# Home Manager already handles config.toml, languages.toml, themes and
# extraPackages through programs.helix.*, so this module only adds what Steel
# needs: init.scm and helix.scm, the plugins in $STEEL_HOME/cogs (and their
# native libraries in $STEEL_HOME/native), and STEEL_HOME itself. The package
# is installed unwrapped, so `forge pkg install` keeps working alongside.
#
# It lives under programs.rebar rather than programs.helix.steel so it can't
# collide with Steel options Home Manager may add itself.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.rebar;
  scm = lib.types.nullOr (lib.types.either lib.types.lines lib.types.path);

  plugins = import ../lib/closure.nix cfg.plugins;
  cogName = plugin: plugin.cogName or plugin.passthru.cogName or (lib.getName plugin);
  natives = lib.filter (x: x != null) (map (p: p.native or p.passthru.native or null) plugins);

  # STEEL_HOME relative to $HOME, for home.file; null when it's elsewhere.
  homePrefix = config.home.homeDirectory + "/";
  relHome =
    if lib.hasPrefix homePrefix cfg.steelHome then lib.removePrefix homePrefix cfg.steelHome else null;

  scmFile =
    value:
    if builtins.isPath value || lib.isStorePath value then { source = value; } else { text = value; };
in
{
  options.programs.rebar = {
    enable = lib.mkEnableOption "Steel plugins for Helix (sets up programs.helix too)";

    package = lib.mkPackageOption pkgs "steelix" {
      extraDescription = ''
        Becomes programs.helix.package. Any Helix built with the `steel`
        feature works; once Steel is in upstream Helix, set this to `pkgs.helix`.
      '';
    };

    init = lib.mkOption {
      type = scm;
      default = null;
      example = ''
        (require "oil/oil.scm")
      '';
      description = "~/.config/helix/init.scm, run on start with access to the editor.";
    };

    module = lib.mkOption {
      type = scm;
      default = null;
      description = ''
        ~/.config/helix/helix.scm, whose `provide`d functions become typable
        commands. Helix creates an empty one if it's missing.
      '';
    };

    plugins = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = ''
        Steel plugins: `steelPlugins.*` from this flake, or your own made with
        `mkSteelPlugin`, linked into $STEEL_HOME/cogs along with their
        dependencies. Each still needs a `require` in `init`.
      '';
    };

    steelHome = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.dataHome}/steel";
      defaultText = lib.literalExpression ''"''${config.xdg.dataHome}/steel"'';
      description = ''
        STEEL_HOME. Exported as a session variable, so set it to ~/.steel if
        that's where `forge` has already put things.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.plugins == [ ] || relHome != null;
        message = "programs.rebar.steelHome must be under the home directory to link plugins into it.";
      }
    ];

    programs.helix = {
      enable = true;
      inherit (cfg) package;
    };

    home.sessionVariables.STEEL_HOME = cfg.steelHome;

    xdg.configFile = lib.mkMerge [
      (lib.mkIf (cfg.init != null) { "helix/init.scm" = scmFile cfg.init; })
      (lib.mkIf (cfg.module != null) { "helix/helix.scm" = scmFile cfg.module; })
    ];

    # Each cog is its own link, so $STEEL_HOME/cogs stays writable for Helix's
    # generated cogs/helix and for forge.
    home.file = lib.mkIf (relHome != null) (
      lib.listToAttrs (
        map (plugin: lib.nameValuePair "${relHome}/cogs/${cogName plugin}" { source = plugin; }) plugins
      )
    );

    # Native libraries' file names are only known once they're built, so link
    # them at activation rather than through home.file (no IFD). Links into the
    # store that no longer belong to a plugin are removed; anything else in
    # native/ (from forge) is left alone.
    home.activation.steelNative = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      native=${lib.escapeShellArg cfg.steelHome}/native
      wanted=" "
      for dir in ${lib.concatMapStringsSep " " (n: "${n}/lib") natives}; do
        for lib in "$dir"/*; do
          [ -e "$lib" ] || continue
          wanted="$wanted$lib "
          target="$native/''${lib##*/}"
          if [ ! -e "$target" ] || [ -L "$target" ]; then
            run mkdir -p "$native"
            run ln -sfn "$lib" "$target"
          fi
        done
      done
      if [ -d "$native" ]; then
        for link in "$native"/*; do
          [ -L "$link" ] || continue
          dest=$(readlink "$link")
          case "$dest" in
            ${builtins.storeDir}/*) case "$wanted" in *" $dest "*) ;; *) run rm "$link" ;; esac ;;
          esac
        done
      fi
    '';
  };
}

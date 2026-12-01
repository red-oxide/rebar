# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# The wrapper is tested against a stand-in `hx` that prints what it was
# started with, so the checks don't build steelix (a full Helix build).
{ self, inputs, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      config,
      system,
      ...
    }:
    let
      inherit (config.legacyPackages) wrapHelix mkSteelPlugin steelPlugins;

      # Looks like nixpkgs' steelix: an outer package plus passthru.unwrapped
      # and passthru.runtime.
      fakeUnwrapped = pkgs.writeShellScriptBin "hx" ''
        echo "args: $*"
        echo "HELIX_RUNTIME=$HELIX_RUNTIME"
        echo "HELIX_STEEL_CONFIG=$HELIX_STEEL_CONFIG"
        echo "STEEL_SEARCH_PATHS=$STEEL_SEARCH_PATHS"
        echo "STEEL_HOME=$STEEL_HOME"
        echo "PATH=$PATH"
        echo "XDG_CONFIG_HOME=$XDG_CONFIG_HOME"
        echo "REBAR_XDG_CONFIG_HOME=$REBAR_XDG_CONFIG_HOME"
      '';
      fakeRuntime = pkgs.runCommand "fake-runtime" { } "mkdir -p $out/queries/nix $out/grammars";
      fakeHelix =
        (pkgs.symlinkJoin {
          name = "fake-helix-1.0";
          paths = [ fakeUnwrapped ];
        }).overrideAttrs
          {
            passthru = {
              unwrapped = fakeUnwrapped;
              runtime = fakeRuntime;
            };
          };

      fakeNative = pkgs.runCommand "fake-native" { } ''
        mkdir -p $out/lib
        touch $out/lib/libdemo.so
      '';
      plugin = mkSteelPlugin {
        pname = "demo";
        version = "1";
        src = pkgs.writeTextDir "demo.scm" "(provide hello) (define (hello) 1)";
        native = fakeNative;
      };

      minimal = wrapHelix { package = fakeHelix; };

      withLanguages = wrapHelix {
        package = fakeHelix;
        languages.language = [
          {
            name = "nix";
            auto-format = true;
          }
        ];
      };

      wrapped = wrapHelix {
        package = fakeHelix;
        settings.editor.line-number = "relative";
        init = ''(require "demo/demo.scm")'';
        plugins = [ plugin ];
        themes.chesapeake.inherits = "base16_default";
        extraPackages = [ pkgs.hello ];
        steelHome = "$HOME/steel-home";
      };

      nixos = inputs.nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          self.nixosModules.default
          {
            boot.isContainer = true;
            system.stateVersion = "26.05";
            programs.rebar = {
              enable = true;
              package = fakeHelix;
              defaultEditor = true;
              init = ''(require "demo/demo.scm")'';
              plugins = [ plugin ];
            };
          }
        ];
      };

      home = inputs.home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        modules = [
          self.homeManagerModules.default
          {
            home = {
              username = "chris";
              homeDirectory = "/home/chris";
              stateVersion = "26.05";
            };
            programs.rebar = {
              enable = true;
              package = fakeHelix;
              init = ''(require "demo/demo.scm")'';
              plugins = [ plugin ];
            };
          }
        ];
      };
      hm = home.config;
    in
    {
      checks = {
        wrapper = pkgs.runCommand "rebar-wrapper-check" { } ''
          export HOME=$TMPDIR
          out_=$(${lib.getExe wrapped} file.nix)
          echo "$out_"
          has() { echo "$out_" | grep -q -- "$1" || { echo "missing: $1"; exit 1; }; }

          has "args: --config /nix/store/.*-config.toml file.nix"
          grep -q 'line-number = "relative"' $(echo "$out_" | sed -n 's|^args: --config \([^ ]*\) .*|\1|p')
          has "HELIX_STEEL_CONFIG=${wrapped.passthru.steelConfig}"
          grep -q demo ${wrapped.passthru.steelConfig}/init.scm
          test -e ${wrapped.passthru.steelConfig}/helix.scm
          has "STEEL_SEARCH_PATHS=${wrapped.passthru.cogs}"
          test -e ${wrapped.passthru.cogs}/demo/demo.scm
          has "STEEL_HOME=$HOME/steel-home"
          has "PATH=.*hello"

          # Themes go in a merged runtime that still has the package's own.
          rt=$(echo "$out_" | sed -n 's/^HELIX_RUNTIME=//p')
          test -e "$rt/themes/chesapeake.toml"
          test -d "$rt/queries/nix"

          # Native libraries are linked into STEEL_HOME on launch.
          test -L "$HOME/steel-home/native/libdemo.so"
          touch $out
        '';

        # languages.toml goes in a shadow of the real config dir, which still
        # links everything else (other programs' config, the user's own Helix
        # files), and an hx started from hx shadows the same real dir.
        wrapper-languages = pkgs.runCommand "rebar-wrapper-languages-check" { } ''
          export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR/run
          mkdir -p $HOME/.config/git $HOME/.config/helix $XDG_RUNTIME_DIR
          echo user > $HOME/.config/git/config
          echo mine > $HOME/.config/helix/config.toml
          echo theirs > $HOME/.config/helix/languages.toml
          out_=$(${lib.getExe withLanguages})
          echo "$out_"
          shadow=$(echo "$out_" | sed -n 's/^XDG_CONFIG_HOME=//p')
          case "$shadow" in $XDG_RUNTIME_DIR/rebar/*) ;; *) echo "bad shadow: $shadow"; exit 1 ;; esac
          echo "$out_" | grep -q "^REBAR_XDG_CONFIG_HOME=$HOME/.config$"
          grep -q 'auto-format = true' "$shadow/helix/languages.toml"
          test "$(cat "$shadow/git/config")" = user
          test "$(cat "$shadow/helix/config.toml")" = mine
          test "$(cat $HOME/.config/helix/languages.toml)" = theirs

          # Nested: still the real dir, and removed files drop out.
          rm $HOME/.config/git/config && rmdir $HOME/.config/git
          again=$(XDG_CONFIG_HOME=$shadow REBAR_XDG_CONFIG_HOME=$HOME/.config ${lib.getExe withLanguages})
          echo "$again" | grep -q "^REBAR_XDG_CONFIG_HOME=$HOME/.config$"
          test ! -e "$shadow/git" && test ! -L "$shadow/git"
          touch $out
        '';

        # Without themes the outer package is wrapped as is.
        wrapper-minimal = pkgs.runCommand "rebar-wrapper-minimal-check" { } ''
          out_=$(${lib.getExe minimal})
          echo "$out_" | grep -q "^args: $"
          echo "$out_" | grep -q "^HELIX_STEEL_CONFIG=$"
          echo "$out_" | grep -q "^REBAR_XDG_CONFIG_HOME=$"
          touch $out
        '';

        nixos =
          assert lib.elem nixos.config.programs.rebar.finalPackage nixos.config.environment.systemPackages;
          assert nixos.config.environment.variables.EDITOR == "hx";
          pkgs.runCommand "rebar-nixos-check" { } ''
            grep -q HELIX_STEEL_CONFIG ${nixos.config.programs.rebar.finalPackage}/bin/hx
            touch $out
          '';

        home-manager =
          assert hm.programs.helix.package == fakeHelix;
          assert hm.home.sessionVariables.STEEL_HOME == "/home/chris/.local/share/steel";
          assert hm.home.file.".local/share/steel/cogs/demo".source == plugin;
          assert lib.hasInfix "demo" hm.xdg.configFile."helix/init.scm".text;
          assert lib.hasInfix (builtins.unsafeDiscardStringContext "${fakeNative}/lib") (
            builtins.unsafeDiscardStringContext hm.home.activation.steelNative.data
          );
          pkgs.runCommand "rebar-home-manager-check" { } "touch $out";

        # Every pinned plugin evaluates, and cog.scm's dependencies resolve:
        # oil requires notify, so installing oil installs notify.
        plugins =
          let
            drvs = lib.mapAttrs (_: p: p.drvPath) steelPlugins;
            withOil = wrapHelix {
              package = fakeHelix;
              plugins = [ steelPlugins.oil ];
            };
            oilClosure = map (p: p.cogName) withOil.passthru.plugins;
          in
          assert lib.all lib.isString (lib.attrValues drvs);
          assert
            oilClosure == [
              "oil"
              "notify"
            ];
          pkgs.runCommand "rebar-plugins-check" { } "touch $out";

        reuse = pkgs.runCommand "rebar-reuse-lint" { nativeBuildInputs = [ pkgs.reuse ]; } ''
          cd ${self}
          reuse lint
          touch $out
        '';
      };
    };
}

# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# Wraps a Steel-enabled Helix so its configuration and plugins come from the
# Nix store instead of ~/.config/helix and $STEEL_HOME.
#
# Nothing here is specific to the steelix fork: `package` is any Helix built
# with the `steel` feature. Once Steel lands in upstream Helix, pass that
# package and everything else keeps working.
#
# How each piece reaches the editor:
#   settings      -> `hx --config <store>/config.toml`
#   init, module  -> HELIX_STEEL_CONFIG=<store dir with init.scm and helix.scm>
#   plugins       -> STEEL_SEARCH_PATHS (the .scm files), plus a symlink into
#                    $STEEL_HOME/native for any native library, made at launch
#   themes        -> an extra runtime dir in HELIX_RUNTIME
#   extraPackages -> appended to PATH
#
# languages.toml has no override: Helix only reads it from
# $XDG_CONFIG_HOME/helix, so it is the Home Manager module's job.
{
  lib,
  symlinkJoin,
  makeWrapper,
  writeText,
  linkFarm,
  formats,
  steelix,
}:

{
  package ? steelix,
  # config.toml, as a Nix attrset. Empty means the user's own config.toml.
  settings ? { },
  # init.scm and helix.scm, as text or a path. null for both means the
  # user's own (or a workspace .helix/) Steel config.
  init ? null,
  module ? null,
  # Steel plugins: derivations whose output is the cog directory (see
  # mkSteelPlugin), optionally with a `native` output or attribute holding
  # lib/*.so. Their `dependencies` come along automatically.
  plugins ? [ ],
  # name -> TOML attrset or path, like Home Manager's programs.helix.themes.
  themes ? { },
  extraPackages ? [ ],
  # Default STEEL_HOME, where Steel keeps its state. Helix writes generated
  # API modules to $STEEL_HOME/cogs/helix on start, so it must be writable.
  # Shell variables in it expand at launch ("$HOME/.local/share/steel").
  # Left null, Steel picks ~/.steel if it exists, else $XDG_DATA_HOME/steel.
  steelHome ? null,
}:

let
  toml = formats.toml { };
  allPlugins = import ./closure.nix plugins;

  toFile =
    name: value:
    if value == null then
      writeText name ""
    else if
      builtins.isPath value || lib.isDerivation value || lib.hasPrefix builtins.storeDir value
    then
      value
    else
      writeText name value;

  cogName = plugin: plugin.cogName or plugin.passthru.cogName or (lib.getName plugin);
  nativeOf = plugin: plugin.native or plugin.passthru.native or null;

  # One directory holding <cogName> -> plugin, so `(require "oil/oil.scm")`
  # resolves the same way it would from $STEEL_HOME/cogs.
  cogs = linkFarm "steel-cogs" (
    map (plugin: {
      name = cogName plugin;
      path = plugin;
    }) allPlugins
  );

  nativeLibs = lib.filter (x: x != null) (map nativeOf allPlugins);
  native = symlinkJoin {
    name = "steel-native";
    paths = nativeLibs;
  };

  steelConfig = linkFarm "helix-steel-config" [
    {
      name = "init.scm";
      path = toFile "init.scm" init;
    }
    {
      name = "helix.scm";
      path = toFile "helix.scm" module;
    }
  ];

  themesDir = linkFarm "helix-themes" (
    lib.mapAttrsToList (name: value: {
      name = "themes/${name}.toml";
      path =
        if builtins.isAttrs value && !lib.isDerivation value then
          toml.generate "${name}.toml" value
        else
          value;
    }) themes
  );

  # nixpkgs' helix (and steelix, built on it) is itself a wrapper that *sets*
  # HELIX_RUNTIME, which would discard ours. When the package exposes the
  # binary it wraps, wrap that one and hand it the merged runtime.
  unwrapped = package.unwrapped or package.passthru.unwrapped or null;
  runtime = package.runtime or package.passthru.runtime or null;
  canAddRuntime = unwrapped != null && runtime != null;
  mergedRuntime = symlinkJoin {
    name = "helix-runtime-with-themes";
    paths = [
      runtime
      themesDir
    ];
  };

  hasSteelConfig = init != null || module != null;
  hasNative = nativeLibs != [ ];

  # Links each native library into $STEEL_HOME/native before starting, since
  # that is the only place Steel loads them from. Existing files that aren't
  # store symlinks (from `forge`, say) are left alone.
  linkNative = ''
    steel_home="''${STEEL_HOME:-}"
    if [ -z "$steel_home" ]; then
      if [ -d "$HOME/.steel" ]; then steel_home="$HOME/.steel"
      else steel_home="''${XDG_DATA_HOME:-$HOME/.local/share}/steel"; fi
    fi
    mkdir -p "$steel_home/native"
    for lib in ${native}/lib/*; do
      [ -e "$lib" ] || continue
      target="$steel_home/native/''${lib##*/}"
      if [ ! -e "$target" ] || [ -L "$target" ]; then ln -sfn "$lib" "$target"; fi
    done
  '';

  # --run rather than --set-default, so "$HOME/..." expands at launch.
  exportSteelHome = ''export STEEL_HOME="''${STEEL_HOME:-${toString steelHome}}"'';

  wrapperArgs = lib.concatStringsSep " " (
    lib.optional (steelHome != null) "--run ${lib.escapeShellArg exportSteelHome}"
    ++ lib.optional hasSteelConfig "--set HELIX_STEEL_CONFIG ${steelConfig}"
    ++ lib.optional (plugins != [ ]) "--prefix STEEL_SEARCH_PATHS : ${cogs}"
    ++ lib.optional (themes != { }) "--set HELIX_RUNTIME ${mergedRuntime}"
    ++ lib.optional (extraPackages != [ ]) "--suffix PATH : ${lib.makeBinPath extraPackages}"
    ++ lib.optional hasNative "--run ${lib.escapeShellArg linkNative}"
    ++ lib.optional (settings != { }) "--add-flags '--config ${toml.generate "config.toml" settings}'"
  );

  base = if themes != { } then unwrapped else package;
in
assert lib.assertMsg (themes == { } || canAddRuntime) ''
  wrapHelix: `themes` needs a package that exposes `unwrapped` and `runtime`
  (as nixpkgs' steelix does), since its own wrapper overrides HELIX_RUNTIME.
  Put the themes in ~/.config/helix/themes instead (the Home Manager module
  does this).
'';
symlinkJoin {
  name = "${lib.getName package}-wrapped-${lib.getVersion package}";
  # The completions, desktop file and icon come from the unwrapped package;
  # the outer wrapper adds nothing else we need when `base` is the unwrapped one.
  paths = [ base ];
  nativeBuildInputs = [ makeWrapper ];
  postBuild = ''
    rm -f $out/bin/hx
    makeWrapper ${lib.getExe' base "hx"} $out/bin/hx ${wrapperArgs}
  '';
  passthru = {
    inherit package cogs;
    plugins = allPlugins;
    steelConfig = if hasSteelConfig then steelConfig else null;
    unwrapped = base;
  };
  meta = (package.meta or { }) // {
    mainProgram = "hx";
  };
}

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
#   languages     -> XDG_CONFIG_HOME pointed at a per-user shadow of the real
#                    one (see `shadowConfig` below)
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
  # languages.toml, as a Nix attrset or a path. Merged by Helix over its
  # built-in languages, like a user's own; empty leaves theirs alone.
  languages ? { },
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

  languagesFile =
    if builtins.isAttrs languages && !lib.isDerivation languages then
      toml.generate "languages.toml" languages
    else
      languages;
  hasLanguages = languages != { };

  # Helix reads languages.toml only from $XDG_CONFIG_HOME/helix: no flag or
  # variable points elsewhere. Pointing XDG_CONFIG_HOME straight at the store
  # would hide every other program's config from what hx starts (language
  # servers, formatters, git), and the user's own Helix files with it. So on
  # launch this builds a shadow of the real config dir instead: a link to
  # each entry of it, except helix/, which is a dir of links to the user's
  # own Helix files with languages.toml swapped for ours. It lives in
  # $XDG_RUNTIME_DIR (else ~/.cache), and the real dir is kept in
  # REBAR_XDG_CONFIG_HOME so an hx started from inside hx finds it again.
  # Files a child process creates at the top of its XDG_CONFIG_HOME land in
  # the shadow, not the real dir; files inside an existing app dir are fine.
  shadowConfig = ''
    real="''${REBAR_XDG_CONFIG_HOME:-''${XDG_CONFIG_HOME:-$HOME/.config}}"
    shadow="''${XDG_RUNTIME_DIR:-''${XDG_CACHE_HOME:-$HOME/.cache}}/rebar/${
      builtins.substring 0 12 (
        builtins.hashString "sha256" (builtins.unsafeDiscardStringContext (toString languagesFile))
      )
    }"
    mkdir -p "$shadow/helix"
    link() { if [ ! -e "$2" ] || [ -L "$2" ]; then ln -sfn "$1" "$2"; fi; }
    for dir in "$shadow" "$shadow/helix"; do
      for l in "$dir"/* "$dir"/.[!.]*; do
        if [ -L "$l" ] && [ ! -e "$l" ]; then rm -f "$l"; fi
      done
    done
    for e in "$real"/* "$real"/.[!.]*; do
      [ -e "$e" ] || [ -L "$e" ] || continue
      [ "''${e##*/}" = helix ] || link "$e" "$shadow/''${e##*/}"
    done
    for e in "$real"/helix/* "$real"/helix/.[!.]*; do
      [ -e "$e" ] || [ -L "$e" ] || continue
      [ "''${e##*/}" = languages.toml ] || link "$e" "$shadow/helix/''${e##*/}"
    done
    ln -sfn ${languagesFile} "$shadow/helix/languages.toml"
    export REBAR_XDG_CONFIG_HOME="$real" XDG_CONFIG_HOME="$shadow"
  '';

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
    ++ lib.optional hasLanguages "--run ${lib.escapeShellArg shadowConfig}"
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
    languages = if hasLanguages then languagesFile else null;
    unwrapped = base;
  };
  meta = (package.meta or { }) // {
    mainProgram = "hx";
  };
}

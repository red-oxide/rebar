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
#   extraPackages -> appended to PATH
#   languages,    -> XDG_CONFIG_HOME pointed at a per-user shadow of the real
#     themes         one (see `shadowConfig` below)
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

  languagesFile =
    if builtins.isAttrs languages && !lib.isDerivation languages then
      toml.generate "languages.toml" languages
    else
      languages;
  hasLanguages = languages != { };
  hasThemes = themes != { };

  # What goes in the shadow's helix/: languages.toml and themes/<name>.toml.
  shadowFiles = linkFarm "helix-config" (
    lib.optional hasLanguages {
      name = "languages.toml";
      path = languagesFile;
    }
    ++ lib.mapAttrsToList (name: value: {
      name = "themes/${name}.toml";
      path =
        if builtins.isAttrs value && !lib.isDerivation value then
          toml.generate "${name}.toml" value
        else
          value;
    }) themes
  );

  # Helix reads languages.toml only from $XDG_CONFIG_HOME/helix, with no flag
  # or variable to point elsewhere, and user themes from there too (its
  # runtime dir is pinned by nixpkgs' own wrapper). Pointing XDG_CONFIG_HOME
  # straight at the store would hide every other program's config from what
  # hx starts (language servers, formatters, git), and the user's own Helix
  # files with it. So on launch this builds a shadow of the real config dir
  # instead: a link to each entry of it, except helix/, which is a dir of
  # links to the user's own Helix files with ours swapped in. Themes are
  # merged, ours winning on a clash. The shadow lives in $XDG_RUNTIME_DIR
  # (else ~/.cache), and the real dir is kept in REBAR_XDG_CONFIG_HOME so an
  # hx started from inside hx finds it again. Files a child process creates
  # at the top of its XDG_CONFIG_HOME land in the shadow, not the real dir;
  # files inside an existing app's dir are fine.
  shadowId = builtins.substring 0 12 (
    builtins.hashString "sha256" (builtins.unsafeDiscardStringContext "${shadowFiles}")
  );
  helixSkip = lib.concatStringsSep " " (
    lib.optional hasLanguages "languages.toml" ++ lib.optional hasThemes "themes"
  );
  shadowConfig = ''
    real="''${REBAR_XDG_CONFIG_HOME:-''${XDG_CONFIG_HOME:-$HOME/.config}}"
    shadow="''${XDG_RUNTIME_DIR:-''${XDG_CACHE_HOME:-$HOME/.cache}}/rebar/${shadowId}"
    mkdir -p "$shadow/helix/themes"
    for dir in "$shadow" "$shadow/helix" "$shadow/helix/themes"; do
      for l in "$dir"/* "$dir"/.[!.]*; do
        if [ -L "$l" ] && [ ! -e "$l" ]; then rm -f "$l"; fi
      done
    done
    # Links each entry of $1 into $2, skipping the names after them. Real
    # files or dirs already in the shadow are left alone.
    rebar_link_all() {
      from=$1 to=$2
      shift 2
      for e in "$from"/* "$from"/.[!.]*; do
        [ -e "$e" ] || [ -L "$e" ] || continue
        n=''${e##*/} skip=
        for s in "$@"; do [ "$n" = "$s" ] && skip=1; done
        [ -z "$skip" ] || continue
        if [ ! -e "$to/$n" ] || [ -L "$to/$n" ]; then ln -sfn "$e" "$to/$n"; fi
      done
    }
    rebar_link_all "$real" "$shadow" helix
    rebar_link_all "$real/helix" "$shadow/helix" ${helixSkip}
    rebar_link_all "$real/helix/themes" "$shadow/helix/themes"
    rebar_link_all ${shadowFiles} "$shadow/helix" themes
    rebar_link_all ${shadowFiles}/themes "$shadow/helix/themes"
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
    ++ lib.optional (extraPackages != [ ]) "--suffix PATH : ${lib.makeBinPath extraPackages}"
    ++ lib.optional hasNative "--run ${lib.escapeShellArg linkNative}"
    ++ lib.optional (hasLanguages || hasThemes) "--run ${lib.escapeShellArg shadowConfig}"
    ++ lib.optional (settings != { }) "--add-flags '--config ${toml.generate "config.toml" settings}'"
  );

in
symlinkJoin {
  name = "${lib.getName package}-wrapped-${lib.getVersion package}";
  paths = [ package ];
  nativeBuildInputs = [ makeWrapper ];
  postBuild = ''
    rm -f $out/bin/hx
    makeWrapper ${lib.getExe' package "hx"} $out/bin/hx ${wrapperArgs}
  '';
  passthru = {
    inherit package cogs;
    plugins = allPlugins;
    steelConfig = if hasSteelConfig then steelConfig else null;
    languages = if hasLanguages then languagesFile else null;
    configFiles = if hasLanguages || hasThemes then shadowFiles else null;
  };
  meta = (package.meta or { }) // {
    mainProgram = "hx";
  };
}

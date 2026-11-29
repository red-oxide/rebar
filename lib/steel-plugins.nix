# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# steelPlugins: one package per pin in the `plugins` group of
# ../.tack/pins.toml.
# Import this with lib and mkSteelPlugin; nix/lib.nix does.
#
# The sources come from tack (`tack update plugins` moves them);
# everything else is read from each plugin's own cog.scm, so adding a plugin
# is usually just a pin:
#   - the cog name, from `(define package-name '...)`
#   - its dependencies, from the `#:name` entries in `(define dependencies ...)`,
#     which must also be pinned here
# `extra` below is for what cog.scm doesn't say: a description, a license
# other than MIT, a native library.
#
# Reading cog.scm is not import-from-derivation: tack fetches the sources
# during evaluation, like any flake input.
{ lib, mkSteelPlugin }:
let
  pins = import ../.tack;
  # The pins in the `plugins` group; the rest are the flake's own inputs.
  names = builtins.attrNames (fromTOML (builtins.readFile ../.tack/pins.toml)).inputs.plugins;

  extra = {
    forest.meta.description = "File tree explorer";
    glyph.meta.description = "Nerd Font icons and colors for other plugins";
    notify.meta.description = "Notifications for Helix";
    oil.meta.description = "Edit the file system like a buffer";
    scopeline.meta.description = "Breadcrumb bar of the scopes around the cursor";
    smooth-scroll.meta.description = "Smooth scrolling";
    showkeys.meta.description = "Show pressed keys on screen";
  };

  readCog =
    src:
    let
      cog = builtins.readFile "${src}/cog.scm";
      name = builtins.match ".*\\(define package-name '([^)[:space:]]+)\\).*" cog;
      # Everything after `(define dependencies`, then each `#:name <cog>`.
      depsText = builtins.match ".*\\(define dependencies(.*)" cog;
      deps =
        if depsText == null then
          [ ]
        else
          lib.flatten (
            lib.filter builtins.isList (
              builtins.split "#:name[[:space:]]+([^[:space:])]+)" (builtins.head depsText)
            )
          );
    in
    {
      cogName = if name == null then null else builtins.head name;
      dependencies = deps;
    };

  plugins =
    let
      byCog = lib.listToAttrs (map (p: lib.nameValuePair p.cogName p) (builtins.attrValues set));
      set = lib.genAttrs names (
        name:
        let
          src = pins.${name};
          meta = pins._meta.${name};
          cog = readCog src;
        in
        mkSteelPlugin (
          lib.recursiveUpdate {
            pname = name;
            # A pin that follows tags has its version; others go by date.
            version = meta.version or "0-unstable-${dateString meta.lastModified}";
            inherit src;
            cogName = if cog.cogName != null then cog.cogName else name;
            dependencies = map (
              dep:
              byCog.${dep}
                or (throw "steelPlugins.${name} depends on cog '${dep}', which isn't pinned in .tack/pins.toml")
            ) cog.dependencies;
            meta = {
              homepage = "https://github.com/${meta.owner}/${meta.repo}";
              license = lib.licenses.mit;
            };
          } (extra.${name} or { })
        )
      );
    in
    set;

  # Unix time to YYYY-MM-DD, for versions like nixpkgs' 0-unstable-<date>.
  dateString =
    t:
    let
      days = t / 86400;
      # Howard Hinnant's civil_from_days.
      z = days + 719468;
      era = z / 146097;
      doe = z - era * 146097;
      yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
      doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
      mp = (5 * doy + 2) / 153;
      d = doy - (153 * mp + 2) / 5 + 1;
      m = if mp < 10 then mp + 3 else mp - 9;
      y = yoe + era * 400 + (if m <= 2 then 1 else 0);
      pad = n: if n < 10 then "0${toString n}" else toString n;
    in
    "${toString y}-${pad m}-${pad d}";
in
plugins

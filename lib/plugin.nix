# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# Packages a Steel plugin (a "cog") from its source tree.
#
# The output is the cog directory itself, the same thing `forge pkg install`
# puts in $STEEL_HOME/cogs/<cogName>, so wrapSteelix and the modules can link
# it anywhere. A plugin with a native Rust library passes the built library as
# `native`; it must contain lib/<name>.so (or .dylib) named as the cog's
# `#%require-dylib` expects.
#
# This matches the layout of helix-plugins-nix's packages, so those work as
# plugins here too.
{ lib, stdenvNoCC }:

{
  pname,
  version ? "0-unstable",
  src,
  # The directory name plugins are required by: `(require "<cogName>/x.scm")`.
  cogName ? pname,
  native ? null,
  meta ? { },
  ...
}@args:

stdenvNoCC.mkDerivation (
  removeAttrs args [
    "cogName"
    "native"
  ]
  // {
    inherit pname version src;
    dontConfigure = true;
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -r --no-preserve=mode . $out
      rm -rf $out/.git $out/.github $out/target
      runHook postInstall
    '';
    passthru = (args.passthru or { }) // {
      inherit cogName native;
    };
    meta = {
      platforms = lib.platforms.all;
    }
    // meta;
  }
)

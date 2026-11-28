# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# Packages a Steel plugin (a "cog") from its source tree.
#
# The output is the cog directory itself, the same thing `forge pkg install`
# puts in $STEEL_HOME/cogs/<cogName>: every .scm file (keeping its path) and
# the license. A plugin with a native Rust library passes the built library
# as `native`; it must contain lib/<name>.so (or .dylib), named as the cog's
# `#%require-dylib` expects. `dependencies` are other plugins it requires;
# wrapHelix and both modules install them too.
{ lib, stdenvNoCC }:

{
  pname,
  version ? "0-unstable",
  src,
  # The directory name plugins are required by: `(require "<cogName>/x.scm")`.
  # This is `package-name` in the plugin's cog.scm.
  cogName ? pname,
  dependencies ? [ ],
  native ? null,
  meta ? { },
  ...
}@args:

stdenvNoCC.mkDerivation (
  removeAttrs args [
    "cogName"
    "dependencies"
    "native"
  ]
  // {
    inherit pname version src;
    dontConfigure = true;
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      shopt -s globstar nullglob
      found=
      for file in **/*.scm; do
        install -Dm644 "$file" "$out/$file"
        found=1
      done
      if [ -z "$found" ]; then
        echo "${pname}: no .scm files in the source; is this a Steel plugin?" >&2
        exit 1
      fi
      for file in LICENSE* COPYING*; do
        install -Dm644 "$file" "$out/$file"
      done
      runHook postInstall
    '';
    passthru = (args.passthru or { }) // {
      inherit cogName dependencies native;
    };
    meta = {
      platforms = lib.platforms.all;
    }
    // meta;
  }
)

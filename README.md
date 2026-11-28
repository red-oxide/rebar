<!--
SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
SPDX-License-Identifier: MIT
-->

# steelix-flake

Declarative [Steel](https://github.com/mattwparas/steel) plugins and config
for Helix on Nix. nixpkgs already builds the Steel fork as `pkgs.steelix`;
this flake adds what's missing around it:

- **`wrapSteelix`**: an `hx` with its config.toml, init.scm, helix.scm,
  plugins, themes and language servers baked in from the store.
- **`mkSteelPlugin`**: packages a Steel cog (and an optional native library).
- **NixOS module** `programs.steelix`: the wrapped editor, system-wide.
- **Home Manager module** `programs.steelix`: Steel on top of
  `programs.helix`, writing real files in `~/.config/helix` and `$STEEL_HOME`.

Nothing here is tied to the fork. Every option takes "a Helix built with the
`steel` feature", so the move to upstream Helix is a one-line change (see
[below](#moving-to-upstream-helix)).

## Inputs

```nix
inputs.steelix = {
  url = "github:red-oxide/steelix-flake";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

## Home Manager

The usual choice for a personal machine. `programs.helix.*` still does
config.toml, languages.toml, themes and `extraPackages`; `programs.steelix`
adds the Steel parts and sets `programs.helix.package`.

```nix
{ inputs, pkgs, ... }:
let
  inherit (inputs.steelix.lib) mkSteelPlugin;
  oil = mkSteelPlugin pkgs {
    pname = "oil";
    src = pkgs.fetchFromGitHub { owner = "…"; repo = "oil.hx"; rev = "…"; hash = "…"; };
  };
in
{
  imports = [ inputs.steelix.homeManagerModules.default ];

  programs.steelix = {
    enable = true;
    plugins = [ oil ];
    init = ''
      (require "oil/oil.scm")
    '';
  };

  programs.helix = {
    settings.editor.line-number = "relative";
    languages.language-server.nixd.command = "nixd";
    extraPackages = [ pkgs.nixd ];
  };
}
```

Each plugin is linked to `$STEEL_HOME/cogs/<name>` and native libraries to
`$STEEL_HOME/native` (at activation, since their file names aren't known
until they're built). Both directories stay writable, so `forge pkg install`
still works next to them. `STEEL_HOME` defaults to `~/.local/share/steel` and
is exported as a session variable.

## NixOS

For a system-wide editor, or a machine without Home Manager. Everything goes
into the wrapper, so it works for every user:

```nix
{ inputs, pkgs, ... }:
{
  imports = [ inputs.steelix.nixosModules.default ];

  programs.steelix = {
    enable = true;
    defaultEditor = true;
    settings.theme = "base16_transparent";
    init = ./helix/init.scm;
    plugins = [ /* … */ ];
    extraPackages = [ pkgs.nil ];
  };
}
```

What setting each option overrides for users:

| Option            | Mechanism                         | Users' own file ignored          |
| ----------------- | --------------------------------- | -------------------------------- |
| `settings`        | `hx --config`                     | `~/.config/helix/config.toml`    |
| `init`, `module`  | `HELIX_STEEL_CONFIG`              | their init.scm, helix.scm, and a workspace `.helix/*.scm` |
| `plugins`         | `STEEL_SEARCH_PATHS` (+ native libs linked at launch) | nothing; their cogs still load |
| `themes`          | an extra dir in `HELIX_RUNTIME`   | nothing                          |
| `extraPackages`   | appended to `PATH`                | nothing                          |

Leave an option unset and users keep theirs. **languages.toml can't be set
here**: Helix only reads it from `$XDG_CONFIG_HOME/helix`, with no flag or
variable to point elsewhere. Use the Home Manager module for that.

## Just the wrapper

```nix
inputs.steelix.lib.wrapSteelix pkgs {
  init = ''(require "oil/oil.scm")'';
  plugins = [ oil ];
}
```

Also available as `pkgs.wrapSteelix` through `overlays.default`, and as
`legacyPackages.<system>.wrapSteelix`. `nix run github:red-oxide/steelix-flake`
starts plain steelix.

## Plugins

`mkSteelPlugin` copies a cog's source tree; its output is what
`forge pkg install` would put in `$STEEL_HOME/cogs/<cogName>`.

```nix
mkSteelPlugin pkgs {
  pname = "smooth-scroll";
  version = "0.2.0";
  src = fetchFromGitHub { … };
  cogName = "smooth-scroll";  # the directory `require` paths start with; defaults to pname
  native = myRustLib;         # optional; must contain lib/<name>.so
}
```

Packages from [helix-plugins-nix](https://codeberg.org/maxschipper/helix-plugins-nix)
use the same layout (cog in `out`, libraries in a `native` output), so they
can go straight into `plugins`.

## Moving to upstream Helix

When Steel is merged into Helix, switch the package and keep everything else:

```nix
programs.steelix.package = pkgs.helix;   # either module
wrapSteelix pkgs { package = pkgs.helix; … };
```

Things to know then:

- If nixpkgs builds Steel behind an option (say `helix.override { withSteel = true; }`),
  use that. A Helix without the `steel` feature ignores init.scm and plugins
  without an error.
- `themes` in the wrapper relies on the package exposing `unwrapped` and
  `runtime` (nixpkgs' helix wrapper *sets* `HELIX_RUNTIME`, so the wrapper
  has to wrap the binary underneath). steelix exposes both; if upstream's
  package doesn't, the wrapper stops with an error telling you so, and
  Home Manager's `programs.helix.themes` keeps working regardless.
- If Home Manager grows its own Steel options, they'll be under
  `programs.helix`; these stay under `programs.steelix`, so nothing collides
  and you can move over at your own pace.
- After that, the project's name is the only thing left that says "steelix".

## Development

```sh
just check   # wrapper (against a stand-in hx), both modules, reuse lint
just fmt
```

The checks never build steelix: the wrapper is tested against a fake `hx`
that prints the arguments and environment it receives.

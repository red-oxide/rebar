<!--
SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
SPDX-License-Identifier: MIT
-->

# rebar

Declarative [Steel](https://github.com/mattwparas/steel) plugins and config for
Helix on Nix. nixpkgs already builds the Steel fork as `pkgs.steelix`; this
flake adds what's missing around it:

- **`wrapHelix`**: an `hx` with its config.toml, init.scm, helix.scm, plugins,
  themes and language servers baked in from the store.
- **`steelPlugins`**: plugins pinned with
  [tack](https://github.com/manic-systems/tack) in `.tack/`, packaged from their
  own `cog.scm`.
- **`mkSteelPlugin`**: packages any other Steel cog (and an optional native
  library).
- **NixOS module** `programs.rebar`: the wrapped editor, system-wide.
- **Home Manager module** `programs.rebar`: Steel on top of `programs.helix`,
  writing real files in `~/.config/helix` and `$STEEL_HOME`.

Nothing here is tied to the fork. Every option takes "a Helix built with the
`steel` feature", so the move to upstream Helix is a one-line change (see
[below](#moving-to-upstream-helix)).

## Inputs

```nix
inputs.rebar.url = "github:red-oxide/rebar";
```

rebar has no flake inputs of its own: nixpkgs, devfmt, home-manager, tack and
the plugins are all pinned with [tack](https://github.com/manic-systems/tack) in
`.tack/`. You don't need tack to use it, and there's nothing to `follows`: the
modules, the overlay and `lib.*` build with your `pkgs`, so rebar's own nixpkgs
is only fetched if you use its `packages` or `legacyPackages` directly. A tack
project that pins rebar can override its pins.

## Home Manager

The usual choice for a personal machine. `programs.helix.*` still does
config.toml, languages.toml, themes and `extraPackages`; `programs.rebar` adds
the Steel parts and sets `programs.helix.package`.

```nix
{ inputs, pkgs, ... }:
let
  # Built with your pkgs. (legacyPackages.<system>.steelPlugins would use
  # rebar's own nixpkgs.)
  steelPlugins = inputs.rebar.lib.steelPlugins pkgs;
in
{
  imports = [ inputs.rebar.homeManagerModules.default ];

  programs.rebar = {
    enable = true;
    plugins = [ steelPlugins.oil ];   # brings notify, which oil requires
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
`$STEEL_HOME/native` (at activation, since their file names aren't known until
they're built). Both directories stay writable, so `forge pkg install` still
works next to them. `STEEL_HOME` defaults to `~/.local/share/steel` and is
exported as a session variable.

## NixOS

For a system-wide editor, or a machine without Home Manager. Everything goes
into the wrapper, so it works for every user:

```nix
{ inputs, pkgs, ... }:
{
  imports = [ inputs.rebar.nixosModules.default ];

  programs.rebar = {
    enable = true;
    defaultEditor = true;
    settings.theme = "base16_transparent";
    init = ./helix/init.scm;
    plugins = with inputs.rebar.lib.steelPlugins pkgs; [
      smooth-scroll
      showkeys
    ];
    extraPackages = [ pkgs.nil ];
  };
}
```

What setting each option overrides for users:

| Option | Mechanism | Users' own file ignored |
| ---------------- | ----------------------------------------------------- | --------------------------------------------------------- |
| `settings` | `hx --config` | `~/.config/helix/config.toml` |
| `init`, `module` | `HELIX_STEEL_CONFIG` | their init.scm, helix.scm, and a workspace `.helix/*.scm` |
| `plugins` | `STEEL_SEARCH_PATHS` (+ native libs linked at launch) | nothing; their cogs still load |
| `themes` | an extra dir in `HELIX_RUNTIME` | nothing |
| `extraPackages` | appended to `PATH` | nothing |
| `languages` | `XDG_CONFIG_HOME` pointed at a shadow config dir (below) | `~/.config/helix/languages.toml` |

Leave an option unset and users keep theirs.

**How `languages` works.** Helix only reads languages.toml from
`$XDG_CONFIG_HOME/helix`, with no flag or variable to point elsewhere. Pointing
`XDG_CONFIG_HOME` straight at the store would also hide every other program's
config from what hx starts (language servers, formatters, git) and the user's
own Helix files. So when `languages` is set, hx builds a shadow of the real
config dir on launch, in `$XDG_RUNTIME_DIR/rebar/` (else `~/.cache/rebar/`): a
link to each entry of the real one, and a `helix/` of links to the user's own
Helix files with languages.toml swapped for the generated one. The real dir is
kept in `REBAR_XDG_CONFIG_HOME`. The one catch: a program started from hx that
creates a *new* top-level dir in its `XDG_CONFIG_HOME` writes it into the
shadow, not your real config.

## Just the wrapper

```nix
inputs.rebar.lib.wrapHelix pkgs {
  init = ''(require "oil/oil.scm")'';
  plugins = [ (inputs.rebar.lib.steelPlugins pkgs).oil ];
}
```

Also available as `pkgs.wrapHelix` through `overlays.default`, and as
`legacyPackages.<system>.wrapHelix`. `nix run github:red-oxide/rebar` starts
plain steelix.

## Plugins

`steelPlugins` holds every pin in the `plugins` group of `.tack/pins.toml`:

| Package | Upstream | `require` |
| --------------- | ---------------------------------------- | --------------------------------------------------- |
| `forest` | [Ra77a3l3-jar/forest.hx][forest] | `forest/forest.scm` (pulls in `notify` and `glyph`) |
| `glyph` | [Ra77a3l3-jar/glyph.hx][glyph] | a library for other plugins |
| `notify` | [chuwy/notify.hx][notify] | `notify/notify.scm` |
| `oil` | [Ra77a3l3-jar/oil.hx][oil] | `oil/oil.scm` (pulls in `notify`) |
| `scopeline` | [Ra77a3l3-jar/scopeline.hx][scopeline] | `scopeline/scopeline.scm` (pulls in `glyph`) |
| `showkeys` | [HeitorAugustoLN/showkeys.hx][showkeys] | `showkeys/showkeys.scm` |
| `smooth-scroll` | [thomasschafer/smooth-scroll.hx][scroll] | `smooth-scroll/smooth-scroll.scm` |

forest, glyph and scopeline follow their release tags (`tag = "{version}"` in
the pin) and are versioned by them; the others follow their default branch.

Also available as `pkgs.steelPlugins` through `overlays.default`, and as
`lib.steelPlugins pkgs`.

**Adding one** is usually just a pin, added by hand to the `plugins` group
(`tack add` can't put a pin in a group):

```toml
[inputs.plugins.zen-mode]
url = "gh:notnmeyer/zen-mode.hx"
```

```fish
tack update zen-mode
just plugins   # check it packages
```

The rest comes from the plugin's own `cog.scm`: the cog name from `package-name`
(what `require` paths start with) and its dependencies from `dependencies`,
which must be pinned too. Anything `cog.scm` doesn't say, like a description or
a native library, goes in `extra` in `lib/steel-plugins.nix`. Only add plugins
whose license lets them be redistributed; a repo with no license isn't.

**Updating** is `tack update plugins` (all plugins) or `tack update oil` (one).
The `Update pins` workflow runs `tack update` for every pin daily. `tack` is in
the dev shell.

**Your own plugins**, outside this set, use `mkSteelPlugin`:

```nix
inputs.rebar.lib.mkSteelPlugin pkgs {
  pname = "my-plugin";
  src = ./my-plugin;
  cogName = "my-plugin";       # cog.scm's package-name; defaults to pname
  dependencies = [ steelPlugins.notify ];
  native = myRustLib;          # optional; must contain lib/<name>.so
}
```

It installs every `.scm` file (keeping paths) and the license, the same tree
`forge pkg install` puts in `$STEEL_HOME/cogs/<cogName>`.

## Moving to upstream Helix

When Steel is merged into Helix, switch the package and keep everything else:

```nix
programs.rebar.package = pkgs.helix;   # either module
wrapHelix pkgs { package = pkgs.helix; … };
```

Things to know then:

- If nixpkgs builds Steel behind an option (say
  `helix.override { withSteel = true; }`), use that. A Helix without the `steel`
  feature ignores init.scm and plugins without an error.
- `themes` in the wrapper relies on the package exposing `unwrapped` and
  `runtime` (nixpkgs' helix wrapper _sets_ `HELIX_RUNTIME`, so the wrapper has
  to wrap the binary underneath). steelix exposes both; if upstream's package
  doesn't, the wrapper stops with an error telling you so, and Home Manager's
  `programs.helix.themes` keeps working regardless.
- If Home Manager grows its own Steel options, they'll be under
  `programs.helix`; these stay under `programs.rebar`, so nothing collides and
  you can move over at your own pace.
- rebar's own name never mentions the fork, so nothing needs renaming.

## Development

```sh
just check   # wrapper (against a stand-in hx), both modules, plugins, reuse lint
just plugins # evaluate every plugin package
just update  # tack update: every pin, or `just update oil`
just fmt
```

The checks never build steelix: the wrapper is tested against a fake `hx` that
prints the arguments and environment it receives.

[forest]: https://github.com/Ra77a3l3-jar/forest.hx
[glyph]: https://github.com/Ra77a3l3-jar/glyph.hx
[notify]: https://github.com/chuwy/notify.hx
[oil]: https://github.com/Ra77a3l3-jar/oil.hx
[scopeline]: https://github.com/Ra77a3l3-jar/scopeline.hx
[scroll]: https://github.com/thomasschafer/smooth-scroll.hx
[showkeys]: https://github.com/HeitorAugustoLN/showkeys.hx

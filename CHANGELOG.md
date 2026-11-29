<!--
SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
SPDX-License-Identifier: MIT
-->

# Changelog

## Unreleased

- `wrapHelix`: wrap a Steel-enabled Helix with config.toml, init.scm, helix.scm,
  plugins, themes and extra packages from the store.
- `mkSteelPlugin`: package a Steel cog, with an optional native library and its
  plugin dependencies.
- `steelPlugins`: forest, glyph, notify, oil, scopeline, showkeys and
  smooth-scroll, packaged from their own `cog.scm`. Pins that follow release
  tags take their version from the tag.
- Everything is pinned with tack in `.tack/`, with no flake inputs, and a daily
  `tack update` workflow.
- NixOS module `programs.rebar` (a system-wide wrapped editor).
- Home Manager module `programs.rebar` (Steel on top of `programs.helix`).

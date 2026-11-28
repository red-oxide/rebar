<!--
SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
SPDX-License-Identifier: MIT
-->

# Changelog

## Unreleased

- `wrapHelix`: wrap a Steel-enabled Helix with config.toml, init.scm,
  helix.scm, plugins, themes and extra packages from the store.
- `mkSteelPlugin`: package a Steel cog, with an optional native library and
  its plugin dependencies.
- `steelPlugins`: notify, oil, smooth-scroll and showkeys, pinned with tack
  in `.tack/` and packaged from their own `cog.scm`, with a daily update
  workflow.
- NixOS module `programs.rebar` (a system-wide wrapped editor).
- Home Manager module `programs.rebar` (Steel on top of `programs.helix`).

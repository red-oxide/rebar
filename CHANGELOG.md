<!--
SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
SPDX-License-Identifier: MIT
-->

# Changelog

## Unreleased

- `wrapSteelix`: wrap a Steel-enabled Helix with config.toml, init.scm,
  helix.scm, plugins, themes and extra packages from the store.
- `mkSteelPlugin`: package a Steel cog, with an optional native library.
- NixOS module `programs.steelix` (a system-wide wrapped editor).
- Home Manager module `programs.steelix` (Steel on top of `programs.helix`).

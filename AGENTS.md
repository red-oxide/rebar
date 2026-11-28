<!--
SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
SPDX-License-Identifier: MIT
-->

# AGENTS.md

## Layout

- `lib/wrap.nix`: `wrapSteelix`; `lib/plugin.nix`: `mkSteelPlugin`
- `modules/`: NixOS and Home Manager modules, both `programs.steelix`
- `nix/`: flake parts, loaded through devfmt's `mkFlake` and `importTree`

## Rules

- Keep everything package-agnostic: options take any Helix built with the
  `steel` feature, so moving to upstream Helix stays a one-line change.
- Don't add options that `programs.helix` in Home Manager already has.
- Checks must not build steelix; test against the stand-in `hx` in
  `nix/checks.nix`.
- Formatting fixes go in red-oxide/devfmt, not per-repo overrides.
- Every file needs an SPDX header (or an entry in REUSE.toml).

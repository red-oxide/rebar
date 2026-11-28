# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

set dotenv-load := false

system := `nix eval --impure --raw --expr builtins.currentSystem`
dev := if env("IN_NIX_SHELL", "") == "" { "nix develop --command " } else { "" }

# List available recipes
default:
    @just --list

# Run plain steelix from this flake's nixpkgs
run *args:
    nix run . -- {{ args }}

# Build the wrapper example (a full steelix build without a cache)
example:
    nix build .#example

# Evaluate every plugin package (cog names and dependencies resolve)
plugins:
    nix eval .#legacyPackages.{{ system }}.steelPlugins --apply 'ps: builtins.mapAttrs (_: p: p.name) ps'

# Update the plugin pins: all, or the ones named
update-plugins *names:
    {{ dev }}tack update {{ names }}

# Run the flake checks: wrapper, NixOS and Home Manager modules, plugins, reuse lint
check:
    nix flake check

# Format everything
fmt:
    nix fmt

# Bump the flake inputs (the plugins are update-plugins)
update:
    nix flake update

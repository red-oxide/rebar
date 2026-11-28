# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

set dotenv-load := false

# List available recipes
default:
    @just --list

# Run plain steelix from this flake's nixpkgs
run *args:
    nix run . -- {{ args }}

# Build the wrapper example (a full steelix build without a cache)
example:
    nix build .#example

# Run the flake checks: wrapper, NixOS and Home Manager modules, reuse lint
check:
    nix flake check

# Format everything
fmt:
    nix fmt

# Bump the flake inputs
update:
    nix flake update

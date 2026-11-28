# SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
# SPDX-License-Identifier: MIT

# The plugins asked for plus everything they depend on (through
# `passthru.dependencies`, as mkSteelPlugin sets it), each once.
plugins:
map (x: x.plugin) (
  builtins.genericClosure {
    startSet = map (plugin: {
      key = plugin.outPath;
      inherit plugin;
    }) plugins;
    operator =
      { plugin, ... }:
      map (dep: {
        key = dep.outPath;
        plugin = dep;
      }) (plugin.dependencies or plugin.passthru.dependencies or [ ]);
  }
)

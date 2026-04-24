<!--
SPDX-FileCopyrightText: © 2026 FireFly
SPDX-License-Identifier: 0BSD
-->


# tinyrwm.lua

Tiny river window manager implemented in Lua.

## Dependencies

System dependencies:
- Lua (5.4 tested)
- libwayland
- libxkbcommon

The lua-ecosystem dependencies should be handled by luarocks.

## Building

Make sure you have luarocks installed as appropriate on your system, then

```sh
% luarocks make tinyrwm-dev-1.rockspec
```

should build-and-install tinyrwm.  You can configure `luarocks config
local_by_default true` if you want luarocks to stay in your home directory.

## Running

Make sure libxkbcommon.so and libwayland-client.so are present in
`LD_LIBRARY_PATH` (and `river` and `foot` in your `PATH`).  You should be able
to run river with the installed Lua tinyrwm with

```sh
% river -c ~/.luarocks/bin/tinyrwm
```

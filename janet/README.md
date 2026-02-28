<!--
SPDX-FileCopyrightText: © 2026 Isaac Freund
SPDX-License-Identifier: 0BSD
-->

# tinyrwm.janet

Tiny river window manager implemented in [Janet](https://janet-lang.org).

## Dependencies

System dependencies:
- janet
- libwayland's main branch (currently required by janet-wayland)
- libxkbcommon

Install either [janet-pm (part of spork)](https://github.com/janet-lang/spork) or
[jpm](https://github.com/janet-lang/jpm).

Fetch janet dependencies with:
```
janet-pm deps
```
or
```
jpm deps
```

## Building

With all dependencies installed tinyrwm.janet can be run directly with

```
janet tinyrwm.janet
```

A standalone executable can also be built with
```
janet-pm build
```
or
```
jpm build
```

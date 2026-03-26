<!--
SPDX-FileCopyrightText: © 2026 Isaac Freund
SPDX-License-Identifier: 0BSD
-->

# tinyrwm.janet

Tiny river window manager implemented in [Janet](https://janet-lang.org).

## Dependencies

System dependencies:
- janet
- libwayland 1.25.0 or newer
- libxkbcommon

Install [janet-pm (part of spork)](https://github.com/janet-lang/spork).

Optionally create and activate a virtual environment with

```
janet-pm env venv
source ./venv/bin/activate
```

Fetch janet dependencies with:
```
janet-pm deps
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

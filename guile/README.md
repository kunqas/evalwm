<!--
SPDX-FileCopyrightText: © 2026 Tor-björn Claesson
SPDX-License-Identifier: 0BSD
-->

This is an implementation of tinyrwm in Guile. It uses the excellent wayland-scm bindings. Wayland objects are wrapped with GOOPS, and things to do at manage are stored in a queue.

Suggestions for improvements are welcome :-)

# Dependencies
The dependencies are wayland-scm and river. A Guix manifest is provided for convenience.

A Guix manifest is provided for convinience. To enter a shell with all dependencies installed, run `guix shell -m manifest.scm`

Otherwise, install wayland-scm or download it from https://codeberg.org/shegeley/wayland-scm

If you downloaded wayland-scm manually, you must generate the protocol bindings (guile.Makefile), and make sure your GUILE_LOAD_PATH includes the path to the downloaded directory.

# Build protocol bindings

Once the dependencies are installed, run `make protocols` to generate river protocol bindings.
If wayland-scm-scanner is not in PATH, you can indicate what executable to use using a WAYLAND_SCM_SCANNER evironment variable.

# Run

After this you can `make run` to start tinyrwm.

#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Tor-björn Claesson (tclaesson@gmail.com)
# SPDX-License-Identifier: 0BSD

mkdir -p wayland-scm/protocols

for i in ./protocol/*;
do guile -L $(guix build guile-wayland-scm)/share/guile/site/3.0/ ./development/scanner.scm $i > ./wayland-scm/protocols/$(basename "${i%.*}").scm;
done;


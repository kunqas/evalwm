# evalwm — (then I'll add)

# Copyright © 2026 Tor-björn Claesson
# Copyright © 2026 kunqa <kunqa@disroot.org>

# This file is part of evalwm.

# evalwm is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.

# evalwm is distributed in the hope that it will be useful, but WITHOUT
# ANY WARRANTY; without even the implied warranty of MERCHANTABILITY
# or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public
# License for more details.

# You should have received a copy of the GNU General Public License
# along with evalwm.  If not, see <https://www.gnu.org/licenses/>.



WAYLAND_SCM_SCANNER ?= wayland-scm-scanner

.PHONY: all protocols compile run clean

all: protocols

protocols:
	@mkdir -p ./wayland-scm/protocols
	@set -eu; \
	export GUILE_AUTO_COMPILE=0; \
	for i in ./protocol/*.xml; do \
		[ -f "$$i" ] || continue; \
		name=$$(basename "$${i%.xml}"); \
		echo "Generating $$name.scm"; \
		$(WAYLAND_SCM_SCANNER) "$$i" > "./wayland-scm/protocols/$$name.scm.tmp"; \
		mv "./wayland-scm/protocols/$$name.scm.tmp" "./wayland-scm/protocols/$$name.scm"; \
	done

compile: protocols
	GUILE_AUTO_COMPILE=0 guild compile -L . evalwm.scm

run: protocols
	GUILE_AUTO_COMPILE=0 river -c ./evalwm.scm

clean:
	rm -rf ./wayland-scm/protocols
	rm -f ./evalwm.go


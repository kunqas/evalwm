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

protocols:
	export GUILE_AUTO_COMPILE=0
	mkdir -p ./wayland-scm/protocols
	for i in ./protocol/* ; do \
		wayland-scm-scanner $$i > ./wayland-scm/protocols/$$(basename "$${i%.*}").scm ; \
	done

compile:
	guild compile tinyrwm.scm -L ./ -x ./wayland-scm/

run:
	river -c ./evalwm.scm

clean:
	rm -rf ./wayland-scm/protocols

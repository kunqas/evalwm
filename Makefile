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


LIBRARY_PATH = LIBRARY_PATH:./

ifndef WAYLAND_SCM_SCANNER
	WAYLAND_SCM_SCANNER := $(shell which wayland-scm-scanner 2>/dev/null)
endif
ifndef WAYLAND_SCM_SCANNER
	WAYLAND_SCM_SCANNER := "./scanner.scm"
endif

get-bindings:
	git clone --branch v0.0.8 https://codeberg.org/shegeley/wayland-scm.git bindings
	# Make a guile scanner script
	echo "#!/usr/bin/guile -s" > scanner.scm
	echo "!#" >> scanner.scm
	echo "(add-to-load-path (dirname (current-filename)))" >> scanner.scm
	cat bindings/scanner.scm >> scanner.scm
	chmod +x scanner.scm

	cd bindings; mv guile.Makefile Makefile; sed -i 's/wlroot-0.19/wlroots-0.20/g' Makefile; make build
	cp -RT bindings/wayland-scm/ wayland-scm/

	cp bindings/ext/shm/guile-shm.scm wayland-scm/shm.scm
	cd bindings/ext/shm; gcc $(shell pkg-config --cflags guile-3.0) -DGUILE -g -o ../../../wayland-scm-shm.so -shared -fPIC shm.c $(shell pkg-config --libs guile-3.0)
	sed -i 's/wayland-scm-shm/.\/wayland-scm-shm/g' wayland-scm/shm.scm

	cp bindings/ext/socket/guile-socket.scm wayland-scm/socket.scm
	cd bindings/ext/socket; gcc $(shell pkg-config --cflags guile-3.0) -DGUILE -g -o ../../../wayland-scm-socket.so -shared -fPIC socket.c $(shell pkg-config --libs guile-3.0)
	sed -i 's/wayland-scm-socket/.\/wayland-scm-socket/g' wayland-scm/socket.scm

	rm -rf bindings

protocols:
	mkdir -p ./wayland-scm/protocols
	for i in ./protocol/* ; do \
		guile $(WAYLAND_SCM_SCANNER) $$i > ./wayland-scm/protocols/$$(basename "$${i%.*}").scm ; \
	done

compile:
	guild compile tinyrwm.scm -L ./ -x ./wayland-scm/

run:
	river -c ./tinyrwm.scm

clean:
	if [ -f scanner.scm ]; then rm ./scanner.scm; fi
	if [ -d bindings ]; then rm -rf ./bindings; fi
	if [ -d wayland-scm ]; then rm -rf ./wayland-scm; fi
	if [ -f wayland-scm-socket.so ]; then rm ./wayland-scm-socket.so; fi
	if [ -f wayland-scm-shm.so ]; then rm ./wayland-scm-shm.so; fi


# SPDX-FileCopyrightText: © 2026 Tor-björn Claesson
# SPDX-License-Identifier: 0BSD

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

	cd bindings; mv guile.Makefile Makefile; sed -i 's/wlroot-0.19/wlroots-0.20/g'; make build

	cp -RT bindings/wayland-scm/ wayland-scm/ 
	rm -rf bindings

protocols:
	mkdir -p ./wayland-scm/protocols
	for i in ./protocol/* ; do \
		guile $(WAYLAND_SCM_SCANNER) $$i > ./wayland-scm/protocols/$$(basename "$${i%.*}").scm ; \
	done

compile:
	guild compile tinyrwm.scm -L ./

run:
	river -c ./tinyrwm.scm

clean:
	if [ -f scanner.scm ]; then rm ./scanner.scm; fi
	if [ -d bindings ]; then rm -rf ./bindings; fi
	if [ -d wayland-scm ]; then rm -rf ./wayland-scm; fi

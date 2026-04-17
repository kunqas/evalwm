# SPDX-FileCopyrightText: © 2026 Tor-björn Claesson
# SPDX-License-Identifier: 0BSD


ifndef WAYLAND_SCM_SCANNER
	WAYLAND_SCM_SCANNER := $(shell which wayland-scm-scanner 2>/dev/null)
endif

ifndef WAYLAND_SCM_SCANNER
	WAYLAND_SCM_SCANNER := ./development/scanner.scm
endif


protocols:
	mkdir -p ./wayland-scm/protocols
	for i in ./protocol/* ; do \
		guile $(WAYLAND_SCM_SCANNER) $$i > ./wayland-scm/protocols/$$(basename "$${i%.*}").scm ; \
	done

run:
	river -c ./tinyrwm.scm

clean:
	rm -rf ./wayland-scm

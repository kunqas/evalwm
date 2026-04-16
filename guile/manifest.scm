;;; This is modified from GNU Guix, and retains the GPL license,
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; <http://www.gnu.org/licenses/>

(use-modules (gnu packages bison)
             (gnu packages documentation)
             (gnu packages freedesktop)
             (gnu packages guile)
             (gnu packages guile-xyz)
             (gnu packages man)
             (gnu packages pkg-config)
             (gnu packages python)
             (gnu packages terminals)
             (gnu packages wm)
             (gnu packages xdisorg)
             (gnu packages xml)
             (gnu packages xorg)
             (gnu packages zig)
                                        ;             (gnu packages zig-xyz)
             (guix build-system meson)
             (guix build-system zig)
             (guix git-download)
             (guix licenses)
             (guix packages))

(define wlroots-X11
  (package
   (inherit (specification->package "wlroots@0.19"))
   (name "wlroots-X11")
   (arguments
    `(#:configure-flags '("-Dbackends=['drm', 'libinput', 'x11']")))
   (propagated-inputs (modify-inputs (package-propagated-inputs wlroots)
                          (prepend xcb-util-renderutil)))))

(define-public libxkbcommon-for-river-0.4
  (package
    (name "libxkbcommon")
    (version "1.13.1")
    (source (origin
              (method git-fetch)
              (uri (git-reference
                     (url "https://github.com/xkbcommon/libxkbcommon")
                     (commit (string-append "xkbcommon-" version))))
              (file-name (git-file-name name version))
              (sha256
               (base32
                "1440s6w7m7xpxw44d3x9wyn5wy4wxdx33idvklxkhp9irnq32jy1"))))
    (outputs '("out" "doc"))
    (build-system meson-build-system)
    (inputs
     (list libx11
           libxcb
           libxml2
           wayland
           wayland-protocols
           xkeyboard-config))
    (native-inputs
     (append
      (list bison
            doxygen
            pkg-config
            python
            ;; For tests.
            setxkbmap
            ;; wayland-scanner is required at build time.
            wayland
            ;; Xvfb for tests.
            xorg-server-for-tests
            ;; xkbcomp for tests.
            xkbcomp)
      (if (%current-target-system)
          (list pkg-config-for-build)
          '())))
    (arguments
     (list
      #:configure-flags
      #~(list (string-append "-Dxkb-config-root="
                             (search-input-directory
                              %build-inputs "share/X11/xkb"))
              (string-append "-Dx-locale-root="
                             (search-input-directory
                              %build-inputs "share/X11/locale"))
              "-Denable-docs=true")
      #:phases
      #~(modify-phases %standard-phases
          (add-after 'install 'move-doc
            (lambda _
              (let ((old (string-append #$output "/share/doc"))
                    (new (string-append #$output:doc "/share/doc")))
                (mkdir-p (dirname new))
                (rename-file old new))))
          (add-after 'install 'symlink-pc
            ;; in Requires.private of xkbregistry.pc
            ;; XXX: Symlink libxml-2.0.pc in order to avoid putting
            ;; libxml2 as a propagated input.
            (lambda _
              (let ((stem "/lib/pkgconfig/libxml-2.0.pc"))
                (symlink (string-append #$(this-package-input "libxml2") stem)
                         (string-append #$output stem))))))))
    (home-page "https://xkbcommon.org/")
    (synopsis "Library to handle keyboard descriptions")
    (description "Xkbcommon is a library to handle keyboard descriptions,
including loading them from disk, parsing them and handling their
state.  It is mainly meant for client toolkits, window systems, and other
system applications; currently that includes Wayland, kmscon, GTK+, Qt,
Clutter, and more.  Despite the name, it is not currently used by anything
X11 (yet).")
    (license (x11-style "file://COPYING"
                        "See 'COPYING' in the distribution."))
    (properties '((cpe-name . "xkbcommon")))))

(define-public zig-xkbcommon-for-river-0.4
  (let ((commit "2f3ecd857b")
        (revision "2"))
    (package
      (name "zig-xkbcommon")
      (version (git-version "0.4.0" revision commit))
      (source (origin
                (method git-fetch)
                (uri (git-reference
                       (url "https://codeberg.org/ifreund/zig-xkbcommon")
                       (commit commit)))
                (file-name (git-file-name name version))
                (sha256
                 (base32
                  "18cjrv4gzyihs6cvr1djkb74lj76yn84p65s71ihp11fywzjc2fd"))))
      (build-system zig-build-system)
      (arguments (list #:zig zig-0.15
                       #:skip-build? #t
                       ))
      (propagated-inputs (list libxkbcommon-for-river-0.4))
      (synopsis "Zig bindings for libxkbcommon")
      (description "This package provides Zig bindings for @code{libxkbcommon}.")
      (home-page "https://codeberg.org/ifreund/zig-xkbcommon")
      (license expat))))

(define-public zig-pixman-for-river-0.4
  (let ((commit "d7851166de")
        (revision "1"))
    (package
      (name "zig-pixman")
      (version (git-version "0.3.0" revision commit))
      (source (origin
                (method git-fetch)
                (uri (git-reference
                       (url "https://codeberg.org/ifreund/zig-pixman")
                       (commit commit)))
                (file-name (git-file-name name version))
                (sha256
                 (base32
                  "1mg0fmcnfl5il8nx9nplxm8hg54jkdg9ks7r40w4451rx9m3il7j"))))
      (build-system zig-build-system)
      (arguments (list #:zig zig-0.15
                       #:skip-build? #t))
      (propagated-inputs (list pixman))
      (synopsis "Zig bindings for Pixman")
      (description "This package provides Zig bindings for @code{pixman}.")
      (home-page "https://codeberg.org/ifreund/zig-pixman")
      (license expat))))

(define-public zig-wayland-for-river-0.4
  (let ((commit "0b7fc007d6")
        (revision "1"))
    (package
      (name "zig-wayland")
      (version (git-version "0.5.0" revision commit))
      (source (origin
                (method git-fetch)
                (uri (git-reference
                       (url "https://codeberg.org/ifreund/zig-wayland")
                       (commit commit)))
                (file-name (git-file-name name version))
                (sha256
                 (base32
                  "16lnhiminyrmpk02scnnr4zd499d3f0fyah5pn40125s5ns8w6ls"))))
      (build-system zig-build-system)
      (arguments
       (list #:zig zig-0.15
             #:zig-release-type "safe"
             #:zig-build-flags
             #~(list "-Denable-tests")
             #:zig-test-flags
             #~(list "-Denable-tests")
             #:phases
             #~(modify-phases %standard-phases
                 (add-after 'configure 'fix-cross-compilation
                   (lambda _
                     (substitute* "build.zig"
                       (("pkg-config") (getenv "PKG_CONFIG"))))))))
      (propagated-inputs (list wayland wayland-protocols))
      (native-inputs (list pkg-config wayland))
      (synopsis "Zig Wayland bindings and protocol scanner")
      (description
       "This package provides Zig bindings for @code{wayland} and a @code{Scanner}
interface.")
      (home-page "https://codeberg.org/ifreund/zig-wayland")
      (license expat))))


(define-public zig-wlroots-for-river-0.4
  (let let ((commit "a17a59f233")
            (revision "1"))
    (package
      (name "zig-wlroots")
      (version (git-version "0.19.4" revision commit))
      (source (origin
                (method git-fetch)
                (uri (git-reference
                       (url "https://codeberg.org/ifreund/zig-wlroots")
                       (commit commit)))
                (file-name (git-file-name name version))
                (sha256
                 (base32
                  "1ij289nfivxha8va9hgamg4i82hlgaycwfz59d465317qd4cwll3"))))
      (build-system zig-build-system)
      (arguments
       (list #:zig zig-0.15
             #:zig-release-type "fast"
             #:zig-build-flags
             #~(list "-Denable-tests")
             #:zig-test-flags
             #~(list "-Denable-tests")
             #:phases
             #~(modify-phases %standard-phases
                 (add-after 'unpack 'prepare-build.zig.zon
                   (lambda _
                     (substitute* "build.zig.zon"
                       (("\\.pixman") ".@\"zig-pixman\"")
                       (("\\.wayland") ".@\"zig-wayland\"")
                       (("\\.xkbcommon") ".@\"zig-xkbcommon\""))))
                 (add-before 'build 'revert-build.zig.zon
                   (lambda _
                     (substitute* "build.zig.zon"
                       (("\\.@\"zig-pixman\"") ".pixman")
                       (("\\.@\"zig-wayland\"") ".wayland")
                       (("\\.@\"zig-xkbcommon\"") ".xkbcommon")))))
             ))
      (propagated-inputs
       (list wlroots-X11
             zig-pixman-for-river-0.4
             zig-wayland-for-river-0.4
             zig-xkbcommon-for-river-0.4))
      (native-inputs (list pkg-config))
      (synopsis "Zig bindings for wlroots")
      (description "This package provides Zig bindings for @code{wlroots}.")
      (home-page "https://codeberg.org/ifreund/zig-wlroots")
      (license expat))))

(define-public river-0.4
  (let ((commit "fb9a580c10")
        (revision "1"))
    (package
      (name "river")
      (version (git-version "0.4.1" revision commit))
      (source
       (origin
         (method git-fetch)
         (uri (git-reference
                (url "https://codeberg.org/river/river")
                (commit commit)))
         (sha256
          (base32 "1dbxhff773pl4603gg1b39mf9lkhpil93mxsw0fdlgamiwjqnr8h"))
         (file-name (git-file-name name version))))
      (build-system zig-build-system)
      (arguments
       (list #:zig zig-0.15
             #:install-source? #f
             #:zig-release-type "safe"
             #:zig-build-flags
             #~(list "-Dxwayland")
             #:phases
             #~(modify-phases %standard-phases
                 (add-after 'unpack 'fix-path
                   (lambda _
                     (substitute* "build.zig"
                       (("/bin/sh") (which "sh")))))
                 (add-after 'unpack 'prepare-build.zig.zon
                   (lambda _
                     (substitute* "build.zig.zon"
                       (("\\.pixman") ".@\"zig-pixman\"")
                       (("\\.wayland") ".@\"zig-wayland\"")
                       (("\\.wlroots") ".@\"zig-wlroots\"")
                       (("\\.xkbcommon") ".@\"zig-xkbcommon\""))))
                 (add-before 'build 'revert-build.zig.zon
                   (lambda _
                     (substitute* "build.zig.zon"
                       (("\\.@\"zig-pixman\"") ".pixman")
                       (("\\.@\"zig-wayland\"") ".wayland")
                       (("\\.@\"zig-wlroots\"") ".wlroots")
                       (("\\.@\"zig-xkbcommon\"") ".xkbcommon"))))
                 (add-after 'install 'install-wayland-session
                   (lambda _
                     (let ((wayland-sessions
                            (string-append #$output "/share/wayland-sessions")))
                       (mkdir-p wayland-sessions)
                       (install-file "contrib/river.desktop"
                                     wayland-sessions)))))))
      (inputs
       (list libevdev
             zig-pixman-for-river-0.4
             wayland-protocols
             zig-wayland-for-river-0.4
             zig-wlroots-for-river-0.4
             zig-xkbcommon-for-river-0.4))
      (native-inputs
       (list pkg-config
             scdoc))
      (home-page "https://isaacfreund.com/software/river/")
      (synopsis "Dynamic tiling Wayland compositor")
      (description
       "River is a dynamic tiling Wayland compositor with flexible
runtime configuration.  It can run nested in an X11/Wayland session or also
directly from a tty using KMS/DRM.")
      (license gpl3))))


(packages->manifest (list foot
                          guile-3.0.11
                          guile-wayland-scm
                          guile-wayland-scm-shm
                          guile-wayland-scm-socket
                          river-0.4))

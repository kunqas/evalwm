;;; This is modified from GNU Guix, and retains the GPL license,
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; SPDX-FileCopyrightText: Guix authors
;;; <http://www.gnu.org/licenses/>


;;; There are pull requests to add these to guix
;;; guile-wayland-scm: https://codeberg.org/guix/guix/pulls/7598/
;;; river 0.4: https://codeberg.org/guix/guix/pulls/7292
;;; this file will be simplified when these are merged.

(use-modules (gnu packages autotools)
             (gnu packages bash)
             (gnu packages bison)
             (gnu packages documentation)
             (gnu packages freedesktop)
             (gnu packages guile)
             (gnu packages guile-xyz)
             (gnu packages man)
             (gnu packages pkg-config)
             (gnu packages python)
             (gnu packages terminals)
             (gnu packages texinfo)
             (gnu packages wm)
             (gnu packages xdisorg)
             (gnu packages xml)
             (gnu packages xorg)
             (gnu packages zig)
                                        ;             (gnu packages zig-xyz)
             (guix build-system gnu)
             (guix build-system meson)
             (guix build-system zig)
             (guix git-download)
             (guix licenses)
             (guix packages))

(define-public guile-wayland-scm
  (package
   (name "guile-wayland-scm")
   (version "0.0.6")
   (source (origin
            (method git-fetch)
            (uri (git-reference
                  (url "https://codeberg.org/shegeley/wayland-scm")
                  (commit (string-append "v" version))))
            (file-name (git-file-name name version))
            (sha256
             (base32
              "1p1y8fzjfk84vrlqfbj91knvw6qw0qr68jzqq20b6q6jki2cwzn5"))))
   (build-system gnu-build-system)
   (arguments
    (list
     #:modules `(((guix build guile-build-system)
                  #:select (target-guile-effective-version))
                 ,@%default-gnu-modules)
     #:imported-modules `((guix build guile-build-system)
                          ,@%default-gnu-imported-modules)
     #:make-flags
     #~(let* ((wayland-dir #$(this-package-input "wayland")))
         (list
          "GUILE_AUTO_COMPILE=0"
          (string-append "DESTDIR" "=" #$output)
          (string-append "WAYLAND_DIR" "=" wayland-dir)
          (string-append "WAYLAND_PROTOCOLS_PATH" "="
                         #$(this-package-input "wayland-protocols"))))
     #:phases
     #~(modify-phases %standard-phases
                      (delete 'configure)
                      (add-before 'build 'respect-guile
                                  (lambda* _
                                    (delete-file "Makefile")
                                    (rename-file "guile.Makefile" "Makefile")
                                    (setenv "GUILE_AUTO_COMPILE" "0")))
                      (delete 'install)
                      (replace 'check
                               (lambda* (#:key tests? #:allow-other-keys)
                                 (when tests? (invoke "make" "-f" "test.Makefile" "test"))))
                      (add-after 'build 'install
                                 (lambda* _
                                   (let* ((v (target-guile-effective-version))
                                          (share-dir (string-append #$output "/share/guile/site/"
                                                                    v "/wayland-scm")))
                                     (copy-recursively "wayland-scm" share-dir))))
                      (add-after 'install 'set-core-protocol-path-in-client
                                 (lambda* _
                                   (let* ((v (target-guile-effective-version))
                                          (dir (string-append #$output "/share/guile/site/"
                                                              v "/wayland-scm"))
                                          (core-protocol-file (string-append
                                                               dir "/protocols" "/wayland.scm"))
                                          (client-file (string-append dir "/client.scm")))
                                     (substitute* (list client-file)
                                                  (("WAYLAND_BASE_PROTOCOL_PATH")
                                                   core-protocol-file)))))
                      (add-after 'build 'install-info-documentation
                                 (lambda* (#:key inputs #:allow-other-keys)
                                   (let* ((share (string-append #$output "/share"))
                                          (info (string-append share "/info/")))
                                     (mkdir-p info)
                                     (invoke "makeinfo" "wayland-scm.texi" "-o" info))))
                      (add-after 'install-info-documentation 'install-scanner
                                 (lambda* _
                                   (let* ((v (target-guile-effective-version))
                                          (share-dir (string-append
                                                      #$output "/share/guile/site/"
                                                      v "/wayland-scm")))
                                     (copy-recursively "wayland-scm" share-dir)
                                     (substitute* "scanner.scm"
                                                  ((";;; Copyright")
                                                   (string-append  "#!" (which "guile") " -s\n!#\n" ";;; Copyright" )))
                                     (rename-file "scanner.scm" "wayland-scm-scanner")
                                     (install-file "wayland-scm-scanner"
                                                   (string-append #$output "/bin"))))))))
   (native-inputs (list guile-3.0-latest pkg-config texinfo autoconf automake
                        weston gnu-make bash))
   (inputs (list wayland wayland-protocols))
   (propagated-inputs (list guile-wayland-scm-socket guile-wayland-scm-shm
                            guile-ares-rs))
   (synopsis "Mostly R7RS-compliant Guile Scheme client bindings for Wayland")
   (description "This package provides mostly R7RS-compliant Guile Scheme
client bindings for Wayland.")
   (home-page "https://codeberg.org/shegeley/wayland-scm")
   (license wtfpl2)))


(define wlroots-X11
  (package
   (inherit (specification->package "wlroots@0.19"))
   (name "wlroots-X11")
   (arguments
    `(#:configure-flags '("-Dbackends=['drm', 'libinput', 'x11']")))
   (propagated-inputs (modify-inputs (package-propagated-inputs wlroots)
                                     (prepend xcb-util-renderutil)))))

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
     (propagated-inputs (list libxkbcommon))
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
                          wayland
                          pkg-config
                          ;; guile-wayland-scm
                          ;; guile-wayland-scm-shm
                          ;; guile-wayland-scm-socket

                          (specification->package "make")
                          river-0.4))

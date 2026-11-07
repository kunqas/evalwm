;; evalwm — (then I'll add)

;; Copyright © 2026 Tor-björn Claesson
;; Copyright © 2026 kunqa <kunqa@disroot.org>

;; This file is part of evalwm.

;; evalwm is free software: you can redistribute it and/or modify it
;; under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; evalwm is distributed in the hope that it will be useful, but WITHOUT
;; ANY WARRANTY; without even the implied warranty of MERCHANTABILITY
;; or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public
;; License for more details.

;; You should have received a copy of the GNU General Public License
;; along with evalwm.  If not, see <https://www.gnu.org/licenses/>.

(use-modules (gnu packages autotools)
             (gnu packages bash)
             (gnu packages bison)
             (gnu packages documentation)
             (gnu packages freedesktop)
             (gnu packages guile)
             (gnu packages guile-xyz)
             (gnu packages linux)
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
             (guix build-system gnu)
             (guix build-system meson)
             (guix build-system zig)
             (guix git-download)
             (guix licenses)
             (guix packages)
             (guix search-paths))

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
     #:tests? #f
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
   (inherit (specification->package "wlroots@0.20"))
   (name "wlroots-X11")
   (arguments
    `(#:configure-flags '("-Dbackends=['drm', 'libinput', 'x11']")))
   (propagated-inputs (modify-inputs (package-propagated-inputs wlroots)
                                     (prepend xcb-util-renderutil)))))

(define-public zig-xkbcommon-for-river-0.4
  (let ((commit "2f3ecd857bad2418cda36c56b794b5a5310391fb")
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
     (arguments (list #:zig zig-0.16
                      #:skip-build? #t))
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
     (arguments (list #:zig zig-0.16
                      #:skip-build? #t))
     (propagated-inputs (list pixman))
     (synopsis "Zig bindings for Pixman")
     (description "This package provides Zig bindings for @code{pixman}.")
     (home-page "https://codeberg.org/ifreund/zig-pixman")
     (license expat))))

(define-public zig-wayland-for-river-0.4
  (let ((commit "3c6da94905ac1b27fe7792709e1b05cc55052d5a")
        (revision "1"))
    (package
     (name "zig-wayland")
     (version (git-version "0.6.0" revision commit))
     (source (origin
              (method git-fetch)
              (uri (git-reference
                    (url "https://codeberg.org/ifreund/zig-wayland")
                    (commit commit)))
              (file-name (git-file-name name version))
              (sha256
               (base32
                "10chjkhahkjpl9wn308qdasa955rnipsmlrzp3wryl2rv16chvyy"))))
     (build-system zig-build-system)
     (arguments
      (list #:zig zig-0.16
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
  (let let ((commit "7a18c03dca6afa0d80bd9e3a0619e5e5ccd18e20")
            (revision "1"))
    (package
     (name "zig-wlroots")
     (version (git-version "0.20.1" revision commit))
     (source (origin
              (method git-fetch)
              (uri (git-reference
                    (url "https://codeberg.org/ifreund/zig-wlroots")
                    (commit commit)))
              (file-name (git-file-name name version))
              (sha256
               (base32
                "16cy0a65jddfhsvgvcmbj5ln7wx37nia6j6rr062k272dhkwgz3i"))))
     (build-system zig-build-system)
     (arguments
      (list #:zig zig-0.16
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

(define-public zig-arocc
  ;; This is on a commit that is required by zig-translate-c.
  ;; No releases as of yet.
  (let ((commit "5f5a050569a95ecc40a426f0c3666ae7ef987ede")
        (revision "0")
        (gcc-toolchain* (delay (module-ref (resolve-interface
                                          '(gnu packages commencement))
                                         'gcc-toolchain))))
    (package
      (name "zig-arocc")
      (version (git-version "0.0.1" revision commit))
      (source
       (origin
         (method git-fetch)
         (uri (git-reference
                (url "https://github.com/Vexu/arocc")
                (commit commit)))
         (file-name (git-file-name name version))
         (sha256
          (base32 "073ky6pbs9z9v0vnjs972pxvrhx5jja0g31hv6d4irdifm4p9ikz"))))
      (build-system zig-build-system)
      (arguments
       (list #:zig zig-0.16
             #:tests? #f ;; XXX: Figure out what's wrong.
             #:zig-build-flags
             #~(list (string-append "-Dgcc-install-prefix=" #$(force gcc-toolchain*)))
             #:phases
             #~(modify-phases %standard-phases
                 ;; (add-before 'check 'prepend-headers
                 ;;     (lambda* _
                 ;;       (setenv "C_INCLUDE_PATH"
                 ;;               (string-append (getenv "TMPDIR")
                 ;;                              "/source/out/include:"
                 ;;                              (getenv "C_INCLUDE_PATH")))))
                 (add-after 'install 'wrap-program
                   (lambda* (#:key inputs outputs #:allow-other-keys)
                     (let* ((out (assoc-ref outputs "out"))
                            (arocc (string-append out "/bin/arocc"))
                            (wrapped-file (string-append (dirname arocc) "/." (basename arocc) "-real"))
                            (sh (search-input-file inputs "/bin/sh")))
                       (rename-file arocc wrapped-file)
                       (call-with-output-file arocc
                         (lambda (port)
                           (format port
                                   "#!~a~%exec -a \"${0##*/}\" \"~a\" -I\"${C_INCLUDE_PATH/:/ -I}\" -L\"${LIBRARY_PATH/:/ -L}\" \"$@\"~%"
                                   sh
                                   (canonicalize-path wrapped-file))))
                       (chmod arocc #o755)))))))
      (search-paths
       (list $C_INCLUDE_PATH $LIBRARY_PATH))
      (native-search-paths search-paths)
      (inputs (list (force gcc-toolchain*)
                    bash-minimal))
      (home-page "https://github.com/Vexu/arocc")
      (synopsis "A C compiler written in Zig")
      (description "Aro is a C compiler written in Zig with a complete implementation of multiple C standards.")
      (license expat))))

(define-public zig-translate-c
  (package
    (name "zig-translate-c")
    (version "1.0.0")
    (source (origin
              (method git-fetch)
              (uri (git-reference
                     (url "https://codeberg.org/ziglang/translate-c")
                     (commit version)))
              (file-name (git-file-name name version))
              (sha256
               (base32
                "0hjzgskrxzqy1c3smg2iqbd7834g9s2nckzswnl4ll5qy6xpgmmm"))))
    (build-system zig-build-system)
    (arguments (list #:zig zig-0.16))
    (propagated-inputs (list zig-arocc))
    (home-page "https://codeberg.org/ziglang/translate-c")
    (synopsis "A Zig library for translating C code into Zig code")
    (description "translate-c is a Zig library maintained by Zig Software Foundation that allows to translate C code into Zig. It is intended to replace built-in implementations of this functionality.")
    (license expat)))


(define-public river-0.4
  (package
    (name "river")
    (version "0.4.5")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://codeberg.org/river/river")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "123bl6n2lcjl1z7ibgq681077xisf1hhcb892a0iyyvzpyb410mb"))))
    (build-system zig-build-system)
    (arguments
     (list #:zig zig-0.16
           #:install-source? #f
           #:zig-release-type "safe"
           #:zig-build-flags
           #~(list "-Dpie" "-Dxwayland"
                   "--search-prefix" #$(or (this-package-input "libinput")
                                           (this-package-input "libinput-minimal"))
                   "--search-prefix" #$(this-package-input "eudev"))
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
                     (("\\.translate_c") ".@\"zig-translate-c\"")
                     (("\\.wayland") ".@\"zig-wayland\"")
                     (("\\.wlroots") ".@\"zig-wlroots\"")
                     (("\\.xkbcommon") ".@\"zig-xkbcommon\""))))
               (add-before 'build 'revert-build.zig.zon
                 (lambda _
                   (substitute* "build.zig.zon"
                     (("\\.@\"zig-pixman\"") ".pixman")
                     (("\\.@\"zig-translate-c\"") ".translate_c")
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
           eudev
           zig-translate-c
           zig-wayland-for-river-0.4
           zig-wlroots-for-river-0.4
           zig-xkbcommon-for-river-0.4
           libinput-minimal))
    (native-inputs
     (list pkg-config
           scdoc))
    (home-page "https://isaacfreund.com/software/river/")
    (synopsis "Dynamic tiling Wayland compositor")
    (description
     "River is a dynamic tiling Wayland compositor with flexible
runtime configuration.  It can run nested in an X11/Wayland session or also
directly from a tty using KMS/DRM.")
    (license gpl3)))


(packages->manifest (list foot
                          guile-3.0.11
                          wayland
                          pkg-config
                          guile-wayland-scm
                          guile-wayland-scm-shm
                          guile-wayland-scm-socket

                          (specification->package "make")
                          river-0.4))

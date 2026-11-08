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
             (gnu packages base)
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
             (gnu packages zig-xyz)
             (guix build-system gnu)
             (guix git-download)
             (guix licenses)
             (guix packages)
             (guix search-paths))

(define-public guile-wayland-scm
  (package
   (name "guile-wayland-scm")
   (version "0.0.10")
   (source (origin
            (method git-fetch)
            (uri (git-reference
                  (url "https://codeberg.org/shegeley/wayland-scm")
                  (commit (string-append "v" version))))
            (file-name (git-file-name name version))
            (sha256
             (base32
              "1jxqv4r1yccpjhjw64h31ddv31x0v3f3w59k7452bw1jr501s67d"))))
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

(packages->manifest (list foot
                          guile-3.0.11
                          wayland
                          pkg-config
                          guile-wayland-scm
                          guile-wayland-scm-shm
                          guile-wayland-scm-socket
                          gnu-make
                          river))


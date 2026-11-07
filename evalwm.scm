#!/usr/bin/env guile 
--r7rs -s -L .
!#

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

(add-to-load-path (dirname (current-filename)))

(use-modules (ice-9 match)
             (ice-9 q)
             (oop goops)
             (srfi srfi-1)
             (srfi srfi-2)
             (srfi srfi-26)
             (srfi srfi-197)
             (wayland-scm client)
             (wayland-scm protocols river-window-management-v1)
             (wayland-scm protocols river-xkb-bindings-v1)
             (wayland-scm protocols wayland)
             (wayland-scm utils))

;;; Global variables
(define *display* #f)
(define *registry* #f)
(define *river-window-manager* #f)
(define *river-xkb-bindings* #f)

(define *window-list* '())
(define *objects* (make-hash-table))
(define *manage-queue* (make-q))
(define *seat-operations* (make-hash-table))

(define LEFT-MOUSE-BUTTON #x110)
(define RIGHT-MOUSE-BUTTON #x111)

(define KSPACE #x20)
(define KESC #xff1b)
(define KQ #x71)
(define KN #x6e)
(define MOD4 #x40)
;(define MOD4 4) ;;Use ctrl instead of super for testing on gnome shell

;;; Helper function
(define (bit-set? bit value)
  (not (zero? (logand bit value))))

;;; Body will be evaluated at manage
(define (at-manage body)
  (enq! *manage-queue* body))

;;; Key and pointer-bindings
(define *key-bindings*
  `((,KESC ,MOD4
           (lambda (seat)
             (at-manage '(river-window-manager-v1-exit-session
                          *river-window-manager*))))
    (,KSPACE ,MOD4
             (lambda (seat)
               (spawn "foot" '("foot"))))
    (,KQ ,MOD4
         (lambda (seat)
           (at-manage `(and-let* ((window (focused ,seat)))
                         (river-window-v1-close (proxy window))))))
    (,KN ,MOD4
         (lambda (seat)
           (at-manage
            `(unless (null? *window-list*)
               (set! *window-list*
                     (append (cdr *window-list*)
                             (list (car *window-list*))))
               (focus ,seat (car *window-list*))))))))

(define *pointer-bindings*
  `((,LEFT-MOUSE-BUTTON ,MOD4
                        (lambda (seat)
                          (at-manage `(and-let* ((window (hovered ,seat)))
                                      (pointer-move ,seat window)))))
    (,RIGHT-MOUSE-BUTTON ,MOD4
                         (lambda (seat)
                           (at-manage `(and-let* ((window (hovered ,seat)))
                                       (pointer-resize
                                        ,seat
                                        window
                                        (+ RIVER-WINDOW-V1-EDGES-BOTTOM
                                           RIVER-WINDOW-V1-EDGES-RIGHT))))))))

;;; Type declarations
(define-class <seat-operation> ()
  (window #:init-keyword #:window
          #:getter window)
  (start-x #:init-keyword #:start-x
           #:getter start-x)
  (start-y #:init-keyword #:start-y
           #:getter start-y)
  (dx #:init-value 0
      #:getter dx
      #:setter set-dx!)
  (dy #:init-value 0
      #:getter dy
      #:setter set-dy!))

(define-class <move> (<seat-operation>))

(define-class <resize> (<seat-operation>)
  (start-w #:init-keyword #:start-w
           #:getter start-w)
  (start-h #:init-keyword #:start-h
           #:getter start-h)
  (edgets #:init-keyword #:edges
          #:getter edges))

(define-class <river-object> ()
  (proxy #:init-keyword #:proxy
         #:getter proxy))

(define-method (destroy (object <river-object>))
  (hashq-remove! *objects* (proxy object))
  #f)

(define-method (manage proxy (object <river-object>))
  #f)

(define-method (render proxy (object <river-object>))
  #f)

(define-class <output> (<river-object>))

(define-method (destroy (output <output>))
  (river-output-v1-destroy (proxy output))
  (next-method))

(define-class <seat> (<river-object>)
  (released? #:init-value #f
             #:getter released?
             #:setter set-released!)
  (hovered #:init-value #f
           #:getter hovered
           #:setter set-hovered!)
  (focused #:init-value #f
           #:getter focused
           #:setter set-focused!)
  (xkb-bindings #:init-value '()
                #:getter xkb-bindings)
  (pointer-bindings #:init-value '()
                    #:getter pointer-bindings))

(define-method (destroy (seat <seat>))
  (for-each river-xkb-binding-v1-destroy
            (xkb-bindings seat))
  (for-each river-pointer-binding-v1-destroy
            (pointer-bindings seat))
  (river-seat-v1-destroy (proxy seat))
  (next-method))

(define-method (manage seat-proxy (seat <seat>))
  (when (null? *window-list*)
    (set-focused! seat #f))
  
  (and-let* ((operation (hashq-ref *seat-operations* seat-proxy))
             (window (window operation))
             (end-operation (lambda ()
                              (river-seat-v1-op-end seat-proxy)
                              (hashq-set! *seat-operations* seat-proxy #f))))
    (cond
     ;; Abort if window does not exist.
     ((not (member window *window-list*))
      (end-operation))

     ;; Done if released.
     ((released? seat)
      (when (is-a? operation <resize>)
        (river-window-v1-inform-resize-end (proxy window)))
      (end-operation))

     ;; Propose size if resize operation
     ((is-a? operation <resize>)
      (let* ((edges (edges operation))
             (w (max 1
                     (cond
                      ((bit-set? RIVER-WINDOW-V1-EDGES-LEFT edges)
                       (- (start-w operation)
                          (dx operation)))
                      ((bit-set? RIVER-WINDOW-V1-EDGES-RIGHT edges)
                       (+ (start-w operation)
                          (dx operation)))
                      (else (start-w operation)))))
             (h (max 1
                     (cond
                      ((bit-set? RIVER-WINDOW-V1-EDGES-TOP
                                 edges)
                       (- (start-h operation)
                          (dy operation)))
                      ((bit-set? RIVER-WINDOW-V1-EDGES-BOTTOM
                                 edges)
                       (+ (start-h operation)
                          (dy operation)))
                      (else (start-h operation))))))
        (river-window-v1-propose-dimensions (proxy window)
                                            w h)))))
  (set-released! seat #f))

(define-method (render seat-proxy (seat <seat>))
  (and-let* ((operation (hashq-ref *seat-operations* seat-proxy))
             (window (window operation)))
    (when (and operation window)
      (cond
       ((is-a? operation <move>)
        (set-position window
                      (+ (start-x operation)
                         (dx operation))
                      (+ (start-y operation)
                         (dy operation))))
       ((is-a? operation <resize>)
        (set-position window
                      (if (bit-set? RIVER-WINDOW-V1-EDGES-LEFT
                                    (edges operation))
                          (+ (start-x operation)
                             (- (start-w operation)
                                (width window)))
                          (start-x operation))
                      (if (bit-set? RIVER-WINDOW-V1-EDGES-TOP
                                    (edges operation))
                          (+ (start-y operation)
                             (- (start-h operation)
                                (height window)))
                          (start-y operation))))))))

(define-method (add-xkb-binding! (seat <seat>) keysym mods action)
  (let ((binding (river-xkb-bindings-v1-get-xkb-binding
                  *river-xkb-bindings*
                  (proxy seat)
                  keysym
                  mods)))
    (wl-set-callback! binding
                      RIVER-XKB-BINDING-V1::PRESSED
                      (lambda (data proxy)
                        (at-manage `(,action ,seat))))
    (river-xkb-binding-v1-enable binding)
    (slot-set! seat 'xkb-bindings (cons binding
                                        (slot-ref seat 'xkb-bindings)))))

(define-method (add-pointer-binding! (seat <seat>) button mods action)
  (let ((binding (river-seat-v1-get-pointer-binding (proxy seat)
                                                    button
                                                    mods)))
    (wl-set-callback! binding
                      RIVER-POINTER-BINDING-V1::PRESSED
                      (lambda (data proxy)
                        (at-manage `(,action ,seat))))
    (river-pointer-binding-v1-enable binding)
    (slot-set! seat 'pointer-bindings (cons binding
                                            (slot-ref seat 'pointer-bindings)))))

(define-class <window> (<river-object>)
  (node #:init-keyword #:node
        #:getter node)
  (x #:init-value 0
     #:getter x)
  (y #:init-value 0
     #:getter y)
  (width #:init-value 0
         #:getter width
         #:setter set-width!)
  (height #:init-value 0
          #:getter height
          #:setter set-height!))

(define-method (destroy (window <window>))
  (river-window-v1-destroy (proxy window))
  (river-node-v1-destroy (node window))
  (set! *window-list* (delq! window *window-list*))
  (all-seats-reset-focus)
  (next-method))

(define-method (set-position (window <window>) x y)
  (river-node-v1-set-position (node window) x y)
  (slot-set! window 'x x)
  (slot-set! window 'y y))

(define-method (focus (seat <seat>) window)
  (let ((focus-window (lambda (window)
                        (set-focused! seat window)
                        (set! *window-list*
                              (cons window
                                    (delq window *window-list*)))
                        (river-seat-v1-focus-window (proxy seat)
                                                    (proxy window))
                        (river-node-v1-place-top (node window)))))
    (cond
     ;; Was there an explicit window given?
     (window (focus-window window))
     ;; Are there open windows, if so focus the first one
     ((not (null? *window-list*))
      (focus-window (car *window-list*)))
     ;; We have no windows, but focus - let's clear that
     ((focused seat)
      (river-seat-v1-clear-focus (proxy seat))
      (set-focused! seat #f)))))

(define* (all-seats-reset-focus #:optional window)
  (chain (hash-map->list (lambda (key value) value) *objects*)
         (filter (cut is-a? <> <seat>) _)
         (map (cut focus <> window) _)))

(define-method (pointer-move (seat <seat>) (window <window>))
  (unless (hashq-ref *seat-operations*
                     (proxy seat))
    (focus seat window)
    (river-seat-v1-op-start-pointer (proxy seat))
    (let ((new-operation (make <move>
                           #:window window
                           #:start-x (x window)
                           #:start-y (y window))))
      (hashq-set! *seat-operations*
                  (proxy seat)
                  new-operation))))

(define-method (pointer-resize (seat <seat>) (window <window>) edges)
  (unless (hashq-ref *seat-operations*
                     (proxy seat))
    (focus seat window)
    (river-window-v1-inform-resize-start (proxy window))
    (river-seat-v1-op-start-pointer (proxy seat))
    (hashq-set! *seat-operations*
                (proxy seat)
                (make <resize>
                  #:window window
                  #:edges edges
                  #:start-x (x window)
                  #:start-y (y window)
                  #:start-w (width window)
                  #:start-h (height window)))))

;;; Initialisation
(set! *display*  (wl-display-connect))

(setenv "WAYLAND_DEBUG" #f)

(set! *registry* (wl-display-get-registry *display*))

(wl-set-callback! *display*
                  WL-DISPLAY::ERROR
                  (lambda (data obj object-id code message)
                    (warnln "error: ~a ~a ~s" object-id code message)))

;; Bind globals
(wl-set-callback! *registry*
                  WL-REGISTRY::GLOBAL
                  (lambda (data obj name interface version)
                    (cond
                     ((string=? interface "river_window_manager_v1")
                      (set! *river-window-manager*
                            (wl-registry-bind obj
                                              name
                                              river-window-manager-v1-interface
                                              version)))
                     ((string=? interface "river_xkb_bindings_v1")
                      (set! *river-xkb-bindings*
                            (wl-registry-bind obj
                                              name
                                              river-xkb-bindings-v1-interface
                                              version))))))
(wl-display-roundtrip)

;; Setup callbacks
(wl-set-callback! *river-window-manager*
                  RIVER-WINDOW-MANAGER-V1::UNAVAILABLE
                  (lambda (data proxy)
                    (warnln "another window manager is already running.")
                    (exit)))

(wl-set-callback! *river-window-manager*
                  RIVER-WINDOW-MANAGER-V1::MANAGE-START
                  (lambda (data proxy)
                    (let process-events ()
                      (unless (q-empty? *manage-queue*)
                        (eval (q-pop! *manage-queue*) (interaction-environment))
                        (process-events)))
                    
                    (hash-for-each (lambda (key value)
                                     (manage key value)) *objects*)
                    
                    (river-window-manager-v1-manage-finish
                     *river-window-manager*)))

(wl-set-callback! *river-window-manager*
                  RIVER-WINDOW-MANAGER-V1::RENDER-START
                  (lambda (data proxy)
                    (hash-for-each (lambda (key value)
                                     (render key value))
                                   *objects*)
                    (river-window-manager-v1-render-finish
                     *river-window-manager*)))

(wl-set-callback! *river-window-manager*
                  RIVER-WINDOW-MANAGER-V1::WINDOW
                  (lambda (data proxy id)
                    (let ((new-window (make <window>
                                        #:proxy id
                                        #:node (river-window-v1-get-node id))))
                      ;; Set up callbacks for the new window
                      (wl-set-callback! id
                                        RIVER-WINDOW-V1::CLOSED
                                        (lambda (data proxy)
                                          (at-manage `(destroy ,new-window))))
                      (wl-set-callback! id
                                        RIVER-WINDOW-V1::DIMENSIONS
                                        (lambda (data proxy w h)
                                          (set-width! new-window w)
                                          (set-height! new-window h)))
                      (wl-set-callback! id
                                        RIVER-WINDOW-V1::POINTER-MOVE-REQUESTED
                                        (lambda (data proxy seat)
                                          (at-manage `(pointer-move
                                                     (hashq-ref *objects*
                                                                ,seat)
                                                     ,new-window))))
                      (wl-set-callback! id
                                        RIVER-WINDOW-V1::POINTER-RESIZE-REQUESTED
                                        (lambda (data proxy seat edges)
                                          (at-manage `(pointer-resize
                                                     (hashq-ref *objects*
                                                                ,seat)
                                                     ,new-window
                                                     ,edges))))
                      ;; Set dimensions for the new window at next manage
                      (at-manage
                       `(begin
                          (set-position ,new-window 0 0)
                          (river-window-v1-propose-dimensions ,id
                                                              0 0)))
                      (all-seats-reset-focus new-window)
                      ;; Store the new window object
                      (hashq-set! *objects* id new-window))))

(wl-set-callback! *river-window-manager*
                  RIVER-WINDOW-MANAGER-V1::OUTPUT
                  (lambda (data proxy id)
                    (let ((new-output (make <output> #:proxy id)))
                      (wl-set-callback! id
                                        RIVER-OUTPUT-V1::REMOVED
                                        (lambda (data proxy)
                                          (at-manage `(destroy ,new-output))))
                      (hashq-set! *objects* id new-output))))

(wl-set-callback! *river-window-manager*
                  RIVER-WINDOW-MANAGER-V1::SEAT
                  (lambda (data proxy id)
                    (let ((new-seat (make <seat> #:proxy id)))
                      ;; Set up callbacks for the new seat
                      (wl-set-callback! id
                                        RIVER-SEAT-V1::REMOVED
                                        (lambda (data proxy)
                                          `(at-manage (destroy ,new-seat))))
                      (wl-set-callback! id
                                        RIVER-SEAT-V1::POINTER-ENTER
                                        (lambda (data proxy window)
                                          (let ((window
                                                 (hashq-ref
                                                  *objects*
                                                  window)))
                                            (focus new-seat window)
                                            (set-hovered! new-seat
                                                          window))))
                      (wl-set-callback! id
                                        RIVER-SEAT-V1::POINTER-LEAVE
                                        (lambda (data proxy)
                                          (set-hovered! new-seat #f)))
                      (wl-set-callback! id
                                        RIVER-SEAT-V1::WINDOW-INTERACTION
                                        (lambda (data proxy window)
                                          (at-manage `(focus ,new-seat
                                                           (hashq-ref *objects*
                                                                      ,window)))))
                      (wl-set-callback! id
                                        RIVER-SEAT-V1::OP-DELTA
                                        (lambda (data proxy dx dy)
                                          (set-dx!
                                           (hashq-ref *seat-operations* id)
                                           dx)
                                          (set-dy!
                                           (hashq-ref *seat-operations* id)
                                           dy)))
                      (wl-set-callback! id
                                        RIVER-SEAT-V1::OP-RELEASE
                                        (lambda (data proxy)
                                          (set-released! new-seat #t)))
                      ;; Add mouse and key bindings at next manage
                      (at-manage
                       `(begin 
                          (for-each (match-lambda
                                      ((keysym modifiers action)
                                       (add-xkb-binding! ,new-seat
                                                         keysym
                                                         modifiers
                                                         action)))
                                    *key-bindings*)
                          (for-each (match-lambda
                                      ((button modifiers action)
                                       (add-pointer-binding! ,new-seat
                                                             button
                                                             modifiers
                                                             action)))
                                    *pointer-bindings*)))
                      ;; Store the new seat object.
                      (hashq-set! *objects* id new-seat)
                      (hashq-set! *seat-operations* id #f))))

;;; Main-loop
(let event-loop ()
  (wl-display-dispatch)
  (event-loop))

#!/usr/bin/env guile 
--r7rs -s
!#

;;; SPDX-FileCopyrightText: © 2026 Tor-björn Claesson
;;; SPDX-License-Identifier: 0BSD

(add-to-load-path (dirname (current-filename)))

(use-modules (ice-9 match)
             (ice-9 q)
             (oop goops)
             (srfi srfi-1)
             (srfi srfi-2)
             (srfi srfi-9)
             (srfi srfi-26)
             (wayland-scm client)
             (wayland-scm protocols river-window-management-v1)
             (wayland-scm protocols river-xkb-bindings-v1)
             (wayland-scm protocols wayland)
             (wayland-scm utils))

;;; This is a kludge to get the proxy object
;;; when we are only given the proxy number
;;; by wayland-scm
(define (id->proxy id)
  ((@(srfi srfi-69) hash-table-ref)
   (@@(wayland-scm client) proxies)
   id))

(define (bit-set? bit value)
  (not (zero? (logand bit value))))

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

(define OPERATION-TYPE-MOVE 0)
(define OPERATION-TYPE-RESIZE 1)

(define OPERATION-EDGE-NONE 0)
(define OPERATION-EDGE-TOP 1)
(define OPERATION-EDGE-BOTTOM 2)
(define OPERATION-EDGE-LEFT 4)
(define OPERATION-EDGE-RIGHT 8)

(define KSPACE #x20)
(define KESC #xff1b)
(define KQ #x71)
(define KN #x6e)
(define MOD4 #x40)

(define *key-bindings*
  `((,KESC ,MOD4
           (lambda (seat)
             (enq! *manage-queue*
                   '(river-window-manager-v1-exit-session
                     *river-window-manager*))))
    (,KSPACE ,MOD4
             (lambda (seat)
               (enq! *manage-queue*
                     '(spawn "foot" '("foot")))))
    (,KQ ,MOD4
         (lambda (seat)
           (enq! *manage-queue*
                 `(and-let* ((window (focused ,seat)))
                    (river-window-v1-close (proxy window))))))
    (,KN ,MOD4
         (lambda (seat)
           (enq! *manage-queue*
                 `(unless (null? *window-list*)
                    (set! *window-list*
                          (append (cdr *window-list*)
                                  (list (car *window-list*))))
                    (focus ,seat (car *window-list*))))))))

(define *pointer-bindings*
  `((,LEFT-MOUSE-BUTTON ,MOD4
                        (lambda (seat)
                          (enq! *manage-queue*
                                `(and-let* ((window (hovered ,seat)))
                                   (pointer-move ,seat window)))))
    (,RIGHT-MOUSE-BUTTON ,MOD4
                         (lambda (seat)
                           (enq! *manage-queue*
                                 `(and-let* ((window (hovered ,seat)))
                                    (pointer-resize
                                     ,seat
                                     window
                                     (+ OPERATION-EDGE-BOTTOM
                                        OPERATION-EDGE-RIGHT))))))))

;;; Type declarations
(define-record-type <seat-operation>
  (make-seat-operation type
                       window
                       edges
                       start-x
                       start-y
                       start-w
                       start-h
                       dx
                       dy)
  seat-operation?
  (type seat-operation-type set-seat-operation-type!)
  (window seat-operation-window set-seat-operation-window!)
  (edges seat-operation-edges set-seat-operation-edges!)
  (start-x seat-operation-start-x set-seat-operation-start-x!)
  (start-y seat-operation-start-y set-seat-operation-start-y!)
  (start-w seat-operation-start-w set-seat-operation-start-w!)
  (start-h seat-operation-start-h set-seat-operation-start-h!)
  (dx seat-operation-dx set-seat-operation-dx!)
  (dy seat-operation-dy set-seat-operation-dy!))

(define-record-type <move>
  (make-move seat)
  move?
  (seat move-seat set-move-seat!))

(define-record-type <resize>
  (make-resize seat edges)
  resize?
  (seat resize-seat set-resize-seat!)
  (edges resize-edges set-resize-edges!))

(define-class <river-object> ()
  (proxy #:init-keyword #:proxy
         #:getter proxy))

(define-method (destroy (object <river-object>))
  (hashq-remove! *objects* (proxy object)))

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
  (for-each (lambda (xkb-binding)
              (river-xkb-binding-v1-destroy
               xkb-binding))
            (xkb-bindings seat))
  (for-each (lambda (pointer-binding)
              (river-pointer-binding-v1-destroy
               pointer-binding))
            (pointer-bindings seat))
  (river-seat-v1-destroy (proxy seat))
  (next-method))

(define-method (manage seat-proxy (seat <seat>))
  (let ((focused-window (focused seat)))
    (when (null? *window-list*)
      (set-focused! seat #f)))
  
  (and-let* ((operation (hashq-ref *seat-operations* seat-proxy))
             (window (seat-operation-window operation))
             (end-operation (lambda _
                              (river-seat-v1-op-end seat-proxy)
                              (hashq-set! *seat-operations* seat-proxy #f))))
    (cond
     ;; Abort if window does not exist.
     ((not (member window *window-list*))
      (end-operation))

     ;; Done if released.
     ((released? seat)
      (when (eqv? (seat-operation-type operation)
                  OPERATION-TYPE-RESIZE)
        (river-window-v1-inform-resize-end (proxy window)))
      (end-operation))

     ;; Propose size if resize operation
     ((eqv? (seat-operation-type operation)
            OPERATION-TYPE-RESIZE)
      (let* ((edges (seat-operation-edges operation))
             (w (max 1
                     (cond
                      ((bit-set? OPERATION-EDGE-LEFT edges)
                       (- (seat-operation-start-w operation)
                          (seat-operation-dx operation)))
                      ((bit-set? OPERATION-EDGE-RIGHT edges)
                       (+ (seat-operation-start-w operation)
                          (seat-operation-dx operation)))
                      (else (seat-operation-start-w operation)))))
             (h (max 1
                     (cond
                      ((bit-set? OPERATION-EDGE-TOP
                                 edges)
                       (- (seat-operation-start-h operation)
                          (seat-operation-dy operation)))
                      ((bit-set? OPERATION-EDGE-BOTTOM
                                 edges)
                       (+ (seat-operation-start-h operation)
                          (seat-operation-dy operation)))
                      (else (seat-operation-start-h operation))))))
        (river-window-v1-propose-dimensions (proxy window)
                                            w h)))))
  (set-released! seat #f))

(define-method (render seat-proxy (seat <seat>))
  (and-let* ((operation (hashq-ref *seat-operations* seat-proxy))
             (window (seat-operation-window operation)))
    (when (and operation window)
      (cond
       ((equal? (seat-operation-type operation) OPERATION-TYPE-MOVE)
        (set-position window
                      (+ (seat-operation-start-x operation)
                         (seat-operation-dx operation))
                      (+ (seat-operation-start-y operation)
                         (seat-operation-dy operation))))
       ((equal? (seat-operation-type operation) OPERATION-TYPE-RESIZE)
        (set-position window
                      (if (bit-set? OPERATION-EDGE-LEFT
                                    (seat-operation-edges operation))
                          (+ (seat-operation-start-x operation)
                             (- (seat-operation-start-w operation)
                                (width window)))
                          (seat-operation-start-x operation))
                      (if (bit-set? OPERATION-EDGE-TOP
                                    (seat-operation-edges operation))
                          (+ (seat-operation-start-y operation)
                             (- (seat-operation-start-h operation)
                                (height window)))
                          (seat-operation-start-y operation))))))))

(define-method (add-xkb-binding! (seat <seat>) keysym mods action)
  (let ((binding (river-xkb-bindings-v1-get-xkb-binding
                  *river-xkb-bindings*
                  (proxy seat)
                  keysym
                  mods)))
    (wl-set-callback! binding
                      RIVER-XKB-BINDING-V1::PRESSED
                      (lambda (data proxy)
                        (enq! *manage-queue* `(,action ,seat))))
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
                        (enq! *manage-queue* `(,action ,seat))))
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

(define-method (pointer-move (seat <seat>) (window <window>))
  (unless (hashq-ref *seat-operations*
                     (proxy seat))
    (focus seat window)
    (river-seat-v1-op-start-pointer (proxy seat))
    (let ((new-operation (make-seat-operation OPERATION-TYPE-MOVE
                                              window
                                              '()
                                              (x window) (y window)
                                              (width window) (height window)
                                              0 0)))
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
                (make-seat-operation OPERATION-TYPE-RESIZE
                                     window
                                     edges
                                     (x window) (y window)
                                     (width window) (height window)
                                     0 0))))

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
                      (wl-set-callback! id
                                        RIVER-WINDOW-V1::CLOSED
                                        (lambda (data proxy)
                                          (enq! *manage-queue* `(destroy
                                                                 ,new-window))))
                      (wl-set-callback! id
                                        RIVER-WINDOW-V1::DIMENSIONS
                                        (lambda (data proxy w h)
                                          (set-width! new-window w)
                                          (set-height! new-window h)))
                      (wl-set-callback! id
                                        RIVER-WINDOW-V1::POINTER-MOVE-REQUESTED
                                        (lambda (data proxy seat)
                                          (enq! *manage-queue*
                                                `(pointer-move
                                                  ,(hashq-ref *objects*
                                                              (id->proxy seat))
                                                  ,new-window))))
                      (wl-set-callback! id
                                        RIVER-WINDOW-V1::POINTER-RESIZE-REQUESTED
                                        (lambda (data proxy seat edges)
                                          (enq! *manage-queue*
                                                `(pointer-resize
                                                  ,(hashq-ref *objects*
                                                              (id->proxy seat))
                                                  ,new-window
                                                  ,edges))))
                      (enq! *manage-queue*
                            (begin
                              (set-position new-window 0 0)
                              (river-window-v1-propose-dimensions id
                                                                  0 0)))
                      (set! *window-list* (cons new-window
                                                *window-list*))
                      (hashq-set! *objects* id new-window))))

(wl-set-callback! *river-window-manager*
                  RIVER-WINDOW-MANAGER-V1::OUTPUT
                  (lambda (data proxy id)
                    (let ((new-output (make <output> #:proxy id)))
                      (wl-set-callback! id
                                        RIVER-OUTPUT-V1::REMOVED
                                        (lambda (data proxy)
                                          (enq! *manage-queue*
                                                `(destroy ,new-output))))
                      (hashq-set! *objects* id new-output))))

(wl-set-callback! *river-window-manager*
                  RIVER-WINDOW-MANAGER-V1::SEAT
                  (lambda (data proxy id)
                    (let ((new-seat (make <seat> #:proxy id)))
                      (wl-set-callback! id
                                        RIVER-SEAT-V1::REMOVED
                                        (lambda (data proxy)
                                          (enq! *manage-queue*
                                                `(destroy ,new-seat))))
                      (wl-set-callback! id
                                        RIVER-SEAT-V1::POINTER-ENTER
                                        (lambda (data proxy window-proxy-id)
                                          (let ((window
                                                 (hashq-ref
                                                  *objects*
                                                  (id->proxy window-proxy-id))))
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
                                          (enq! *manage-queue*
                                                `(focus ,new-seat
                                                        ,(hashq-ref *objects*
                                                                    (id->proxy
                                                                     window))))))
                      (wl-set-callback! id
                                        RIVER-SEAT-V1::OP-DELTA
                                        (lambda (data proxy dx dy)
                                          (set-seat-operation-dx!
                                           (hashq-ref *seat-operations* id)
                                           dx)
                                          (set-seat-operation-dy!
                                           (hashq-ref *seat-operations* id)
                                           dy)))
                      (wl-set-callback! id
                                        RIVER-SEAT-V1::OP-RELEASE
                                        (lambda (data proxy)
                                          (set-released! new-seat #t)))
                      (enq! *manage-queue*
                            (begin
                              (for-each (match-lambda
                                          ((keysym modifiers action)
                                           (add-xkb-binding! new-seat
                                                             keysym
                                                             modifiers
                                                             action)))
                                        *key-bindings*)
                              (for-each (match-lambda
                                          ((button modifiers action)
                                           (add-pointer-binding! new-seat
                                                                 button
                                                                 modifiers
                                                                 action)))
                                        *pointer-bindings*)))
                      (hashq-set! *objects* id new-seat)
                      (hashq-set! *seat-operations* id #f))))

;;; Main-loop
(let event-loop ()
  (wl-display-dispatch)
  (event-loop))

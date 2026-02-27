(import wayland)
(import xkbcommon)

(def interfaces
  (wayland/scan
    :custom-protocols ["protocol/river-window-management-v1.xml"
                       "protocol/river-xkb-bindings-v1.xml"]))

(def globals @{})
(def required-globals
  @{"river_window_manager_v1" 2
    "river_xkb_bindings_v1" 1})

(def config @{:xkb-bindings @[]
              :pointer-bindings @[]})

(def wm @{:outputs @[]
          :seats @[]
          # Windows are kept in rendering order.
          # The last window in the array is rendered on top.
          :windows @[]})

(defn output/manage-start [output]
  (if (output :removed)
    (:destroy (output :obj))
    output))

(defn output/create [obj]
  (def output @{:obj obj})
  (defn output/handle-event [event]
    (match event
      [:removed] (put output :removed true)))
  (:set-user-data obj output)
  (:set-handler obj output/handle-event)
  output)

(defn window/set-position [window x y]
  (:set-position (window :node) x y)
  (put window :x x)
  (put window :y y))

(defn window/create [obj]
  (def window @{:obj obj
                :node (:get-node obj)
                :new true})
  (defn window/handle-event [event]
    (match event
      [:closed] (put window :closed true)
      [:dimensions w h] (do (put window :w w) (put window :h h))
      [:pointer-move-requested seat] (put window :pointer-move-requested
                                          {:seat (:get-user-data seat)})
      [:pointer-resize-requested seat edges] (put window :pointer-resize-requested
                                                  {:seat (:get-user-data seat)
                                                   :edges edges})))
  (:set-handler obj window/handle-event)
  (:set-user-data obj window)
  window)

(defn pointer-binding/create [seat button mods action]
  # From /usr/include/linux/input-event-codes.h
  (def button-code {:left 0x110
                    :right 0x111})
  (def binding @{:obj (:get-pointer-binding (seat :obj) (button-code button) mods)})
  (defn handle-event [event]
    (match event
      [:pressed] (put seat :pending-action action)))
  (:set-handler (binding :obj) handle-event)
  (:enable (binding :obj))
  (array/push (seat :pointer-bindings) binding))

(defn xkb-binding/create [seat keysym mods action]
  (def binding @{:obj (:get-xkb-binding (globals "river_xkb_bindings_v1")
                                        (seat :obj) (xkbcommon/keysym keysym) mods)})
  (defn handle-event [event]
    (match event
      [:pressed] (put seat :pending-action action)))
  (:set-handler (binding :obj) handle-event)
  (:enable (binding :obj))
  (array/push (seat :xkb-bindings) binding))

(defn seat/focus [seat window]
  (defn focus-window [window]
    (unless (= (seat :focused) window)
      (:focus-window (seat :obj) (window :obj))
      (put seat :focused window)
      (array/remove (wm :windows) (index-of window (wm :windows)))
      (array/push (wm :windows) window)
      (:place-top (window :node))))
  (defn clear-focus []
    (when (seat :focused)
      (:clear-focus (seat :obj))
      (put seat :focused nil)))
  (cond
    # If there is an explict target window, focus it.
    window (focus-window window)
    # If there is no explict target, focus the window on top if any.
    (def window (last (wm :windows))) (focus-window window)
    # Otherwise clear focus
    (clear-focus)))

(defn seat/pointer-move [seat window]
  (unless (seat :op)
    (seat/focus seat window)
    (:op-start-pointer (seat :obj))
    (put seat :op @{:type :move
                    :window window
                    :start-x (window :x) :start-y (window :y)
                    :dx 0 :dy 0})))

(defn seat/pointer-resize [seat window edges]
  (unless (seat :op)
    (seat/focus seat window)
    (:inform-resize-start (window :obj))
    (:op-start-pointer (seat :obj))
    (put seat :op @{:type :resize
                    :window window
                    :edges edges
                    :start-x (window :x) :start-y (window :y)
                    :start-w (window :w) :start-h (window :h)
                    :dx 0 :dy 0})))

(defn window/manage-start [window]
  (if (window :closed)
    (do
      (:destroy (window :obj))
      (:destroy (window :node)))
    window))

(defn window/manage [window]
  (when (window :new)
    (window/set-position window 0 0)
    (:propose-dimensions (window :obj) 0 0))
  (when-let [move (window :pointer-move-requested)]
    (seat/pointer-move (move :seat) window))
  (when-let [resize (window :pointer-resize-requested)]
    (seat/pointer-resize (resize :seat) window (resize :edges))))

(defn window/manage-finish [window]
  (put window :new nil)
  (put window :pointer-move-requested nil)
  (put window :pointer-resize-requested nil))

(defn seat/manage-start [seat]
  (if (seat :removed)
    (do
      (each binding (seat :xkb-bindings)
        (:destroy (binding :obj)))
      (each binding (seat :pointer-bindings)
        (:destroy (binding :obj)))
      (:destroy (seat :obj)))
    seat))

(defn seat/manage [seat]
  (when (seat :new)
    (each binding (config :xkb-bindings)
      (xkb-binding/create seat ;binding))
    (each binding (config :pointer-bindings)
      (pointer-binding/create seat ;binding)))
  (when-let [window (seat :focused)]
    (when (window :closed)
      (put seat :focused nil)))
  (when-let [op (seat :op)]
    (when ((op :window) :closed)
      (put seat :op nil)))

  (seat/focus seat nil)
  (each window (wm :windows)
    (when (window :new)
      (seat/focus seat window)))
  (when-let [window (seat :window-interaction)]
    (seat/focus seat window))

  (when-let [action (seat :pending-action)]
    (action seat))

  (when-let [op (seat :op)]
    (cond
      (seat :op-release)
      (do
        (when (= :resize (op :type))
          (:inform-resize-end ((op :window) :obj)))
        (:op-end (seat :obj))
        (put seat :op nil))

      (= :resize (op :type))
      (let [w (max 1 (cond
                       ((op :edges) :left) (- (op :start-w) (op :dx))
                       ((op :edges) :right) (+ (op :start-w) (op :dx))
                       (op :start-w)))
            h (max 1 (cond
                       ((op :edges) :top) (- (op :start-h) (op :dy))
                       ((op :edges) :bottom) (+ (op :start-h) (op :dy))
                       (op :start-h)))]
        (:propose-dimensions ((op :window) :obj) w h)))))

(defn seat/manage-finish [seat]
  (put seat :new nil)
  (put seat :window-interaction nil)
  (put seat :pending-action nil)
  (put seat :op-release nil))

(defn seat/render [seat]
  (when-let [op (seat :op)
             window (op :window)]
    (case (op :type)
      :move (window/set-position
              window
              (+ (op :start-x) (op :dx))
              (+ (op :start-y) (op :dy)))
      :resize (window/set-position
                window
                (if ((op :edges) :left)
                  (+ (op :start-x) (- (op :start-w) (window :w)))
                  (op :start-x))
                (if ((op :edges) :top)
                  (+ (op :start-y) (- (op :start-h) (window :h)))
                  (op :start-y))))))


(defn seat/create [obj]
  (def seat @{:obj obj
              :new true
              :xkb-bindings @[]
              :pointer-bindings @[]})
  (defn seat/handle-event [event]
    (match event
      [:removed] (put seat :removed true)
      [:pointer-enter window] (put seat :pointer-target (:get-user-data window))
      [:pointer-leave] (put seat :pointer-target nil)
      [:window-interaction window] (put seat :window-interaction (:get-user-data window))
      [:op-delta dx dy] (do (put (seat :op) :dx dx) (put (seat :op) :dy dy))
      [:op-release] (put seat :op-release true)))
  (:set-handler obj seat/handle-event)
  (:set-user-data obj seat)
  seat)

(defn wm/manage []
  (update wm :outputs |(keep output/manage-start $))
  (update wm :windows |(keep window/manage-start $))
  (update wm :seats |(keep seat/manage-start $))

  (map window/manage (wm :windows))
  (map seat/manage (wm :seats))

  (map window/manage-finish (wm :windows))
  (map seat/manage-finish (wm :seats))

  (:manage-finish (globals "river_window_manager_v1")))

(defn wm/render []
  (map seat/render (wm :seats))
  (:render-finish (globals "river_window_manager_v1")))

(defn wm/handle-event [event]
  (match event
    [:unavailable] (do
                     (print "another window manager is already running")
                     (os/exit 1))
    [:finished] (os/exit 0)
    [:manage-start] (wm/manage)
    [:render-start] (wm/render)
    [:output obj] (array/push (wm :outputs) (output/create obj))
    [:seat obj] (array/push (wm :seats) (seat/create obj))
    [:window obj] (array/push (wm :windows) (window/create obj))))

(defn action/spawn [command]
  (fn [seat]
    (ev/spawn
      (os/proc-wait (os/spawn command :p)))))

(defn action/close []
  (fn [seat]
    (when-let [window (seat :focused)]
      (:close (window :obj)))))

(defn action/focus [dir]
  (fn [seat]
    (when-let [window (seat :focused)
               windows (wm :windows)
               i (assert (index-of window windows))]
      (seat/focus seat (case dir
                         :next (get windows (+ i 1) (first windows))
                         :prev (get windows (- i 1) (last windows))
                         (error "invalid dir"))))))

(defn action/pointer-move []
  (fn [seat]
    (when-let [window (seat :pointer-target)]
      (seat/pointer-move seat window))))

(defn action/pointer-resize []
  (fn [seat]
    (when-let [window (seat :pointer-target)]
      (seat/pointer-resize seat window {:bottom true :right true}))))

(array/push
  (config :xkb-bindings)
  [:space {:mod4 true} (action/spawn ["foot"])]
  [:q {:mod4 true} (action/close)]
  [:Left {:mod4 true} (action/focus :prev)]
  [:Right {:mod4 true} (action/focus :next)])

(array/push
  (config :pointer-bindings)
  [:left {:mod4 :true} (action/pointer-move)]
  [:right {:mod4 :true} (action/pointer-resize)])

(defn main [& args]
  (def display (wayland/connect interfaces))

  # Avoid passing WAYLAND_DEBUG on to our children.
  # It only matters if it's set when the display is created.
  (os/setenv "WAYLAND_DEBUG" nil)

  (def registry (:get-registry display))
  (:set-handler
    registry
    (defn registry/handle-event [event]
      (match event
        [:global name interface version]
        (when-let [required-version (get required-globals interface)]
          (when (< version required-version)
            (errorf "wayland compositor supported %s version too old (need %d, got %d)"
                    interface required-version version))
          (put globals interface (:bind registry name interface required-version))))))

  (:roundtrip display)
  (eachk i required-globals
    (unless (get globals i)
      (errorf "wayland compositor does not support %s" i)))

  (:set-handler (globals "river_window_manager_v1") wm/handle-event)

  (forever (:dispatch display)))

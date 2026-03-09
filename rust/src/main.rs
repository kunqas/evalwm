use std::collections::{HashMap, HashSet, VecDeque};
use std::fmt::Debug;

use wayland_backend::client::ObjectId;
use wayland_client::{Connection, Dispatch, Proxy, QueueHandle, WEnum, protocol::wl_registry};

use crate::river_window_management::river_node_v1::RiverNodeV1;
use crate::river_window_management::{
    river_output_v1::RiverOutputV1,
    river_pointer_binding_v1::RiverPointerBindingV1,
    river_seat_v1::{Modifiers, RiverSeatV1},
    river_window_manager_v1::RiverWindowManagerV1,
    river_window_v1::{Edges, RiverWindowV1},
};
use crate::river_xkb_bindings::{
    river_xkb_binding_v1::RiverXkbBindingV1, river_xkb_bindings_v1::RiverXkbBindingsV1,
};

pub mod river_window_management {
    use wayland_client;
    use wayland_client::protocol::*;

    pub mod __interfaces {
        use wayland_client::protocol::__interfaces::*;
        wayland_scanner::generate_interfaces!("protocol/river-window-management-v1.xml");
    }
    use self::__interfaces::*;

    wayland_scanner::generate_client_code!("protocol/river-window-management-v1.xml");
}

pub mod river_xkb_bindings {
    use crate::river_window_management::*;
    use wayland_client;

    pub mod __interfaces {
        use crate::river_window_management::__interfaces::*;
        wayland_scanner::generate_interfaces!("protocol/river-xkb-bindings-v1.xml");
    }
    use self::__interfaces::*;

    wayland_scanner::generate_client_code!("protocol/river-xkb-bindings-v1.xml");
}

macro_rules! find_or_log {
    ($map:expr, $id:expr, $type:literal) => {
        match $map.get_mut(&$id) {
            Some(v) => v,
            None => {
                eprintln!("[{}] {} with id {} not found", module_path!(), $type, $id);
                return;
            }
        }
    };
}

#[derive(Debug, Clone, Copy)]
enum Action {
    None,
    SpawnFoot,
    Close,
    FocusNext,
    Move,
    Resize,
}

#[derive(Debug, Clone)]
enum SeatOp {
    None,
    Move { window_proxy: RiverWindowV1 },
    Resize { window_proxy: RiverWindowV1 },
}

#[derive(Debug, Default)]
struct AppData {
    river_wm: Option<RiverWindowManagerV1>,
    river_xkb: Option<RiverXkbBindingsV1>,
    wm: WindowManager,
}

#[derive(Debug, Default)]
struct WindowManager {
    windows: VecDeque<Window>,
    outputs: HashMap<ObjectId, Output>,
    seats: HashMap<ObjectId, Seat>,
    xkb_bindings: HashMap<ObjectId, XkbBinding>,
    pointer_bindings: HashMap<ObjectId, PointerBinding>,
}

#[derive(Debug)]
struct Window {
    proxy: RiverWindowV1,
    node: RiverNodeV1,
    new: bool,
    closed: bool,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    pointer_move_requested: Option<RiverSeatV1>,
    pointer_resize_requested: Option<RiverSeatV1>,
    pointer_resize_requested_edges: Edges,
}

#[derive(Debug)]
struct Output {
    proxy: RiverOutputV1,
    removed: bool,
}

#[derive(Debug)]
struct Seat {
    proxy: RiverSeatV1,
    new: bool,
    removed: bool,
    focused: Option<RiverWindowV1>,
    hovered: Option<RiverWindowV1>,
    interacted: Option<RiverWindowV1>,
    pending_action: Action,
    op: SeatOp,
    op_start_x: i32,
    op_start_y: i32,
    op_dx: i32,
    op_dy: i32,
    op_release: bool,
    op_start_width: i32,
    op_start_height: i32,
    op_edges: Edges,
}

#[derive(Debug)]
struct XkbBinding {
    proxy: RiverXkbBindingV1,
    seat_proxy: RiverSeatV1,
    action: Action,
}

#[derive(Debug)]
struct PointerBinding {
    proxy: RiverPointerBindingV1,
    seat_proxy: RiverSeatV1,
    action: Action,
}

impl WindowManager {
    fn handle_unavailable(&mut self) {
        eprintln!("Error: Another WM is already running");
        std::process::exit(1);
    }

    fn handle_finished(&mut self) {
        std::process::exit(0);
    }

    fn handle_manage_start(
        &mut self,
        proxy: &RiverWindowManagerV1,
        river_xkb: &RiverXkbBindingsV1,
        qh: &QueueHandle<AppData>,
    ) {
        self.remove_outputs();
        self.remove_windows();
        self.remove_seats();
        self.init_new_windows();
        self.init_new_seats(river_xkb, qh);
        self.manage_windows();
        self.manage_seats();
        proxy.manage_finish();
    }

    fn handle_render_start(&mut self, proxy: &RiverWindowManagerV1) {
        for seat in &mut self.seats.values_mut() {
            match &seat.op {
                SeatOp::None => {}
                SeatOp::Move { window_proxy } => {
                    if let Some(window) = self
                        .windows
                        .iter_mut()
                        .find(|window| &window.proxy == window_proxy)
                    {
                        let x = seat.op_start_x + seat.op_dx;
                        let y = seat.op_start_y + seat.op_dy;
                        window.set_position(x, y);
                    }
                }
                SeatOp::Resize { window_proxy } => {
                    if let Some(window) = self
                        .windows
                        .iter_mut()
                        .find(|window| &window.proxy == window_proxy)
                    {
                        let mut x = seat.op_start_x;
                        let mut y = seat.op_start_y;
                        if seat.op_edges.contains(Edges::Left) {
                            x += seat.op_start_width - window.width;
                        }
                        if seat.op_edges.contains(Edges::Top) {
                            y += seat.op_start_height - window.height;
                        }
                        window.set_position(x, y);
                    }
                }
            }
        }

        proxy.render_finish();
    }

    fn handle_window(&mut self, proxy: RiverWindowV1, qh: &QueueHandle<AppData>) {
        self.windows.push_back(Window::new(proxy, qh));
    }

    fn handle_output(&mut self, proxy: RiverOutputV1) {
        self.outputs.insert(proxy.id(), Output::new(proxy));
    }

    fn handle_seat(&mut self, proxy: RiverSeatV1) {
        self.seats.insert(proxy.id(), Seat::new(proxy));
    }

    fn create_xkb_binding(
        &mut self,
        seat_proxy: RiverSeatV1,
        river_xkb: &RiverXkbBindingsV1,
        qh: &QueueHandle<AppData>,
        mods: Modifiers,
        keysym: u32,
        action: Action,
    ) {
        let proxy = river_xkb.get_xkb_binding(&seat_proxy, keysym, mods, qh, ());
        proxy.enable();
        let binding = XkbBinding {
            proxy,
            seat_proxy,
            action,
        };
        self.xkb_bindings.insert(binding.proxy.id(), binding);
    }

    fn create_pointer_binding(
        &mut self,
        seat_proxy: RiverSeatV1,
        qh: &QueueHandle<AppData>,
        mods: Modifiers,
        button: u32,
        action: Action,
    ) {
        let proxy = seat_proxy.get_pointer_binding(button, mods, qh, ());
        proxy.enable();
        let binding = PointerBinding {
            proxy,
            seat_proxy,
            action,
        };
        self.pointer_bindings.insert(binding.proxy.id(), binding);
    }

    fn remove_outputs(&mut self) {
        self.outputs.retain(|_, output| {
            if output.removed {
                output.proxy.destroy();
                return false;
            }
            true
        });
    }

    fn remove_windows(&mut self) {
        let old_windows = std::mem::take(&mut self.windows);
        self.windows = old_windows
            .into_iter()
            .filter(|window| {
                if window.closed {
                    for seat in self.seats.values_mut() {
                        if seat.focused.as_ref() == Some(&window.proxy) {
                            seat.focused = None;
                        }
                        if let SeatOp::Move { .. } | SeatOp::Resize { .. } = seat.op {
                            seat.proxy.op_end();
                            seat.op = SeatOp::None;
                        }
                    }
                    return false;
                }
                true
            })
            .collect();
    }

    fn remove_seats(&mut self) {
        let removed_ids: HashSet<_> = self
            .seats
            .iter()
            .filter(|(_, seat)| seat.removed)
            .map(|(id, _)| id.clone())
            .collect();
        self.xkb_bindings.retain(|_, binding| {
            if removed_ids.contains(&binding.seat_proxy.id()) {
                binding.proxy.destroy();
                return false;
            }
            true
        });
        self.pointer_bindings.retain(|_, binding| {
            if removed_ids.contains(&binding.seat_proxy.id()) {
                binding.proxy.destroy();
                return false;
            }
            true
        });
        self.seats.retain(|id, seat| {
            if removed_ids.contains(id) {
                seat.proxy.destroy();
                return false;
            }
            true
        });
    }

    fn init_new_windows(&mut self) {
        for window in self.windows.iter_mut().filter(|w| w.new) {
            window.set_position(window.x, window.y);
            window.proxy.propose_dimensions(window.width, window.height);
            window.new = false;
        }
    }

    fn init_new_seats(&mut self, river_xkb: &RiverXkbBindingsV1, qh: &QueueHandle<AppData>) {
        const SPACE: u32 = 0x20;
        const N: u32 = 0x6e;
        const Q: u32 = 0x71;
        const BTN_LEFT: u32 = 0x110;
        const BTN_RIGHT: u32 = 0x111;
        let mods = Modifiers::Mod4;

        let new_ids: Vec<_> = self
            .seats
            .iter()
            .filter(|(_, seat)| seat.new)
            .map(|(id, _)| id.clone())
            .collect();
        for id in new_ids {
            let proxy = self.seats.get(&id).unwrap().proxy.clone();
            self.create_xkb_binding(proxy.clone(), river_xkb, qh, mods, SPACE, Action::SpawnFoot);
            self.create_xkb_binding(proxy.clone(), river_xkb, qh, mods, Q, Action::Close);
            self.create_xkb_binding(proxy.clone(), river_xkb, qh, mods, N, Action::FocusNext);
            self.create_pointer_binding(proxy.clone(), qh, mods, BTN_LEFT, Action::Move);
            self.create_pointer_binding(proxy, qh, mods, BTN_RIGHT, Action::Resize);
            self.seats.get_mut(&id).unwrap().new = false;
        }
    }

    fn manage_windows(&mut self) {
        for window in self.windows.iter_mut() {
            if let Some(seat_proxy) = window.pointer_move_requested.take() {
                let seat = find_or_log!(self.seats, seat_proxy.id(), "seat");
                seat.interacted = Some(window.proxy.clone());
                seat.pointer_move(window);
            }
            if let Some(seat_proxy) = window.pointer_resize_requested.take() {
                let seat = find_or_log!(self.seats, seat_proxy.id(), "seat");
                seat.interacted = Some(window.proxy.clone());
                seat.pointer_resize(window, window.pointer_resize_requested_edges);
            }
        }
    }

    fn manage_seats(&mut self) {
        for seat in self.seats.values_mut() {
            if self.windows.is_empty() {
                seat.proxy.clear_focus();
            } else {
                match seat.interacted.take() {
                    Some(window_proxy) => {
                        let window = self
                            .windows
                            .iter()
                            .find(|window| window.proxy == window_proxy)
                            .unwrap();
                        seat.focus(window);
                    }
                    None => seat.focus(self.windows.iter().last().unwrap()),
                }
            }
            seat.do_action(&mut self.windows);
            seat.do_op();
        }
    }
}

impl Window {
    fn new(proxy: RiverWindowV1, qh: &QueueHandle<AppData>) -> Self {
        let node = proxy.get_node(qh, ());
        Window {
            proxy,
            node,
            new: true,
            closed: false,
            x: 0,
            y: 0,
            width: 0,
            height: 0,
            pointer_move_requested: None,
            pointer_resize_requested: None,
            pointer_resize_requested_edges: Edges::None,
        }
    }

    fn handle_closed(&mut self) {
        self.closed = true;
    }

    fn handle_dimensions(&mut self, width: i32, height: i32) {
        self.width = width;
        self.height = height;
    }

    fn handle_pointer_move_requested(&mut self, seat_proxy: RiverSeatV1) {
        self.pointer_move_requested = Some(seat_proxy);
    }

    fn handle_pointer_resize_requested(&mut self, seat_proxy: RiverSeatV1, edges: WEnum<Edges>) {
        self.pointer_resize_requested = Some(seat_proxy);
        self.pointer_resize_requested_edges = edges.into_result().unwrap();
    }

    fn set_position(&mut self, x: i32, y: i32) {
        self.node.set_position(x, y);
        self.x = x;
        self.y = y;
    }
}

impl Output {
    fn new(proxy: RiverOutputV1) -> Self {
        Self {
            proxy,
            removed: false,
        }
    }

    fn handle_removed(&mut self) {
        self.removed = true;
    }
}

impl Seat {
    fn new(proxy: RiverSeatV1) -> Self {
        Self {
            proxy,
            new: true,
            removed: false,
            focused: None,
            hovered: None,
            interacted: None,
            pending_action: Action::None,
            op: SeatOp::None,
            op_start_x: 0,
            op_start_y: 0,
            op_dx: 0,
            op_dy: 0,
            op_release: false,
            op_start_width: 0,
            op_start_height: 0,
            op_edges: Edges::None,
        }
    }

    fn handle_removed(&mut self) {
        self.removed = true;
    }

    fn handle_pointer_enter(&mut self, window: RiverWindowV1) {
        self.hovered = Some(window);
    }

    fn handle_pointer_leave(&mut self) {
        self.hovered = None;
    }

    fn handle_window_interaction(&mut self, window: RiverWindowV1) {
        self.interacted = Some(window);
    }

    fn handle_op_delta(&mut self, dx: i32, dy: i32) {
        self.op_dx = dx;
        self.op_dy = dy;
    }

    fn handle_op_release(&mut self) {
        self.op_release = true;
    }

    fn do_action(&mut self, windows: &mut VecDeque<Window>) {
        match self.pending_action {
            Action::None => {}
            Action::SpawnFoot => match std::process::Command::new("foot").spawn() {
                Ok(_) => {}
                Err(e) => eprintln!("Failed to spawn foot: {e}"),
            },
            Action::Close => {
                if let Some(window_proxy) = self.focused.as_ref() {
                    window_proxy.close();
                }
            }
            Action::FocusNext => {
                if let Some(current) = windows.pop_back() {
                    self.focus(&current);
                    windows.push_front(current);
                }
            }
            Action::Move => {
                if let (Some(window_proxy), SeatOp::None) = (self.hovered.as_ref(), &self.op) {
                    let window = windows
                        .iter()
                        .find(|window| &window.proxy == window_proxy)
                        .unwrap();
                    self.pointer_move(window);
                }
            }
            Action::Resize => {
                if let (Some(window_proxy), SeatOp::None) = (self.hovered.as_ref(), &self.op) {
                    let window = windows
                        .iter()
                        .find(|window| &window.proxy == window_proxy)
                        .unwrap();
                    self.pointer_resize(window, Edges::Bottom.union(Edges::Right));
                }
            }
        }
        self.pending_action = Action::None;
    }

    fn do_op(&mut self) {
        let op = self.op.clone();
        match op {
            SeatOp::None => {}
            SeatOp::Move { window_proxy: _ } => {
                if self.op_release {
                    self.proxy.op_end();
                    self.op = SeatOp::None;
                }
            }
            SeatOp::Resize { window_proxy } => {
                if self.op_release {
                    window_proxy.inform_resize_end();
                    self.proxy.op_end();
                    self.op = SeatOp::None;
                }
                let mut width = self.op_start_width;
                let mut height = self.op_start_height;
                if self.op_edges.contains(Edges::Left) {
                    width -= self.op_dx;
                }
                if self.op_edges.contains(Edges::Right) {
                    width += self.op_dx;
                }
                if self.op_edges.contains(Edges::Top) {
                    height -= self.op_dy;
                }
                if self.op_edges.contains(Edges::Bottom) {
                    height += self.op_dy;
                }

                window_proxy.propose_dimensions(width, height);
            }
        }
        self.op_release = false;
    }

    fn focus(&mut self, window: &Window) {
        self.proxy.focus_window(&window.proxy);
        window.node.place_top();
        self.focused = Some(window.proxy.clone());
    }

    fn pointer_move(&mut self, window: &Window) {
        self.proxy.op_start_pointer();
        self.op = SeatOp::Move {
            window_proxy: window.proxy.clone(),
        };
        self.op_start_x = window.x;
        self.op_start_y = window.y;
        self.op_dx = 0;
        self.op_dy = 0;
    }

    fn pointer_resize(&mut self, window: &Window, edges: Edges) {
        self.proxy.op_start_pointer();
        self.op = SeatOp::Resize {
            window_proxy: window.proxy.clone(),
        };
        self.op_edges = edges;
        self.op_start_x = window.x;
        self.op_start_y = window.y;
        self.op_start_width = window.width;
        self.op_start_height = window.height;
        self.op_dx = 0;
        self.op_dy = 0;
    }
}

impl Dispatch<wl_registry::WlRegistry, ()> for AppData {
    fn event(
        state: &mut Self,
        registry: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _data: &(),
        _conn: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        if let wl_registry::Event::Global {
            name,
            interface,
            version,
        } = event
        {
            const RIVER_WINDOW_MANAGER_V1_VERSION: u32 = 2;
            const RIVER_XKB_BINDINGS_V1_VERSION: u32 = 1;
            match interface.as_str() {
                "river_window_manager_v1" => {
                    if version < RIVER_WINDOW_MANAGER_V1_VERSION {
                        eprintln!(
                            "Server river_window_manager_v1 v{version}, but we need at least v{RIVER_WINDOW_MANAGER_V1_VERSION}",
                        );
                        std::process::exit(1);
                    }
                    let wm = registry.bind::<RiverWindowManagerV1, _, _>(
                        name,
                        RIVER_WINDOW_MANAGER_V1_VERSION,
                        qh,
                        (),
                    );
                    state.river_wm = Some(wm);
                }
                "river_xkb_bindings_v1" => {
                    if version < RIVER_XKB_BINDINGS_V1_VERSION {
                        eprintln!(
                            "Server supports river_xkb_bindings_v1 v{version}, but we need at least v{RIVER_XKB_BINDINGS_V1_VERSION}"
                        );
                        std::process::exit(1);
                    }
                    let xkb = registry.bind::<RiverXkbBindingsV1, _, _>(
                        name,
                        RIVER_XKB_BINDINGS_V1_VERSION,
                        qh,
                        (),
                    );
                    state.river_xkb = Some(xkb);
                }
                _ => {}
            }
        }
    }
}

impl Dispatch<RiverWindowManagerV1, ()> for AppData {
    fn event(
        state: &mut Self,
        proxy: &RiverWindowManagerV1,
        event: <RiverWindowManagerV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        use river_window_management::river_window_manager_v1::Event;
        match event {
            Event::Unavailable => state.wm.handle_unavailable(),
            Event::Finished => state.wm.handle_finished(),
            Event::ManageStart => {
                let river_xkb = state
                    .river_xkb
                    .as_ref()
                    .expect("river_xkb_bindings_v1 missing");
                state.wm.handle_manage_start(proxy, river_xkb, qh)
            }
            Event::RenderStart => state.wm.handle_render_start(proxy),
            Event::SessionLocked => {}
            Event::SessionUnlocked => {}
            Event::Window { id } => state.wm.handle_window(id, qh),
            Event::Output { id } => state.wm.handle_output(id),
            Event::Seat { id } => state.wm.handle_seat(id),
        }
    }

    wayland_client::event_created_child!(AppData, RiverWindowManagerV1, [
        river_window_management::river_window_manager_v1::EVT_WINDOW_OPCODE => (RiverWindowV1, ()),
        river_window_management::river_window_manager_v1::EVT_OUTPUT_OPCODE => (RiverOutputV1, ()),
        river_window_management::river_window_manager_v1::EVT_SEAT_OPCODE => (RiverSeatV1, ())
    ]);
}

impl Dispatch<RiverWindowV1, ()> for AppData {
    fn event(
        state: &mut Self,
        proxy: &RiverWindowV1,
        event: <RiverWindowV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        use river_window_management::river_window_v1::Event;
        let window = match state.wm.windows.iter_mut().find(|o| &o.proxy == proxy) {
            Some(window) => window,
            None => return,
        };
        match event {
            Event::Closed => window.handle_closed(),
            Event::DimensionsHint {
                min_width: _,
                min_height: _,
                max_width: _,
                max_height: _,
            } => {}
            Event::Dimensions { width, height } => window.handle_dimensions(width, height),
            Event::AppId { app_id: _ } => {}
            Event::Title { title: _ } => {}
            Event::Parent { parent: _ } => {}
            Event::DecorationHint { hint: _ } => {}
            Event::PointerMoveRequested { seat } => window.handle_pointer_move_requested(seat),
            Event::PointerResizeRequested { seat, edges } => {
                window.handle_pointer_resize_requested(seat, edges)
            }
            Event::ShowWindowMenuRequested { x: _, y: _ } => {}
            Event::MaximizeRequested => {}
            Event::UnmaximizeRequested => {}
            Event::FullscreenRequested { output: _ } => {}
            Event::ExitFullscreenRequested => {}
            Event::MinimizeRequested => {}
            Event::UnreliablePid { unreliable_pid: _ } => {}
        }
    }
}

impl Dispatch<RiverOutputV1, ()> for AppData {
    fn event(
        state: &mut Self,
        proxy: &RiverOutputV1,
        event: <RiverOutputV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        use river_window_management::river_output_v1::Event;
        let output = find_or_log!(state.wm.outputs, proxy.id(), "output");
        match event {
            Event::Removed => output.handle_removed(),
            Event::WlOutput { name: _ } => {}
            Event::Position { x: _, y: _ } => {}
            Event::Dimensions {
                width: _,
                height: _,
            } => {}
        }
    }
}

impl Dispatch<RiverSeatV1, ()> for AppData {
    fn event(
        state: &mut Self,
        proxy: &RiverSeatV1,
        event: <RiverSeatV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        use river_window_management::river_seat_v1::Event;
        let seat = find_or_log!(state.wm.seats, proxy.id(), "seat");
        match event {
            Event::Removed => seat.handle_removed(),
            Event::WlSeat { name: _ } => {}
            Event::PointerEnter { window } => seat.handle_pointer_enter(window),
            Event::PointerLeave => seat.handle_pointer_leave(),
            Event::WindowInteraction { window } => seat.handle_window_interaction(window),
            Event::ShellSurfaceInteraction {
                shell_surface: _shell_surface,
            } => {}
            Event::OpDelta { dx, dy } => seat.handle_op_delta(dx, dy),
            Event::OpRelease => seat.handle_op_release(),
            Event::PointerPosition { x: _, y: _ } => {}
        }
    }
}

impl Dispatch<RiverXkbBindingV1, ()> for AppData {
    fn event(
        state: &mut Self,
        proxy: &RiverXkbBindingV1,
        event: <RiverXkbBindingV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        use river_xkb_bindings::river_xkb_binding_v1::Event;
        let binding = find_or_log!(state.wm.xkb_bindings, proxy.id(), "xkb_binding");
        let seat = find_or_log!(state.wm.seats, binding.seat_proxy.id(), "seat");
        match event {
            Event::Pressed => {
                seat.pending_action = binding.action;
            }
            Event::Released => {}
            Event::StopRepeat => {}
        }
    }
}

impl Dispatch<RiverPointerBindingV1, ()> for AppData {
    fn event(
        state: &mut Self,
        proxy: &RiverPointerBindingV1,
        event: <RiverPointerBindingV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        use river_window_management::river_pointer_binding_v1::Event;
        let binding = find_or_log!(state.wm.pointer_bindings, proxy.id(), "pointer_binding");
        let seat = find_or_log!(state.wm.seats, binding.seat_proxy.id(), "seat");
        match event {
            Event::Pressed => {
                seat.pending_action = binding.action;
            }
            Event::Released => {}
        }
    }
}

wayland_client::delegate_noop!(AppData: ignore RiverXkbBindingsV1);
wayland_client::delegate_noop!(AppData: ignore RiverNodeV1);

fn main() -> Result<(), Box<dyn std::error::Error>> {
    // Queue up a get_registry event.
    let conn = Connection::connect_to_env()?;
    let display = conn.display();
    let mut event_queue = conn.new_event_queue();
    let _registry = display.get_registry(&event_queue.handle(), ());

    // Initial state
    let mut app_data = AppData::default();

    // Roundtrip to process the get_registry event and bind interfaces.
    event_queue.roundtrip(&mut app_data)?;
    if app_data.river_wm.is_none() {
        eprintln!("river_window_manager_v1 global not found! Is river running?");
        std::process::exit(1);
    }
    if app_data.river_xkb.is_none() {
        eprintln!("river_xkb_bindings_v1 global not found! Is river running with xkb support?");
        std::process::exit(1);
    }

    loop {
        event_queue.blocking_dispatch(&mut app_data)?;
    }
}

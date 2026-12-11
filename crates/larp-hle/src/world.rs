//! The menu's World page (`larp_game::settings::Target::World`): the
//! game's weather and clock, a vehicle spawn, and actions on the player
//! and their vehicle, by the title's own code (`larp_game::hooks::WorldNatives`).
//!
//! The menu only queues a request ([`from_menu`]); the title's update
//! thread takes the queue at the start of its next in-game tick ([`tick`],
//! from `apps/larp` `hooks.rs` `ingame_ticking`) and calls the title there,
//! the thread its scripts and cheats run on. With nothing asked a tick
//! costs one atomic load. Nothing is kept up: what the game undoes (an
//! invincible player who dies) is picked again. Three things are kept up
//! while asked, each tick: the population (the game's multipliers last a
//! frame), a teleport waiting for the ground to load, and a spawn's
//! clean-up.
//!
//! For tests: a test scene (place, heading, time, weather) is kept in a
//! slot of `world_scenes.ini` and put back with the clock stopped and the
//! weather frozen, so each run of an A/B test sees the same picture; the
//! page's status line shows where the player is. "Restore everything"
//! gives the game back each override the page has on ([`DIRTY`]), after
//! VISE 0.4.0's clean-up of its own overrides.

use std::collections::VecDeque;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU32, Ordering};
use std::sync::{Mutex, OnceLock};

use larp_game::hooks::{Function, Native, WorldNatives};
use larp_game::settings::{CLOCK_TIMES, POPULATIONS, PUDDLES, TIME_SCALES, WAVES, WEATHERS, WINDS, World};

/// How long a weather change takes, in seconds (as the title's scripts ask).
const TRANSITION_SECONDS: f32 = 5.0;

/// One thing asked of the game.
#[derive(Debug, Clone, Copy, PartialEq)]
enum Ask {
    /// A weather type's hash, or `None` for the title's own weather back.
    Weather(Option<u32>),
    WeatherFrozen(bool),
    ClockAt(i32, i32),
    ClockShift(i32),
    ClockPaused(bool),
    /// A model's key.
    Spawn(u64),
    Repair,
    Clean,
    Upright,
    Fuel,
    Nitro,
    Boost,
    VehicleInvincible(bool),
    BulletproofTyres(bool),
    Seatbelt(bool),
    Heal,
    RefillAmmo,
    Invincible(bool),
    NoRagdoll(bool),
    InfiniteAmmo(bool),
    InfiniteStamina(bool),
    /// A wanted level, 0 cleared.
    Wanted(i32),
    NeverWanted(bool),
    TimeScale(f32),
    Where,
    Teleport,
    /// A slot, from 0.
    SceneSave(usize),
    SceneLoad(usize),
    /// A multiplier, `None` for the game's own.
    Population(Option<f32>),
    /// m/s, `None` for the game's own.
    Wind(Option<f32>),
    Puddles(Option<f32>),
    /// Beaufort, `None` for the game's own.
    Waves(Option<i32>),
    Lightning,
    DryNow,
    ClearPostFx,
    Restore,
}

/// The overrides the page has on, one bit each: what "restore everything"
/// gives back. Changed only on the update thread.
static DIRTY: AtomicU32 = AtomicU32::new(0);
mod dirty {
    pub const WEATHER: u32 = 1 << 0;
    pub const WEATHER_FROZEN: u32 = 1 << 1;
    pub const CLOCK_PAUSED: u32 = 1 << 2;
    pub const TIME_SCALE: u32 = 1 << 3;
    pub const POPULATION: u32 = 1 << 4;
    pub const WIND: u32 = 1 << 5;
    pub const PUDDLES: u32 = 1 << 6;
    pub const WAVES: u32 = 1 << 7;
    pub const INVINCIBLE: u32 = 1 << 8;
    pub const NO_RAGDOLL: u32 = 1 << 9;
    pub const INFINITE_AMMO: u32 = 1 << 10;
    pub const INFINITE_STAMINA: u32 = 1 << 11;
    pub const NEVER_WANTED: u32 = 1 << 12;
    pub const SEATBELT: u32 = 1 << 13;
    pub const VEHICLE_INVINCIBLE: u32 = 1 << 14;
    pub const BULLETPROOF_TYRES: u32 = 1 << 15;
}

fn mark(bit: u32, on: bool) {
    if on {
        DIRTY.fetch_or(bit, Ordering::Relaxed);
    } else {
        DIRTY.fetch_and(!bit, Ordering::Relaxed);
    }
}

/// No population held / no cap kept (an f32's bits otherwise).
const NONE: u32 = u32::MAX;
/// The population multiplier held each tick ([`NONE`]: the game's own).
static POPULATION: AtomicU32 = AtomicU32::new(NONE);
/// The game's vehicle density cap before a population above 1 raised it.
static CAP_WAS: AtomicU32 = AtomicU32::new(NONE);

/// The menu wants the status line's place again (set as it draws).
static WANT_WHERE: AtomicBool = AtomicBool::new(false);
/// The status line's place, heading and time, the last read.
static WHERE: Mutex<String> = Mutex::new(String::new());

/// A teleport waiting for the ground to load. Update thread only.
struct Trip {
    x: f32,
    y: f32,
    /// Where to put it, when known (a test scene); else on the ground found.
    z: Option<f32>,
    /// The waypoint's own height, for when no ground is found.
    hint: f32,
    /// Where it waits while the ground loads.
    park: f32,
    heading: Option<f32>,
    waited: u32,
}

static TRIP: Mutex<Option<Trip>> = Mutex::new(None);
static TRIP_ON: AtomicBool = AtomicBool::new(false);
/// The most ticks a teleport waits for the ground (about 5 s).
const TRIP_TICKS: u32 = 300;
/// The fewest: what has just started to load is not looked at yet.
const TRIP_SETTLE: u32 = 10;
/// The height the ground is looked for from, in metres.
const PROBE_FROM: f32 = 1500.0;

/// The folder of `world_scenes.ini` (the settings file's).
static FOLDER: OnceLock<PathBuf> = OnceLock::new();
const SCENES_FILE: &str = "world_scenes.ini";
const SCENE_SLOTS: usize = 4;

/// The game's own most wanted level, kept while "never wanted" holds it
/// at 0 (-1: not held).
static MAX_WANTED: AtomicI32 = AtomicI32::new(-1);

/// The push forward's speed, in m/s (about 110 km/h).
const BOOST_SPEED: f32 = 30.0;

static QUEUE: Mutex<VecDeque<Ask>> = Mutex::new(VecDeque::new());
/// The queue has something, or a spawn's clean-up is due: the one thing a
/// tick reads while neither.
static PENDING: AtomicBool = AtomicBool::new(false);
/// Ticks until a spawned vehicle's clean-up (0: none due). Read only on the
/// update thread.
static CLEAN_IN: AtomicU32 = AtomicU32::new(0);
/// A spawn makes its vehicle once the model streams in: the clean-up waits
/// about a second and a half (as CptnTrainer's).
const CLEAN_AFTER: u32 = 90;
/// Looks again this many ticks later while the vehicle is not there yet
/// (a model streamed in slowly), up to [`CLEAN_TRIES`] times.
const CLEAN_AGAIN: u32 = 60;
const CLEAN_TRIES: u32 = 4;
/// The looks left for the current spawn's clean-up. Update thread only.
static CLEAN_LEFT: AtomicU32 = AtomicU32::new(0);
/// How far from the player the spawned vehicle is looked for, in metres
/// (the spawn puts it about 10 m ahead; the player may have moved).
const CLEAN_RADIUS: f32 = 40.0;

/// What was found in the image: each handler's address, 0 where this build
/// has none or its code is not the table's.
#[derive(Default)]
struct Found {
    set_weather_type: usize,
    clear_override_weather: usize,
    clear_weather_type_persist: usize,
    set_weather_type_frozen: usize,
    set_clock_time: usize,
    get_clock_hours: usize,
    get_clock_minutes: usize,
    pause_clock: usize,
    player_ped_id: usize,
    get_players_last_vehicle: usize,
    set_vehicle_fixed: usize,
    set_vehicle_dirt_level: usize,
    place_entity_on_ground_properly: usize,
    set_entity_invincible: usize,
    set_ped_can_ragdoll: usize,
    set_ped_infinite_ammo_clip: usize,
    clear_player_wanted_level: usize,
    get_entity_coords: usize,
    get_closest_vehicle: usize,
    set_vehicle_doors_locked: usize,
    set_vehicle_doors_locked_for_ped: usize,
    set_vehicle_influences_wanted_level: usize,
    set_vehicle_is_stolen: usize,
    set_vehicle_tyres_can_burst: usize,
    set_petrol_level_fraction: usize,
    set_nitrous_level: usize,
    set_vehicle_forward_speed: usize,
    set_ped_can_be_knocked_off_vehicle: usize,
    refill_ammo_in_current_ped_weapon: usize,
    set_stamina_depletion_multiplier: usize,
    set_player_wanted_level: usize,
    set_time_scale: usize,
    get_max_wanted_level: usize,
    set_max_wanted_level: usize,
    set_police_ignore_player: usize,
    set_wanted_suppressed: usize,
    get_entity_heading: usize,
    set_entity_heading: usize,
    set_entity_coords_no_offset: usize,
    freeze_entity_position: usize,
    get_vehicle_ped_is_using: usize,
    set_vehicle_on_ground_properly: usize,
    get_clock_seconds: usize,
    is_clock_paused: usize,
    is_waypoint_active: usize,
    get_waypoint_coords: usize,
    request_collision_at_coord: usize,
    has_collision_loaded_around_position: usize,
    get_ground_z_and_normal: usize,
    get_curr_weather_state: usize,
    set_curr_weather_state: usize,
    set_vehicle_density_this_frame: usize,
    set_ped_density_this_frame: usize,
    set_scenario_ped_density_this_frame: usize,
    set_vehicle_density_cap: usize,
    set_wind_speed: usize,
    set_puddle_level_override: usize,
    clear_puddle_level_override: usize,
    remove_wetness: usize,
    override_ocean_beaufort_scale: usize,
    force_lightning_flash: usize,
    clear_timecycle_modifier: usize,
    vehicle_density_cap_store: usize,
    vehicle_spawn: usize,
    health_cheat: usize,
    /// The vehicle density cap's f32 (where `vehicle_density_cap_store`
    /// stores it), 0 where that was not found.
    density_cap: usize,
}

static FOUND: OnceLock<Found> = OnceLock::new();

/// The title's hash of a name (Jenkins one-at-a-time, lower case): weather
/// types.
pub const fn joaat(name: &str) -> u32 {
    let bytes = name.as_bytes();
    let mut h: u32 = 0;
    let mut i = 0;
    while i < bytes.len() {
        h = h.wrapping_add(bytes[i].to_ascii_lowercase() as u32);
        h = h.wrapping_add(h << 10);
        h ^= h >> 6;
        i += 1;
    }
    h = h.wrapping_add(h << 3);
    h ^= h >> 11;
    h.wrapping_add(h << 15)
}

/// A model's key: the low 64 bits (h1) of MurmurHash3_x64_128, seed 0, of
/// its lower-case name.
pub fn model_key(name: &str) -> u64 {
    const C1: u64 = 0x87C3_7B91_1142_53D5;
    const C2: u64 = 0x4CF5_AD43_2745_937F;
    fn fmix(mut k: u64) -> u64 {
        k ^= k >> 33;
        k = k.wrapping_mul(0xFF51_AFD7_ED55_8CCD);
        k ^= k >> 33;
        k = k.wrapping_mul(0xC4CE_B9FE_1A85_EC53);
        k ^ (k >> 33)
    }
    let data = name.to_ascii_lowercase().into_bytes();
    let (mut h1, mut h2) = (0u64, 0u64);
    let blocks = data.chunks_exact(16);
    let tail = blocks.remainder();
    for block in blocks {
        let k1 = u64::from_le_bytes(block[..8].try_into().unwrap());
        let k2 = u64::from_le_bytes(block[8..].try_into().unwrap());
        h1 ^= k1.wrapping_mul(C1).rotate_left(31).wrapping_mul(C2);
        h1 = h1.rotate_left(27).wrapping_add(h2).wrapping_mul(5).wrapping_add(0x52DC_E729);
        h2 ^= k2.wrapping_mul(C2).rotate_left(33).wrapping_mul(C1);
        h2 = h2.rotate_left(31).wrapping_add(h1).wrapping_mul(5).wrapping_add(0x3849_5AB5);
    }
    let mut k1 = 0u64;
    let mut k2 = 0u64;
    for (i, &b) in tail.iter().enumerate() {
        if i < 8 {
            k1 |= u64::from(b) << (8 * i);
        } else {
            k2 |= u64::from(b) << (8 * (i - 8));
        }
    }
    if tail.len() > 8 {
        h2 ^= k2.wrapping_mul(C2).rotate_left(33).wrapping_mul(C1);
    }
    if !tail.is_empty() {
        h1 ^= k1.wrapping_mul(C1).rotate_left(31).wrapping_mul(C2);
    }
    let len = data.len() as u64;
    h1 ^= len;
    h2 ^= len;
    h1 = h1.wrapping_add(h2);
    h2 = h2.wrapping_add(h1);
    h1 = fmix(h1);
    h2 = fmix(h2);
    h1.wrapping_add(h2)
}

/// The handler of `n` in the image at `base`, if its first bytes write the
/// native's hash (`mov rcx, imm64`, its error path).
///
/// # Safety
/// The image is mapped at `base` and `n` lies in it.
unsafe fn native_at(base: usize, name: &str, n: &Native) -> usize {
    let at = base + n.rva;
    // SAFETY: by the contract, readable code of the image.
    let code = unsafe { std::slice::from_raw_parts(at as *const u8, 0x100) };
    let mut pattern = [0x48, 0xB9, 0, 0, 0, 0, 0, 0, 0, 0];
    pattern[2..].copy_from_slice(&n.hash.to_le_bytes());
    if code.windows(pattern.len()).any(|w| w == pattern) {
        at
    } else {
        tracing::warn!("world: {name} at title+{:#x} is not the expected handler; what needs it does nothing", n.rva);
        0
    }
}

/// The function `f` in the image at `base`, if its first bytes are the
/// table's.
///
/// # Safety
/// As [`native_at`].
unsafe fn function_at(base: usize, name: &str, f: &Function) -> usize {
    let at = base + f.rva;
    // SAFETY: by the contract, readable code of the image.
    let code = unsafe { std::slice::from_raw_parts(at as *const u8, f.entry.len()) };
    if code == f.entry {
        at
    } else {
        tracing::warn!("world: {name} at title+{:#x} is not the expected code; what needs it does nothing", f.rva);
        0
    }
}

/// Finds what the World page calls in the image at `base` (`apps/larp`
/// `hooks.rs`).
///
/// # Safety
/// The table is for this exact image (its hash), mapped at `base`.
pub unsafe fn install(base: usize, w: &WorldNatives) {
    macro_rules! found {
        ($($native:ident),* ; $($function:ident),*) => {
            // SAFETY: the caller's image.
            Found {
                $($native: unsafe { native_at(base, stringify!($native), &w.$native) },)*
                $($function: unsafe { function_at(base, stringify!($function), &w.$function) },)*
                density_cap: 0,
            }
        };
    }
    let found = found!(
        set_weather_type, clear_override_weather, clear_weather_type_persist, set_weather_type_frozen,
        set_clock_time, get_clock_hours, get_clock_minutes, pause_clock, player_ped_id,
        get_players_last_vehicle, set_vehicle_fixed, set_vehicle_dirt_level, place_entity_on_ground_properly,
        set_entity_invincible, set_ped_can_ragdoll, set_ped_infinite_ammo_clip, clear_player_wanted_level,
        get_entity_coords, get_closest_vehicle, set_vehicle_doors_locked, set_vehicle_doors_locked_for_ped,
        set_vehicle_influences_wanted_level, set_vehicle_is_stolen, set_vehicle_tyres_can_burst,
        set_petrol_level_fraction, set_nitrous_level, set_vehicle_forward_speed, set_ped_can_be_knocked_off_vehicle,
        refill_ammo_in_current_ped_weapon, set_stamina_depletion_multiplier, set_player_wanted_level, set_time_scale,
        get_max_wanted_level, set_max_wanted_level, set_police_ignore_player, set_wanted_suppressed,
        get_entity_heading, set_entity_heading, set_entity_coords_no_offset, freeze_entity_position,
        get_vehicle_ped_is_using, set_vehicle_on_ground_properly, get_clock_seconds, is_clock_paused,
        is_waypoint_active, get_waypoint_coords, request_collision_at_coord, has_collision_loaded_around_position,
        get_ground_z_and_normal, get_curr_weather_state, set_curr_weather_state, set_vehicle_density_this_frame,
        set_ped_density_this_frame, set_scenario_ped_density_this_frame, set_vehicle_density_cap, set_wind_speed,
        set_puddle_level_override, clear_puddle_level_override, remove_wetness, override_ocean_beaufort_scale,
        force_lightning_flash, clear_timecycle_modifier;
        vehicle_spawn, health_cheat, vehicle_density_cap_store
    );
    let density_cap = rip_target(found.vehicle_density_cap_store, &w.vehicle_density_cap_store);
    let _ = FOUND.set(Found { density_cap, ..found });
}

/// Where the first RIP-relative operand of `f`, found at `at` (0: not
/// found), points: its displacement counts from the instruction's end,
/// right after the displacement (no immediate follows it in a `vmovss`
/// store).
fn rip_target(at: usize, f: &Function) -> usize {
    match (at, f.rip_relative.first()) {
        (0, _) | (_, None) => 0,
        (at, Some(&d)) => {
            let disp = i32::from_le_bytes(f.entry[d..d + 4].try_into().unwrap());
            (at + d + 4).wrapping_add_signed(disp as isize)
        }
    }
}

/// The folder `world_scenes.ini` is kept in: the settings file's
/// (`crate::settings::load`).
pub fn set_folder(folder: &Path) {
    let _ = FOLDER.set(folder.to_owned());
}

/// Whether the World page is wanted: `LARP_WORLD_MENU=1` (off by default).
/// Off, the menu has no World page and nothing of the title is looked up.
pub fn enabled() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| larp_core::switch::on("LARP_WORLD_MENU"))
}

/// Whether this build has the World page's calls.
pub fn available() -> bool {
    FOUND.get().is_some_and(|f| f.set_weather_type != 0)
}

/// A line for the menu: empty, or why the page does nothing.
pub fn status() -> String {
    if !available() {
        return "not available in this game build".to_owned();
    }
    // Read again at the next tick, as the menu is drawn.
    WANT_WHERE.store(true, Ordering::Relaxed);
    PENDING.store(true, Ordering::Release);
    let here = WHERE.lock().map(|w| w.clone()).unwrap_or_default();
    if TRIP_ON.load(Ordering::Relaxed) { format!("teleport: waiting for the ground to load; {here}") } else { here }
}

/// A choice of a World option (`None`: its default), from the menu:
/// queued for the next in-game tick.
pub fn from_menu(what: World, value: Option<f64>) {
    let index = value.map(|v| v as usize);
    let on = value == Some(1.0);
    let ask = match what {
        World::Weather => Ask::Weather(index.and_then(|i| WEATHERS.get(i)).map(|name| joaat(name))),
        World::WeatherFrozen => Ask::WeatherFrozen(on),
        World::Clock => match index {
            Some(i) if i < CLOCK_TIMES.len() => Ask::ClockAt(CLOCK_TIMES[i].0, CLOCK_TIMES[i].1),
            Some(i) if i == CLOCK_TIMES.len() => Ask::ClockShift(1),
            Some(_) => Ask::ClockShift(-1),
            None => return,
        },
        World::ClockPaused => Ask::ClockPaused(on),
        World::Spawn => match index.and_then(|i| larp_game::vehicles::VEHICLES.get(i)) {
            Some(v) => Ask::Spawn(model_key(v.model)),
            None => return,
        },
        World::Vehicle => match index {
            Some(0) => Ask::Repair,
            Some(1) => Ask::Clean,
            Some(2) => Ask::Upright,
            Some(3) => Ask::Fuel,
            Some(4) => Ask::Nitro,
            Some(5) => Ask::Boost,
            _ => return,
        },
        World::VehicleInvincible => Ask::VehicleInvincible(on),
        World::BulletproofTyres => Ask::BulletproofTyres(on),
        World::Seatbelt => Ask::Seatbelt(on),
        World::Player => match index {
            Some(0) => Ask::Heal,
            Some(1) => Ask::RefillAmmo,
            _ => return,
        },
        World::InfiniteStamina => Ask::InfiniteStamina(on),
        World::Wanted => match index {
            Some(level) => Ask::Wanted(level.min(5) as i32),
            None => return,
        },
        World::NeverWanted => Ask::NeverWanted(on),
        World::TimeScale => Ask::TimeScale(index.and_then(|i| TIME_SCALES.get(i)).copied().unwrap_or(1.0)),
        World::Invincible => Ask::Invincible(on),
        World::NoRagdoll => Ask::NoRagdoll(on),
        World::InfiniteAmmo => Ask::InfiniteAmmo(on),
        World::Where => Ask::Where,
        World::Teleport => Ask::Teleport,
        World::SceneSave => match index {
            Some(slot) if slot < SCENE_SLOTS => Ask::SceneSave(slot),
            _ => return,
        },
        World::SceneLoad => match index {
            Some(slot) if slot < SCENE_SLOTS => Ask::SceneLoad(slot),
            _ => return,
        },
        World::Population => Ask::Population(index.and_then(|i| POPULATIONS.get(i)).copied()),
        World::Wind => Ask::Wind(index.and_then(|i| WINDS.get(i)).copied()),
        World::Puddles => Ask::Puddles(index.and_then(|i| PUDDLES.get(i)).copied()),
        World::Waves => Ask::Waves(index.and_then(|i| WAVES.get(i)).copied()),
        World::Effects => match index {
            Some(0) => Ask::Lightning,
            Some(1) => Ask::DryNow,
            Some(2) => Ask::ClearPostFx,
            _ => return,
        },
        World::Restore => Ask::Restore,
    };
    QUEUE.lock().unwrap_or_else(|e| e.into_inner()).push_back(ask);
    PENDING.store(true, Ordering::Release);
}

/// A native's call context, as its handler reads it.
#[repr(C)]
struct Context {
    args: *mut u64,
    result: *mut u64,
    count: i32,
    /// Room for what other handlers keep after the count.
    rest: [u32; 23],
}

/// Argument or result cells, 16-byte aligned (an entity's two cells are
/// moved as one 16-byte value).
#[repr(C, align(16))]
struct Cells([u64; 8]);

/// Calls the handler at `at` with `args`; its first four result cells.
/// Nothing for a handler this build lacks (0).
///
/// # Safety
/// `at` is a native's handler that takes `args`, on the title's update
/// thread.
unsafe fn call(at: usize, args: &[u64]) -> [u64; 4] {
    if at == 0 {
        return [0; 4];
    }
    let mut cells = Cells([0; 8]);
    let n = args.len().min(8);
    cells.0[..n].copy_from_slice(&args[..n]);
    let mut result = Cells([0; 8]);
    let mut context = Context { args: cells.0.as_mut_ptr(), result: result.0.as_mut_ptr(), count: n as i32, rest: [0; 23] };
    // SAFETY: by the contract, a handler of this type.
    let handler: extern "system" fn(*mut Context) = unsafe { std::mem::transmute(at) };
    handler(&mut context);
    [result.0[0], result.0[1], result.0[2], result.0[3]]
}

/// An entity's two cells, `None` for no entity.
fn entity(r: [u64; 4]) -> Option<[u64; 2]> {
    (r[0] != 0).then_some([r[0], r[1]])
}

/// An f32 argument's cell.
fn f32_cell(v: f32) -> u64 {
    u64::from(v.to_bits())
}

/// A place's two cells: x and y, then z.
fn place_cells(x: f32, y: f32, z: f32) -> [u64; 2] {
    [u64::from(x.to_bits()) | u64::from(y.to_bits()) << 32, u64::from(z.to_bits())]
}

/// A place from a result's first two cells.
fn place_of(r: [u64; 4]) -> (f32, f32, f32) {
    (f32::from_bits(r[0] as u32), f32::from_bits((r[0] >> 32) as u32), f32::from_bits(r[1] as u32))
}

/// Whether a result's first cell is a true bool.
fn yes(r: [u64; 4]) -> bool {
    r[0] & 0xFF != 0
}

/// Whether a tick still has something to keep up.
fn busy() -> bool {
    CLEAN_IN.load(Ordering::Relaxed) > 0 || TRIP_ON.load(Ordering::Relaxed) || POPULATION.load(Ordering::Relaxed) != NONE
}

/// An f32 kept in `cell`, `None` while [`NONE`].
fn held(cell: &AtomicU32) -> Option<f32> {
    match cell.load(Ordering::Relaxed) {
        NONE => None,
        bits => Some(f32::from_bits(bits)),
    }
}

/// At the start of an in-game tick, on the title's update thread: what was
/// asked, if anything.
pub fn tick() {
    if !PENDING.load(Ordering::Relaxed) {
        return;
    }
    let Some(found) = FOUND.get() else { return };
    let clean_in = CLEAN_IN.load(Ordering::Relaxed);
    if clean_in > 0 {
        CLEAN_IN.store(clean_in - 1, Ordering::Relaxed);
        if clean_in == 1 {
            // SAFETY: as below.
            match unsafe { clean_spawned(found) } {
                Ok(what) => tracing::info!("world: {what}"),
                Err(why) => {
                    let left = CLEAN_LEFT.load(Ordering::Relaxed);
                    if left > 0 {
                        CLEAN_LEFT.store(left - 1, Ordering::Relaxed);
                        CLEAN_IN.store(CLEAN_AGAIN, Ordering::Relaxed);
                    } else {
                        tracing::info!("world: spawn clean-up not done: {why}");
                    }
                }
            }
        }
    }
    // SAFETY: as below.
    unsafe {
        if let Some(by) = held(&POPULATION) {
            hold_population(found, by);
        }
        if TRIP_ON.load(Ordering::Relaxed) {
            step_trip(found);
        }
        if WANT_WHERE.swap(false, Ordering::Relaxed) {
            let here = where_now(found).unwrap_or_default();
            // Never waits for the menu's thread either.
            if let Ok(mut w) = WHERE.try_lock() {
                *w = here;
            }
        }
    }
    // Never waits for the menu's thread: a queue it holds now is taken next tick.
    let Ok(mut queue) = QUEUE.try_lock() else { return };
    let asks: Vec<Ask> = queue.drain(..).collect();
    PENDING.store(busy(), Ordering::Release);
    drop(queue);
    for ask in asks {
        // SAFETY: the handlers `install` found, on the update thread, with
        // the arguments each takes (`larp_game::hooks::WorldNatives`).
        match unsafe { run(found, ask) } {
            Ok(what) => tracing::info!("world: {what}"),
            Err(why) => tracing::info!("world: {ask:?} not done: {why}"),
        }
    }
    if busy() {
        PENDING.store(true, Ordering::Release);
    }
}

/// The population multiplier asked again for this frame.
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn hold_population(f: &Found, by: f32) {
    // SAFETY: as this function's contract; each takes one f32.
    unsafe {
        call(f.set_vehicle_density_this_frame, &[f32_cell(by)]);
        call(f.set_ped_density_this_frame, &[f32_cell(by)]);
        // Only ever lowered (the least asked in a frame).
        call(f.set_scenario_ped_density_this_frame, &[f32_cell(by.min(1.0))]);
    }
}

/// The game's vehicle density cap back, if a population above 1 raised it.
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn cap_back(f: &Found) {
    if let Some(was) = held(&CAP_WAS) {
        // SAFETY: as this function's contract; it takes one f32.
        unsafe { call(f.set_vehicle_density_cap, &[f32_cell(was)]) };
        CAP_WAS.store(NONE, Ordering::Relaxed);
    }
}

/// What moves with the player `p`: the vehicle they use, else themselves.
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn mover(f: &Found, p: [u64; 2]) -> [u64; 2] {
    if f.get_vehicle_ped_is_using == 0 {
        return p;
    }
    // SAFETY: as this function's contract: (entity, bool) -> entity.
    entity(unsafe { call(f.get_vehicle_ped_is_using, &[p[0], p[1], 0]) }).unwrap_or(p)
}

/// The ground's height under (x, y), looked for from [`PROBE_FROM`] down,
/// once its collision is there.
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn ground(f: &Found, x: f32, y: f32) -> Option<f32> {
    if f.get_ground_z_and_normal == 0 {
        return None;
    }
    // Cell 0 the height (an f32), cells 2 and 3 the normal (16 bytes).
    let mut out = Cells([0; 8]);
    let height = std::ptr::addr_of_mut!(out.0[0]) as u64;
    let normal = std::ptr::addr_of_mut!(out.0[2]) as u64;
    let [a, b] = place_cells(x, y, PROBE_FROM);
    // SAFETY: as this function's contract: (a place, f32*, a pointer to 16
    // bytes) -> bool; both point into `out`, alive across the call.
    let found = yes(unsafe { call(f.get_ground_z_and_normal, &[a, b, height, normal]) });
    found.then(|| f32::from_bits(out.0[0] as u32))
}

/// The entity `e` put at a place.
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn put(f: &Found, e: [u64; 2], x: f32, y: f32, z: f32) {
    let [a, b] = place_cells(x, y, z);
    // SAFETY: as this function's contract: (entity, a place, bool, bool,
    // bool, f32), eight cells.
    unsafe { call(f.set_entity_coords_no_offset, &[e[0], e[1], a, b, 0, 0, 0, f32_cell(0.0)]) };
}

/// Starts a teleport: the player (and the vehicle they use) frozen where
/// it is to end, or above the waypoint, until the ground there has loaded
/// ([`step_trip`]).
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn start_trip(f: &Found, x: f32, y: f32, z: Option<f32>, hint: f32, heading: Option<f32>) -> Result<(), &'static str> {
    if f.set_entity_coords_no_offset == 0 || f.freeze_entity_position == 0 || f.request_collision_at_coord == 0 {
        return Err("the teleport's natives are missing");
    }
    if !(x.is_finite() && y.is_finite() && hint.is_finite() && z.is_none_or(f32::is_finite)) {
        return Err("not a place");
    }
    let park = z.unwrap_or(hint.max(0.0) + 50.0);
    // SAFETY: as this function's contract, each call with its native's
    // arguments.
    unsafe {
        let p = entity(call(f.player_ped_id, &[])).ok_or("no player")?;
        let e = mover(f, p);
        call(f.freeze_entity_position, &[e[0], e[1], 1]);
        put(f, e, x, y, park);
        let [a, b] = place_cells(x, y, park);
        call(f.request_collision_at_coord, &[a, b]);
    }
    *TRIP.lock().unwrap_or_else(|e| e.into_inner()) = Some(Trip { x, y, z, hint, park, heading, waited: 0 });
    TRIP_ON.store(true, Ordering::Relaxed);
    PENDING.store(true, Ordering::Release);
    Ok(())
}

/// A tick of a teleport: the ground there asked for again, and once it
/// is loaded (or [`TRIP_TICKS`] went by) the player put on it, turned and
/// let go.
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn step_trip(f: &Found) {
    let Ok(mut slot) = TRIP.try_lock() else { return };
    let Some(t) = slot.as_mut() else {
        TRIP_ON.store(false, Ordering::Relaxed);
        return;
    };
    // SAFETY: as this function's contract, each call with its native's
    // arguments.
    unsafe {
        let Some(p) = entity(call(f.player_ped_id, &[])) else {
            tracing::info!("world: teleport given up: no player");
            *slot = None;
            TRIP_ON.store(false, Ordering::Relaxed);
            return;
        };
        let e = mover(f, p);
        let [a, b] = place_cells(t.x, t.y, t.z.unwrap_or(t.park));
        call(f.request_collision_at_coord, &[a, b]);
        t.waited += 1;
        let ready = t.waited >= TRIP_SETTLE
            && match t.z {
                Some(_) => f.has_collision_loaded_around_position == 0 || yes(call(f.has_collision_loaded_around_position, &[a, b])),
                None => ground(f, t.x, t.y).is_some(),
            };
        if !ready && t.waited < TRIP_TICKS {
            return;
        }
        let (z, how) = match t.z {
            Some(z) => (z, "the scene's height"),
            None => match ground(f, t.x, t.y) {
                Some(g) => (g + 1.0, "on the ground"),
                None if t.hint > 1.0 => (t.hint + 1.5, "no ground found, the waypoint's height"),
                None => (t.park, "no ground found"),
            },
        };
        put(f, e, t.x, t.y, z);
        if let Some(h) = t.heading {
            call(f.set_entity_heading, &[e[0], e[1], f32_cell(h)]);
        }
        call(f.freeze_entity_position, &[e[0], e[1], 0]);
        if t.z.is_none() {
            if e == p {
                call(f.place_entity_on_ground_properly, &[e[0], e[1], 0]);
            } else {
                call(f.set_vehicle_on_ground_properly, &[e[0], e[1], 1, 0, 1]);
            }
        }
        tracing::info!(
            "world: teleport done at {:.1} {:.1} {z:.1} ({how}; {} ticks{})",
            t.x,
            t.y,
            t.waited,
            if ready { "" } else { ", collision not loaded" }
        );
    }
    *slot = None;
    TRIP_ON.store(false, Ordering::Relaxed);
}

/// The player's place, heading and the game's time, as the status line and
/// the log show them.
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn where_now(f: &Found) -> Option<String> {
    // SAFETY: as this function's contract.
    let s = unsafe { scene_now(f) }.ok()?;
    // SAFETY: as this function's contract; it takes nothing.
    let stopped = f.is_clock_paused != 0 && yes(unsafe { call(f.is_clock_paused, &[]) });
    Some(format!(
        "at {:.1} {:.1} {:.1}, heading {:.0}, {:02}:{:02}:{:02}{}",
        s.x,
        s.y,
        s.z,
        s.heading,
        s.hour,
        s.minute,
        s.second,
        if stopped { " (clock stopped)" } else { "" }
    ))
}

/// A test scene: where the player (or their vehicle) is, which way it
/// faces, the game's time and its weather.
#[derive(Debug, Clone, Copy, PartialEq)]
struct Scene {
    x: f32,
    y: f32,
    z: f32,
    heading: f32,
    hour: i32,
    minute: i32,
    second: i32,
    /// The weather's two types (hashes) and the blend between them; 0, 0
    /// where the build has no reading of it.
    weather_from: u32,
    weather_to: u32,
    blend: f32,
}

/// The scene as it is now.
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn scene_now(f: &Found) -> Result<Scene, &'static str> {
    if f.get_entity_coords == 0 {
        return Err("the natives that read the place are missing");
    }
    // SAFETY: as this function's contract, each call with its native's
    // arguments.
    unsafe {
        let p = entity(call(f.player_ped_id, &[])).ok_or("no player")?;
        let e = mover(f, p);
        let (x, y, z) = place_of(call(f.get_entity_coords, &[e[0], e[1], 1]));
        let heading = f32::from_bits(call(f.get_entity_heading, &e)[0] as u32);
        let hour = call(f.get_clock_hours, &[])[0] as i32;
        let minute = call(f.get_clock_minutes, &[])[0] as i32;
        let second = call(f.get_clock_seconds, &[])[0] as i32;
        let (mut weather_from, mut weather_to, mut blend) = (0, 0, 0.0);
        if f.get_curr_weather_state != 0 {
            let mut out = Cells([0; 8]);
            let from = std::ptr::addr_of_mut!(out.0[0]) as u64;
            let to = std::ptr::addr_of_mut!(out.0[1]) as u64;
            let by = std::ptr::addr_of_mut!(out.0[2]) as u64;
            // (u32*, u32*, f32*), all into `out`.
            call(f.get_curr_weather_state, &[from, to, by]);
            (weather_from, weather_to, blend) = (out.0[0] as u32, out.0[1] as u32, f32::from_bits(out.0[2] as u32));
        }
        Ok(Scene { x, y, z, heading, hour, minute, second, weather_from, weather_to, blend })
    }
}

/// A scene's line in `world_scenes.ini`.
fn scene_line(slot: usize, s: &Scene) -> String {
    format!(
        "scene{} = {} {} {} {} {} {} {} {:#010x} {:#010x} {}",
        slot + 1,
        s.x,
        s.y,
        s.z,
        s.heading,
        s.hour,
        s.minute,
        s.second,
        s.weather_from,
        s.weather_to,
        s.blend
    )
}

/// The slot and scene of one line of `world_scenes.ini`.
fn parse_scene(line: &str) -> Option<(usize, Scene)> {
    let (key, value) = line.split_once('=')?;
    let slot = key.trim().strip_prefix("scene")?.parse::<usize>().ok()?.checked_sub(1)?;
    let v: Vec<&str> = value.split_whitespace().collect();
    if slot >= SCENE_SLOTS || v.len() != 10 {
        return None;
    }
    let f = |i: usize| v[i].parse::<f32>().ok().filter(|n| n.is_finite());
    let n = |i: usize| v[i].parse::<i32>().ok();
    let h = |i: usize| u32::from_str_radix(v[i].trim_start_matches("0x"), 16).ok();
    let scene = Scene {
        x: f(0)?,
        y: f(1)?,
        z: f(2)?,
        heading: f(3)?,
        hour: n(4)?,
        minute: n(5)?,
        second: n(6)?,
        weather_from: h(7)?,
        weather_to: h(8)?,
        blend: f(9)?,
    };
    Some((slot, scene))
}

/// The scene of `slot` in the file's text.
fn scene_in(text: &str, slot: usize) -> Option<Scene> {
    text.lines().filter_map(parse_scene).find(|(s, _)| *s == slot).map(|(_, scene)| scene)
}

/// The file's text with `slot` holding `scene`, its other lines kept.
fn with_scene(text: &str, slot: usize, scene: &Scene) -> String {
    let mut out = String::new();
    if text.trim().is_empty() {
        out.push_str("; Test scenes of the World page (F10), from \"Save test scene\":\n");
        out.push_str("; x y z heading hour minute second weather-from weather-to blend\n");
    }
    let mut put = false;
    for line in text.lines() {
        if parse_scene(line).is_some_and(|(s, _)| s == slot) {
            if !put {
                out.push_str(&scene_line(slot, scene));
                out.push('\n');
                put = true;
            }
        } else {
            out.push_str(line);
            out.push('\n');
        }
    }
    if !put {
        out.push_str(&scene_line(slot, scene));
        out.push('\n');
    }
    out
}

fn scenes_path() -> Result<PathBuf, &'static str> {
    FOLDER.get().map(|f| f.join(SCENES_FILE)).ok_or("no folder for world_scenes.ini")
}

/// Does `ask`.
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn run(f: &Found, ask: Ask) -> Result<String, &'static str> {
    const TRUE: u64 = 1;
    // SAFETY: as this function's contract; both take no arguments.
    let ped = || entity(unsafe { call(f.player_ped_id, &[]) }).ok_or("no player");
    let vehicle = || entity(unsafe { call(f.get_players_last_vehicle, &[]) }).ok_or("no vehicle of the player's");
    // SAFETY: as this function's contract, each call with its native's
    // arguments.
    unsafe {
        Ok(match ask {
            Ask::Weather(Some(hash)) => {
                // hash, at once, persist, transition, seconds, two flags off
                // (as the title's scripts pass them for a timed change).
                call(f.set_weather_type, &[u64::from(hash), 0, 1, 1, u64::from(TRANSITION_SECONDS.to_bits()), 0, 0]);
                mark(dirty::WEATHER, true);
                format!("weather {hash:#010x} ({TRANSITION_SECONDS} s)")
            }
            Ask::Weather(None) => {
                call(f.clear_override_weather, &[]);
                call(f.clear_weather_type_persist, &[]);
                call(f.set_weather_type_frozen, &[0]);
                mark(dirty::WEATHER | dirty::WEATHER_FROZEN, false);
                "the game's own weather back".to_owned()
            }
            Ask::WeatherFrozen(on) => {
                call(f.set_weather_type_frozen, &[u64::from(on)]);
                mark(dirty::WEATHER_FROZEN, on);
                format!("weather frozen: {on}")
            }
            Ask::ClockAt(h, m) => {
                call(f.set_clock_time, &[h as u64, m as u64, 0, TRUE]);
                format!("clock {h:02}:{m:02}")
            }
            Ask::ClockShift(by) => {
                if f.get_clock_hours == 0 || f.get_clock_minutes == 0 {
                    return Err("the clock's natives are missing");
                }
                let h = call(f.get_clock_hours, &[])[0] as i32;
                let m = call(f.get_clock_minutes, &[])[0] as i32;
                let to = (h + by).rem_euclid(24);
                call(f.set_clock_time, &[to as u64, m as u64, 0, TRUE]);
                format!("clock {h:02}:{m:02} -> {to:02}:{m:02}")
            }
            Ask::ClockPaused(on) => {
                call(f.pause_clock, &[u64::from(on)]);
                mark(dirty::CLOCK_PAUSED, on);
                format!("clock stopped: {on}")
            }
            Ask::Spawn(key) => {
                if f.vehicle_spawn == 0 {
                    return Err("the vehicle spawn is missing");
                }
                ped()?;
                let spawn: extern "system" fn(u64) = std::mem::transmute(f.vehicle_spawn);
                spawn(key);
                CLEAN_IN.store(CLEAN_AFTER, Ordering::Relaxed);
                CLEAN_LEFT.store(CLEAN_TRIES, Ordering::Relaxed);
                PENDING.store(true, Ordering::Release);
                format!("vehicle {key:#018x} asked of the game's spawn")
            }
            Ask::Repair => {
                let v = vehicle()?;
                call(f.set_vehicle_fixed, &v);
                call(f.set_vehicle_dirt_level, &[v[0], v[1], 0]);
                "vehicle repaired".to_owned()
            }
            Ask::Clean => {
                let v = vehicle()?;
                call(f.set_vehicle_dirt_level, &[v[0], v[1], 0]);
                "vehicle cleaned".to_owned()
            }
            Ask::Upright => {
                let v = vehicle()?;
                call(f.place_entity_on_ground_properly, &[v[0], v[1], TRUE]);
                "vehicle set upright".to_owned()
            }
            Ask::Heal => {
                if f.health_cheat == 0 {
                    return Err("the health cheat is missing");
                }
                ped()?;
                let cheat: extern "system" fn() = std::mem::transmute(f.health_cheat);
                cheat();
                "health and armour".to_owned()
            }
            Ask::Fuel => {
                let v = vehicle()?;
                call(f.set_petrol_level_fraction, &[v[0], v[1], u64::from(1.0f32.to_bits())]);
                "vehicle's tank filled".to_owned()
            }
            Ask::Nitro => {
                let v = vehicle()?;
                call(f.set_nitrous_level, &[v[0], v[1], u64::from(1.0f32.to_bits())]);
                "vehicle's nitro filled".to_owned()
            }
            Ask::Boost => {
                let v = vehicle()?;
                call(f.set_vehicle_forward_speed, &[v[0], v[1], u64::from(BOOST_SPEED.to_bits()), 0]);
                format!("vehicle pushed to {BOOST_SPEED} m/s")
            }
            Ask::VehicleInvincible(on) => {
                let v = vehicle()?;
                call(f.set_entity_invincible, &[v[0], v[1], u64::from(on)]);
                mark(dirty::VEHICLE_INVINCIBLE, on);
                format!("vehicle invincible: {on}")
            }
            Ask::BulletproofTyres(on) => {
                let v = vehicle()?;
                // The native's "can burst": the opposite.
                call(f.set_vehicle_tyres_can_burst, &[v[0], v[1], u64::from(!on)]);
                mark(dirty::BULLETPROOF_TYRES, on);
                format!("bulletproof tyres: {on}")
            }
            Ask::Seatbelt(on) => {
                let p = ped()?;
                // The knock-off state: 1 never, 0 the game's own.
                call(f.set_ped_can_be_knocked_off_vehicle, &[p[0], p[1], u64::from(on)]);
                mark(dirty::SEATBELT, on);
                format!("seatbelt: {on}")
            }
            Ask::RefillAmmo => {
                let p = ped()?;
                let done = call(f.refill_ammo_in_current_ped_weapon, &p)[0] & 0xFF != 0;
                format!("current weapon's ammunition refilled: {done}")
            }
            Ask::InfiniteStamina(on) => {
                let p = ped()?;
                let by: f32 = if on { 0.0 } else { 1.0 };
                call(f.set_stamina_depletion_multiplier, &[p[0], p[1], u64::from(by.to_bits())]);
                mark(dirty::INFINITE_STAMINA, on);
                format!("infinite stamina: {on}")
            }
            Ask::Wanted(level) => {
                let p = ped()?;
                call(f.set_player_wanted_level, &[p[0], p[1], level as u64]);
                if level == 0 {
                    // Cleared, the wanted state too (else the HUD may keep
                    // its stars, as CptnTrainer saw).
                    call(f.clear_player_wanted_level, &p);
                }
                format!("wanted level {level}")
            }
            Ask::NeverWanted(on) => {
                let p = ped()?;
                // The most wanted level 0 (the game's own put back after),
                // the police ignoring the player and wanted levels
                // suppressed: all three held by the game, nothing per frame.
                let max = if on {
                    let was = call(f.get_max_wanted_level, &[])[0] as i32;
                    if MAX_WANTED.load(Ordering::Relaxed) < 0 {
                        MAX_WANTED.store(was.clamp(1, 6), Ordering::Relaxed);
                    }
                    0
                } else {
                    match MAX_WANTED.swap(-1, Ordering::Relaxed) {
                        -1 => 5,
                        was => was,
                    }
                };
                call(f.set_max_wanted_level, &[max as u64]);
                call(f.set_police_ignore_player, &[p[0], p[1], u64::from(on)]);
                call(f.set_wanted_suppressed, &[u64::from(on)]);
                if on {
                    call(f.set_player_wanted_level, &[p[0], p[1], 0]);
                    call(f.clear_player_wanted_level, &p);
                }
                mark(dirty::NEVER_WANTED, on);
                format!("never wanted: {on} (most wanted level {max})")
            }
            Ask::TimeScale(scale) => {
                call(f.set_time_scale, &[u64::from(scale.to_bits())]);
                mark(dirty::TIME_SCALE, scale != 1.0);
                format!("game speed {scale}")
            }
            Ask::Invincible(on) => {
                let p = ped()?;
                call(f.set_entity_invincible, &[p[0], p[1], u64::from(on)]);
                mark(dirty::INVINCIBLE, on);
                format!("invincible: {on}")
            }
            Ask::NoRagdoll(on) => {
                let p = ped()?;
                // The native's "can ragdoll": the opposite.
                call(f.set_ped_can_ragdoll, &[p[0], p[1], u64::from(!on)]);
                mark(dirty::NO_RAGDOLL, on);
                format!("never falls over: {on}")
            }
            Ask::InfiniteAmmo(on) => {
                let p = ped()?;
                call(f.set_ped_infinite_ammo_clip, &[p[0], p[1], u64::from(on)]);
                mark(dirty::INFINITE_AMMO, on);
                format!("infinite ammo: {on}")
            }
            Ask::Where => where_now(f).ok_or("no player")?,
            Ask::Teleport => {
                if f.is_waypoint_active == 0 || f.get_waypoint_coords == 0 {
                    return Err("the waypoint's natives are missing");
                }
                if !yes(call(f.is_waypoint_active, &[])) {
                    return Err("no waypoint on the map");
                }
                let (x, y, z) = place_of(call(f.get_waypoint_coords, &[]));
                start_trip(f, x, y, None, z, None)?;
                format!("teleport to the waypoint at {x:.1} {y:.1} started (its height {z:.1})")
            }
            Ask::SceneSave(slot) => {
                let scene = scene_now(f)?;
                let path = scenes_path()?;
                let text = std::fs::read_to_string(&path).unwrap_or_default();
                std::fs::write(&path, with_scene(&text, slot, &scene)).map_err(|_| "world_scenes.ini not written")?;
                format!("saved {}", scene_line(slot, &scene))
            }
            Ask::SceneLoad(slot) => {
                let text = std::fs::read_to_string(scenes_path()?).map_err(|_| "no world_scenes.ini yet")?;
                let s = scene_in(&text, slot).ok_or("that slot is empty")?;
                call(f.set_clock_time, &[s.hour as u64, s.minute as u64, s.second as u64, TRUE]);
                call(f.pause_clock, &[TRUE]);
                mark(dirty::CLOCK_PAUSED, true);
                if s.weather_from != 0 && f.set_curr_weather_state != 0 {
                    let (from, to) = (u64::from(s.weather_from), u64::from(s.weather_to));
                    call(f.set_curr_weather_state, &[from, to, f32_cell(s.blend), TRUE]);
                    call(f.set_weather_type_frozen, &[TRUE]);
                    mark(dirty::WEATHER | dirty::WEATHER_FROZEN, true);
                }
                start_trip(f, s.x, s.y, Some(s.z), s.z, Some(s.heading))?;
                format!("loading {}", scene_line(slot, &s))
            }
            Ask::Population(Some(by)) => {
                if by > 1.0 {
                    if f.density_cap != 0 && CAP_WAS.load(Ordering::Relaxed) == NONE {
                        // The cap's f32 in the image (`rip_target`), read
                        // where its own store writes it.
                        let was = std::ptr::read_volatile(f.density_cap as *const f32);
                        CAP_WAS.store(was.to_bits(), Ordering::Relaxed);
                    }
                    call(f.set_vehicle_density_cap, &[f32_cell(by)]);
                } else {
                    cap_back(f);
                }
                POPULATION.store(by.to_bits(), Ordering::Relaxed);
                PENDING.store(true, Ordering::Release);
                mark(dirty::POPULATION, true);
                format!("population held at {by}x")
            }
            Ask::Population(None) => {
                POPULATION.store(NONE, Ordering::Relaxed);
                cap_back(f);
                mark(dirty::POPULATION, false);
                "the game's own population back".to_owned()
            }
            Ask::Wind(by) => {
                call(f.set_wind_speed, &[f32_cell(by.unwrap_or(-1.0))]);
                mark(dirty::WIND, by.is_some());
                match by {
                    Some(v) => format!("wind held at {v} m/s"),
                    None => "the game's own wind back".to_owned(),
                }
            }
            Ask::Puddles(level) => {
                match level {
                    Some(v) => call(f.set_puddle_level_override, &[f32_cell(v)]),
                    None => call(f.clear_puddle_level_override, &[]),
                };
                mark(dirty::PUDDLES, level.is_some());
                match level {
                    Some(v) => format!("puddles held at {v}"),
                    None => "the game's own puddles back".to_owned(),
                }
            }
            Ask::Waves(scale) => {
                let s = scale.unwrap_or(-1).clamp(-1, 12);
                call(f.override_ocean_beaufort_scale, &[u64::from(s as u32), 0]);
                mark(dirty::WAVES, scale.is_some());
                match scale {
                    Some(v) => format!("ocean held at Beaufort {v}"),
                    None => "the game's own ocean back".to_owned(),
                }
            }
            Ask::Lightning => {
                call(f.force_lightning_flash, &[]);
                "a lightning flash".to_owned()
            }
            Ask::DryNow => {
                call(f.remove_wetness, &[]);
                "everything dried".to_owned()
            }
            Ask::ClearPostFx => {
                call(f.clear_timecycle_modifier, &[]);
                "the post-effect modifier cleared".to_owned()
            }
            Ask::Restore => {
                let d = DIRTY.load(Ordering::Relaxed);
                let undo = [
                    (dirty::WEATHER, Ask::Weather(None)),
                    (dirty::WEATHER_FROZEN, Ask::WeatherFrozen(false)),
                    (dirty::CLOCK_PAUSED, Ask::ClockPaused(false)),
                    (dirty::TIME_SCALE, Ask::TimeScale(1.0)),
                    (dirty::POPULATION, Ask::Population(None)),
                    (dirty::WIND, Ask::Wind(None)),
                    (dirty::PUDDLES, Ask::Puddles(None)),
                    (dirty::WAVES, Ask::Waves(None)),
                    (dirty::INVINCIBLE, Ask::Invincible(false)),
                    (dirty::NO_RAGDOLL, Ask::NoRagdoll(false)),
                    (dirty::INFINITE_AMMO, Ask::InfiniteAmmo(false)),
                    (dirty::INFINITE_STAMINA, Ask::InfiniteStamina(false)),
                    (dirty::NEVER_WANTED, Ask::NeverWanted(false)),
                    (dirty::SEATBELT, Ask::Seatbelt(false)),
                    (dirty::VEHICLE_INVINCIBLE, Ask::VehicleInvincible(false)),
                    (dirty::BULLETPROOF_TYRES, Ask::BulletproofTyres(false)),
                ];
                let mut done = Vec::new();
                for (bit, ask) in undo {
                    // The weather given back unfreezes it too.
                    if d & bit == 0 || (bit == dirty::WEATHER_FROZEN && d & dirty::WEATHER != 0) {
                        continue;
                    }
                    done.push(match run(f, ask) {
                        Ok(what) => what,
                        Err(why) => format!("{ask:?} not done: {why}"),
                    });
                }
                if done.is_empty() { "nothing to restore".to_owned() } else { format!("restored: {}", done.join("; ")) }
            }
        })
    }
}

/// The vehicle a spawn made, the closest to the player: as the player's
/// own, not a cheat's: doors unlocked (for the player too), not stolen,
/// and no wanted level for taking it.
///
/// # Safety
/// As [`call`], with the handlers of `f`.
unsafe fn clean_spawned(f: &Found) -> Result<String, &'static str> {
    if f.get_entity_coords == 0 || f.get_closest_vehicle == 0 {
        return Err("the natives that find it are missing");
    }
    // SAFETY: as this function's contract, each call with its native's
    // arguments.
    unsafe {
        let p = entity(call(f.player_ped_id, &[])).ok_or("no player")?;
        let here = call(f.get_entity_coords, &[p[0], p[1], 1]);
        let near = call(f.get_closest_vehicle, &[here[0], here[1], u64::from(CLEAN_RADIUS.to_bits()), 0, 0]);
        let v = entity(near).ok_or("no vehicle near the player")?;
        call(f.set_vehicle_doors_locked, &[v[0], v[1], 1]);
        call(f.set_vehicle_doors_locked_for_ped, &[v[0], v[1], p[0], p[1], 0]);
        call(f.set_vehicle_is_stolen, &[v[0], v[1], 0]);
        call(f.set_vehicle_influences_wanted_level, &[v[0], v[1], 0]);
    }
    Ok("spawned vehicle unlocked, not stolen, no wanted level".to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_hash_as_the_title_does() {
        assert_eq!(joaat("extrasunny"), 0x97AA_0A79);
        assert_eq!(joaat("clear"), 0x36A8_3D84);
        assert_eq!(joaat("RAIN"), joaat("rain"));
    }

    /// Keys the title's spawn takes, from VISE's list of verified ones.
    #[test]
    fn model_keys_are_the_titles() {
        assert_eq!(model_key("banshee"), 0x4892_BE1F_9E76_DE37);
        assert_eq!(model_key("cheetah2"), 0xA7F6_AF9F_0637_077C);
        assert_eq!(model_key("sandking_4dr"), 0x5414_B212_485D_F7C9);
        assert_eq!(model_key("trailergooseneck"), 0x524E_E43F_2896_3650);
        assert_eq!(model_key("Rhino"), 0x833F_7939_ECB6_A4E3);
    }

    #[test]
    fn a_menu_choice_is_queued_as_its_ask() {
        from_menu(World::Clock, Some(4.0));
        from_menu(World::Clock, None);
        from_menu(World::NoRagdoll, Some(1.0));
        from_menu(World::Weather, None);
        from_menu(World::SceneLoad, Some(2.0));
        from_menu(World::SceneSave, Some(9.0));
        from_menu(World::Population, Some(0.0));
        from_menu(World::Population, None);
        from_menu(World::Waves, Some(2.0));
        from_menu(World::Effects, Some(1.0));
        let asks: Vec<Ask> = QUEUE.lock().unwrap().drain(..).collect();
        assert_eq!(
            asks,
            [
                Ask::ClockShift(1),
                Ask::NoRagdoll(true),
                Ask::Weather(None),
                Ask::SceneLoad(2),
                Ask::Population(Some(0.0)),
                Ask::Population(None),
                Ask::Waves(Some(12)),
                Ask::DryNow,
            ]
        );
    }

    #[test]
    fn a_scene_goes_to_its_slot_and_back() {
        let a = Scene {
            x: -1234.5678,
            y: 98.765,
            z: 12.25,
            heading: 271.5,
            hour: 18,
            minute: 30,
            second: 5,
            weather_from: joaat("rain"),
            weather_to: joaat("clear"),
            blend: 0.375,
        };
        let b = Scene { x: 1.0, hour: 6, weather_from: 0, weather_to: 0, blend: 0.0, ..a };
        let text = with_scene("", 1, &a);
        assert!(text.starts_with(';'));
        let text = with_scene(&text, 3, &b);
        assert_eq!(scene_in(&text, 1), Some(a));
        assert_eq!(scene_in(&text, 3), Some(b));
        assert_eq!(scene_in(&text, 0), None);
        // A slot saved again is replaced, the others kept.
        let text = with_scene(&text, 1, &b);
        assert_eq!(scene_in(&text, 1), Some(b));
        assert_eq!(scene_in(&text, 3), Some(b));
        assert_eq!(text.lines().filter(|l| l.starts_with("scene")).count(), 2);
        assert_eq!(parse_scene("scene5 = 1 2 3 4 5 6 7 0x0 0x0 0"), None);
        assert_eq!(parse_scene("scene1 = 1 2 3"), None);
        assert_eq!(parse_scene("scene1 = NaN 2 3 4 5 6 7 0x0 0x0 0"), None);
    }

    #[test]
    fn a_place_is_two_cells() {
        let [a, b] = place_cells(1.5, -2.0, 3.25);
        assert_eq!(place_of([a, b, 0, 0]), (1.5, -2.0, 3.25));
    }

    /// The cap _SET_VEHICLE_DENSITY_MULTIPLIER_CAP writes first, as its
    /// store in build 1.0.2.1 points (VISE 0.4.0 has it at 0x0A4A7D1C too).
    #[test]
    fn the_density_cap_is_where_its_store_points() {
        let f = Function { rva: 0x310_9200, entry: &[0xC5, 0xFA, 0x11, 0x05, 0x14, 0xEB, 0x39, 0x07, 0xC3], rip_relative: &[4] };
        assert_eq!(rip_target(0x310_9200, &f), 0xA4A_7D1C);
        assert_eq!(rip_target(0, &f), 0);
    }
}

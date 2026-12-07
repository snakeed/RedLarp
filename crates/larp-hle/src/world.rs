//! The game's weather from the menu (`larp_game::settings::Target::Weather`),
//! by the title's own script natives (`larp_game::hooks::WorldNatives`).
//!
//! The menu only leaves a request ([`ask_weather`]); the title's update
//! thread takes it at the start of its next in-game tick ([`tick`], from
//! `apps/larp` `hooks.rs` `ingame_ticking`) and calls the natives there, the
//! thread the title's scripts call them from. With nothing asked a tick
//! costs one atomic load.

use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering};

use larp_game::hooks::{Function, WorldNatives};

/// How long a weather change takes, in seconds (as the title's scripts ask).
const TRANSITION_SECONDS: f32 = 5.0;

/// No request.
const NONE: u64 = 0;
/// The title's own weather back.
const DYNAMIC: u64 = 1;
/// A weather type: this bit and the name's hash in the low 32 bits.
const WEATHER: u64 = 1 << 32;

static ASKED: AtomicU64 = AtomicU64::new(NONE);

/// The handlers' addresses, 0 where this build has none or its entry
/// differs from the table's.
static SET_WEATHER_TYPE: AtomicUsize = AtomicUsize::new(0);
static CLEAR_OVERRIDE_WEATHER: AtomicUsize = AtomicUsize::new(0);
static CLEAR_WEATHER_TYPE_PERSIST: AtomicUsize = AtomicUsize::new(0);
static SET_WEATHER_TYPE_FROZEN: AtomicUsize = AtomicUsize::new(0);

/// The title's hash of a name (Jenkins one-at-a-time, lower case).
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

/// The handler of `f` in the image at `base`, if its first bytes are the
/// table's.
///
/// # Safety
/// The image is mapped at `base` and `f` lies in it.
unsafe fn found(base: usize, f: &Function) -> usize {
    let at = base + f.rva;
    // SAFETY: by the contract, readable code of the image.
    let bytes = unsafe { std::slice::from_raw_parts(at as *const u8, f.entry.len()) };
    if bytes == f.entry { at } else { 0 }
}

/// Finds the natives in the image at `base` (`apps/larp` `hooks.rs`).
///
/// # Safety
/// The table is for this exact image (its hash), mapped at `base`.
pub unsafe fn install(base: usize, natives: &WorldNatives) {
    let places = [
        ("MISC::SET_WEATHER_TYPE", &natives.set_weather_type, &SET_WEATHER_TYPE),
        ("MISC::CLEAR_OVERRIDE_WEATHER", &natives.clear_override_weather, &CLEAR_OVERRIDE_WEATHER),
        ("MISC::CLEAR_WEATHER_TYPE_PERSIST", &natives.clear_weather_type_persist, &CLEAR_WEATHER_TYPE_PERSIST),
        ("MISC::_SET_WEATHER_TYPE_FROZEN", &natives.set_weather_type_frozen, &SET_WEATHER_TYPE_FROZEN),
    ];
    for (name, f, slot) in places {
        // SAFETY: the caller's image.
        let at = unsafe { found(base, f) };
        if at == 0 {
            tracing::warn!("world: {name} at title+{:#x} is not the expected code; the weather option does nothing", f.rva);
        }
        slot.store(at, Ordering::Release);
    }
}

/// Whether the weather can be set in this build.
pub fn available() -> bool {
    SET_WEATHER_TYPE.load(Ordering::Acquire) != 0
}

/// Asks for a weather type by name, or `None` for the title's own weather
/// back; taken at the next in-game tick (the last request wins).
pub fn ask_weather(name: Option<&str>) {
    let request = match name {
        Some(name) => WEATHER | u64::from(joaat(name)),
        None => DYNAMIC,
    };
    ASKED.store(request, Ordering::Release);
}

/// A line for the menu: empty, or why the option does nothing.
pub fn status() -> String {
    if available() {
        String::new()
    } else {
        "not available in this game build".to_owned()
    }
}

/// The context a native's handler takes.
#[repr(C)]
struct Context {
    args: *mut u64,
    result: *mut u64,
    count: i32,
    /// Room for what other handlers keep after the count; none of these
    /// reads it.
    rest: [u64; 12],
}

/// Calls the handler at `at` with `args`.
///
/// # Safety
/// `at` is a native's handler that takes at most `args.len()` cells, on
/// the title's update thread.
unsafe fn call(at: usize, args: &mut [u64]) {
    let mut result = [0u64; 4];
    let mut context = Context {
        args: args.as_mut_ptr(),
        result: result.as_mut_ptr(),
        count: args.len() as i32,
        rest: [0; 12],
    };
    // SAFETY: by the contract, a handler of this type.
    let handler: extern "system" fn(*mut Context) = unsafe { std::mem::transmute(at) };
    handler(&mut context);
}

/// At the start of an in-game tick, on the title's update thread: the
/// request, if any.
pub fn tick() {
    if ASKED.load(Ordering::Relaxed) == NONE {
        return;
    }
    let request = ASKED.swap(NONE, Ordering::Acquire);
    let set = SET_WEATHER_TYPE.load(Ordering::Acquire);
    if set == 0 {
        return;
    }
    if request & WEATHER != 0 {
        let hash = request & 0xFFFF_FFFF;
        // hash, at once, persist, transition, seconds, two flags off (as
        // the title's scripts pass them for a timed change).
        let mut args = [hash, 0, 1, 1, u64::from(TRANSITION_SECONDS.to_bits()), 0, 0];
        // SAFETY: the handler found by `install`, on the update thread.
        unsafe { call(set, &mut args) };
        tracing::info!("world: weather {hash:#010x} asked ({TRANSITION_SECONDS} s)");
    } else if request == DYNAMIC {
        for slot in [&CLEAR_OVERRIDE_WEATHER, &CLEAR_WEATHER_TYPE_PERSIST] {
            let at = slot.load(Ordering::Acquire);
            if at != 0 {
                // SAFETY: as above; no arguments.
                unsafe { call(at, &mut [0]) };
            }
        }
        let frozen = SET_WEATHER_TYPE_FROZEN.load(Ordering::Acquire);
        if frozen != 0 {
            // SAFETY: as above; one bool, off.
            unsafe { call(frozen, &mut [0]) };
        }
        tracing::info!("world: the game's own weather back");
    }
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

    #[test]
    fn a_request_keeps_its_hash() {
        ask_weather(Some("snow"));
        assert_eq!(ASKED.swap(NONE, Ordering::Relaxed), WEATHER | u64::from(joaat("snow")));
        ask_weather(None);
        assert_eq!(ASKED.swap(NONE, Ordering::Relaxed), DYNAMIC);
    }
}

//! Which of the host's processors the title runs on.
//!
//! The console is uniform: eight cores of one kind with two hardware
//! threads each, seven of them the title's, which are the fourteen
//! processors its masks count. The title places its threads by those
//! numbers with `SetThreadGroupAffinity`, its only placement call (the five
//! recording threads share 8 to 12). On the console that only keeps groups
//! of threads apart; it says nothing about which of a host's cores are the
//! better ones, and a host has kinds: cores with a larger shared cache, or
//! cores of a faster class.
//!
//! `LARP_CORES` says what is done:
//! - `fast`, the default: the threads that run the title are bound to the
//!   host's better cores ([`better`]), with the layer's threads that do a
//!   frame's work beside them, and the title's masks are not passed on: the
//!   host's scheduler spreads those threads over those cores. Every other
//!   thread runs on all the processors the process was started with, so
//!   that compiles and writes do not take processors from the title's
//!   threads while the others idle: the layer's pipeline workers, its
//!   writers and watchers, the emulated console units (storage, XMA), and
//!   the host libraries' threads (the host D3D12's, the card driver's, the
//!   host's thread pool). The process itself is not bound: a thread's mask
//!   must lie inside its process's. A new thread starts with its process's
//!   mask, not its creator's (on Windows; Wine's server does the same), so
//!   each thread is bound by itself, before it runs anything of its own:
//!   - the title's main thread first thing (`spawn_main`'s start, [`title_thread`]);
//!   - every thread a title image creates: the title's `CreateThread` is
//!     this module's, which creates it suspended and binds it ([`CreateThread`]);
//!   - the layer's threads that run title code (the task queues' workers,
//!     delayed deliveries and completions, input callbacks, suspend
//!     routines) as each starts ([`title_thread`]);
//!   - the layer's frame threads as each starts (`larp_gpu::on_frame_thread`).
//!
//!   A mask a title image gives a thread with `SetThreadAffinityMask` (the
//!   video library's, for its own threads: one console processor) is not
//!   passed on either ([`SetThreadAffinityMask`]): it would take the thread
//!   off those cores, or put it on one processor of them.
//!
//!   A thread the card driver starts from the host's own side under Proton
//!   is not a Windows thread: it takes its creator's mask (Linux), which is
//!   all of the process's processors unless a bound thread created it. A host
//!   whose cores are all alike to the process binds nothing. A CPU whose
//!   fastest cores sit under several third-level caches of one size (a
//!   symmetric multi-CCD part) counts as all alike: binding the title to one
//!   CCD gave more long frames while streaming (#1802).
//! - `ccd`: as `fast`, but on such a CPU the title's threads are bound to the
//!   first CCD that holds all of the console's processors (the placement of
//!   #1223, for CPU-bound runs that gain from one shared cache).
//! - `title`: the process is not bound, and a mask of console processors is
//!   translated: each console processor is one host core, taken in the
//!   host's order, and the thread may run on every hardware thread of the
//!   cores its mask names. (The call as it was put the five recording
//!   threads on two cores and a half on Windows, which numbers a core's two
//!   hardware threads next to each other: the other hardware thread of a
//!   recording thread's core busy for 76 to 84% of its running time, kernel
//!   traces.) A host that cannot give each console processor
//!   a core of its own gets no placement.
//! - `free`: nothing is bound and no mask is passed on.
#![allow(non_snake_case)]
// Title code calls this through its import table, passing pointers the real
// API would trust.
#![allow(clippy::not_unsafe_ptr_arg_deref)]

use std::ffi::c_void;
use std::sync::atomic::AtomicU64;
use std::sync::atomic::Ordering::Relaxed;
use std::sync::{Mutex, OnceLock};

use crate::modules::files::host;
use crate::{HleModule, hle_export};

/// `GROUP_AFFINITY`.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct GroupAffinity {
    mask: usize,
    group: u16,
    reserved: [u16; 3],
}

/// Processors the console gives a title, numbered from 0.
const CONSOLE_PROCESSORS: usize = 14;

/// Why the host has no core for each console processor.
#[derive(Clone, Copy)]
enum NoCores {
    /// The host would not describe its cores.
    NotTold,
    /// Its processors are in more than one group: a thread's mask names
    /// processors of one group only.
    Groups,
    /// It has this many cores of its fastest kind, fewer than the console
    /// has processors.
    Few(usize),
}

/// The host's cores of its fastest kind in the host's order, as the mask of
/// each core's processors: the first [`CONSOLE_PROCESSORS`] of them, one
/// for each console processor.
fn cores() -> &'static Result<[u64; CONSOLE_PROCESSORS], NoCores> {
    static CORES: OnceLock<Result<[u64; CONSOLE_PROCESSORS], NoCores>> = OnceLock::new();
    CORES.get_or_init(|| {
        let cores = host_cores();
        match &cores {
            Ok(cores) => tracing::info!(
                "thread placement: a console processor is a host core; console processors 0 to {} are the host's \
                 processors {}",
                CONSOLE_PROCESSORS - 1,
                cores.iter().map(|&core| listed(core)).collect::<Vec<_>>().join(", ")
            ),
            Err(why) => tracing::info!(
                "thread placement: the host has no core for each of the console's {CONSOLE_PROCESSORS} processors \
                 ({}); the title's placement of its threads is not passed on",
                match why {
                    NoCores::NotTold => "it would not describe its cores".to_owned(),
                    NoCores::Groups => "its processors are in more than one group".to_owned(),
                    NoCores::Few(cores) => format!("it has {cores} cores of its fastest kind"),
                }
            ),
        }
        cores
    })
}

/// `RelationProcessorCore`.
const CORE: u32 = 0;
/// `RelationCache`.
const CACHE: u32 = 2;

/// The host's description of itself by `relation`
/// (`GetLogicalProcessorInformationEx`): of each entry, its bytes.
fn described(relation: u32) -> Option<Vec<Vec<u8>>> {
    let describe = host!("kernel32.dll", "GetLogicalProcessorInformationEx": extern "system" fn(u32, *mut u8, *mut u32) -> i32);
    let mut len = 0u32;
    describe(relation, std::ptr::null_mut(), &mut len);
    // (In 8-byte words: the entries hold 8-byte masks.)
    let mut words = vec![0u64; (len as usize).div_ceil(8)];
    if len == 0 || describe(relation, words.as_mut_ptr().cast(), &mut len) == 0 {
        return None;
    }
    let bytes: Vec<u8> = words.iter().flat_map(|w| w.to_le_bytes()).take(len as usize).collect();
    let mut entries = Vec::new();
    let mut at = 0;
    while at + 8 <= bytes.len() {
        let size = word(&bytes, at + 4, 4) as usize;
        if size < 8 || at + size > bytes.len() {
            return None;
        }
        if word(&bytes, at, 4) as u32 == relation {
            entries.push(bytes[at..at + size].to_vec());
        }
        at += size;
    }
    Some(entries)
}

/// The `n` bytes of `bytes` at `at` as a number.
fn word(bytes: &[u8], at: usize, n: usize) -> u64 {
    bytes[at..at + n].iter().rev().fold(0u64, |v, &b| v << 8 | u64::from(b))
}

/// The host's cores: of each, its efficiency class and its processors.
fn classed_cores() -> Result<Vec<(u8, u64)>, NoCores> {
    /// A `SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX` of a core with one group:
    /// relationship and size, flags, efficiency class, 20 reserved bytes,
    /// the group count at 30, the group's mask at 32 and its number at 40.
    const ENTRY: usize = 48;
    let mut found = Vec::new();
    for entry in described(CORE).ok_or(NoCores::NotTold)? {
        if entry.len() < ENTRY {
            return Err(NoCores::NotTold);
        }
        if word(&entry, 30, 2) != 1 || word(&entry, 40, 2) != 0 {
            return Err(NoCores::Groups);
        }
        found.push((entry[9], word(&entry, 32, 8)));
    }
    Ok(found)
}

/// The processors under the largest L3 cache(s), restricted to the fastest core class.
///
/// On symmetric multi-CCD CPUs the equally sized L3 domains are unioned (the
/// cores are all alike), unless `one_domain` (`LARP_CORES=ccd`): then the
/// lowest-numbered domain is picked when it can provide all console
/// processors; otherwise the union is kept.
fn largest_cache_mask(caches: &[(u64, u64)], fast: u64, one_domain: bool) -> u64 {
    let largest = caches
        .iter()
        .filter(|(_, mask)| *mask & fast != 0)
        .map(|(size, _)| *size)
        .max();
    let Some(largest) = largest else {
        return 0;
    };
    let mut masks: Vec<u64> = caches
        .iter()
        .filter(|(size, mask)| *size == largest && *mask & fast != 0)
        .map(|(_, mask)| *mask & fast)
        .collect();
    masks.sort_unstable();
    masks.dedup();
    masks.sort_unstable_by_key(|mask| mask.trailing_zeros());
    if one_domain
        && masks.len() > 1
        && let Some(mask) = masks
            .iter()
            .copied()
            .find(|mask| mask.count_ones() >= CONSOLE_PROCESSORS as u32)
    {
        return mask;
    }
    masks.into_iter().fold(0, |all, mask| all | mask)
}

/// The host's better cores, as a mask of their processors: of its cores of
/// the fastest class, those under the largest third-level cache where cache
/// sizes differ (or, with `LARP_CORES=ccd`, one sufficiently large domain
/// when equal-sized L3 caches span multiple CCDs); otherwise all of that class. `None` where the host
/// does not describe its cores or has several processor groups.
fn better() -> Option<u64> {
    /// A cache's entry: its level at 8, its size at 12, its processors'
    /// mask at 40 and their group at 48.
    const ENTRY: usize = 56;
    let cores = classed_cores().ok()?;
    let fastest = cores.iter().map(|core| core.0).max()?;
    let fast = cores.iter().filter(|core| core.0 == fastest).fold(0, |all, core| all | core.1);
    // (size, the processors under it) of each third-level cache over them.
    let caches: Vec<(u64, u64)> = described(CACHE)
        .unwrap_or_default()
        .iter()
        .filter(|entry| entry.len() >= ENTRY && entry[8] == 3 && word(entry, 48, 2) == 0)
        .map(|entry| (word(entry, 12, 4), word(entry, 40, 8)))
        .filter(|cache| cache.1 & fast != 0)
        .collect();
    let under = largest_cache_mask(&caches, fast, mode() == Mode::Ccd);
    Some(if under & fast != 0 { under & fast } else { fast })
}

/// What `LARP_CORES` asks for (the module's text).
#[derive(Clone, Copy, Debug, PartialEq)]
enum Mode {
    Fast,
    /// `fast`, with one CCD picked on a symmetric multi-CCD CPU.
    Ccd,
    Title,
    Free,
}

/// The mode, read when first asked ([`start`]).
fn mode() -> Mode {
    static MODE: OnceLock<Mode> = OnceLock::new();
    *MODE.get_or_init(|| {
        let mode = parse_mode(std::env::var_os("LARP_CORES").as_deref());
        if mode == Mode::Free {
            tracing::info!("thread placement: LARP_CORES=free; nothing is bound");
        }
        mode
    })
}

/// `LARP_CORES` (`fast`, `title` or `free`), as [`larp_core::switch::word`]
/// reads it: anything else is [`Mode::Fast`].
fn parse_mode(value: Option<&std::ffi::OsStr>) -> Mode {
    match larp_core::switch::word_in("LARP_CORES", value, &["fast", "ccd", "title", "free"]) {
        Some("ccd") => Mode::Ccd,
        Some("title") => Mode::Title,
        Some("free") => Mode::Free,
        _ => Mode::Fast,
    }
}

/// Reads the mode and, in [`Mode::Fast`], which processors threads are
/// bound to, and has the layer's frame threads bound as they start. Called
/// once, before any title code runs.
pub fn start() {
    if bound_to().is_some() {
        larp_gpu::on_frame_thread(frame_thread);
        #[cfg(feature = "diagnostics")]
        larp_gpu::on_report(report);
    }
    boost_start();
    rec_start();
}

/// The processors the title's threads and the layer's frame threads are
/// bound to (the module's text): in [`Mode::Fast`] the host's better cores
/// within the process's processors, where they are fewer than those;
/// otherwise none, and nothing is bound.
fn bound_to() -> Option<usize> {
    static BOUND: OnceLock<Option<usize>> = OnceLock::new();
    *BOUND.get_or_init(|| if matches!(mode(), Mode::Fast | Mode::Ccd) { chosen() } else { None })
}

fn chosen() -> Option<usize> {
    let process = host!("kernel32.dll", "GetCurrentProcess": extern "system" fn() -> *mut c_void)();
    let get = host!("kernel32.dll", "GetProcessAffinityMask": extern "system" fn(*mut c_void, *mut usize, *mut usize) -> i32);
    let (mut allowed, mut system) = (0usize, 0usize);
    if get(process, &mut allowed, &mut system) == 0 {
        tracing::warn!("thread placement: the host would not say the process's processors; nothing is bound");
        return None;
    }
    let Some(better) = better() else {
        tracing::info!("thread placement: the host does not describe its cores in one group; nothing is bound");
        return None;
    };
    // (Inside what the process was started with.)
    let wanted = better & allowed as u64;
    if wanted == 0 || wanted == allowed as u64 {
        tracing::info!(
            processors = listed(allowed as u64),
            "thread placement: the host's cores are all alike to the process; nothing is bound"
        );
        return None;
    }
    tracing::info!(
        bound = listed(wanted),
        free = listed(allowed as u64),
        "thread placement: the title's threads and the layer's frame threads are bound to the host's better cores \
         as each starts; every other thread (pipeline compiles, the layer's writers, storage and XMA, the host \
         libraries' threads) runs on all of the process's processors"
    );
    Some(wanted as usize)
}

/// Whose a bound thread is.
#[derive(Clone, Copy)]
enum Side {
    Title,
    Layer,
}

/// Threads bound so far: the title's, the layer's frame threads; and binds
/// the host refused.
static BOUND_THREADS: [AtomicU64; 3] = [const { AtomicU64::new(0) }; 3];

/// Binds `thread` to [`bound_to`]'s processors, if any.
fn bind(thread: *mut c_void, side: Side) {
    let Some(mask) = bound_to() else { return };
    let set = host!("kernel32.dll", "SetThreadAffinityMask": extern "system" fn(*mut c_void, usize) -> usize);
    if set(thread, mask) == 0 {
        if BOUND_THREADS[2].fetch_add(1, Relaxed) == 0 {
            tracing::warn!(
                error = %std::io::Error::last_os_error(),
                "thread placement: the host refused to bind a thread; it runs on all of the process's processors"
            );
        }
        return;
    }
    BOUND_THREADS[side as usize].fetch_add(1, Relaxed);
}

fn current_thread() -> *mut c_void {
    host!("kernel32.dll", "GetCurrentThread": extern "system" fn() -> *mut c_void)()
}

/// Binds the calling thread, one that runs title code, where the title's
/// threads run (the module's text), and gives it [`Denormals::All`]'s float
/// mode. Called first by such a thread.
pub fn title_thread() {
    if denormals() == Denormals::All {
        flush_denormals();
    }
    bind(current_thread(), Side::Title);
}

/// Where MXCSR's flush-to-zero and denormals-are-zero bits are set
/// (`LARP_DENORMALS`). Subnormal floats cost x86 cores a microcode assist
/// of a hundred-odd cycles each; audio that decays to silence makes runs
/// of them.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Denormals {
    /// `keep`: no thread's mode changes.
    Keep,
    /// The default: the layer's own audio threads (the XMA decoder).
    Audio,
    /// `all`: those and every thread that runs title code too.
    All,
}

/// [`Denormals`] from `LARP_DENORMALS`, read once.
pub fn denormals() -> Denormals {
    static MODE: OnceLock<Denormals> = OnceLock::new();
    *MODE.get_or_init(|| {
        let asked = std::env::var("LARP_DENORMALS").ok();
        let mode = parse_denormals(asked.as_deref());
        tracing::info!(
            mode = ?mode,
            "float mode: denormals flushed to zero on {} (LARP_DENORMALS=keep|audio|all)",
            match mode {
                Denormals::Keep => "no thread",
                Denormals::Audio => "the layer's audio threads",
                Denormals::All => "the audio threads and the title's threads",
            }
        );
        mode
    })
}

fn parse_denormals(asked: Option<&str>) -> Denormals {
    match asked.map(|v| v.trim().to_ascii_lowercase()).as_deref() {
        Some("keep" | "0" | "off") => Denormals::Keep,
        Some("all" | "title") => Denormals::All,
        _ => Denormals::Audio,
    }
}

/// MXCSR's flush-to-zero (results) and denormals-are-zero (inputs) bits.
#[cfg(target_arch = "x86_64")]
const FTZ_DAZ: u32 = 0x8000 | 0x0040;

/// Sets [`FTZ_DAZ`] on the calling thread, unless `LARP_DENORMALS=keep`.
/// The layer's audio threads call it first; title threads get it through
/// [`title_thread`] and [`CreateThread`] under [`Denormals::All`].
pub fn flush_denormals() {
    if denormals() == Denormals::Keep {
        return;
    }
    #[cfg(target_arch = "x86_64")]
    {
        let mut csr = 0u32;
        // SAFETY: reads and writes this thread's SSE control word; only the
        // two denormal bits change.
        unsafe {
            std::arch::asm!("stmxcsr [{}]", in(reg) &raw mut csr, options(nostack));
            csr |= FTZ_DAZ;
            std::arch::asm!("ldmxcsr [{}]", in(reg) &raw const csr, options(nostack));
        }
    }
}

/// A title thread's start routine and its parameter, for [`title_start`].
struct Start {
    start: extern "system" fn(*mut c_void) -> u32,
    parameter: *mut c_void,
}

/// Where a title image's new thread starts under [`Denormals::All`]: the
/// float mode first, then the title's own start routine.
extern "system" fn title_start(start: *mut c_void) -> u32 {
    // SAFETY: made by `CreateThread` below with `Box::into_raw`, for this
    // thread alone.
    let Start { start, parameter } = *unsafe { Box::from_raw(start.cast::<Start>()) };
    flush_denormals();
    start(parameter)
}

/// [`title_thread`] for a thread of the layer's that does a frame's work
/// (`larp_gpu::on_frame_thread`).
fn frame_thread() {
    bind(current_thread(), Side::Layer);
}

/// The report's line, when threads were bound since the last one.
#[cfg(feature = "diagnostics")]
fn report() {
    static SAID: Mutex<[u64; 3]> = Mutex::new([0; 3]);
    let now: [u64; 3] = std::array::from_fn(|i| BOUND_THREADS[i].load(Relaxed));
    let mut said = SAID.lock().unwrap_or_else(|e| e.into_inner());
    if *said == now {
        return;
    }
    *said = now;
    tracing::debug!(
        "thread placement: bound to the better cores so far: {} title threads, {} of the layer's frame threads; \
         {} binds refused",
        now[0],
        now[1],
        now[2]
    );
}

/// `CREATE_SUSPENDED`.
const CREATE_SUSPENDED: u32 = 4;

/// A title image's new thread, bound where the title's threads run (the
/// module's text) before it runs: created suspended, bound, then let go
/// unless the title asked for it suspended.
pub extern "system" fn CreateThread(
    attributes: *const c_void,
    stack: usize,
    start: *const c_void,
    parameter: *mut c_void,
    flags: u32,
    id: *mut u32,
) -> *mut c_void {
    let create = host!("kernel32.dll", "CreateThread": extern "system" fn(*const c_void, usize, *const c_void, *mut c_void, u32, *mut u32) -> *mut c_void);
    // Under `LARP_DENORMALS=all` the thread starts in `title_start`, which
    // sets the float mode and calls the title's routine.
    let wrapped = (!start.is_null() && denormals() == Denormals::All).then(|| {
        // SAFETY: the title passes a thread start routine with this signature.
        let routine = unsafe { std::mem::transmute::<*const c_void, extern "system" fn(*mut c_void) -> u32>(start) };
        Box::into_raw(Box::new(Start { start: routine, parameter }))
    });
    let (host_start, host_parameter) = match wrapped {
        Some(boxed) => (title_start as *const c_void, boxed.cast::<c_void>()),
        None => (start, parameter),
    };
    let bind_mask = bound_to();
    if bind_mask.is_none() && rec_mode() == RecMode::Off {
        let thread = create(attributes, stack, host_start, host_parameter, flags, id);
        if thread.is_null() {
            if let Some(boxed) = wrapped {
                // SAFETY: no thread was made to take it.
                drop(unsafe { Box::from_raw(boxed) });
            }
        }
        return thread;
    }
    let thread = create(attributes, stack, host_start, host_parameter, flags | CREATE_SUSPENDED, id);
    if thread.is_null() {
        if let Some(boxed) = wrapped {
            // SAFETY: no thread was made to take it.
            drop(unsafe { Box::from_raw(boxed) });
        }
        return thread;
    }
    rec_created(thread, start, parameter);
    if bind_mask.is_some() {
        bind(thread, Side::Title);
    }
    if flags & CREATE_SUSPENDED == 0 {
        host!("kernel32.dll", "ResumeThread": extern "system" fn(*mut c_void) -> u32)(thread);
    }
    thread
}

/// A title image's mask for a thread: in [`Mode::Fast`] not passed on (the
/// module's text; the answer is the mask the thread is taken to have, the
/// better cores); in the other modes the host's call as it is.
pub extern "system" fn SetThreadAffinityMask(thread: *mut c_void, mask: usize) -> usize {
    static SAID: std::sync::Once = std::sync::Once::new();
    match bound_to() {
        Some(bound) => {
            SAID.call_once(|| {
                tracing::debug!(
                    asked = listed(mask as u64),
                    "thread placement: a title image places a thread with SetThreadAffinityMask; not passed on"
                )
            });
            bound
        }
        None => host!("kernel32.dll", "SetThreadAffinityMask": extern "system" fn(*mut c_void, usize) -> usize)(thread, mask),
    }
}

fn host_cores() -> Result<[u64; CONSOLE_PROCESSORS], NoCores> {
    // (efficiency class, the core's processors)
    let found = classed_cores()?;
    // On a host with two kinds of core, the faster kind (the higher class).
    let fastest = found.iter().map(|core| core.0).max().ok_or(NoCores::NotTold)?;
    let mut masks: Vec<u64> = found.iter().filter(|core| core.0 == fastest && core.1 != 0).map(|core| core.1).collect();
    masks.sort_unstable_by_key(|mask| mask.trailing_zeros());
    if masks.len() < CONSOLE_PROCESSORS {
        return Err(NoCores::Few(masks.len()));
    }
    Ok(std::array::from_fn(|k| masks[k]))
}

/// The processors of `mask` as text: "8-12", "0-7, 13".
fn listed(mask: u64) -> String {
    let mut out: Vec<String> = Vec::new();
    let mut n = 0;
    while n < 64 {
        if mask >> n & 1 == 0 {
            n += 1;
            continue;
        }
        let first = n;
        while n < 64 && mask >> n & 1 == 1 {
            n += 1;
        }
        out.push(if n - 1 == first { format!("{first}") } else { format!("{first}-{}", n - 1) });
    }
    out.join(", ")
}

/// What the layer does with a mask the title places a thread with, in
/// [`Mode::Title`].
enum Placed {
    /// A mask of console processors: these host processors.
    Host(u64),
    /// A mask of console processors on a host with no core for each: the
    /// thread is not placed.
    Dropped,
    /// Not console processors (no processor, or one past the console's:
    /// the title's mask of "all", which it makes from the host's own
    /// count): to the host as it is.
    AsItIs,
}

fn placed(mask: u64) -> Placed {
    if mask == 0 || mask >> CONSOLE_PROCESSORS != 0 {
        return Placed::AsItIs;
    }
    match cores() {
        Ok(cores) => Placed::Host(
            (0..CONSOLE_PROCESSORS).filter(|k| mask >> k & 1 == 1).fold(0, |host, k| host | cores[k]),
        ),
        Err(_) => Placed::Dropped,
    }
}

/// Says each mask of console processors the title places threads with once,
/// with what became of it.
fn said(mask: u64, host: Option<u64>, done: bool) {
    static SAID: Mutex<Vec<u64>> = Mutex::new(Vec::new());
    let mut said = SAID.lock().unwrap_or_else(|e| e.into_inner());
    if said.contains(&mask) {
        return;
    }
    said.push(mask);
    match host {
        Some(host) => tracing::debug!(
            console = listed(mask),
            host = listed(host),
            accepted = done,
            "thread placement: the title places a thread on console processors; it runs on the host's"
        ),
        None => tracing::debug!(console = listed(mask), "thread placement: the title places a thread on console processors; not passed on"),
    }
}

/// The title's placement of a thread: not passed on, or translated from the
/// console's processors to the host's, by the mode (the module's text).
pub extern "system" fn SetThreadGroupAffinity(
    thread: *mut c_void,
    affinity: *const GroupAffinity,
    previous: *mut GroupAffinity,
) -> i32 {
    let set = host!("kernel32.dll", "SetThreadGroupAffinity": extern "system" fn(*mut c_void, *const GroupAffinity, *mut GroupAffinity) -> i32);
    if affinity.is_null() {
        return set(thread, affinity, previous);
    }
    // SAFETY: the title passes a `GROUP_AFFINITY`.
    let asked = unsafe { affinity.read_unaligned() };
    let placed = if mode() == Mode::Title { placed(asked.mask as u64) } else { Placed::Dropped };
    match placed {
        Placed::AsItIs => set(thread, affinity, previous),
        Placed::Host(mask) => {
            // (The group as the title has it: it reads the thread's own
            // first, and the cores are all of group 0.)
            let host = GroupAffinity { mask: mask as usize, ..asked };
            let done = set(thread, &host, previous);
            said(asked.mask as u64, Some(mask), done != 0);
            done
        }
        Placed::Dropped => {
            said(asked.mask as u64, None, true);
            if previous.is_null() {
                return 1;
            }
            // What the thread has, as the call would have told it.
            let get = host!("kernel32.dll", "GetThreadGroupAffinity": extern "system" fn(*mut c_void, *mut GroupAffinity) -> i32);
            get(thread, previous)
        }
    }
}

/// What `LARP_PRIORITY_BOOST` asks for about the title's
/// `SetProcessPriorityBoost` (the title turns the host's wake boost off for
/// the whole process at its start, 0x1421b5cf7, so the layer's threads lose
/// it too): unset/`0`, passed on as asked; `report`, counted and said, passed
/// on as asked; `keep`, a call asking to turn the boost off is answered done
/// and not passed on (counted), so the boost stays on as on any Windows
/// process; a call asking it on is passed on.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Boost {
    Off,
    Report,
    Keep,
}

fn parse_boost_mode(value: Option<&str>) -> Boost {
    match value.map(str::trim) {
        None | Some("") | Some("0") => Boost::Off,
        Some("report") => Boost::Report,
        Some("keep") => Boost::Keep,
        Some(other) => {
            tracing::warn!("priority boost: LARP_PRIORITY_BOOST={other} is neither report nor keep; off");
            Boost::Off
        }
    }
}

fn boost_mode() -> Boost {
    static MODE: OnceLock<Boost> = OnceLock::new();
    *MODE.get_or_init(|| parse_boost_mode(std::env::var("LARP_PRIORITY_BOOST").ok().as_deref()))
}

fn boost_text() -> &'static str {
    match boost_mode() {
        Boost::Off => "unset",
        Boost::Report => "report",
        Boost::Keep => "keep",
    }
}

/// The title's `SetProcessPriorityBoost` calls: all, those asking the boost
/// off, those not passed on.
static BOOST_CALLS: [AtomicU64; 3] = [const { AtomicU64::new(0) }; 3];
/// What the title last asked: 0 nothing, 1 the boost on, 2 off.
static BOOST_ASKED: AtomicU64 = AtomicU64::new(0);

/// Whether this process's wake boost is off now (`None`: not told).
fn boost_now() -> Option<bool> {
    let process = host!("kernel32.dll", "GetCurrentProcess": extern "system" fn() -> *mut c_void)();
    let get = host!("kernel32.dll", "GetProcessPriorityBoost": extern "system" fn(*mut c_void, *mut i32) -> i32);
    let mut disabled = 0i32;
    (get(process, &mut disabled) != 0).then_some(disabled != 0)
}

fn boost_now_text() -> &'static str {
    match boost_now() {
        Some(true) => "off",
        Some(false) => "on",
        None => "not told",
    }
}

/// The title's `SetProcessPriorityBoost` ([`Boost`]). Ported from GIMZZY larp V4 (GPL-3.0-or-later).
pub extern "system" fn SetProcessPriorityBoost(process: *mut c_void, disable: i32) -> i32 {
    let set = host!("kernel32.dll", "SetProcessPriorityBoost": extern "system" fn(*mut c_void, i32) -> i32);
    let mode = boost_mode();
    if mode == Boost::Off {
        return set(process, disable);
    }
    BOOST_CALLS[0].fetch_add(1, Relaxed);
    if disable != 0 {
        BOOST_CALLS[1].fetch_add(1, Relaxed);
    }
    BOOST_ASKED.store(if disable != 0 { 2 } else { 1 }, Relaxed);
    let own = {
        let id = host!("kernel32.dll", "GetProcessId": extern "system" fn(*mut c_void) -> u32)(process);
        id != 0 && id == host!("kernel32.dll", "GetCurrentProcessId": extern "system" fn() -> u32)()
    };
    if disable != 0 && own && mode == Boost::Keep {
        BOOST_CALLS[2].fetch_add(1, Relaxed);
        tracing::info!(
            disable,
            own_process = own,
            calls = BOOST_CALLS[0].load(Relaxed),
            boost_now = boost_now_text(),
            "priority boost (LARP_PRIORITY_BOOST={}): the title's SetProcessPriorityBoost asks the wake boost off; \
             answered done, not passed on",
            boost_text()
        );
        return 1;
    }
    let done = set(process, disable);
    tracing::info!(
        disable,
        own_process = own,
        done,
        calls = BOOST_CALLS[0].load(Relaxed),
        boost_now = boost_now_text(),
        "priority boost (LARP_PRIORITY_BOOST={}): the title's SetProcessPriorityBoost, passed on as asked",
        boost_text()
    );
    done
}

/// Says `LARP_PRIORITY_BOOST`'s mode and has its line said at exit.
fn boost_start() {
    if boost_mode() == Boost::Off {
        return;
    }
    tracing::info!(
        "priority boost (LARP_PRIORITY_BOOST={}): {}; the process's wake boost is {} now; a line at each of the title's \
         calls and at exit",
        boost_text(),
        if boost_mode() == Boost::Keep {
            "the title's calls asking the wake boost off are answered done and not passed on"
        } else {
            "the title's calls are counted and passed on as asked"
        },
        boost_now_text()
    );
    unsafe extern "C" {
        fn atexit(f: extern "C" fn()) -> i32;
    }
    extern "C" fn at_crt_exit() {
        let _ = std::panic::catch_unwind(|| {
            tracing::info!(
                "priority boost (LARP_PRIORITY_BOOST={}, at exit): the title's SetProcessPriorityBoost calls {}, asking \
                 the boost off {}, not passed on {}; the process's wake boost is {} now",
                boost_text(),
                BOOST_CALLS[0].load(Relaxed),
                BOOST_CALLS[1].load(Relaxed),
                BOOST_CALLS[2].load(Relaxed),
                boost_now_text()
            )
        });
    }
    // SAFETY: registers a function of ours with the C runtime.
    unsafe { atexit(at_crt_exit) };
}

// ---------------------------------------------------------------------------
// `LARP_RECORD_PRIORITY=report|above|1|highest`: the title's render thread
// and recording threads at ABOVE_NORMAL (1) or the job pools' HIGHEST (2).
// Reduced from GIMZZY larp V4's `recordside.rs` (GPL-3.0-or-later): only its
// `priority` part, which needs no hybrid CPU. The title sets the job workers
// to HIGHEST (2) and the render/recording threads to ABOVE_NORMAL/NORMAL, so
// on a 4-core host the threads that record the frame lose the cores to pool
// jobs. Unset: nothing. Only for the known build (title+0x2215ea0 trampoline
// bytes checked).

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum RecMode {
    Off,
    Report,
    Above,
    Highest,
}

impl RecMode {
    fn target_priority(self) -> Option<i32> {
        match self {
            RecMode::Above => Some(REC_THREAD_PRIORITY_ABOVE_NORMAL),
            RecMode::Highest => Some(REC_THREAD_PRIORITY_HIGHEST),
            RecMode::Off | RecMode::Report => None,
        }
    }

    fn text(self) -> &'static str {
        match self {
            RecMode::Off => "0",
            RecMode::Report => "report",
            RecMode::Above => "above",
            RecMode::Highest => "1",
        }
    }
}

fn parse_rec_mode(value: Option<&str>) -> RecMode {
    match value.map(str::trim) {
        None | Some("") | Some("0") => RecMode::Off,
        Some("report") => RecMode::Report,
        Some("above") => RecMode::Above,
        Some("1") | Some("highest") => RecMode::Highest,
        Some(other) => {
            tracing::warn!("record priority: LARP_RECORD_PRIORITY={other} is not report, above, 1, or highest; off");
            RecMode::Off
        }
    }
}

fn rec_mode() -> RecMode {
    static MODE: OnceLock<RecMode> = OnceLock::new();
    *MODE.get_or_init(|| parse_rec_mode(std::env::var("LARP_RECORD_PRIORITY").ok().as_deref()))
}

const REC_TRAMPOLINE: usize = 0x2215ea0;
const REC_TRAMPOLINE_BYTES: [u8; 5] = [0x56, 0x48, 0x83, 0xec, 0x20];
const REC_RENDER: usize = 0x23cefb0;
const REC_RECORDER: usize = 0x43c4140;
const REC_THREAD_PRIORITY_ABOVE_NORMAL: i32 = 1;
const REC_THREAD_PRIORITY_HIGHEST: i32 = 2;

/// A title thread as made: `class` 1 render, 2 recorder, 0 any other
/// (kept only under `report`); `start` the address `CreateThread` was
/// given; `entry` the function the trampoline 0x2215ea0 runs, if it is one.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct RecThread {
    class: u8,
    start: usize,
    entry: Option<usize>,
}

impl RecThread {
    /// Where the thread came from, for the `report` lines: `title+0x…`
    /// inside the title's image, else the bare address.
    fn origin(&self, base: usize, size: usize) -> String {
        let at = |a: usize| if a >= base && a - base < size { format!("title+{:#x}", a - base) } else { format!("{a:#x}") };
        match self.entry {
            Some(e) => format!("entry {} via trampoline {}", at(e), at(self.start)),
            None => format!("start {}", at(self.start)),
        }
    }
}

/// Thread id → how it was made ([`RecThread`]).
static REC_THREADS: Mutex<Option<std::collections::HashMap<u32, RecThread>>> = Mutex::new(None);
static REC_SEEN: [AtomicU64; 3] = [const { AtomicU64::new(0) }; 3];
static REC_RAISED: AtomicU64 = AtomicU64::new(0);
static REC_ASKED: [AtomicU64; 3] = [const { AtomicU64::new(0) }; 3];
static REC_OTHER_REPORTED: AtomicU64 = AtomicU64::new(0);

fn rec_read<const N: usize>(at: usize) -> Option<[u8; N]> {
    if at == 0 {
        return None;
    }
    let process = host!("kernel32.dll", "GetCurrentProcess": extern "system" fn() -> *mut c_void)();
    let rpm = host!("kernel32.dll", "ReadProcessMemory": extern "system" fn(*mut c_void, *const c_void, *mut c_void, usize, *mut usize) -> i32);
    let mut buf = [0u8; N];
    let mut got = 0usize;
    (rpm(process, at as *const c_void, buf.as_mut_ptr().cast(), N, &mut got) != 0 && got == N).then_some(buf)
}

/// The image is the known build (checked once).
fn rec_known(base: usize) -> bool {
    static KNOWN: OnceLock<bool> = OnceLock::new();
    *KNOWN.get_or_init(|| {
        let ok = rec_read::<5>(base + REC_TRAMPOLINE) == Some(REC_TRAMPOLINE_BYTES);
        if ok {
            tracing::info!("record priority (LARP_RECORD_PRIORITY): the title's thread trampoline is as in the known build");
        } else {
            tracing::warn!("record priority (LARP_RECORD_PRIORITY): the title's thread trampoline has other bytes; nothing is changed");
        }
        ok
    })
}

/// Sorts a title thread at its creation, from the start it was given.
/// When `LARP_RECORD_PRIORITY` targets a priority (`above`/`1`/`highest`),
/// applies it immediately while the thread is still suspended.
fn rec_created(thread: *mut c_void, start: *const c_void, parameter: *mut c_void) {
    let mode = rec_mode();
    if mode == RecMode::Off {
        return;
    }
    let Some(base) = crate::runtime::main_image() else { return };
    // Only a thread made through the known trampoline has an entry to sort
    // by; under `report` every other one is kept too, with its start, so
    // the lines below name where each thread the title sets came from.
    let entry = if start as usize == base + REC_TRAMPOLINE && rec_known(base) {
        rec_read::<8>(parameter as usize).map(usize::from_le_bytes)
    } else {
        None
    };
    let class = match entry.map(|e| e.wrapping_sub(base)) {
        Some(REC_RENDER) => 1u8,
        Some(REC_RECORDER) => 2u8,
        _ if mode == RecMode::Report => 0u8,
        _ => return,
    };
    let id = host!("kernel32.dll", "GetThreadId": extern "system" fn(*mut c_void) -> u32)(thread);
    if id == 0 {
        return;
    }
    if class != 0 {
        REC_SEEN[class as usize].fetch_add(1, Relaxed);
        if let Some(target_prio) = mode.target_priority() {
            let set = host!("kernel32.dll", "SetThreadPriority": extern "system" fn(*mut c_void, i32) -> i32);
            if set(thread, target_prio) != 0 {
                REC_RAISED.fetch_add(1, Relaxed);
            }
        }
    }
    REC_THREADS
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .get_or_insert_with(Default::default)
        .insert(id, RecThread { class, start: start as usize, entry });
}

/// The title's `SetThreadPriority`: as asked, except a render or recording
/// thread under `LARP_RECORD_PRIORITY=above|1|highest`, raised to the target priority.
pub extern "system" fn SetThreadPriority(thread: *mut c_void, priority: i32) -> i32 {
    let set = host!("kernel32.dll", "SetThreadPriority": extern "system" fn(*mut c_void, i32) -> i32);
    let mode = rec_mode();
    if mode == RecMode::Off {
        return set(thread, priority);
    }
    let id = host!("kernel32.dll", "GetThreadId": extern "system" fn(*mut c_void) -> u32)(thread);
    let info = REC_THREADS.lock().unwrap_or_else(|e| e.into_inner()).as_ref().and_then(|m| m.get(&id).copied());
    if info.is_none_or(|t| t.class == 0) {
        if mode == RecMode::Report {
            let n = REC_OTHER_REPORTED.fetch_add(1, Relaxed) + 1;
            if n <= 32 || n.is_power_of_two() {
                let origin = match (info, crate::runtime::main_image()) {
                    (Some(t), Some(base)) => t.origin(base, crate::runtime::image_size(base)),
                    _ => "not made through CreateThread after start".to_owned(),
                };
                tracing::info!(
                    "record priority (LARP_RECORD_PRIORITY=report): the title asks priority {priority} for thread {id} ({origin})"
                );
            }
        }
        return set(thread, priority);
    }
    let class = info.map_or(0, |t| t.class);
    REC_ASKED[class as usize].fetch_add(1, Relaxed);
    let target = mode.target_priority();
    let raised_to = target.filter(|&t| priority < t);
    let total = REC_ASKED[1].load(Relaxed) + REC_ASKED[2].load(Relaxed);
    if total <= 16 || total.is_power_of_two() {
        tracing::info!(
            "record priority (LARP_RECORD_PRIORITY={}): the title asks priority {priority} for its {} thread {id}{}; render threads seen {}, recording threads seen {}",
            mode.text(),
            if class == 1 { "render" } else { "recording" },
            match raised_to {
                Some(REC_THREAD_PRIORITY_HIGHEST) => ", set HIGHEST instead",
                Some(REC_THREAD_PRIORITY_ABOVE_NORMAL) => ", set ABOVE_NORMAL instead",
                _ => "",
            },
            REC_SEEN[1].load(Relaxed),
            REC_SEEN[2].load(Relaxed),
        );
    }
    if let Some(target_prio) = raised_to {
        REC_RAISED.fetch_add(1, Relaxed);
        return set(thread, target_prio);
    }
    set(thread, priority)
}

/// Says `LARP_RECORD_PRIORITY`'s mode and registers its exit summary.
fn rec_start() {
    let mode = rec_mode();
    if mode == RecMode::Off {
        return;
    }
    tracing::info!(
        "record priority (LARP_RECORD_PRIORITY={}): {}",
        mode.text(),
        match mode.target_priority() {
            Some(REC_THREAD_PRIORITY_HIGHEST) => "render and recording threads raised to HIGHEST (2) at creation and on SetThreadPriority",
            Some(REC_THREAD_PRIORITY_ABOVE_NORMAL) => "render and recording threads raised to ABOVE_NORMAL (1) at creation and on SetThreadPriority",
            _ => "report only: the title's SetThreadPriority calls logged with each thread's start (or trampoline entry) and the priority asked",
        }
    );
    unsafe extern "C" {
        fn atexit(f: extern "C" fn()) -> i32;
    }
    extern "C" fn at_crt_exit() {
        let _ = std::panic::catch_unwind(|| {
            tracing::info!(
                "record priority (LARP_RECORD_PRIORITY={}, at exit): render seen {} (asked {}), recording seen {} (asked {}), raised {}; \
                 other threads' SetThreadPriority calls {}",
                rec_mode().text(),
                REC_SEEN[1].load(Relaxed),
                REC_ASKED[1].load(Relaxed),
                REC_SEEN[2].load(Relaxed),
                REC_ASKED[2].load(Relaxed),
                REC_RAISED.load(Relaxed),
                REC_OTHER_REPORTED.load(Relaxed),
            );
        });
    }
    // SAFETY: registers a function of ours with the C runtime.
    unsafe { atexit(at_crt_exit) };
}

pub(crate) fn module() -> HleModule {
    HleModule {
        name: "placement",
        dlls: &[
            "kernel32.dll",
            "kernelbase.dll",
            "api-ms-win-core-processtopology-*",
            "api-ms-win-core-processthreads-*",
        ],
        exports: vec![
            hle_export!(SetThreadGroupAffinity),
            hle_export!(SetThreadAffinityMask),
            hle_export!(CreateThread),
            hle_export!(SetProcessPriorityBoost),
            hle_export!(SetThreadPriority),
        ],
    }
}

#[cfg(test)]
mod tests {
    use super::{
        Boost, CONSOLE_PROCESSORS, Mode, RecMode, RecThread, Denormals, largest_cache_mask, denormals, flush_denormals, parse_boost_mode, parse_denormals, parse_mode, parse_rec_mode,
    };
    #[cfg(target_arch = "x86_64")]
    use super::FTZ_DAZ;
    use std::ffi::OsStr;

    #[test]
    fn rec_thread_origin_names_title_offsets_and_outside_addresses() {
        let (base, size) = (0x1_4000_0000usize, 0x800_0000usize);
        let tramp = RecThread { class: 0, start: base + 0x2215ea0, entry: Some(base + 0x123) };
        assert_eq!(tramp.origin(base, size), "entry title+0x123 via trampoline title+0x2215ea0");
        let plain = RecThread { class: 0, start: base + 0x4000, entry: None };
        assert_eq!(plain.origin(base, size), "start title+0x4000");
        let outside = RecThread { class: 0, start: 0x7ff0_0000_1000, entry: None };
        assert_eq!(outside.origin(base, size), "start 0x7ff000001000");
    }

    #[test]
    fn rec_mode_parses_expected_values() {
        assert_eq!(parse_rec_mode(None), RecMode::Off);
        assert_eq!(parse_rec_mode(Some("")), RecMode::Off);
        assert_eq!(parse_rec_mode(Some("0")), RecMode::Off);
        assert_eq!(parse_rec_mode(Some("report")), RecMode::Report);
        assert_eq!(parse_rec_mode(Some(" above ")), RecMode::Above);
        assert_eq!(parse_rec_mode(Some("1")), RecMode::Highest);
        assert_eq!(parse_rec_mode(Some("highest")), RecMode::Highest);
        assert_eq!(RecMode::Above.target_priority(), Some(1));
        assert_eq!(RecMode::Highest.target_priority(), Some(2));
        assert_eq!(RecMode::Report.target_priority(), None);
    }

    #[test]
    fn boost_mode_parses_expected_values() {
        assert_eq!(parse_boost_mode(None), Boost::Off);
        assert_eq!(parse_boost_mode(Some("")), Boost::Off);
        assert_eq!(parse_boost_mode(Some("0")), Boost::Off);
        assert_eq!(parse_boost_mode(Some("report")), Boost::Report);
        assert_eq!(parse_boost_mode(Some(" keep ")), Boost::Keep);
        assert_eq!(parse_boost_mode(Some("invalid")), Boost::Off);
    }

    #[test]
    fn cores_mode_reads_each_word_whatever_its_case() {
        let mode = |v: &str| parse_mode(Some(OsStr::new(v)));
        assert_eq!(parse_mode(None), Mode::Fast, "unset");
        assert_eq!(mode("fast"), Mode::Fast);
        assert_eq!(mode("title"), Mode::Title);
        assert_eq!(mode("free"), Mode::Free);
        assert_eq!(mode("FREE"), Mode::Free);
        assert_eq!(mode(" Title\r"), Mode::Title);
    }

    #[test]
    fn cores_mode_reads_empty_and_other_values_as_fast() {
        let mode = |v: &str| parse_mode(Some(OsStr::new(v)));
        for value in ["", " ", "fre", "freely", "1"] {
            assert_eq!(mode(value), Mode::Fast, "{value:?}");
        }
    }

    /// A 5950X / 7950X / 9950X: two CCDs of 8 cores (16 processors) under
    /// two 32 MiB caches.
    const FIRST: u64 = 0xffff;
    const SECOND: u64 = 0xffff_0000;

    #[test]
    fn symmetric_l3_domains_are_all_alike_by_default() {
        // #1802: binding the title to one CCD gave more long frames.
        assert_eq!(
            largest_cache_mask(&[(32, SECOND), (32, FIRST)], FIRST | SECOND, false),
            FIRST | SECOND
        );
    }

    #[test]
    fn symmetric_l3_domains_choose_one_console_sized_domain_with_ccd() {
        assert_eq!(
            largest_cache_mask(&[(32, SECOND), (32, FIRST)], FIRST | SECOND, true),
            FIRST
        );
    }

    #[test]
    fn symmetric_l3_domains_smaller_than_console_keep_the_union() {
        let first = 0x0fff;
        let second = 0x0fff_0000;
        for one_domain in [false, true] {
            assert_eq!(
                largest_cache_mask(&[(32, first), (32, second)], first | second, one_domain),
                first | second
            );
        }
    }

    #[test]
    fn symmetric_l3_tie_uses_the_exact_console_processor_threshold() {
        let fourteen = (1u64 << CONSOLE_PROCESSORS) - 1;
        let second_fourteen = fourteen << 16;
        assert_eq!(
            largest_cache_mask(&[(32, second_fourteen), (32, fourteen)], fourteen | second_fourteen, true),
            fourteen
        );

        let thirteen = (1u64 << (CONSOLE_PROCESSORS - 1)) - 1;
        let second_thirteen = thirteen << 16;
        assert_eq!(
            largest_cache_mask(&[(32, second_thirteen), (32, thirteen)], thirteen | second_thirteen, true),
            thirteen | second_thirteen
        );
    }

    #[test]
    fn unequal_l3_sizes_keep_the_largest_domain() {
        // An X3D part: the stacked-cache CCD, in either mode.
        for one_domain in [false, true] {
            assert_eq!(
                largest_cache_mask(&[(32, FIRST), (96, SECOND)], FIRST | SECOND, one_domain),
                SECOND
            );
        }
    }

    #[test]
    fn a_single_largest_l3_domain_keeps_existing_selection() {
        let larger_cache = 0x0fff;
        let smaller_cache = 0xffff_0000;
        for one_domain in [false, true] {
            assert_eq!(
                largest_cache_mask(&[(96, larger_cache), (32, smaller_cache)], larger_cache | smaller_cache, one_domain),
                larger_cache
            );
        }
    }

    #[test]
    fn selected_l3_mask_is_limited_to_the_fastest_class() {
        let first = 0xffff;
        let fastest = 0x00ff;
        assert_eq!(largest_cache_mask(&[(96, first)], fastest, false), fastest);
    }

    #[test]
    fn no_l3_cache_data_returns_an_empty_mask() {
        assert_eq!(largest_cache_mask(&[], u64::MAX, false), 0);
    }

    #[test]
    fn denormals_setting_parses() {
        assert_eq!(parse_denormals(None), Denormals::Audio);
        assert_eq!(parse_denormals(Some("")), Denormals::Audio);
        assert_eq!(parse_denormals(Some(" KEEP ")), Denormals::Keep);
        assert_eq!(parse_denormals(Some("0")), Denormals::Keep);
        assert_eq!(parse_denormals(Some("all")), Denormals::All);
        assert_eq!(parse_denormals(Some("title")), Denormals::All);
    }

    #[cfg(target_arch = "x86_64")]
    #[test]
    fn flushing_sets_only_the_two_denormal_bits() {
        if denormals() == Denormals::Keep {
            return;
        }
        let (before, after) = std::thread::spawn(|| {
            let read = || {
                let mut csr = 0u32;
                // SAFETY: reads this thread's SSE control word.
                unsafe { std::arch::asm!("stmxcsr [{}]", in(reg) &raw mut csr, options(nostack)) };
                csr
            };
            let before = read();
            flush_denormals();
            (before, read())
        })
        .join()
        .unwrap();
        assert_eq!(after, before | FTZ_DAZ);
    }
}

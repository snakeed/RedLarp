//! Fork only: `LARP_PIPELINE_STATS=1` measures what pipelines cost the
//! title once it has its input (after the menu's hold, `make::holding_input`).
//! It logs at info level, so a release build shows it, and it changes
//! nothing it measures.
//!
//! - Each creation's outcome (`blobs::pipeline_in`): loaded from its blob,
//!   made without one (and why), passed over, or failed; the driver's time
//!   and the blob's size. A load that takes [`SLOW_LOAD`] or more is counted
//!   as compiled again inside the load. On AMD a blob is a reference into
//!   the driver's own cache (`DxcCache`), about 1 KB per ReVIctory's notes,
//!   and a load the driver no longer has the code for compiles.
//! - Each wait of a title thread for a pipeline in play (`make::ready`, every
//!   path: unbudgeted, frame budget, `LARP_PIPELINE_WAIT_MS`): how long, its
//!   cause (the outcome of its making, or dropped), who made it, the time
//!   its shaders' translation took. Put into buckets by cause, and a row each
//!   in `late-pipelines.csv` beside the pipeline lists.
//! - First asks in play: how many found their pipeline made.
//! - The hold: how long, and the process's resident memory (peak sampled
//!   each second).
//! - At the start: the AMD driver cache's size, and other processes running
//!   the same executable (the driver keeps 10 cache parts per executable
//!   name, per ReVIctory `known.rs`).
//!
//! A line each 60 s while something changed, and at the end.

use std::cell::Cell;
use std::collections::HashMap;
use std::io::Write;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

/// A load from a blob this long or longer compiled inside the driver.
const SLOW_LOAD: Duration = Duration::from_millis(100);

/// Whether the statistics are on (`LARP_PIPELINE_STATS=1`); the first call
/// starts their thread.
pub(super) fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| {
        let on = std::env::var("LARP_PIPELINE_STATS")
            .is_ok_and(|v| matches!(v.trim().to_ascii_lowercase().as_str(), "1" | "on" | "true" | "yes"));
        if on {
            start();
        }
        on
    })
}

/// How one creation went (`blobs::pipeline_in`).
#[derive(Clone, Copy, Default)]
pub(super) enum Outcome {
    #[default]
    Unknown,
    /// Created from its blob in `us`.
    Loaded { us: u64 },
    /// Created without a blob in `us`: `why` none was used.
    Made { us: u64, why: &'static str },
    /// Not created: its blob is on disk and nothing asked for it.
    PassedOver,
    /// The host refused it.
    Failed,
}

/// Causes of a wait, in the order they are said.
const CAUSES: [&str; 8] = ["load", "load-recompiled", "compile", "dropped", "failed", "passed-over", "unknown", "left-out"];

impl Outcome {
    fn cause(self) -> usize {
        match self {
            Outcome::Loaded { us } if us < SLOW_LOAD.as_micros() as u64 => 0,
            Outcome::Loaded { .. } => 1,
            Outcome::Made { .. } => 2,
            Outcome::Failed => 4,
            Outcome::PassedOver => 5,
            Outcome::Unknown => 6,
        }
    }

    fn driver_us(self) -> u64 {
        match self {
            Outcome::Loaded { us } | Outcome::Made { us, .. } => us,
            _ => 0,
        }
    }

    fn why(self) -> &'static str {
        match self {
            Outcome::Made { why, .. } => why,
            _ => "",
        }
    }
}

thread_local! {
    /// The last creation's outcome on this thread, and the translation time
    /// this thread spent since [`Making::begin`].
    static LAST: Cell<(Outcome, u64)> = const { Cell::new((Outcome::Unknown, 0)) };
    /// This thread made the pipeline it waited for (`make::make_here`).
    static HERE: Cell<bool> = const { Cell::new(false) };
}

/// A shader's translation took `ns` on this thread (`super::timed`).
pub(super) fn translated(ns: u64) {
    if on() {
        LAST.with(|l| {
            let (o, t) = l.get();
            l.set((o, t + ns));
        });
    }
}

/// Counts by creation kind (compute, graphics, mesh): loads under
/// [`SLOW_LOAD`], loads over it, creations without a blob; and the blobs'
/// bytes (count, sum, largest).
struct Kinds {
    loads: [AtomicU64; 3],
    slow_loads: [AtomicU64; 3],
    made: [AtomicU64; 3],
    blobs: [[AtomicU64; 3]; 3],
}

static KINDS: Kinds = Kinds {
    loads: [const { AtomicU64::new(0) }; 3],
    slow_loads: [const { AtomicU64::new(0) }; 3],
    made: [const { AtomicU64::new(0) }; 3],
    blobs: [const { [const { AtomicU64::new(0) }; 3] }; 3],
};

/// A creation ended (`blobs::pipeline_in`): `kind` its index in `blobs::KINDS`
/// (out of range: not known), `blob` the bytes of its blob (0: none).
pub(super) fn created(kind: usize, outcome: Outcome, blob: usize) {
    if !on() {
        return;
    }
    LAST.with(|l| l.set((outcome, l.get().1)));
    let Some(k) = (kind < 3).then_some(kind) else { return };
    match outcome {
        Outcome::Loaded { .. } if outcome.cause() == 1 => KINDS.slow_loads[k].fetch_add(1, Relaxed),
        Outcome::Loaded { .. } => KINDS.loads[k].fetch_add(1, Relaxed),
        Outcome::Made { .. } => KINDS.made[k].fetch_add(1, Relaxed),
        _ => 0,
    };
    if blob > 0 {
        KINDS.blobs[k][0].fetch_add(1, Relaxed);
        KINDS.blobs[k][1].fetch_add(blob as u64, Relaxed);
        KINDS.blobs[k][2].fetch_max(blob as u64, Relaxed);
    }
}

/// What a making in play left for the wait that may follow it: outcome,
/// translation ns, and the whole making's µs.
#[derive(Clone, Copy)]
struct Made {
    outcome: Outcome,
    translate_ns: u64,
    took_us: u64,
}

/// The most makings [`MADE`] keeps for a wait that may follow.
const MADE_MOST: usize = 16_384;
/// Makings in play by pipeline key, until a wait takes theirs.
static MADE: Mutex<Option<HashMap<String, Made>>> = Mutex::new(None);
/// Makings in play by cause ([`CAUSES`]).
static MADE_IN_PLAY: [AtomicU64; 8] = [const { AtomicU64::new(0) }; 8];

/// One pipeline's making (`make::Pending::make`), noted when dropped.
pub(super) struct Making<'a> {
    began: Option<Instant>,
    key: &'a str,
}

impl<'a> Making<'a> {
    pub(super) fn begin(key: &'a str) -> Making<'a> {
        let began = on().then(|| {
            LAST.set((Outcome::Unknown, 0));
            Instant::now()
        });
        Making { began, key }
    }
}

impl Drop for Making<'_> {
    fn drop(&mut self) {
        let Some(began) = self.began else { return };
        if super::make::holding_input() {
            return;
        }
        let (outcome, translate_ns) = LAST.get();
        MADE_IN_PLAY[outcome.cause()].fetch_add(1, Relaxed);
        let made = Made { outcome, translate_ns, took_us: began.elapsed().as_micros() as u64 };
        let mut map = MADE.lock().unwrap_or_else(|e| e.into_inner());
        let map = map.get_or_insert_with(HashMap::new);
        // A making no wait takes stays: past this many, the oldest are not
        // told apart from the rest, and all go (a wait for one of them then
        // has no making of its own, as one made before play).
        if map.len() >= MADE_MOST {
            map.clear();
        }
        map.insert(self.key.to_owned(), made);
    }
}

/// The calling thread made the pipeline it waits for (`make::make_here`).
pub(super) fn made_here() {
    if on() {
        HERE.set(true);
    }
}

/// First asks in play, and those that found their pipeline made.
static ASKS: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];

/// A draw or dispatch asked for a pipeline the first time (`make::ready`).
pub(super) fn first_ask(made: bool) {
    if on() && !super::make::holding_input() {
        ASKS[0].fetch_add(1, Relaxed);
        ASKS[1].fetch_add(u64::from(made), Relaxed);
    }
}

/// Wait buckets' upper bounds in ms (the last is open).
const BUCKETS: [u64; 5] = [4, 16, 50, 250, 1000];

/// Waits in play by cause and bucket, and by cause: their ms and the longest.
struct Waits {
    n: [[AtomicU64; 6]; 8],
    ms: [AtomicU64; 8],
    longest: [AtomicU64; 8],
}

static WAITS: Waits = Waits {
    n: [const { [const { AtomicU64::new(0) }; 6] }; 8],
    ms: [const { AtomicU64::new(0) }; 8],
    longest: [const { AtomicU64::new(0) }; 8],
};

/// A title thread is about to wait for a pipeline not made (`make::ready`):
/// when, if the statistics are on and the title has its input.
pub(super) fn wait_begin() -> Option<Instant> {
    (on() && !super::make::holding_input()).then(|| {
        HERE.set(false);
        Instant::now()
    })
}

/// What a wait was for ([`wait_end`]).
pub(super) struct Waited<'a> {
    pub(super) key: &'a str,
    pub(super) shaders: String,
    pub(super) compute: bool,
    pub(super) quad: bool,
    pub(super) lasting: bool,
    pub(super) drawn_before: bool,
    /// The pipeline is made (it may be `None` inside: refused or left out).
    pub(super) made: bool,
    /// It is made but has no host pipeline.
    pub(super) refused: bool,
}

/// The wait begun at `began` ([`wait_begin`]) ended.
pub(super) fn wait_end(began: Option<Instant>, w: Waited<'_>) {
    let Some(began) = began else { return };
    let waited = began.elapsed();
    let ms = waited.as_millis() as u64;
    let here = HERE.replace(false);
    let made = MADE.lock().unwrap_or_else(|e| e.into_inner()).as_mut().and_then(|m| m.remove(w.key));
    let cause = match (w.made, made) {
        (false, _) => 3,
        (true, Some(m)) => m.outcome.cause(),
        (true, None) if w.refused => 7,
        (true, None) => 6,
    };
    let bucket = BUCKETS.iter().position(|&b| ms < b).unwrap_or(BUCKETS.len());
    WAITS.n[cause][bucket].fetch_add(1, Relaxed);
    WAITS.ms[cause].fetch_add(ms, Relaxed);
    WAITS.longest[cause].fetch_max(ms, Relaxed);
    CHANGED.store(true, std::sync::atomic::Ordering::Relaxed);
    let since = HOLD.lock().unwrap_or_else(|e| e.into_inner()).1.map_or(0.0, |at| at.elapsed().as_secs_f64());
    let m = made.unwrap_or(Made { outcome: Outcome::Unknown, translate_ns: 0, took_us: 0 });
    let row = format!(
        "{since:.1},{},{},{},{},{},{},{:.1},{},{:.1},{:.1},{:.1},{},{},\"{}\"\n",
        crate::frame::current(),
        w.key,
        u8::from(w.compute),
        u8::from(w.quad),
        u8::from(w.lasting),
        CAUSES[cause],
        waited.as_secs_f64() * 1e3,
        u8::from(here),
        m.took_us as f64 / 1e3,
        m.outcome.driver_us() as f64 / 1e3,
        m.translate_ns as f64 / 1e6,
        m.outcome.why(),
        u8::from(w.drawn_before),
        w.shaders.replace('"', "'"),
    );
    if let Some(file) = CSV.get_or_init(open_csv) {
        let _ = file.lock().unwrap_or_else(|e| e.into_inner()).write_all(row.as_bytes());
    }
}

static CSV: OnceLock<Option<Mutex<std::io::BufWriter<std::fs::File>>>> = OnceLock::new();

/// `late-pipelines.csv` beside the pipeline lists, appended to; a header
/// when it is new.
fn open_csv() -> Option<Mutex<std::io::BufWriter<std::fs::File>>> {
    let path = super::blobs::dir()?.join("late-pipelines.csv");
    let new = !path.is_file();
    let file = std::fs::OpenOptions::new().create(true).append(true).open(&path).ok()?;
    let mut file = std::io::BufWriter::new(file);
    if new {
        let _ = file.write_all(
            b"s_since_hold_end,frame,key,compute,quad,lasting,cause,wait_ms,made_by_this_thread,make_ms,driver_ms,\
              translate_ms,made_why,drawn_before,shaders\n",
        );
    }
    let _ = writeln!(file, "# run pid {}", std::process::id());
    tracing::info!(path = %path.display(), "pipeline stats: a row per wait in play");
    Some(Mutex::new(file))
}

/// When the hold began and when it ended.
static HOLD: Mutex<(Option<Instant>, Option<Instant>)> = Mutex::new((None, None));
/// The process's private resident bytes, the most sampled.
static PEAK_RESIDENT: AtomicU64 = AtomicU64::new(0);
/// A wait was noted since the last line.
static CHANGED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// The title is held at its menu from now (`make::listed`).
pub(super) fn hold_began() {
    if on() {
        HOLD.lock().unwrap_or_else(|e| e.into_inner()).0.get_or_insert_with(Instant::now);
    }
}

/// The hold ended with `made` pipelines made, by `workers` workers.
pub(super) fn hold_ended(made: u64, workers: u64) {
    if !on() {
        return;
    }
    let held = {
        let mut hold = HOLD.lock().unwrap_or_else(|e| e.into_inner());
        hold.1 = Some(Instant::now());
        hold.0.map_or(0.0, |at| at.elapsed().as_secs_f64())
    };
    let resident = crate::host::private_resident();
    PEAK_RESIDENT.fetch_max(resident, Relaxed);
    tracing::info!(
        held_s = format_args!("{held:.1}"),
        made,
        workers,
        resident_gb = format_args!("{:.1}", resident as f64 / 1e9),
        peak_resident_gb = format_args!("{:.1}", PEAK_RESIDENT.load(Relaxed) as f64 / 1e9),
        "pipeline stats: the hold at the menu ended"
    );
    say("the hold's end");
}

/// At the end of the run (`super::save_pipeline_cache`).
pub(crate) fn end() {
    if on() {
        say("the end");
    }
}

/// The counts' lines, said `at`.
fn say(at: &str) {
    let kinds = ["compute", "graphics", "mesh"];
    let by_kind: Vec<String> = kinds
        .iter()
        .enumerate()
        .map(|(k, name)| {
            let [n, sum, max] = &KINDS.blobs[k];
            let n = n.load(Relaxed);
            format!(
                "{name}: {} loads, {} recompiled in the load (>= {} ms), {} made without a blob; blobs {} avg {} B, largest {} B",
                KINDS.loads[k].load(Relaxed),
                KINDS.slow_loads[k].load(Relaxed),
                SLOW_LOAD.as_millis(),
                KINDS.made[k].load(Relaxed),
                n,
                sum.load(Relaxed).checked_div(n).unwrap_or(0),
                max.load(Relaxed),
            )
        })
        .collect();
    let waits: Vec<String> = CAUSES
        .iter()
        .enumerate()
        .filter_map(|(c, name)| {
            let n: Vec<u64> = WAITS.n[c].iter().map(|a| a.load(Relaxed)).collect();
            let all: u64 = n.iter().sum();
            (all > 0).then(|| {
                format!(
                    "{name} {all} ({} ms, longest {} ms; <4 {} / <16 {} / <50 {} / <250 {} / <1000 {} / more {})",
                    WAITS.ms[c].load(Relaxed),
                    WAITS.longest[c].load(Relaxed),
                    n[0],
                    n[1],
                    n[2],
                    n[3],
                    n[4],
                    n[5]
                )
            })
        })
        .collect();
    let made: Vec<String> = CAUSES
        .iter()
        .zip(&MADE_IN_PLAY)
        .filter_map(|(name, n)| {
            let n = n.load(Relaxed);
            (n > 0).then(|| format!("{name} {n}"))
        })
        .collect();
    let since = HOLD.lock().unwrap_or_else(|e| e.into_inner()).1.map_or(0.0, |at| at.elapsed().as_secs_f64());
    tracing::info!(
        at,
        s_since_hold_end = format_args!("{since:.0}"),
        first_asks_in_play = ASKS[0].load(Relaxed),
        found_made = ASKS[1].load(Relaxed),
        waits = %if waits.is_empty() { "none".to_owned() } else { waits.join("; ") },
        made_in_play = %if made.is_empty() { "none".to_owned() } else { made.join(", ") },
        peak_resident_gb = format_args!("{:.1}", PEAK_RESIDENT.load(Relaxed) as f64 / 1e9),
        "pipeline stats: waits of title threads for pipelines in play by cause (count, ms, buckets in ms), \
         first asks in play and those whose pipeline was made, pipelines made in play by outcome"
    );
    tracing::info!(at, creations = %by_kind.join("; "), "pipeline stats: creations since the start by kind");
    if let Some(Some(file)) = CSV.get() {
        let _ = file.lock().unwrap_or_else(|e| e.into_inner()).flush();
    }
}

/// Says the driver cache and the other processes of this executable, then
/// samples the resident memory each second and says the counts each 60 s
/// while waits are being noted.
fn start() {
    let spawned = std::thread::Builder::new().name("larp-pipeline-stats".into()).spawn(|| {
        driver_cache();
        let mut last = Instant::now();
        loop {
            std::thread::sleep(Duration::from_secs(1));
            PEAK_RESIDENT.fetch_max(crate::host::private_resident(), Relaxed);
            if last.elapsed() >= Duration::from_secs(60) && CHANGED.swap(false, Relaxed) {
                last = Instant::now();
                say("every 60 s");
            }
        }
    });
    if let Err(e) = spawned {
        tracing::warn!(error = %e, "pipeline stats: no thread for them");
    }
}

/// The AMD driver's shader cache folder: its files and bytes; and how many
/// other processes run an executable of this one's name.
fn driver_cache() {
    let folder = std::env::var_os("LOCALAPPDATA").map(|d| std::path::PathBuf::from(d).join("AMD").join("DxcCache"));
    let (mut files, mut bytes) = (0u64, 0u64);
    let mut stack: Vec<std::path::PathBuf> = folder.iter().cloned().collect();
    while let Some(dir) = stack.pop() {
        let Ok(entries) = std::fs::read_dir(&dir) else { continue };
        for entry in entries.flatten() {
            match entry.metadata() {
                Ok(m) if m.is_dir() => stack.push(entry.path()),
                Ok(m) => {
                    files += 1;
                    bytes += m.len();
                }
                Err(_) => {}
            }
        }
    }
    let exe = std::env::current_exe().ok().and_then(|p| p.file_name().map(|n| n.to_string_lossy().to_lowercase()));
    let others = exe.as_deref().map_or(0, same_name_processes);
    tracing::info!(
        folder = %folder.as_ref().map_or("?".into(), |f| f.display().to_string()),
        files,
        mb = bytes / 1_000_000,
        exe = exe.as_deref().unwrap_or("?"),
        other_processes_of_this_exe = others,
        "pipeline stats: the AMD driver's shader cache at the start (it keeps 10 parts per executable name: \
         past 10 processes of one name at once, a process compiles into a cache no other one reads)"
    );
}

/// Processes other than this one whose image file is named `exe`.
fn same_name_processes(exe: &str) -> usize {
    use windows_sys::Win32::Foundation::CloseHandle;
    use windows_sys::Win32::System::ProcessStatus::K32EnumProcesses;
    use windows_sys::Win32::System::Threading::{OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION, QueryFullProcessImageNameW};
    let mut pids = vec![0u32; 4096];
    let mut got = 0u32;
    // SAFETY: the buffer and its byte size match.
    if unsafe { K32EnumProcesses(pids.as_mut_ptr(), (pids.len() * 4) as u32, &mut got) } == 0 {
        return 0;
    }
    let me = std::process::id();
    pids.truncate(got as usize / 4);
    pids.into_iter()
        .filter(|&pid| pid != me && pid != 0)
        .filter(|&pid| {
            // SAFETY: a query-only handle, closed below; the name buffer and its length match.
            unsafe {
                let h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
                if h.is_null() {
                    return false;
                }
                let mut name = [0u16; 1024];
                let mut len = name.len() as u32;
                let ok = QueryFullProcessImageNameW(h, 0, name.as_mut_ptr(), &mut len) != 0;
                CloseHandle(h);
                ok && String::from_utf16_lossy(&name[..len as usize])
                    .rsplit(['\\', '/'])
                    .next()
                    .is_some_and(|n| n.eq_ignore_ascii_case(exe))
            }
        })
        .count()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_slow_load_counts_as_compiled_in_the_load() {
        assert_eq!(CAUSES[Outcome::Loaded { us: 99_999 }.cause()], "load");
        assert_eq!(CAUSES[Outcome::Loaded { us: 100_000 }.cause()], "load-recompiled");
        assert_eq!(CAUSES[Outcome::Made { us: 1, why: "no blob" }.cause()], "compile");
        assert_eq!(CAUSES[Outcome::PassedOver.cause()], "passed-over");
        assert_eq!(CAUSES[Outcome::Unknown.cause()], "unknown");
    }
}

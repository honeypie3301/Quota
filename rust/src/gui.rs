// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::duplicates::{find_duplicates_cancellable, DuplicateProgress, DuplicateReport};
use crate::scanner::{
    delete_targets, disk_limiter, effective_tree_row_cap, find_cleanup_candidates, format_bytes,
    CleanupKind, CleanupResult,
    fs_watcher::FsWatcher, is_elevated, is_protected_system_path, list_drives, ram_limit_mb,
    relaunch_as_admin, scan_path, set_cpu_limit_pct, set_ram_limit_mb, DeleteResult, DriveInfo,
    ScanCounters, ScanReport, NO_PARENT,
};
use crate::treemap::{
    category_color, category_name, compute_treemap_viewport_f64, TreemapTile, CATEGORY_LEGEND,
    PROTECTED_COLOR,
};
use eframe::egui::{
    self, Align, Color32, CursorIcon, FontData, FontDefinitions, FontFamily, Pos2, Rect, Rounding,
    Sense, Stroke, Vec2,
};
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver};
use std::sync::Arc;
use std::thread;

#[derive(Clone, Copy, PartialEq, Eq)]
enum ViewTab {
    Treemap,
    Extensions,
    LargeFiles,
    Duplicates,
    Cleanup,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum BtnStyle {
    Primary,
    Outline,
    OutlineInvert,
    ActiveOutline,
    Ghost,
}

#[derive(Clone, Copy)]
enum ExportAction {
    TreemapCsv,
    TreemapJson,
    DuplicatesCsv,
    DuplicatesJson,
    CleanupCsv,
    CleanupJson,
}

enum WorkerMsg {
    Scanned(ScanReport),
    Duplicates(Option<DuplicateReport>),
    Deleted(DeleteResult),
    Cleanup(Option<CleanupResult>),
}

struct PendingDelete {
    items: Vec<(PathBuf, u64, bool)>,
    total_bytes: u64,
    protected_warnings: Vec<(String, &'static str)>,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum ContextMenuKind {
    Node(u32),
    Workspace,
}

struct ContextMenuState {
    kind: ContextMenuKind,
    pos: Pos2,
    active_index: Option<usize>,
    just_opened: bool,
    screen_size: Vec2,
    last_rect: Option<Rect>,
}

#[derive(Clone)]
enum ContextMenuAction {
    OpenInExplorer(PathBuf),
    CopyFullPath(PathBuf),
    ZoomIntoFolder(u32),
    ZoomToParent(u32),
    HighlightExt(String),
    ClearExtFilter,
    ToggleSelect(u32),
    Rescan,
    BrowseFolder,
    ToggleShowLog,
    ToggleLiveScan,
}

enum ContextMenuItem {
    Separator,
    Action {
        label: String,
        hint: Option<&'static str>,
        checked: bool,
        disabled: bool,
        action: ContextMenuAction,
    },
}

fn clamp_menu_position(x: f32, y: f32, menu_w: f32, menu_h: f32, viewport: Rect) -> Pos2 {
    let margin = 8.0_f32;
    let min_x = viewport.left() + margin;
    let max_x = (viewport.right() - menu_w - margin).max(min_x);
    let raw_x = if x + menu_w + margin > viewport.right() {
        x - menu_w
    } else {
        x
    };
    let min_y = viewport.top() + margin;
    let max_y = (viewport.bottom() - menu_h - margin).max(min_y);
    let raw_y = if y + menu_h + margin > viewport.bottom() {
        y - menu_h
    } else {
        y
    };
    Pos2::new(raw_x.clamp(min_x, max_x), raw_y.clamp(min_y, max_y))
}

fn truncate_menu_label(
    ctx: &egui::Context,
    text: &str,
    font_id: &egui::FontId,
    max_width: f32,
) -> String {
    let fits = |s: &str| {
        ctx.fonts(|f| f.layout_no_wrap(s.to_owned(), font_id.clone(), Color32::WHITE).size().x)
            <= max_width
    };
    if max_width <= 0.0 || fits(text) {
        return text.to_owned();
    }
    let chars: Vec<char> = text.chars().collect();
    if chars.len() <= 3 {
        return text.to_owned();
    }
    let mut lo = 1usize;
    let mut hi = chars.len() - 1;
    let mut best = "...".to_owned();
    while lo <= hi {
        let mid = (lo + hi) / 2;
        let mut candidate: String = chars[..mid].iter().collect();
        candidate.push_str("...");
        if fits(&candidate) {
            best = candidate;
            lo = mid + 1;
        } else if mid == 0 {
            break;
        } else {
            hi = mid - 1;
        }
    }
    best
}

pub struct QuotaApp {
    drives: Vec<DriveInfo>,
    drive_refresh: Option<Receiver<Vec<DriveInfo>>>,
    target_path: String,
    report: Option<Arc<ScanReport>>,
    dup_report: Option<DuplicateReport>,
    cleanup_kind: CleanupKind,
    cleanup_min_mb: u32,
    cleanup_min_days: u32,
    cleanup_result: Option<CleanupResult>,
    cleanup_gen: u64,
    cleanup_cancel: Option<Arc<AtomicBool>>,
    cleanup_empty_selected: HashSet<PathBuf>,
    tab: ViewTab,
    zoom_node_id: u32,
    active_node: Option<u32>,
    scroll_to_node: Option<u32>,
    split_ratio: f32,
    expanded_dirs: HashSet<u32>,
    selected_nodes: HashSet<u32>,
    permanent_delete: bool,
    min_dup_mb: u64,
    search_filter: String,
    ext_filter: Option<String>,
    context_menu: Option<ContextMenuState>,
    pending_delete: Option<PendingDelete>,
    busy: bool,
    busy_label: String,
    counters: Option<Arc<ScanCounters>>,
    duplicate_progress: Option<Arc<DuplicateProgress>>,
    duplicate_exclusions: Vec<PathBuf>,
    duplicates_after_scan: bool,
    rx: Option<Receiver<WorkerMsg>>,
    logs: Vec<String>,
    cached_tiles: Vec<TreemapTile>,
    protected_tiles: HashMap<u32, Option<&'static str>>,
    protected_tiles_gen: u64,
    cached_report_gen: u64,
    cached_ram_cap: u32,
    cached_zoom_id: u32,
    cached_bounds: Rect,
    cached_cam_zoom: f64,
    cached_cam_pan_x: f64,
    cached_cam_pan_y: f64,
    last_cam_zoom_node: u32,
    cam_zoom: f64,
    cam_pan_x: f64,
    cam_pan_y: f64,
    report_gen: u64,
    search_cache_query: String,
    search_cache_zoom: u32,
    search_cache_gen: u64,
    tree_rows: Vec<(u32, usize)>,
    tree_rows_key: Option<(u64, u32, usize)>,
    search_pending: Vec<u32>,
    search_rows: Vec<(u32, usize)>,
    large_files_key: Option<(u64, String)>,
    large_files_cursor: usize,
    large_files_rows: Vec<u32>,
    search_match_ids: HashSet<u32>,
    search_ancestor_ids: HashSet<u32>,
    show_log: bool,
    has_serif: bool,
    title_bar_initialized: bool,
    elevated: bool,
    disk_limit_mbps: u32,
    cpu_limit_pct: u32,
    ram_limit_mb: u32,
    fs_watcher: Option<FsWatcher>,
    live_scan: bool,
}

#[cfg(windows)]
fn reveal_in_explorer(path: &Path) -> Result<(), String> {
    use std::ffi::c_void;
    use std::os::windows::ffi::OsStrExt;

    #[link(name = "ole32")]
    extern "system" {
        fn CoInitializeEx(reserved: *mut c_void, flags: u32) -> i32;
        fn CoUninitialize();
        fn CoTaskMemFree(memory: *mut c_void);
    }
    #[link(name = "shell32")]
    extern "system" {
        fn SHParseDisplayName(name: *const u16, bind_context: *mut c_void,
            pidl: *mut *mut c_void, attributes: u32, result_attributes: *mut u32) -> i32;
        fn SHOpenFolderAndSelectItems(folder: *const c_void, count: u32,
            items: *const *const c_void, flags: u32) -> i32;
    }

    let absolute = std::path::absolute(path).map_err(|err| err.to_string())?;
    let wide: Vec<u16> = absolute.as_os_str().encode_wide().chain(std::iter::once(0)).collect();
    thread::spawn(move || unsafe {
        // Shell selection requires COM initialization. Use a dedicated STA because
        // the GUI thread may already use a different COM apartment.
        let initialized = CoInitializeEx(std::ptr::null_mut(), 2);
        if initialized < 0 {
            return Err(format!("COM initialization failed (0x{:08X})", initialized as u32));
        }
        let mut pidl = std::ptr::null_mut();
        let parsed = SHParseDisplayName(wide.as_ptr(), std::ptr::null_mut(),
            &mut pidl, 0, std::ptr::null_mut());
        let status = if parsed >= 0 && !pidl.is_null() {
            SHOpenFolderAndSelectItems(pidl, 0, std::ptr::null(), 0)
        } else {
            parsed
        };
        if !pidl.is_null() {
            CoTaskMemFree(pidl);
        }
        CoUninitialize();
        if parsed >= 0 && pidl.is_null() {
            Err("Explorer could not resolve the selected path".to_owned())
        } else if parsed < 0 || status < 0 {
            Err(format!("Explorer could not reveal the selected path (0x{:08X})", status as u32))
        } else {
            Ok(())
        }
    }).join().map_err(|_| "Explorer request failed".to_owned())?
}

#[cfg(not(windows))]
fn reveal_in_explorer(path: &Path) -> Result<(), String> {
    let target = if path.is_dir() { path } else { path.parent().unwrap_or(path) };
    std::process::Command::new("xdg-open").arg(target).spawn()
        .map(|_| ()).map_err(|err| err.to_string())
}

fn explorer_log(path: &Path) -> String {
    match reveal_in_explorer(path) {
        Ok(()) => format!("Opened in Explorer: {}", path.display()),
        Err(err) => format!("Could not open {}: {err}", path.display()),
    }
}

const PROTECTED_TEXT: Color32 = Color32::from_rgb(248, 113, 113);

fn protected_node_reason(report: &ScanReport, id: u32) -> Option<&'static str> {
    is_protected_system_path(&report.node_path(id)).filter(|reason| *reason != "Drive root directory")
}

fn system_text_color(report: &ScanReport, id: u32, normal: Color32) -> Color32 {
    if protected_node_reason(report, id).is_some() {
        PROTECTED_TEXT
    } else {
        normal
    }
}

fn node_matches_ext(report: &ScanReport, node_id: u32, ext_lower: &str) -> bool {
    let Some(node) = report.nodes.get(node_id as usize) else {
        return false;
    };
    if !node.is_dir {
        let e = report.node_ext(node_id);
        if ext_lower.is_empty() {
            return e.is_empty();
        }
        return e.eq_ignore_ascii_case(ext_lower);
    }
    let mut stack = vec![node_id];
    let mut visited = 0usize;
    while let Some(id) = stack.pop() {
        visited += 1;
        if visited > 64 {
            break;
        }
        if report.nodes.get(id as usize).is_none() {
            continue;
        }
        for &cid in report.node_children(id) {
            let Some(child) = report.nodes.get(cid as usize) else {
                continue;
            };
            if !child.is_dir {
                let e = report.node_ext(cid);
                if (ext_lower.is_empty() && e.is_empty())
                    || (!ext_lower.is_empty() && e.eq_ignore_ascii_case(ext_lower))
                {
                    return true;
                }
            } else {
                stack.push(cid);
            }
        }
    }
    false
}

fn contains_ignore_case(haystack: &str, needle_lower: &str) -> bool {
    if needle_lower.is_empty() {
        return true;
    }
    if needle_lower.is_ascii() && haystack.is_ascii() {
        let n = needle_lower.as_bytes();
        let h = haystack.as_bytes();
        if n.len() > h.len() {
            return false;
        }
        return h.windows(n.len()).any(|w| w.eq_ignore_ascii_case(n));
    }
    haystack.to_ascii_lowercase().contains(needle_lower)
}

fn node_matches_search(
    report: &ScanReport,
    node_id: u32,
    zoom_id: u32,
    match_ids: &HashSet<u32>,
    ancestor_ids: &HashSet<u32>,
) -> bool {
    if match_ids.contains(&node_id) || ancestor_ids.contains(&node_id) {
        return true;
    }
    let mut cur = report
        .nodes
        .get(node_id as usize)
        .map(|n| n.parent)
        .unwrap_or(NO_PARENT);
    let mut guard = 0usize;
    while cur != NO_PARENT && cur != zoom_id && guard < 128 {
        guard += 1;
        if match_ids.contains(&cur) {
            return true;
        }
        cur = report
            .nodes
            .get(cur as usize)
            .map(|n| n.parent)
            .unwrap_or(NO_PARENT);
    }
    false
}

fn clamp_cam_pan_f64(pan_x: f64, pan_y: f64, avail_size: Vec2, zoom: f64) -> (f64, f64) {
    if zoom <= 1.0 {
        return (0.0, 0.0);
    }
    let min_x = -((avail_size.x as f64) * (zoom - 1.0));
    let min_y = -((avail_size.y as f64) * (zoom - 1.0));
    (pan_x.clamp(min_x, 0.0), pan_y.clamp(min_y, 0.0))
}

#[cfg(windows)]
fn apply_dark_title_bar() {
    #[link(name = "dwmapi")]
    extern "system" {
        fn DwmSetWindowAttribute(
            hwnd: *mut std::ffi::c_void,
            dw_attribute: u32,
            pv_attribute: *const i32,
            cb_attribute: u32,
        ) -> i32;
    }
    extern "system" {
        fn GetActiveWindow() -> *mut std::ffi::c_void;
    }
    unsafe {
        let hwnd = GetActiveWindow();
        if !hwnd.is_null() {
            let dark: i32 = 1;
            let _ = DwmSetWindowAttribute(hwnd, 20, &dark, std::mem::size_of::<i32>() as u32);
        }
    }
}

#[cfg(not(windows))]
fn apply_dark_title_bar() {}

#[cfg(windows)]
fn trim_working_set() {
    extern "system" {
        fn GetCurrentProcess() -> *mut std::ffi::c_void;
        fn GetProcessHeap() -> *mut std::ffi::c_void;
        fn HeapCompact(h_heap: *mut std::ffi::c_void, dw_flags: u32) -> usize;
        fn SetProcessWorkingSetSize(
            h_process: *mut std::ffi::c_void,
            dw_minimum_working_set_size: usize,
            dw_maximum_working_set_size: usize,
        ) -> i32;
    }
    unsafe {
        let heap = GetProcessHeap();
        if !heap.is_null() {
            let _ = HeapCompact(heap, 0);
        }
        let _ = SetProcessWorkingSetSize(GetCurrentProcess(), usize::MAX, usize::MAX);
    }
}

#[cfg(not(windows))]
fn trim_working_set() {}

fn split_config_path() -> PathBuf {
    if let Ok(local) = std::env::var("LOCALAPPDATA") {
        return PathBuf::from(local).join("Quota").join("layout.cfg");
    }
    std::env::temp_dir().join("quota_layout.cfg")
}

fn load_split_ratio() -> f32 {
    let path = split_config_path();
    if let Ok(text) = std::fs::read_to_string(path) {
        if let Ok(v) = text.trim().parse::<f32>() {
            if v.is_finite() {
                return v.clamp(0.18, 0.78);
            }
        }
    }
    0.40
}

fn save_split_ratio(ratio: f32) {
    let path = split_config_path();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let _ = std::fs::write(path, format!("{:.4}", ratio.clamp(0.18, 0.78)));
}

#[derive(Clone, Copy)]
struct ResourceSettings {
    disk_limit_mbps: u32,
    cpu_limit_pct: u32,
    ram_limit_mb: u32,
    live_scan: bool,
}

impl Default for ResourceSettings {
    fn default() -> Self {
        Self {
            disk_limit_mbps: 1020,
            cpu_limit_pct: 100,
            ram_limit_mb: 2048,
            live_scan: true,
        }
    }
}

fn duplicate_exclusions_path() -> PathBuf {
    resources_config_path().with_extension("duplicate-folders")
}

fn load_duplicate_exclusions() -> Vec<PathBuf> {
    std::fs::read_to_string(duplicate_exclusions_path())
        .unwrap_or_default()
        .lines()
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .collect()
}

fn legacy_disk_limit_config_path() -> PathBuf {
    if let Ok(local) = std::env::var("LOCALAPPDATA") {
        return PathBuf::from(local).join("Quota").join("disk_limit.cfg");
    }
    std::env::temp_dir().join("quota_disk_limit.cfg")
}

fn resources_config_path() -> PathBuf {
    if let Ok(local) = std::env::var("LOCALAPPDATA") {
        return PathBuf::from(local).join("Quota").join("resources.cfg");
    }
    std::env::temp_dir().join("quota_resources.cfg")
}

fn load_resource_settings() -> ResourceSettings {
    let mut cfg = ResourceSettings::default();
    let path = resources_config_path();
    if let Ok(text) = std::fs::read_to_string(&path) {
        for line in text.lines() {
            if let Some((k, v)) = line.split_once('=') {
                if let Ok(num) = v.trim().parse::<u32>() {
                    match k.trim() {
                        "disk_mbps" => cfg.disk_limit_mbps = num.clamp(20, 1020),
                        "cpu_pct" => cfg.cpu_limit_pct = num.clamp(10, 100),
                        "ram_mb" => cfg.ram_limit_mb = num.clamp(128, 2048),
                        "live_scan" => cfg.live_scan = num != 0,
                        _ => {}
                    }
                }
            }
        }
        return cfg;
    }
    if let Ok(text) = std::fs::read_to_string(legacy_disk_limit_config_path()) {
        if let Ok(v) = text.trim().parse::<u32>() {
            cfg.disk_limit_mbps = v.clamp(20, 1020);
        }
    }
    cfg
}

fn save_resource_settings(cfg: ResourceSettings) {
    let path = resources_config_path();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let body = format!(
        "disk_mbps={}\ncpu_pct={}\nram_mb={}\nlive_scan={}\n",
        cfg.disk_limit_mbps.clamp(20, 1020),
        cfg.cpu_limit_pct.clamp(10, 100),
        cfg.ram_limit_mb.clamp(128, 2048),
        u8::from(cfg.live_scan)
    );
    let _ = std::fs::write(path, body);
}

fn csv_escape(s: &str) -> String {
    if s.contains([',', '"', '\n', '\r']) {
        let mut out = String::with_capacity(s.len() + 4);
        out.push('"');
        for ch in s.chars() {
            if ch == '"' {
                out.push('"');
            }
            out.push(ch);
        }
        out.push('"');
        out
    } else {
        s.to_owned()
    }
}

fn json_escape(s: &str) -> String {
    use std::fmt::Write;
    let mut out = String::with_capacity(s.len() + 4);
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out
}

fn write_treemap_csv(
    path: &Path,
    report: &ScanReport,
    zoom_id: u32,
    ids: &[u32],
) -> Result<usize, String> {
    use std::io::{BufWriter, Write};
    let file = std::fs::File::create(path).map_err(|e| e.to_string())?;
    let mut w = BufWriter::new(file);
    writeln!(w, "path,name,type,extension,size_bytes,size_human,percent_of_view,files,dirs")
        .map_err(|e| e.to_string())?;
    let zoom_total = report
        .nodes
        .get(zoom_id as usize)
        .map(|n| n.size.max(1))
        .unwrap_or(1) as f64;
    for &nid in ids {
        let n = &report.nodes[nid as usize];
        let rel = report.node_rel_path(nid);
        let pct = (n.size as f64 / zoom_total) * 100.0;
        let kind = if n.is_dir { "dir" } else { "file" };
        writeln!(
            w,
            "{},{},{},{},{},{},{:.2},{},{}",
            csv_escape(&rel),
            csv_escape(report.node_name(nid)),
            kind,
            csv_escape(report.node_ext(nid)),
            n.size,
            csv_escape(&format_bytes(n.size)),
            pct,
            n.file_count,
            n.dir_count
        )
        .map_err(|e| e.to_string())?;
    }
    w.flush().map_err(|e| e.to_string())?;
    Ok(ids.len())
}

fn write_treemap_json(
    path: &Path,
    report: &ScanReport,
    zoom_id: u32,
    ids: &[u32],
) -> Result<usize, String> {
    use std::io::{BufWriter, Write};
    let file = std::fs::File::create(path).map_err(|e| e.to_string())?;
    let mut w = BufWriter::new(file);
    let zoom_node = report.nodes.get(zoom_id as usize);
    let zoom_total = zoom_node.map(|n| n.size).unwrap_or(0);
    let zoom_denom = zoom_total.max(1) as f64;
    let view_path = report.node_rel_path(zoom_id);

    writeln!(
        w,
        "{{\n  \"root\": \"{}\",\n  \"view_path\": \"{}\",\n  \"view_total_bytes\": {},\n  \"exported_count\": {},\n  \"items\": [",
        json_escape(&report.root.display().to_string()),
        json_escape(&view_path),
        zoom_total,
        ids.len()
    )
    .map_err(|e| e.to_string())?;

    for (idx, &nid) in ids.iter().enumerate() {
        let n = &report.nodes[nid as usize];
        let rel = report.node_rel_path(nid);
        let pct = (n.size as f64 / zoom_denom) * 100.0;
        let kind = if n.is_dir { "dir" } else { "file" };
        let comma = if idx + 1 < ids.len() { "," } else { "" };
        writeln!(
            w,
            "    {{\"path\":\"{}\",\"name\":\"{}\",\"type\":\"{}\",\"ext\":\"{}\",\"size_bytes\":{},\"size_human\":\"{}\",\"percent\":{:.2},\"files\":{},\"dirs\":{}}}{}",
            json_escape(&rel),
            json_escape(report.node_name(nid)),
            kind,
            json_escape(report.node_ext(nid)),
            n.size,
            json_escape(&format_bytes(n.size)),
            pct,
            n.file_count,
            n.dir_count,
            comma
        )
        .map_err(|e| e.to_string())?;
    }
    writeln!(w, "  ]\n}}").map_err(|e| e.to_string())?;
    w.flush().map_err(|e| e.to_string())?;
    Ok(ids.len())
}

fn write_duplicates_csv(
    path: &Path,
    report: &ScanReport,
    dup: &DuplicateReport,
) -> Result<usize, String> {
    use std::io::{BufWriter, Write};
    let file = std::fs::File::create(path).map_err(|e| e.to_string())?;
    let mut w = BufWriter::new(file);
    writeln!(
        w,
        "group_id,sha256_prefix,copies,size_bytes,size_human,wasted_bytes,wasted_human,role,path"
    )
    .map_err(|e| e.to_string())?;
    let mut rows = 0usize;
    for (gidx, g) in dup.groups.iter().enumerate() {
        let sz_h = format_bytes(g.size);
        let wasted_h = format_bytes(g.wasted_bytes);
        for (idx, &nid) in g.node_ids.iter().enumerate() {
            let role = if idx == 0 { "Original" } else { "Duplicate" };
            let rel = report.node_rel_path(nid);
            writeln!(
                w,
                "{},{},{},{},{},{},{},{},{}",
                gidx + 1,
                csv_escape(&g.hash_hex),
                g.node_ids.len(),
                g.size,
                csv_escape(&sz_h),
                g.wasted_bytes,
                csv_escape(&wasted_h),
                role,
                csv_escape(&rel)
            )
            .map_err(|e| e.to_string())?;
            rows += 1;
        }
    }
    w.flush().map_err(|e| e.to_string())?;
    Ok(rows)
}

fn write_duplicates_json(
    path: &Path,
    report: &ScanReport,
    dup: &DuplicateReport,
) -> Result<usize, String> {
    use std::io::{BufWriter, Write};
    let file = std::fs::File::create(path).map_err(|e| e.to_string())?;
    let mut w = BufWriter::new(file);
    writeln!(
        w,
        "{{\n  \"root\": \"{}\",\n  \"total_wasted_bytes\": {},\n  \"group_count\": {},\n  \"groups\": [",
        json_escape(&report.root.display().to_string()),
        dup.total_wasted_bytes,
        dup.groups.len()
    )
    .map_err(|e| e.to_string())?;

    for (gidx, g) in dup.groups.iter().enumerate() {
        let comma_g = if gidx + 1 < dup.groups.len() { "," } else { "" };
        write!(
            w,
            "    {{\"group_id\":{},\"sha256\":\"{}\",\"size_bytes\":{},\"wasted_bytes\":{},\"paths\":[",
            gidx + 1,
            json_escape(&g.hash_hex),
            g.size,
            g.wasted_bytes
        )
        .map_err(|e| e.to_string())?;
        for (pidx, &nid) in g.node_ids.iter().enumerate() {
            let comma_p = if pidx + 1 < g.node_ids.len() { "," } else { "" };
            let rel = report.node_rel_path(nid);
            write!(w, "\"{}\"{}", json_escape(&rel), comma_p).map_err(|e| e.to_string())?;
        }
        writeln!(w, "]}}{}", comma_g).map_err(|e| e.to_string())?;
    }
    writeln!(w, "  ]\n}}").map_err(|e| e.to_string())?;
    w.flush().map_err(|e| e.to_string())?;
    Ok(dup.groups.len())
}

fn cleanup_csv_cell(value: &str) -> String {
    if value.starts_with(['=', '+', '-', '@', '\t', '\r', '\n']) {
        csv_escape(&format!("'{value}"))
    } else {
        csv_escape(value)
    }
}

fn write_cleanup_export(
    path: &Path,
    report: &ScanReport,
    cleanup: &CleanupResult,
    kind: CleanupKind,
    selected: &HashSet<u32>,
    stale: bool,
    json: bool,
) -> Result<usize, String> {
    use std::io::{BufWriter, Write};

    let rows: Vec<_> = cleanup.rows.iter().filter(|row| {
        report.nodes.get(row.id as usize).is_some_and(|node| node.parent != NO_PARENT)
    }).collect();
    let file = std::fs::File::create(path).map_err(|err| err.to_string())?;
    let mut writer = BufWriter::new(file);
    let root = report.root.display().to_string();
    let total: u64 = rows.iter().map(|row| report.nodes[row.id as usize].size).sum();
    let result = (|| -> std::io::Result<()> {
        if json {
            writeln!(writer,
                "{{\n  \"root\": \"{}\",\n  \"category\": \"{}\",\n  \"candidate_count\": {},\n  \"potential_bytes\": {},\n  \"unreadable\": {},\n  \"stale\": {},\n  \"items\": [",
                json_escape(&root), json_escape(kind.label()), rows.len(), total, cleanup.unreadable, stale)?;
        } else {
            writeln!(writer, "root,category,path,type,size_bytes,size_human,reason,selected,stale")?;
        }
        for (index, row) in rows.iter().enumerate() {
            let node = &report.nodes[row.id as usize];
            let rel = report.node_rel_path(row.id);
            let item_type = if node.is_dir { "dir" } else { "file" };
            let checked = selected.contains(&row.id);
            if json {
                let comma = if index + 1 < rows.len() { "," } else { "" };
                writeln!(writer,
                    "    {{\"path\":\"{}\",\"type\":\"{}\",\"size_bytes\":{},\"size_human\":\"{}\",\"reason\":\"{}\",\"selected\":{}}}{}",
                    json_escape(&rel), item_type, node.size, json_escape(&format_bytes(node.size)),
                    json_escape(&row.reason), checked, comma)?;
            } else {
                writeln!(writer, "{},{},{},{},{},{},{},{},{}",
                    cleanup_csv_cell(&root), csv_escape(kind.label()), cleanup_csv_cell(&rel),
                    item_type, node.size, csv_escape(&format_bytes(node.size)),
                    cleanup_csv_cell(&row.reason), checked, stale)?;
            }
        }
        if json { writeln!(writer, "  ]\n}}")?; }
        writer.flush()
    })();
    result.map_err(|err| err.to_string())?;
    Ok(rows.len())
}

impl QuotaApp {
    pub fn new(cc: &eframe::CreationContext<'_>, initial_scan: Option<PathBuf>) -> Self {
        let has_serif = Self::configure_fonts(&cc.egui_ctx);
        Self::configure_theme(&cc.egui_ctx);
        let drives = Vec::new();
        let elevated = is_elevated();
        let res_cfg = load_resource_settings();
        disk_limiter().set_limit_mbps(res_cfg.disk_limit_mbps);
        set_cpu_limit_pct(res_cfg.cpu_limit_pct);
        set_ram_limit_mb(res_cfg.ram_limit_mb);
        let default_target = initial_scan
            .as_ref()
            .map(|p| p.display().to_string())
            .or_else(|| std::env::var("SystemDrive").ok().map(|drive| format!("{drive}\\")))
            .unwrap_or_default();
        let init_log = if elevated {
            "Administrator mode active ($MFT enabled) — choose a drive or folder to scan."
                .to_string()
        } else {
            "Select a drive above or Browse Folder to scan disk space.".to_string()
        };

        let mut app = Self {
            drives,
            drive_refresh: None,
            target_path: default_target,
            report: None,
            dup_report: None,
            cleanup_kind: CleanupKind::Suggestions,
            cleanup_min_mb: 1,
            cleanup_min_days: 365,
            cleanup_result: None,
            cleanup_gen: u64::MAX,
            cleanup_cancel: None,
            cleanup_empty_selected: HashSet::new(),
            tab: ViewTab::Treemap,
            zoom_node_id: 0,
            active_node: None,
            scroll_to_node: None,
            split_ratio: load_split_ratio(),
            expanded_dirs: HashSet::from([0]),
            selected_nodes: HashSet::new(),
            permanent_delete: false,
            min_dup_mb: 1,
            search_filter: String::new(),
            ext_filter: None,
            context_menu: None,
            pending_delete: None,
            busy: false,
            busy_label: String::new(),
            counters: None,
            duplicate_progress: None,
            duplicate_exclusions: load_duplicate_exclusions(),
            duplicates_after_scan: false,
            rx: None,
            logs: vec![init_log],
            cached_tiles: Vec::new(),
            protected_tiles: HashMap::new(),
            protected_tiles_gen: 0,
            cached_report_gen: u64::MAX,
            cached_ram_cap: 0,
            cached_zoom_id: u32::MAX,
            cached_bounds: Rect::NOTHING,
            cached_cam_zoom: 1.0,
            cached_cam_pan_x: 0.0,
            cached_cam_pan_y: 0.0,
            last_cam_zoom_node: 0,
            cam_zoom: 1.0,
            cam_pan_x: 0.0,
            cam_pan_y: 0.0,
            report_gen: 0,
            search_cache_query: String::new(),
            search_cache_zoom: u32::MAX,
            search_cache_gen: 0,
            tree_rows: Vec::new(),
            tree_rows_key: None,
            search_pending: Vec::new(),
            search_rows: Vec::new(),
            large_files_key: None,
            large_files_cursor: 0,
            large_files_rows: Vec::new(),
            search_match_ids: HashSet::new(),
            search_ancestor_ids: HashSet::new(),
            show_log: true,
            has_serif,
            title_bar_initialized: false,
            elevated,
            disk_limit_mbps: res_cfg.disk_limit_mbps,
            cpu_limit_pct: res_cfg.cpu_limit_pct,
            ram_limit_mb: res_cfg.ram_limit_mb,
            fs_watcher: None,
            live_scan: res_cfg.live_scan,
        };
        app.refresh_drives(cc.egui_ctx.clone());
        if let Some(dir) = initial_scan {
            if dir.is_dir() {
                app.start_scan(dir);
            }
        }
        app
    }

    fn collect_export_treemap_ids(&mut self) -> Vec<u32> {
        self.refresh_search_cache(None);
        let Some(report) = &self.report else {
            return Vec::new();
        };
        let nodes = &report.nodes;
        if self.zoom_node_id as usize >= nodes.len() {
            return Vec::new();
        }
        let active_ext = self.ext_filter.as_deref();
        let search_active = !self.search_cache_query.is_empty() && self.search_pending.is_empty();
        let mut out = Vec::new();
        let mut stack = vec![self.zoom_node_id];
        while let Some(nid) = stack.pop() {
            let n = &nodes[nid as usize];
            if nid != 0 && n.parent == NO_PARENT {
                continue;
            }
            let ext_ok = active_ext
                .map(|ext| node_matches_ext(report, nid, ext))
                .unwrap_or(true);
            let search_ok = if search_active {
                nid == self.zoom_node_id
                    || node_matches_search(
                        report,
                        nid,
                        self.zoom_node_id,
                        &self.search_match_ids,
                        &self.search_ancestor_ids,
                    )
            } else {
                true
            };
            if ext_ok && search_ok {
                out.push(nid);
            }
            if n.is_dir {
                for &cid in report.node_children(nid).iter().rev() {
                    stack.push(cid);
                }
            }
        }
        out.sort_unstable_by(|&a, &b| nodes[b as usize].size.cmp(&nodes[a as usize].size));
        out
    }

    fn handle_export(&mut self, action: ExportAction) {
        match action {
            ExportAction::TreemapCsv => {
                let ids = self.collect_export_treemap_ids();
                let Some(report) = &self.report else {
                    return;
                };
                if let Some(save_path) = rfd::FileDialog::new()
                    .set_file_name("quota_treemap.csv")
                    .add_filter("CSV", &["csv"])
                    .save_file()
                {
                    match write_treemap_csv(&save_path, report, self.zoom_node_id, &ids) {
                        Ok(n) => self.push_log(format!(
                            "Exported {n} treemap entries to {}",
                            save_path.display()
                        )),
                        Err(e) => self.push_log(format!("Export error: {e}")),
                    }
                }
            }
            ExportAction::TreemapJson => {
                let ids = self.collect_export_treemap_ids();
                let Some(report) = &self.report else {
                    return;
                };
                if let Some(save_path) = rfd::FileDialog::new()
                    .set_file_name("quota_treemap.json")
                    .add_filter("JSON", &["json"])
                    .save_file()
                {
                    match write_treemap_json(&save_path, report, self.zoom_node_id, &ids) {
                        Ok(n) => self.push_log(format!(
                            "Exported {n} treemap entries to {}",
                            save_path.display()
                        )),
                        Err(e) => self.push_log(format!("Export error: {e}")),
                    }
                }
            }
            ExportAction::CleanupCsv | ExportAction::CleanupJson => {
                let (Some(report), Some(cleanup)) = (&self.report, &self.cleanup_result) else {
                    return;
                };
                let json = matches!(action, ExportAction::CleanupJson);
                let (extension, label) = if json { ("json", "JSON") } else { ("csv", "CSV") };
                if let Some(save_path) = rfd::FileDialog::new()
                    .set_file_name(format!("quota_cleanup.{extension}"))
                    .add_filter(label, &[extension])
                    .save_file()
                {
                    match write_cleanup_export(
                        &save_path, report, cleanup, self.cleanup_kind, &self.selected_nodes,
                        self.cleanup_gen != self.report_gen, json,
                    ) {
                        Ok(n) => self.push_log(format!("Exported {n} cleanup candidates to {}", save_path.display())),
                        Err(err) => self.push_log(format!("Export error: {err}")),
                    }
                }
            }
            ExportAction::DuplicatesCsv => {
                let (Some(report), Some(dup)) = (&self.report, &self.dup_report) else {
                    return;
                };
                if let Some(save_path) = rfd::FileDialog::new()
                    .set_file_name("quota_duplicates.csv")
                    .add_filter("CSV", &["csv"])
                    .save_file()
                {
                    match write_duplicates_csv(&save_path, report, dup) {
                        Ok(n) => self.push_log(format!(
                            "Exported {n} duplicate file rows to {}",
                            save_path.display()
                        )),
                        Err(e) => self.push_log(format!("Export error: {e}")),
                    }
                }
            }
            ExportAction::DuplicatesJson => {
                let (Some(report), Some(dup)) = (&self.report, &self.dup_report) else {
                    return;
                };
                if let Some(save_path) = rfd::FileDialog::new()
                    .set_file_name("quota_duplicates.json")
                    .add_filter("JSON", &["json"])
                    .save_file()
                {
                    match write_duplicates_json(&save_path, report, dup) {
                        Ok(n) => self.push_log(format!(
                            "Exported {n} duplicate groups to {}",
                            save_path.display()
                        )),
                        Err(e) => self.push_log(format!("Export error: {e}")),
                    }
                }
            }
        }
    }

    fn refresh_search_cache(&mut self, ctx: Option<&egui::Context>) {
        let needle = self.search_filter.trim().to_ascii_lowercase();
        if self.search_cache_query != needle
            || self.search_cache_zoom != self.zoom_node_id
            || self.search_cache_gen != self.report_gen
        {
            self.search_cache_query = needle.clone();
            self.search_cache_zoom = self.zoom_node_id;
            self.search_cache_gen = self.report_gen;
            self.search_rows.clear();
            self.search_match_ids.clear();
            self.search_ancestor_ids.clear();
            self.search_pending.clear();
            if !needle.is_empty() {
                self.search_pending.push(self.zoom_node_id);
            }
        }

        if self.search_pending.is_empty() {
            return;
        }
        let Some(report) = &self.report else {
            return;
        };
        let nodes = &report.nodes;
        if self.zoom_node_id as usize >= nodes.len() {
            return;
        }

        let has_sep = needle.contains('\\') || needle.contains('/');
        let norm_needle = if has_sep {
            needle.replace('/', "\\")
        } else {
            needle
        };

        let deadline = std::time::Instant::now() + std::time::Duration::from_millis(3);
        let mut visited = 0;
        while let Some(nid) = self.search_pending.pop() {
            let node = &nodes[nid as usize];
            if nid != self.zoom_node_id {
                let matched = if has_sep {
                    contains_ignore_case(&report.node_rel_path(nid), &norm_needle)
                } else {
                    contains_ignore_case(report.node_name(nid), &norm_needle)
                };
                if matched {
                    self.search_match_ids.insert(nid);
                    let mut p = node.parent;
                    let mut guard = 0usize;
                    while p != NO_PARENT && guard < 128 {
                        guard += 1;
                        if !self.search_ancestor_ids.insert(p) {
                            break;
                        }
                        if p == self.zoom_node_id {
                            break;
                        }
                        p = nodes[p as usize].parent;
                    }
                }
            }
            if node.is_dir {
                for &cid in report.node_children(nid).iter().rev() {
                    self.search_pending.push(cid);
                }
            }
            visited += 1;
            if visited % 128 == 0
                && !self.search_pending.is_empty()
                && std::time::Instant::now() >= deadline
            {
                if let Some(ctx) = ctx {
                    ctx.request_repaint();
                    return;
                }
            }
        }

        if self.search_match_ids.is_empty() {
            return;
        }

        let max_rows = effective_tree_row_cap();
        let mut row_stack = vec![(self.zoom_node_id, 0usize)];
        while let Some((nid, depth)) = row_stack.pop() {
            self.search_rows.push((nid, depth));
            if self.search_rows.len() >= max_rows {
                break;
            }
            let node = &nodes[nid as usize];
            if node.is_dir && (nid == self.zoom_node_id || self.search_ancestor_ids.contains(&nid))
            {
                for &cid in report.node_children(nid).iter().rev() {
                    if self.search_match_ids.contains(&cid)
                        || self.search_ancestor_ids.contains(&cid)
                    {
                        row_stack.push((cid, depth + 1));
                    }
                }
            }
        }
    }

    fn push_log(&mut self, msg: String) {
        let max_logs = if ram_limit_mb() < 512 { 40 } else { 120 };
        self.logs.push(msg);
        if self.logs.len() > max_logs {
            let excess = self.logs.len() - max_logs;
            self.logs.drain(0..excess);
        }
    }

    fn configure_fonts(ctx: &egui::Context) -> bool {
        let mut fonts = FontDefinitions::default();
        let mut has_serif = false;
        let windir = std::env::var("WINDIR").unwrap_or_else(|_| "C:\\Windows".to_string());
        for name in ["times.ttf", "georgia.ttf"] {
            let path = format!("{windir}\\Fonts\\{name}");
            if let Ok(bytes) = std::fs::read(&path) {
                fonts
                    .font_data
                    .insert("editorial_serif".to_owned(), FontData::from_owned(bytes));
                fonts
                    .families
                    .entry(FontFamily::Name("EditorialSerif".into()))
                    .or_default()
                    .insert(0, "editorial_serif".to_owned());
                has_serif = true;
                break;
            }
        }
        for name in ["Geist-Regular.ttf", "Inter-Regular.ttf", "Aptos.ttf", "segoeui.ttf", "arial.ttf"] {
            let path = format!("{windir}\\Fonts\\{name}");
            if let Ok(bytes) = std::fs::read(&path) {
                fonts
                    .font_data
                    .insert("ui_sans".to_owned(), FontData::from_owned(bytes));
                fonts
                    .families
                    .entry(FontFamily::Proportional)
                    .or_default()
                    .insert(0, "ui_sans".to_owned());
                break;
            }
        }
        for name in ["GeistMono-Regular.ttf", "CascadiaMono.ttf", "consola.ttf", "cour.ttf"] {
            let path = format!("{windir}\\Fonts\\{name}");
            if let Ok(bytes) = std::fs::read(&path) {
                fonts
                    .font_data
                    .insert("ui_mono".to_owned(), FontData::from_owned(bytes));
                fonts
                    .families
                    .entry(FontFamily::Monospace)
                    .or_default()
                    .insert(0, "ui_mono".to_owned());
                break;
            }
        }
        ctx.set_fonts(fonts);
        has_serif
    }

    fn configure_theme(ctx: &egui::Context) {
        let mut style = (*ctx.style()).clone();
        let mut visuals = egui::Visuals::dark();
        let black = Color32::BLACK;
        let thumb = Color32::from_rgb(38, 38, 38);
        let thumb_hover = Color32::from_rgb(64, 64, 64);

        visuals.dark_mode = true;
        visuals.panel_fill = black;
        visuals.window_fill = black;
        visuals.extreme_bg_color = black;
        visuals.faint_bg_color = Color32::from_rgb(10, 10, 10);
        visuals.selection.bg_fill = Color32::from_rgb(38, 38, 38);
        visuals.selection.stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.text_cursor.stroke = Stroke::new(1.5_f32, Color32::WHITE);
        visuals.popup_shadow = egui::epaint::Shadow::NONE;
        visuals.window_shadow = egui::epaint::Shadow::NONE;
        visuals.window_rounding = Rounding::ZERO;
        visuals.menu_rounding = Rounding::ZERO;
        visuals.window_stroke = Stroke::new(1.0_f32, Color32::from_rgb(64, 64, 64));
        visuals.widgets.noninteractive.bg_fill = black;
        visuals.widgets.noninteractive.weak_bg_fill = black;
        visuals.widgets.noninteractive.bg_stroke =
            Stroke::new(1.0_f32, Color32::from_rgb(28, 28, 28));
        visuals.widgets.noninteractive.fg_stroke =
            Stroke::new(1.0_f32, Color32::from_rgb(163, 163, 163));
        visuals.widgets.noninteractive.rounding = Rounding::ZERO;
        visuals.widgets.inactive.bg_fill = thumb;
        visuals.widgets.inactive.weak_bg_fill = thumb;
        visuals.widgets.inactive.bg_stroke =
            Stroke::new(1.0_f32, Color32::from_rgb(38, 38, 38));
        visuals.widgets.inactive.fg_stroke = Stroke::new(1.0_f32, Color32::from_rgb(212, 212, 212));
        visuals.widgets.inactive.rounding = Rounding::ZERO;
        visuals.widgets.hovered.bg_fill = thumb_hover;
        visuals.widgets.hovered.weak_bg_fill = thumb_hover;
        visuals.widgets.hovered.bg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.hovered.fg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.hovered.rounding = Rounding::ZERO;
        visuals.widgets.active.bg_fill = thumb_hover;
        visuals.widgets.active.weak_bg_fill = thumb_hover;
        visuals.widgets.active.bg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.active.fg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.active.rounding = Rounding::ZERO;
        visuals.widgets.open.bg_fill = black;
        visuals.widgets.open.weak_bg_fill = black;
        visuals.widgets.open.bg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.open.fg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.open.rounding = Rounding::ZERO;
        style.visuals = visuals;
        style.spacing.item_spacing = Vec2::new(8.0_f32, 0.0_f32);
        style.spacing.scroll = egui::style::ScrollStyle {
            floating: false,
            bar_width: 6.0_f32,
            handle_min_length: 24.0_f32,
            bar_inner_margin: 0.0_f32,
            bar_outer_margin: 0.0_f32,
            foreground_color: false,
            ..Default::default()
        };
        ctx.set_style(style);
    }

    fn update_fs_watcher(&mut self, ctx: &egui::Context) {
        if !self.live_scan {
            self.fs_watcher = None;
        } else if self.fs_watcher.is_none() && self.counters.is_none() {
            if let Some(report) = &self.report {
                self.fs_watcher = FsWatcher::start(report.root.clone(), ctx.clone());
            }
        }
    }

    fn refresh_drives(&mut self, ctx: egui::Context) {
        let (tx, rx) = mpsc::channel();
        self.drive_refresh = Some(rx);
        thread::spawn(move || {
            let _ = tx.send(list_drives());
            ctx.request_repaint();
        });
    }

    fn start_scan(&mut self, path: PathBuf) {
        if self.busy {
            return;
        }
        if let Some(watcher) = self.fs_watcher.take() {
            thread::spawn(move || drop(watcher));
        }
        self.target_path = path.display().to_string();
        self.busy = true;
        self.busy_label = format!("Scanning {}...", self.target_path);
        if let Some(old_dup) = self.dup_report.take() {
            thread::spawn(move || drop(old_dup));
        }
        self.selected_nodes.clear();
        self.cleanup_empty_selected.clear();
        self.cleanup_result = None;
        self.active_node = None;
        self.scroll_to_node = None;
        self.ext_filter = None;
        self.context_menu = None;
        self.pending_delete = None;
        self.cached_tiles.clear();
        self.cached_zoom_id = u32::MAX;
        self.cam_zoom = 1.0;
        self.cam_pan_x = 0.0;
        self.cam_pan_y = 0.0;
        self.push_log(format!("Scanning {}", self.target_path));

        let counters = Arc::new(ScanCounters::new());
        self.counters = Some(Arc::clone(&counters));
        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);

        thread::spawn(move || {
            let report = scan_path(&path, &counters);
            let _ = tx.send(WorkerMsg::Scanned(report));
        });
    }

    fn start_cleanup(&mut self, ctx: &egui::Context) {
        if self.busy { return; }
        let Some(report) = self.report.clone() else { return; };
        let kind = self.cleanup_kind;
        let min_bytes = u64::from(self.cleanup_min_mb) * 1024 * 1024;
        let min_days = self.cleanup_min_days;
        let cancel = Arc::new(AtomicBool::new(false));
        self.cleanup_cancel = Some(Arc::clone(&cancel));
        self.cleanup_result = None;
        self.cleanup_gen = self.report_gen;
        self.busy = true;
        self.busy_label = format!("Finding {}...", kind.label().to_lowercase());
        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);
        let ctx = ctx.clone();
        thread::spawn(move || {
            let result = find_cleanup_candidates(&report, kind, min_bytes, min_days, &cancel);
            let _ = tx.send(WorkerMsg::Cleanup(result));
            ctx.request_repaint();
        });
    }

    fn start_duplicates(&mut self) {
        if self.busy {
            return;
        }
        let Some(report) = self.report.clone() else {
            let target = PathBuf::from(&self.target_path);
            if target.is_dir() {
                self.start_scan(target);
                self.duplicates_after_scan = true;
            } else {
                self.push_log("No default drive is available for duplicate checking.".to_string());
            }
            return;
        };
        self.busy = true;
        self.busy_label = "Checking for duplicates...".to_string();
        self.push_log(format!("Searching duplicates (>= {} MB)...", self.min_dup_mb));
        let min_bytes = self.min_dup_mb.saturating_mul(1024 * 1024);
        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);
        let progress = Arc::new(DuplicateProgress::default());
        self.duplicate_progress = Some(Arc::clone(&progress));
        let exclusions = self.duplicate_exclusions.clone();

        thread::spawn(move || {
            let result = find_duplicates_cancellable(&report, min_bytes, &exclusions, &progress);
            // Release the shared report before the UI resumes applying live changes.
            drop(report);
            let _ = tx.send(WorkerMsg::Duplicates(result));
        });
    }

    fn draw_duplicate_exclusions(&mut self, ui: &mut egui::Ui) {
        let label = if self.duplicate_exclusions.is_empty() {
            "Exclude Folders".to_string()
        } else {
            format!("Excluded ({})", self.duplicate_exclusions.len())
        };
        let button = Self::ui_button(
            ui,
            &label,
            if self.duplicate_exclusions.is_empty() {
                BtnStyle::Outline
            } else {
                BtnStyle::ActiveOutline
            },
            !self.busy,
            32.0,
        )
            .on_hover_text("Skip these folders and their contents in future duplicate checks");
        let id = ui.make_persistent_id("duplicate_exclusions");
        if button.clicked() {
            ui.memory_mut(|memory| memory.toggle_popup(id));
        }
        let mut changed = false;
        egui::popup_below_widget(
            ui,
            id,
            &button,
            egui::PopupCloseBehavior::CloseOnClickOutside,
            |ui| {
                ui.set_width(300.0);
                ui.spacing_mut().item_spacing = Vec2::new(8.0_f32, 6.0_f32);
                if Self::ui_button(ui, "Add Folder…", BtnStyle::OutlineInvert, true, 30.0).clicked() {
                    if let Some(path) = rfd::FileDialog::new().pick_folder() {
                        if !self.duplicate_exclusions.contains(&path) {
                            self.duplicate_exclusions.push(path);
                            changed = true;
                        }
                    }
                }
                let mut remove = None;
                egui::ScrollArea::vertical()
                    .max_height(180.0)
                    .show(ui, |ui| {
                        for (index, path) in self.duplicate_exclusions.iter().enumerate() {
                            ui.push_id(index, |ui| {
                                ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                                    if Self::ui_button(ui, "Remove", BtnStyle::Ghost, true, 22.0).clicked() {
                                        remove = Some(index);
                                    }
                                    ui.with_layout(
                                        egui::Layout::left_to_right(Align::Center),
                                        |ui| {
                                            ui.add(
                                                egui::Label::new(path.display().to_string())
                                                    .truncate(),
                                            );
                                        },
                                    );
                                })
                            });
                        }
                    });
                if let Some(index) = remove {
                    self.duplicate_exclusions.remove(index);
                    changed = true;
                }
            },
        );
        if changed {
            let path = duplicate_exclusions_path();
            let body = self
                .duplicate_exclusions
                .iter()
                .map(|path| path.display().to_string())
                .collect::<Vec<_>>()
                .join("\n");
            let result = std::fs::create_dir_all(path.parent().unwrap_or(Path::new(".")))
                .and_then(|_| std::fs::write(path, body));
            if let Err(err) = result {
                self.push_log(format!("Could not save duplicate exclusions: {err}"));
            }
        }
    }

    fn prepare_delete_selected(&mut self) {
        let Some(report) = &self.report else {
            return;
        };
        if self.busy || self.selected_nodes.is_empty() {
            return;
        }
        let mut items = Vec::new();
        let mut total_bytes = 0u64;
        let mut protected_warnings = Vec::new();
        for &id in &self.selected_nodes {
            if let Some(node) = report.nodes.get(id as usize) {
                if node.parent != NO_PARENT {
                    let mut ancestor = node.parent;
                    let mut covered = false;
                    while ancestor != NO_PARENT {
                        if self.selected_nodes.contains(&ancestor) { covered = true; break; }
                        ancestor = report.nodes[ancestor as usize].parent;
                    }
                    if covered { continue; }
                    let full_path = report.node_path(id);
                    if let Some(reason) = is_protected_system_path(&full_path) {
                        protected_warnings.push((full_path.display().to_string(), reason));
                    }
                    total_bytes += node.size;
                    items.push((full_path, node.size, node.is_dir));
                }
            }
        }
        if items.is_empty() {
            return;
        }
        self.pending_delete = Some(PendingDelete {
            items,
            total_bytes,
            protected_warnings,
        });
    }

    fn execute_delete(&mut self, items: Vec<(PathBuf, u64, bool)>) {
        if self.busy || items.is_empty() {
            return;
        }
        let permanent = self.permanent_delete;
        self.busy = true;
        self.busy_label = format!("Deleting {} items...", items.len());
        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);

        let empty_only = self.cleanup_empty_selected.clone();
        thread::spawn(move || {
            let res = delete_targets(&items, permanent, &empty_only);
            let _ = tx.send(WorkerMsg::Deleted(res));
        });
    }

    fn poll_worker(&mut self, ctx: &egui::Context) {
        let mut finished: Option<WorkerMsg> = None;

        if let Some(rx) = &self.rx {
            if let Ok(msg) = rx.try_recv() {
                finished = Some(msg);
            }
        }

        match finished {
            Some(WorkerMsg::Scanned(report)) => {
                let check_duplicates = std::mem::take(&mut self.duplicates_after_scan)
                    && !report.cancelled
                    && !report.nodes.is_empty();
                if report.cancelled {
                    self.push_log("Scan cancelled by user.".to_string());
                } else {
                    self.push_log(format!(
                        "Scanned {} files across {} dirs ({}) in {} ms [{}] (skipped {})",
                        report.total_files,
                        report.total_dirs,
                        format_bytes(report.total_bytes),
                        report.duration_ms,
                        report.scan_engine,
                        report.skipped_entries
                    ));
                    if let Some(counters) = &self.counters {
                        let tree_ms = counters.tree_ready_ms.load(Ordering::Relaxed);
                        self.push_log(format!(
                            "Scan and tree: {tree_ms} ms | File and extension indexes: {} ms",
                            report.duration_ms.saturating_sub(tree_ms),
                        ));
                    }
                    if report.scan_engine == "NTFS $MFT" {
                        if let Some(counters) = &self.counters {
                            let parse_ms = counters.directory_walk_ms.load(Ordering::Relaxed);
                            let tree = counters.tree_ready_ms.load(Ordering::Relaxed);
                            self.push_log(format!(
                                "MFT read & parse: {parse_ms} ms | Tree build: {} ms",
                                tree.saturating_sub(parse_ms)
                            ));
                        }
                    } else {
                        if let Some(counters) = &self.counters {
                            let walk = counters.directory_walk_ms.load(Ordering::Relaxed);
                            let tree = counters.tree_ready_ms.load(Ordering::Relaxed);
                            self.push_log(format!(
                                "Directory walk: {walk} ms | Arena build: {} ms",
                                tree.saturating_sub(walk)
                            ));
                        }
                        if report.root.to_string_lossy().len() <= 3 {
                            self.push_log(
                                "Tip: Click \"Admin (MFT)\" above to relaunch as Administrator for faster NTFS $MFT drive scans."
                                    .to_string(),
                            );
                        }
                    }
                    if let Some(old_report) = self.report.replace(Arc::new(report)) {
                        thread::spawn(move || drop(old_report));
                    }
                    self.zoom_node_id = 0;
                    self.last_cam_zoom_node = 0;
                    self.cam_zoom = 1.0;
                    self.cam_pan_x = 0.0;
                    self.cam_pan_y = 0.0;
                    self.report_gen = self.report_gen.wrapping_add(1);
                    self.active_node = None;
                    self.scroll_to_node = None;
                    self.expanded_dirs = HashSet::from([0]);
                    self.cached_tiles.clear();
                    self.cached_zoom_id = u32::MAX;
                }
                self.busy = false;
                self.busy_label.clear();
                self.counters = None;
                self.update_fs_watcher(ctx);
                self.rx = None;
                if check_duplicates {
                    self.start_duplicates();
                }
            }
            Some(WorkerMsg::Duplicates(result)) => {
                let cancelled = self
                    .duplicate_progress
                    .take()
                    .is_some_and(|flag| flag.cancelled.load(Ordering::Relaxed));
                if let Some(dup) = result.filter(|_| !cancelled) {
                    self.push_log(format!(
                        "Found {} duplicate groups ({} reclaimable, hashed {} candidates) in {} ms",
                        dup.groups.len(),
                        format_bytes(dup.total_wasted_bytes),
                        dup.hashed_candidates,
                        dup.duration_ms
                    ));
                    self.dup_report = Some(dup);
                } else {
                    self.push_log("Duplicate check cancelled.".to_string());
                }
                self.busy = false;
                self.busy_label.clear();
                self.rx = None;
            }
            Some(WorkerMsg::Cleanup(result)) => {
                let cancelled = self.cleanup_cancel.take().is_some_and(|flag| flag.load(Ordering::Relaxed));
                self.cleanup_result = if cancelled { None } else { result };
                self.busy = false;
                self.busy_label.clear();
                self.rx = None;
            }
            Some(WorkerMsg::Deleted(res)) => {
                self.push_log(format!(
                    "Deleted {} items ({} freed, mode: {})",
                    res.deleted_count,
                    format_bytes(res.freed_bytes),
                    if self.permanent_delete {
                        "Permanent"
                    } else {
                        "Recycle Bin"
                    }
                ));
                for err in res.errors {
                    self.push_log(format!("Error: {err}"));
                }
                if let Some(report) = &mut self.report {
                    if Arc::make_mut(report).remove_paths(&res.deleted_paths) {
                        self.report_gen = self.report_gen.wrapping_add(1);
                        if self.zoom_node_id != 0
                            && report
                                .nodes
                                .get(self.zoom_node_id as usize)
                                .is_some_and(|n| n.parent == NO_PARENT)
                        {
                            self.zoom_node_id = 0;
                        }
                        self.cached_tiles.clear();
                        self.cached_zoom_id = u32::MAX;
                    }
                }
                if let Some(old_dup) = self.dup_report.take() {
                    thread::spawn(move || drop(old_dup));
                }
                self.selected_nodes.clear();
                self.cleanup_empty_selected.clear();
                self.cleanup_result = None;
                self.active_node = None;
                self.refresh_drives(ctx.clone());
                self.busy = false;
                self.busy_label.clear();
                self.rx = None;
                trim_working_set();
            }
            None => {}
        }

        if !self.busy {
            let mut changed_any = false;
            if let (Some(w), Some(report)) = (&self.fs_watcher, &mut self.report) {
                while let Ok(batch) = w.rx.try_recv() {
                    if Arc::make_mut(report).apply_fs_changes(&batch) {
                        changed_any = true;
                    }
                }
            }
            if changed_any {
                if let (Some(result), Some(report)) = (&mut self.cleanup_result, &self.report) {
                    result.rows.retain(|row| report.nodes.get(row.id as usize).is_some_and(|node| node.parent != NO_PARENT));
                    result.bytes = result.rows.iter().map(|row| report.nodes[row.id as usize].size).sum();
                }
                self.report_gen = self.report_gen.wrapping_add(1);
                self.cached_zoom_id = u32::MAX;
                if let Some(report) = &self.report {
                    if self.zoom_node_id != 0
                        && report
                            .nodes
                            .get(self.zoom_node_id as usize)
                            .is_some_and(|n| n.parent == NO_PARENT)
                    {
                        self.zoom_node_id = 0;
                    }
                    if let Some(aid) = self.active_node {
                        if aid != 0
                            && report
                                .nodes
                                .get(aid as usize)
                                .is_some_and(|n| n.parent == NO_PARENT)
                        {
                            self.active_node = None;
                        }
                    }
                }
            }
        }
    }

    fn selected_bytes(&self) -> u64 {
        let Some(report) = &self.report else {
            return 0;
        };
        self.selected_nodes
            .iter()
            .filter_map(|&id| report.nodes.get(id as usize))
            .map(|n| n.size)
            .sum()
    }

    fn reveal_in_tree(&mut self, node_id: u32) {
        let Some(report) = &self.report else {
            return;
        };
        let mut cur = report
            .nodes
            .get(node_id as usize)
            .map(|n| n.parent)
            .unwrap_or(NO_PARENT);
        while cur != NO_PARENT {
            self.expanded_dirs.insert(cur);
            if cur == self.zoom_node_id {
                break;
            }
            cur = report
                .nodes
                .get(cur as usize)
                .map(|n| n.parent)
                .unwrap_or(NO_PARENT);
        }
        self.expanded_dirs.insert(self.zoom_node_id);
        self.active_node = Some(node_id);
        self.scroll_to_node = Some(node_id);
        self.tree_rows_key = None;
    }

    fn open_node_context_menu(&mut self, ctx: &egui::Context, pos: Pos2, node_id: u32) {
        self.active_node = Some(node_id);
        self.context_menu = Some(ContextMenuState {
            kind: ContextMenuKind::Node(node_id),
            pos,
            active_index: None,
            just_opened: true,
            screen_size: ctx.screen_rect().size(),
            last_rect: None,
        });
    }

    fn open_workspace_context_menu(&mut self, ctx: &egui::Context, pos: Pos2) {
        self.context_menu = Some(ContextMenuState {
            kind: ContextMenuKind::Workspace,
            pos,
            active_index: None,
            just_opened: true,
            screen_size: ctx.screen_rect().size(),
            last_rect: None,
        });
    }

    fn build_context_menu_items(&self, kind: ContextMenuKind) -> Vec<ContextMenuItem> {
        let mut items = Vec::new();
        match kind {
            ContextMenuKind::Node(nid) => {
                let Some(report) = self.report.as_ref() else {
                    return items;
                };
                let Some(node) = report.nodes.get(nid as usize) else {
                    return items;
                };
                let full = report.node_path(nid);
                items.push(ContextMenuItem::Action {
                    label: "Open in Explorer".to_owned(),
                    hint: None,
                    checked: false,
                    disabled: false,
                    action: ContextMenuAction::OpenInExplorer(full.clone()),
                });
                items.push(ContextMenuItem::Action {
                    label: "Copy Full Path".to_owned(),
                    hint: Some("Ctrl+C"),
                    checked: false,
                    disabled: false,
                    action: ContextMenuAction::CopyFullPath(full),
                });
                items.push(ContextMenuItem::Separator);
                if node.is_dir {
                    items.push(ContextMenuItem::Action {
                        label: "Zoom Into Folder".to_owned(),
                        hint: None,
                        checked: false,
                        disabled: false,
                        action: ContextMenuAction::ZoomIntoFolder(nid),
                    });
                } else {
                    items.push(ContextMenuItem::Action {
                        label: "Zoom To Parent Folder".to_owned(),
                        hint: None,
                        checked: false,
                        disabled: node.parent == NO_PARENT,
                        action: ContextMenuAction::ZoomToParent(node.parent),
                    });
                    let ext = report.node_ext(nid);
                    if !ext.is_empty() {
                        let ext_l = ext.to_ascii_lowercase();
                        let checked = self.ext_filter.as_deref() == Some(ext_l.as_str());
                        items.push(ContextMenuItem::Action {
                            label: format!("Highlight .{ext_l} Files"),
                            hint: None,
                            checked,
                            disabled: false,
                            action: ContextMenuAction::HighlightExt(ext_l),
                        });
                    }
                }
                if self.ext_filter.is_some() {
                    items.push(ContextMenuItem::Action {
                        label: "Clear Extension Highlight".to_owned(),
                        hint: None,
                        checked: true,
                        disabled: false,
                        action: ContextMenuAction::ClearExtFilter,
                    });
                }
                if node.parent != NO_PARENT {
                    let is_selected = self.selected_nodes.contains(&nid);
                    items.push(ContextMenuItem::Separator);
                    items.push(ContextMenuItem::Action {
                        label: if is_selected {
                            "Deselect Item".to_owned()
                        } else {
                            "Select Item".to_owned()
                        },
                        hint: None,
                        checked: is_selected,
                        disabled: false,
                        action: ContextMenuAction::ToggleSelect(nid),
                    });
                }
            }
            ContextMenuKind::Workspace => {
                let can_rescan = !self.busy
                    && !self.target_path.is_empty()
                    && Path::new(&self.target_path).is_dir();
                items.push(ContextMenuItem::Action {
                    label: "Rescan".to_owned(),
                    hint: None,
                    checked: false,
                    disabled: !can_rescan,
                    action: ContextMenuAction::Rescan,
                });
                items.push(ContextMenuItem::Action {
                    label: "Browse Folder...".to_owned(),
                    hint: None,
                    checked: false,
                    disabled: self.busy,
                    action: ContextMenuAction::BrowseFolder,
                });
                items.push(ContextMenuItem::Separator);
                items.push(ContextMenuItem::Action {
                    label: "Show Summary Log".to_owned(),
                    hint: None,
                    checked: self.show_log,
                    disabled: false,
                    action: ContextMenuAction::ToggleShowLog,
                });
                items.push(ContextMenuItem::Action {
                    label: "Live Scanning".to_owned(),
                    hint: None,
                    checked: self.live_scan,
                    disabled: false,
                    action: ContextMenuAction::ToggleLiveScan,
                });
                if self.ext_filter.is_some() {
                    items.push(ContextMenuItem::Action {
                        label: "Clear Extension Highlight".to_owned(),
                        hint: None,
                        checked: true,
                        disabled: false,
                        action: ContextMenuAction::ClearExtFilter,
                    });
                }
            }
        }
        items
    }

    fn render_context_menu(&mut self, ctx: &egui::Context) {
        let Some((kind, anchor_pos, mut active_index, just_opened, prev_screen_size)) = self
            .context_menu
            .as_ref()
            .map(|s| (s.kind, s.pos, s.active_index, s.just_opened, s.screen_size))
        else {
            return;
        };

        let items = self.build_context_menu_items(kind);
        if items.is_empty() {
            self.context_menu = None;
            return;
        }

        let screen_rect = ctx.screen_rect();
        let label_font = egui::FontId::proportional(12.0_f32);
        let hint_font = egui::FontId::monospace(10.0_f32);
        let pad_x = 12.0_f32;
        let pad_y = 6.0_f32;
        let gutter_w = 12.0_f32;
        let label_gap = 8.0_f32;
        let hint_gap = 16.0_f32;
        let sep_h = 9.0_f32;
        let frame_pad_y = 4.0_f32;
        let min_w = 220.0_f32;
        let max_w = 280.0_f32;

        let line_h = ctx.fonts(|f| f.row_height(&label_font)).max(15.0_f32);
        let row_h = (line_h + pad_y * 2.0_f32).max(28.0_f32);

        let mut desired_w = min_w;
        let mut total_h = frame_pad_y * 2.0_f32;
        let mut enabled_indices = Vec::new();
        for (idx, item) in items.iter().enumerate() {
            match item {
                ContextMenuItem::Separator => total_h += sep_h,
                ContextMenuItem::Action {
                    label,
                    hint,
                    disabled,
                    ..
                } => {
                    total_h += row_h;
                    if !*disabled {
                        enabled_indices.push(idx);
                    }
                    let lw = ctx.fonts(|f| {
                        f.layout_no_wrap(label.clone(), label_font.clone(), Color32::WHITE)
                            .size()
                            .x
                    });
                    let hw = hint
                        .map(|h| {
                            hint_gap
                                + ctx.fonts(|f| {
                                    f.layout_no_wrap(h.to_owned(), hint_font.clone(), Color32::WHITE)
                                        .size()
                                        .x
                                })
                        })
                        .unwrap_or(0.0_f32);
                    let item_w = pad_x * 2.0_f32 + gutter_w + label_gap + lw + hw;
                    desired_w = desired_w.max(item_w);
                }
            }
        }
        let menu_w = desired_w.clamp(min_w, max_w);
        let clamped_pos = clamp_menu_position(anchor_pos.x, anchor_pos.y, menu_w, total_h, screen_rect);

        let mut close = false;
        let mut triggered: Option<ContextMenuAction> = None;

        let (esc_pressed, down_pressed, up_pressed, home_pressed, end_pressed, confirm_pressed, scrolled, lost_focus, pointer_moved) =
            ctx.input(|i| {
                (
                    i.key_pressed(egui::Key::Escape),
                    i.key_pressed(egui::Key::ArrowDown),
                    i.key_pressed(egui::Key::ArrowUp),
                    i.key_pressed(egui::Key::Home),
                    i.key_pressed(egui::Key::End),
                    i.key_pressed(egui::Key::Enter) || i.key_pressed(egui::Key::Space),
                    i.raw_scroll_delta != Vec2::ZERO,
                    i.events
                        .iter()
                        .any(|e| matches!(e, egui::Event::WindowFocused(false))),
                    i.pointer.delta() != Vec2::ZERO,
                )
            });

        if esc_pressed || scrolled || lost_focus || screen_rect.size() != prev_screen_size {
            close = true;
        } else if !enabled_indices.is_empty() {
            if down_pressed {
                let next_pos = match active_index.and_then(|ai| enabled_indices.iter().position(|&e| e == ai)) {
                    Some(p) => (p + 1) % enabled_indices.len(),
                    None => 0,
                };
                active_index = Some(enabled_indices[next_pos]);
            } else if up_pressed {
                let next_pos = match active_index.and_then(|ai| enabled_indices.iter().position(|&e| e == ai)) {
                    Some(p) => (p + enabled_indices.len() - 1) % enabled_indices.len(),
                    None => enabled_indices.len() - 1,
                };
                active_index = Some(enabled_indices[next_pos]);
            } else if home_pressed {
                active_index = Some(enabled_indices[0]);
            } else if end_pressed {
                active_index = Some(*enabled_indices.last().unwrap());
            } else if confirm_pressed {
                if let Some(ai) = active_index {
                    if let Some(ContextMenuItem::Action {
                        disabled: false,
                        action,
                        ..
                    }) = items.get(ai)
                    {
                        triggered = Some(action.clone());
                        close = true;
                    }
                }
            }
        }

        let area_resp = egui::Area::new(egui::Id::new("quota_context_menu"))
            .order(egui::Order::Foreground)
            .fixed_pos(clamped_pos)
            .show(ctx, |ui| {
                egui::Frame::none()
                    .fill(Color32::BLACK)
                    .stroke(Stroke::new(1.0_f32, Color32::from_rgb(64, 64, 64)))
                    .shadow(egui::epaint::Shadow {
                        offset: Vec2::new(0.0_f32, 12.0_f32),
                        blur: 32.0_f32,
                        spread: 0.0_f32,
                        color: Color32::from_rgba_unmultiplied(0, 0, 0, 217),
                    })
                    .inner_margin(egui::Margin::symmetric(0.0_f32, frame_pad_y))
                    .show(ui, |ui| {
                        ui.spacing_mut().item_spacing = Vec2::ZERO;
                        ui.set_min_width(menu_w);
                        ui.set_max_width(menu_w);

                        for (idx, item) in items.iter().enumerate() {
                            match item {
                                ContextMenuItem::Separator => {
                                    let (sep_rect, _) = ui.allocate_exact_size(
                                        Vec2::new(menu_w, sep_h),
                                        Sense::hover(),
                                    );
                                    let y = sep_rect.center().y.round();
                                    ui.painter().line_segment(
                                        [Pos2::new(sep_rect.left(), y), Pos2::new(sep_rect.right(), y)],
                                        Stroke::new(1.0_f32, Color32::from_rgb(38, 38, 38)),
                                    );
                                }
                                ContextMenuItem::Action {
                                    label,
                                    hint,
                                    checked,
                                    disabled,
                                    action,
                                } => {
                                    let (row_rect, row_resp) = ui.allocate_exact_size(
                                        Vec2::new(menu_w, row_h),
                                        if *disabled {
                                            Sense::hover()
                                        } else {
                                            Sense::click()
                                        },
                                    );
                                    if row_resp.hovered() {
                                        ctx.set_cursor_icon(if *disabled {
                                            CursorIcon::NotAllowed
                                        } else {
                                            CursorIcon::PointingHand
                                        });
                                        if pointer_moved {
                                            active_index = if *disabled { None } else { Some(idx) };
                                        }
                                    }
                                    let is_active = !*disabled && active_index == Some(idx);
                                    let bg = if is_active {
                                        Color32::WHITE
                                    } else {
                                        Color32::BLACK
                                    };
                                    let label_color = if *disabled {
                                        Color32::from_rgb(82, 82, 82)
                                    } else if is_active {
                                        Color32::BLACK
                                    } else {
                                        Color32::from_rgb(229, 229, 229)
                                    };
                                    let hint_color = if *disabled || is_active {
                                        Color32::from_rgb(64, 64, 64)
                                    } else {
                                        Color32::from_rgb(115, 115, 115)
                                    };

                                    ui.painter().rect_filled(row_rect, Rounding::ZERO, bg);

                                    if *checked {
                                        let cx = row_rect.left() + pad_x + gutter_w * 0.5_f32;
                                        let cy = row_rect.center().y;
                                        let chk = Stroke::new(1.75_f32, label_color);
                                        ui.painter().line_segment(
                                            [
                                                Pos2::new(cx - 4.0_f32, cy + 0.2_f32),
                                                Pos2::new(cx - 1.2_f32, cy + 3.0_f32),
                                            ],
                                            chk,
                                        );
                                        ui.painter().line_segment(
                                            [
                                                Pos2::new(cx - 1.2_f32, cy + 3.0_f32),
                                                Pos2::new(cx + 4.2_f32, cy - 2.8_f32),
                                            ],
                                            chk,
                                        );
                                    }

                                    let hint_galley = hint.map(|h| {
                                        ctx.fonts(|f| {
                                            f.layout_no_wrap(
                                                h.to_owned(),
                                                hint_font.clone(),
                                                hint_color,
                                            )
                                        })
                                    });
                                    let reserved_hint = hint_galley
                                        .as_ref()
                                        .map(|g| g.size().x + hint_gap)
                                        .unwrap_or(0.0_f32);
                                    let label_left = row_rect.left() + pad_x + gutter_w + label_gap;
                                    let max_label_w = (row_rect.right() - pad_x - reserved_hint - label_left).max(0.0_f32);
                                    let fitted = truncate_menu_label(ctx, label, &label_font, max_label_w);
                                    let label_galley = ctx.fonts(|f| {
                                        f.layout_no_wrap(fitted, label_font.clone(), label_color)
                                    });
                                    let label_pos = Pos2::new(
                                        label_left,
                                        row_rect.center().y - label_galley.size().y * 0.5_f32,
                                    );
                                    ui.painter().galley(label_pos, label_galley, label_color);

                                    if let Some(hg) = hint_galley {
                                        let h_pos = Pos2::new(
                                            row_rect.right() - pad_x - hg.size().x,
                                            row_rect.center().y - hg.size().y * 0.5_f32,
                                        );
                                        ui.painter().galley(h_pos, hg, hint_color);
                                    }

                                    if !*disabled && row_resp.clicked() {
                                        triggered = Some(action.clone());
                                        close = true;
                                    }
                                }
                            }
                        }
                    });
            });

        if !close && !just_opened {
            let clicked_outside = ctx.input(|i| {
                i.pointer.any_pressed()
                    && i.pointer
                        .interact_pos()
                        .map(|pos| !area_resp.response.rect.contains(pos))
                        .unwrap_or(false)
            });
            if clicked_outside {
                close = true;
            }
        }

        if close {
            self.context_menu = None;
        } else if let Some(state) = &mut self.context_menu {
            state.active_index = active_index;
            state.just_opened = false;
            state.last_rect = Some(area_resp.response.rect);
        }

        if let Some(action) = triggered {
            self.execute_context_menu_action(ctx, action);
        }
    }

    fn execute_context_menu_action(&mut self, ctx: &egui::Context, action: ContextMenuAction) {
        match action {
            ContextMenuAction::OpenInExplorer(full) => {
                self.push_log(explorer_log(&full));
            }
            ContextMenuAction::CopyFullPath(full) => {
                let text = full.display().to_string();
                ctx.copy_text(text.clone());
                self.push_log(format!("Copied path: {text}"));
            }
            ContextMenuAction::ZoomIntoFolder(nid) => {
                self.zoom_node_id = nid;
                self.expanded_dirs.insert(nid);
                self.tree_rows_key = None;
                self.active_node = Some(nid);
                self.tab = ViewTab::Treemap;
            }
            ContextMenuAction::ZoomToParent(parent) => {
                if parent != NO_PARENT {
                    self.zoom_node_id = parent;
                    self.expanded_dirs.insert(parent);
                    self.tree_rows_key = None;
                    self.tab = ViewTab::Treemap;
                }
            }
            ContextMenuAction::HighlightExt(ext_l) => {
                self.ext_filter = Some(ext_l);
                self.tab = ViewTab::Treemap;
            }
            ContextMenuAction::ClearExtFilter => {
                self.ext_filter = None;
            }
            ContextMenuAction::ToggleSelect(nid) => {
                if self.selected_nodes.contains(&nid) {
                    self.selected_nodes.remove(&nid);
                    if let Some(report) = &self.report {
                        self.cleanup_empty_selected.remove(&report.node_path(nid));
                    }
                } else {
                    self.selected_nodes.insert(nid);
                    if self.tab == ViewTab::Cleanup && self.cleanup_kind == CleanupKind::EmptyFolders
                    {
                        if let Some(report) = &self.report {
                            self.cleanup_empty_selected.insert(report.node_path(nid));
                        }
                    }
                }
                self.active_node = Some(nid);
            }
            ContextMenuAction::Rescan => {
                if !self.busy && !self.target_path.is_empty() {
                    let p = PathBuf::from(&self.target_path);
                    if p.is_dir() {
                        self.start_scan(p);
                    }
                }
            }
            ContextMenuAction::BrowseFolder => {
                if !self.busy {
                    if let Some(folder) = rfd::FileDialog::new().pick_folder() {
                        self.start_scan(folder);
                    }
                }
            }
            ContextMenuAction::ToggleShowLog => {
                self.show_log = !self.show_log;
            }
            ContextMenuAction::ToggleLiveScan => {
                self.live_scan = !self.live_scan;
                self.update_fs_watcher(ctx);
                self.push_log(if self.live_scan {
                    "Live scanning enabled".to_owned()
                } else {
                    "Live scanning disabled".to_owned()
                });
            }
        }
    }

    fn draw_hline(ui: &mut egui::Ui, color: Color32) {
        let width = ui.available_width();
        let (rect, _) = ui.allocate_exact_size(Vec2::new(width, 1.0_f32), Sense::hover());
        if ui.is_rect_visible(rect) {
            ui.painter().line_segment(
                [
                    Pos2::new(rect.left(), rect.center().y),
                    Pos2::new(rect.right(), rect.center().y),
                ],
                Stroke::new(1.0_f32, color),
            );
        }
    }

    fn ui_button(
        ui: &mut egui::Ui,
        label: &str,
        style: BtnStyle,
        enabled: bool,
        height: f32,
    ) -> egui::Response {
        let font_id = egui::FontId::proportional(12.0_f32);
        let measure =
            ui.fonts(|f| f.layout_no_wrap(label.to_owned(), font_id.clone(), Color32::WHITE));
        let pad_x = match style {
            BtnStyle::Ghost => 8.0_f32,
            BtnStyle::Primary => 18.0_f32,
            _ => 12.0_f32,
        };
        let size = Vec2::new(measure.size().x + pad_x * 2.0_f32, height);
        let (rect, response) = ui.allocate_exact_size(
            size,
            if enabled {
                Sense::click()
            } else {
                Sense::hover()
            },
        );
        if ui.is_rect_visible(rect) {
            let hovered = enabled && response.hovered();
            let (fill, stroke, text_color) = match style {
                BtnStyle::Primary => {
                    if !enabled {
                        (
                            Color32::from_rgb(20, 20, 20),
                            Stroke::NONE,
                            Color32::from_rgb(82, 82, 82),
                        )
                    } else if hovered {
                        (
                            Color32::from_rgb(230, 230, 230),
                            Stroke::NONE,
                            Color32::BLACK,
                        )
                    } else {
                        (Color32::WHITE, Stroke::NONE, Color32::BLACK)
                    }
                }
                BtnStyle::ActiveOutline => (
                    Color32::BLACK,
                    Stroke::new(1.0_f32, Color32::WHITE),
                    Color32::WHITE,
                ),
                BtnStyle::Outline => (
                    Color32::BLACK,
                    Stroke::new(
                        1.0_f32,
                        if hovered {
                            Color32::WHITE
                        } else {
                            Color32::from_rgb(38, 38, 38)
                        },
                    ),
                    if hovered {
                        Color32::WHITE
                    } else {
                        Color32::from_rgb(212, 212, 212)
                    },
                ),
                BtnStyle::OutlineInvert => (
                    if enabled && hovered {
                        Color32::WHITE
                    } else {
                        Color32::BLACK
                    },
                    Stroke::new(
                        1.0_f32,
                        if !enabled {
                            Color32::from_rgb(38, 38, 38)
                        } else if hovered {
                            Color32::WHITE
                        } else {
                            Color32::from_rgb(64, 64, 64)
                        },
                    ),
                    if !enabled {
                        Color32::from_rgb(82, 82, 82)
                    } else if hovered {
                        Color32::BLACK
                    } else {
                        Color32::WHITE
                    },
                ),
                BtnStyle::Ghost => (
                    Color32::TRANSPARENT,
                    Stroke::NONE,
                    if !enabled {
                        Color32::from_rgb(64, 64, 64)
                    } else if hovered {
                        Color32::WHITE
                    } else {
                        Color32::from_rgb(163, 163, 163)
                    },
                ),
            };
            if fill != Color32::TRANSPARENT || stroke != Stroke::NONE {
                ui.painter().rect(rect, Rounding::ZERO, fill, stroke);
            }
            let galley = ui.fonts(|f| f.layout_no_wrap(label.to_owned(), font_id, text_color));
            let text_pos = Pos2::new(
                rect.center().x - galley.size().x * 0.5_f32,
                rect.center().y - galley.size().y * 0.5_f32 + 1.0_f32,
            );
            ui.painter().galley(text_pos, galley, text_color);
        }
        response
    }

    fn ui_menu_item(ui: &mut egui::Ui, label: &str, enabled: bool) -> egui::Response {
        let height = 26.0_f32;
        let width = ui.available_width().max(152.0_f32);
        let (rect, response) = ui.allocate_exact_size(
            Vec2::new(width, height),
            if enabled {
                Sense::click()
            } else {
                Sense::hover()
            },
        );
        if ui.is_rect_visible(rect) {
            let hovered = enabled && response.hovered();
            if hovered {
                ui.painter()
                    .rect_filled(rect, Rounding::ZERO, Color32::from_rgb(23, 23, 23));
            }
            let text_color = if !enabled {
                Color32::from_rgb(82, 82, 82)
            } else if hovered {
                Color32::WHITE
            } else {
                Color32::from_rgb(229, 229, 229)
            };
            let galley = ui.fonts(|f| {
                f.layout_no_wrap(label.to_owned(), egui::FontId::monospace(12.0_f32), text_color)
            });
            let pos = Pos2::new(
                rect.left() + 12.0_f32,
                rect.center().y - galley.size().y * 0.5_f32,
            );
            ui.painter().galley(pos, galley, text_color);
        }
        response
    }

    fn ui_sharp_select<T: Copy + PartialEq>(
        ui: &mut egui::Ui,
        id: egui::Id,
        value: &mut T,
        options: &[(T, &str)],
        enabled: bool,
    ) -> egui::Response {
        let font_id = egui::FontId::proportional(12.0_f32);
        let max_label_w = options
            .iter()
            .map(|(_, label)| {
                ui.fonts(|f| {
                    f.layout_no_wrap((*label).to_owned(), font_id.clone(), Color32::WHITE)
                        .size()
                        .x
                })
            })
            .fold(0.0_f32, f32::max);
        let width = (max_label_w + 40.0_f32).max(168.0_f32);
        let height = 30.0_f32;
        let (rect, mut response) = ui.allocate_exact_size(
            Vec2::new(width, height),
            if enabled {
                Sense::click()
            } else {
                Sense::hover()
            },
        );
        let mut is_open = if enabled {
            ui.ctx().data_mut(|d| d.get_temp::<bool>(id).unwrap_or(false))
        } else {
            ui.ctx().data_mut(|d| d.remove::<bool>(id));
            false
        };
        if enabled && response.clicked() {
            is_open = !is_open;
            ui.ctx().data_mut(|d| d.insert_temp(id, is_open));
        }
        if enabled && response.hovered() {
            ui.ctx().set_cursor_icon(CursorIcon::PointingHand);
        }
        let selected_label = options
            .iter()
            .find(|(opt, _)| *opt == *value)
            .map(|(_, label)| *label)
            .unwrap_or("");
        if ui.is_rect_visible(rect) {
            let hovered = enabled && response.hovered();
            let fill = if hovered {
                Color32::from_rgb(10, 10, 10)
            } else {
                Color32::BLACK
            };
            let border_color = if !enabled {
                Color32::from_rgb(38, 38, 38)
            } else if is_open {
                Color32::WHITE
            } else if hovered {
                Color32::from_rgb(82, 82, 82)
            } else {
                Color32::from_rgb(38, 38, 38)
            };
            ui.painter().rect(
                rect,
                Rounding::ZERO,
                fill,
                Stroke::new(1.0_f32, border_color),
            );
            let text_color = if !enabled {
                Color32::from_rgb(82, 82, 82)
            } else {
                Color32::from_rgb(229, 229, 229)
            };
            let galley = ui.fonts(|f| {
                f.layout_no_wrap(selected_label.to_owned(), font_id.clone(), text_color)
            });
            let text_pos = Pos2::new(
                rect.left() + 10.0_f32,
                rect.center().y - galley.size().y * 0.5_f32,
            );
            ui.painter().galley(text_pos, galley, text_color);

            let chev_center = Pos2::new(rect.right() - 15.0_f32, rect.center().y);
            let chev_color = if !enabled {
                Color32::from_rgb(82, 82, 82)
            } else if is_open || hovered {
                Color32::WHITE
            } else {
                Color32::from_rgb(163, 163, 163)
            };
            let chev_stroke = Stroke::new(1.25_f32, chev_color);
            if is_open {
                ui.painter().line_segment(
                    [
                        Pos2::new(chev_center.x - 4.0_f32, chev_center.y + 2.0_f32),
                        Pos2::new(chev_center.x, chev_center.y - 2.0_f32),
                    ],
                    chev_stroke,
                );
                ui.painter().line_segment(
                    [
                        Pos2::new(chev_center.x, chev_center.y - 2.0_f32),
                        Pos2::new(chev_center.x + 4.0_f32, chev_center.y + 2.0_f32),
                    ],
                    chev_stroke,
                );
            } else {
                ui.painter().line_segment(
                    [
                        Pos2::new(chev_center.x - 4.0_f32, chev_center.y - 2.0_f32),
                        Pos2::new(chev_center.x, chev_center.y + 2.0_f32),
                    ],
                    chev_stroke,
                );
                ui.painter().line_segment(
                    [
                        Pos2::new(chev_center.x, chev_center.y + 2.0_f32),
                        Pos2::new(chev_center.x + 4.0_f32, chev_center.y - 2.0_f32),
                    ],
                    chev_stroke,
                );
            }
        }
        if is_open {
            let mut close = ui.input(|i| i.key_pressed(egui::Key::Escape));
            let area_resp = egui::Area::new(id.with("popup"))
                .order(egui::Order::Foreground)
                .fixed_pos(Pos2::new(rect.left(), rect.bottom() + 4.0_f32))
                .show(ui.ctx(), |ui| {
                    egui::Frame::none()
                        .fill(Color32::BLACK)
                        .stroke(Stroke::new(1.0_f32, Color32::from_rgb(64, 64, 64)))
                        .inner_margin(egui::Margin::symmetric(0.0_f32, 4.0_f32))
                        .show(ui, |ui| {
                            ui.spacing_mut().item_spacing = Vec2::ZERO;
                            ui.set_min_width(width);
                            for (opt_val, opt_label) in options {
                                let selected = *opt_val == *value;
                                let (row_rect, row_resp) = ui.allocate_exact_size(
                                    Vec2::new(width, 28.0_f32),
                                    Sense::click(),
                                );
                                let row_hovered = row_resp.hovered();
                                if row_hovered {
                                    ui.ctx().set_cursor_icon(CursorIcon::PointingHand);
                                }
                                let row_bg = if selected {
                                    Color32::from_rgb(23, 23, 23)
                                } else if row_hovered {
                                    Color32::from_rgb(10, 10, 10)
                                } else {
                                    Color32::TRANSPARENT
                                };
                                if row_bg != Color32::TRANSPARENT {
                                    ui.painter().rect_filled(row_rect, Rounding::ZERO, row_bg);
                                }
                                let row_text = if selected || row_hovered {
                                    Color32::WHITE
                                } else {
                                    Color32::from_rgb(212, 212, 212)
                                };
                                let galley = ui.fonts(|f| {
                                    f.layout_no_wrap(
                                        (*opt_label).to_owned(),
                                        font_id.clone(),
                                        row_text,
                                    )
                                });
                                let pos = Pos2::new(
                                    row_rect.left() + 10.0_f32,
                                    row_rect.center().y - galley.size().y * 0.5_f32,
                                );
                                ui.painter().galley(pos, galley, row_text);
                                if selected {
                                    let cx = row_rect.right() - 16.0_f32;
                                    let cy = row_rect.center().y;
                                    let chk = Stroke::new(1.25_f32, Color32::WHITE);
                                    ui.painter().line_segment(
                                        [
                                            Pos2::new(cx - 4.0_f32, cy),
                                            Pos2::new(cx - 1.0_f32, cy + 3.0_f32),
                                        ],
                                        chk,
                                    );
                                    ui.painter().line_segment(
                                        [
                                            Pos2::new(cx - 1.0_f32, cy + 3.0_f32),
                                            Pos2::new(cx + 4.5_f32, cy - 3.0_f32),
                                        ],
                                        chk,
                                    );
                                }
                                if row_resp.clicked() {
                                    if *value != *opt_val {
                                        *value = *opt_val;
                                        response.mark_changed();
                                    }
                                    close = true;
                                }
                            }
                        });
                });
            let clicked_outside = !response.clicked()
                && ui.input(|i| {
                    i.pointer.any_pressed()
                        && i.pointer
                            .interact_pos()
                            .map(|pos| !rect.contains(pos) && !area_resp.response.rect.contains(pos))
                            .unwrap_or(false)
                });
            if close || clicked_outside {
                ui.ctx().data_mut(|d| d.insert_temp(id, false));
            }
        }
        response
    }

    fn ui_number_box(
        ui: &mut egui::Ui,
        value: &mut u32,
        range: std::ops::RangeInclusive<u32>,
        enabled: bool,
    ) -> egui::Response {
        let box_size = Vec2::new(80.0_f32, 30.0_f32);
        let (rect, _) = ui.allocate_exact_size(box_size, Sense::hover());
        let hovered = enabled && ui.rect_contains_pointer(rect);
        let bg = if hovered {
            Color32::from_rgb(10, 10, 10)
        } else {
            Color32::BLACK
        };
        ui.painter().rect_filled(rect, Rounding::ZERO, bg);
        let inner_rect = Rect::from_min_max(
            Pos2::new(rect.left() + 8.0_f32, rect.top() + 1.0_f32),
            Pos2::new(rect.right() - 6.0_f32, rect.bottom() - 1.0_f32),
        );
        let mut child = ui.new_child(
            egui::UiBuilder::new()
                .max_rect(inner_rect)
                .layout(egui::Layout::left_to_right(Align::Center)),
        );
        child.set_clip_rect(inner_rect.intersect(ui.clip_rect()));
        child.spacing_mut().interact_size = Vec2::new(0.0_f32, 24.0_f32);
        {
            let v = child.visuals_mut();
            v.extreme_bg_color = Color32::TRANSPARENT;
            v.widgets.inactive.bg_fill = Color32::TRANSPARENT;
            v.widgets.inactive.weak_bg_fill = Color32::TRANSPARENT;
            v.widgets.inactive.bg_stroke = Stroke::NONE;
            v.widgets.hovered.bg_fill = Color32::TRANSPARENT;
            v.widgets.hovered.weak_bg_fill = Color32::TRANSPARENT;
            v.widgets.hovered.bg_stroke = Stroke::NONE;
            v.widgets.active.bg_fill = Color32::TRANSPARENT;
            v.widgets.active.weak_bg_fill = Color32::TRANSPARENT;
            v.widgets.active.bg_stroke = Stroke::NONE;
            let text_col = if enabled {
                Color32::from_rgb(229, 229, 229)
            } else {
                Color32::from_rgb(82, 82, 82)
            };
            v.widgets.inactive.fg_stroke = Stroke::new(1.0_f32, text_col);
            v.widgets.hovered.fg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
            v.widgets.active.fg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
            v.override_text_color = Some(text_col);
        }
        child.style_mut().override_font_id = Some(egui::FontId::monospace(12.0_f32));
        let resp = child.add_enabled(enabled, egui::DragValue::new(value).range(range));
        let focused = enabled && resp.has_focus();
        let border_color = if focused {
            Color32::WHITE
        } else if hovered || resp.hovered() {
            Color32::from_rgb(82, 82, 82)
        } else {
            Color32::from_rgb(38, 38, 38)
        };
        ui.painter()
            .rect_stroke(rect, Rounding::ZERO, Stroke::new(1.0_f32, border_color));
        resp
    }

    fn ui_sharp_checkbox(
        ui: &mut egui::Ui,
        checked: &mut bool,
        label: &str,
        enabled: bool,
    ) -> egui::Response {
        let box_size = 14.0_f32;
        let font_id = egui::FontId::proportional(12.0_f32);
        let has_label = !label.is_empty();
        let galley = if has_label {
            Some(ui.fonts(|f| {
                f.layout_no_wrap(
                    label.to_owned(),
                    font_id,
                    if !enabled {
                        Color32::from_rgb(82, 82, 82)
                    } else {
                        Color32::from_rgb(212, 212, 212)
                    },
                )
            }))
        } else {
            None
        };
        let total_w = if let Some(ref g) = galley {
            box_size + 8.0_f32 + g.size().x
        } else {
            18.0_f32
        };
        let height = 20.0_f32;
        let (rect, mut response) = ui.allocate_exact_size(
            Vec2::new(total_w, height),
            if enabled {
                Sense::click()
            } else {
                Sense::hover()
            },
        );
        if enabled && response.clicked() {
            *checked = !*checked;
            response.mark_changed();
        }
        if ui.is_rect_visible(rect) {
            let hovered = enabled && response.hovered();
            let box_center = Pos2::new(
                if has_label {
                    rect.left() + box_size * 0.5_f32
                } else {
                    rect.center().x
                },
                rect.center().y,
            );
            let box_rect = Rect::from_center_size(box_center, Vec2::splat(box_size));
            let (fill, border_color) = if *checked {
                if enabled {
                    (Color32::WHITE, Color32::WHITE)
                } else {
                    (Color32::from_rgb(115, 115, 115), Color32::from_rgb(115, 115, 115))
                }
            } else if !enabled {
                (Color32::BLACK, Color32::from_rgb(38, 38, 38))
            } else if hovered {
                (Color32::BLACK, Color32::from_rgb(212, 212, 212))
            } else {
                (Color32::BLACK, Color32::from_rgb(82, 82, 82))
            };
            ui.painter().rect(
                box_rect,
                Rounding::ZERO,
                fill,
                Stroke::new(1.0_f32, border_color),
            );
            if *checked {
                let p1 = Pos2::new(box_rect.left() + 3.0_f32, box_rect.center().y + 0.2_f32);
                let p2 = Pos2::new(box_rect.left() + 5.7_f32, box_rect.bottom() - 3.2_f32);
                let p3 = Pos2::new(box_rect.right() - 2.8_f32, box_rect.top() + 3.4_f32);
                let tick = Stroke::new(1.8_f32, Color32::BLACK);
                ui.painter().line_segment([p1, p2], tick);
                ui.painter().line_segment([p2, p3], tick);
            }
            if let Some(g) = galley {
                let text_color = if !enabled {
                    Color32::from_rgb(82, 82, 82)
                } else if hovered || *checked {
                    Color32::WHITE
                } else {
                    Color32::from_rgb(212, 212, 212)
                };
                let text_pos = Pos2::new(
                    box_rect.right() + 8.0_f32,
                    rect.center().y - g.size().y * 0.5_f32,
                );
                ui.painter().galley(text_pos, g, text_color);
            }
        }
        response
    }

    fn search_field(ui: &mut egui::Ui, value: &mut String, width: f32, hint: &str) {
        let total_w = width.max(60.0_f32);
        let (full_rect, _) =
            ui.allocate_exact_size(Vec2::new(total_w, 30.0_f32), Sense::hover());
        let edit_id = ui.id().with(("search_edit", hint));
        let has_focus = ui.memory(|m| m.has_focus(edit_id));
        let is_hovered = ui.rect_contains_pointer(full_rect);

        let bg_fill = if has_focus {
            Color32::BLACK
        } else if is_hovered {
            Color32::from_rgb(10, 10, 10)
        } else {
            Color32::BLACK
        };
        let border_color = if has_focus {
            Color32::WHITE
        } else if is_hovered {
            Color32::from_rgb(82, 82, 82)
        } else {
            Color32::from_rgb(38, 38, 38)
        };
        ui.painter()
            .rect(full_rect, Rounding::ZERO, bg_fill, Stroke::new(1.0_f32, border_color));

        let icon_color = if has_focus {
            Color32::WHITE
        } else if !value.is_empty() {
            Color32::from_rgb(212, 212, 212)
        } else if is_hovered {
            Color32::from_rgb(163, 163, 163)
        } else {
            Color32::from_rgb(115, 115, 115)
        };
        let icon_center = Pos2::new(full_rect.left() + 13.0_f32, full_rect.center().y - 0.8_f32);
        ui.painter()
            .circle_stroke(icon_center, 4.0_f32, Stroke::new(1.25_f32, icon_color));
        ui.painter().line_segment(
            [
                Pos2::new(icon_center.x + 2.9_f32, icon_center.y + 2.9_f32),
                Pos2::new(icon_center.x + 5.7_f32, icon_center.y + 5.7_f32),
            ],
            Stroke::new(1.25_f32, icon_color),
        );

        let right_pad = if value.is_empty() { 8.0_f32 } else { 29.0_f32 };
        let input_rect = Rect::from_min_max(
            Pos2::new(full_rect.left() + 28.0_f32, full_rect.top() + 1.0_f32),
            Pos2::new(
                (full_rect.right() - right_pad).max(full_rect.left() + 36.0_f32),
                full_rect.bottom() - 1.0_f32,
            ),
        );
        let mut input_ui = ui.new_child(egui::UiBuilder::new().max_rect(input_rect));
        input_ui.set_clip_rect(input_rect);
        let mut edit_resp = None;
        input_ui.with_layout(egui::Layout::left_to_right(Align::Center), |ui| {
            let resp = ui.add(
                egui::TextEdit::singleline(value)
                    .id(edit_id)
                    .frame(false)
                    .font(egui::FontId::monospace(12.0_f32))
                    .hint_text(egui::RichText::new(hint).color(Color32::from_rgb(82, 82, 82)))
                    .text_color(Color32::WHITE)
                    .margin(egui::Margin::ZERO)
                    .desired_width(input_rect.width()),
            );
            edit_resp = Some(resp);
        });

        if !value.is_empty() {
            let clear_rect = Rect::from_min_max(
                Pos2::new(full_rect.right() - 29.0_f32, full_rect.top() + 1.0_f32),
                Pos2::new(full_rect.right() - 1.0_f32, full_rect.bottom() - 1.0_f32),
            );
            let clear_resp = ui
                .interact(clear_rect, edit_id.with("clear"), Sense::click())
                .on_hover_cursor(CursorIcon::PointingHand)
                .on_hover_text("Clear search");
            if clear_resp.hovered() {
                ui.painter()
                    .rect_filled(clear_rect, Rounding::ZERO, Color32::from_rgb(23, 23, 23));
            }
            let x_color = if clear_resp.hovered() {
                Color32::WHITE
            } else {
                Color32::from_rgb(115, 115, 115)
            };
            let c = clear_rect.center();
            let d = 3.5_f32;
            let x_stroke = Stroke::new(1.3_f32, x_color);
            ui.painter()
                .line_segment([Pos2::new(c.x - d, c.y - d), Pos2::new(c.x + d, c.y + d)], x_stroke);
            ui.painter()
                .line_segment([Pos2::new(c.x + d, c.y - d), Pos2::new(c.x - d, c.y + d)], x_stroke);
            if clear_resp.clicked() {
                value.clear();
                if let Some(resp) = edit_resp {
                    resp.request_focus();
                }
            }
        }
    }

    fn label_with_trailing(
        ui: &mut egui::Ui,
        trailing: egui::RichText,
        trailing_font: egui::FontId,
        label: egui::Label,
    ) -> egui::Response {
        let width = ui.fonts(|fonts| {
            fonts
                .layout_no_wrap(trailing.text().to_owned(), trailing_font, Color32::WHITE)
                .size()
                .x
        });
        let label_width =
            (ui.available_width() - width - ui.spacing().item_spacing.x - 8.0).max(0.0);
        let response = ui
            .allocate_ui_with_layout(
                Vec2::new(label_width, ui.spacing().interact_size.y),
                egui::Layout::left_to_right(Align::Center),
                |ui| {
                    ui.set_width(label_width);
                    ui.add(label)
                },
            )
            .inner;
        ui.label(trailing);
        response
    }

    fn ui_segmented<T: Copy + PartialEq>(
        ui: &mut egui::Ui,
        current: &mut T,
        options: &[(T, String)],
        height: f32,
    ) {
        let font_id = egui::FontId::proportional(12.0_f32);
        let widths: Vec<f32> = options
            .iter()
            .map(|(_, label)| {
                let g =
                    ui.fonts(|f| f.layout_no_wrap(label.clone(), font_id.clone(), Color32::WHITE));
                g.size().x + 22.0_f32
            })
            .collect();
        let total_w: f32 = widths.iter().sum();
        let (full, _) = ui.allocate_exact_size(Vec2::new(total_w, height), Sense::hover());

        let mut x = full.left();
        for (idx, (val, label)) in options.iter().enumerate() {
            let w = widths[idx];
            let rect = Rect::from_min_size(Pos2::new(x, full.top()), Vec2::new(w, height));
            let resp = ui.interact(rect, ui.id().with(("seg", idx)), Sense::click());
            let active = *current == *val;
            if resp.clicked() {
                *current = *val;
            }
            if ui.is_rect_visible(rect) {
                let fill = if active { Color32::WHITE } else { Color32::BLACK };
                let fg = if active {
                    Color32::BLACK
                } else if resp.hovered() {
                    Color32::WHITE
                } else {
                    Color32::from_rgb(163, 163, 163)
                };
                ui.painter().rect_filled(rect, Rounding::ZERO, fill);
                let g = ui.fonts(|f| f.layout_no_wrap(label.clone(), font_id.clone(), fg));
                let pos = Pos2::new(
                    rect.center().x - g.size().x * 0.5_f32,
                    rect.center().y - g.size().y * 0.5_f32 + 1.0_f32,
                );
                ui.painter().galley(pos, g, fg);
            }
            x += w;
        }
        ui.painter().rect_stroke(
            full,
            Rounding::ZERO,
            Stroke::new(1.0_f32, Color32::from_rgb(38, 38, 38)),
        );
    }

    fn ui_resource_slider(
        ui: &mut egui::Ui,
        value: &mut u32,
        min_v: u32,
        max_v: u32,
        step: u32,
        snap_max_from: u32,
        label: String,
        width: f32,
        height: f32,
    ) -> egui::Response {
        let (rect, resp) =
            ui.allocate_exact_size(Vec2::new(width, height), Sense::click_and_drag());
        if resp.hovered() || resp.dragged() {
            ui.ctx().set_cursor_icon(CursorIcon::ResizeHorizontal);
        }
        if resp.clicked() || resp.dragged() {
            if let Some(pos) = resp.interact_pointer_pos() {
                let t = ((pos.x - rect.left()) / rect.width().max(1.0_f32))
                    .clamp(0.0_f32, 1.0_f32);
                let step_f = step.max(1) as f32;
                let raw = min_v as f32 + t * ((max_v - min_v) as f32);
                let snapped = (((raw / step_f).round() as u32) * step.max(1)).clamp(min_v, max_v);
                *value = if snapped >= snap_max_from {
                    max_v
                } else {
                    snapped
                };
            }
        }
        if ui.is_rect_visible(rect) {
            let active = resp.hovered() || resp.dragged();
            let border = if active {
                Color32::WHITE
            } else {
                Color32::from_rgb(38, 38, 38)
            };
            ui.painter().rect(
                rect,
                Rounding::ZERO,
                Color32::BLACK,
                Stroke::new(1.0_f32, border),
            );
            let frac =
                ((*value - min_v) as f32 / (max_v - min_v).max(1) as f32).clamp(0.0_f32, 1.0_f32);
            let fill_w = (rect.width() - 2.0_f32).max(0.0_f32) * frac;
            if fill_w > 0.5_f32 {
                let fill_rect = Rect::from_min_size(
                    Pos2::new(rect.left() + 1.0_f32, rect.top() + 1.0_f32),
                    Vec2::new(fill_w, (rect.height() - 2.0_f32).max(0.0_f32)),
                );
                ui.painter().rect_filled(
                    fill_rect,
                    Rounding::ZERO,
                    Color32::from_rgb(31, 31, 31),
                );
            }
            let font_id = egui::FontId::monospace(11.5_f32);
            let fg = if active {
                Color32::WHITE
            } else {
                Color32::from_rgb(229, 229, 229)
            };
            let g = ui.fonts(|f| f.layout_no_wrap(label, font_id, fg));
            let pos = Pos2::new(
                rect.center().x - g.size().x * 0.5_f32,
                rect.center().y - g.size().y * 0.5_f32 + 1.5_f32,
            );
            ui.painter().galley(pos, g, fg);
        }
        resp
    }

    fn fit_text_with_ellipsis(
        ui: &egui::Ui,
        text: &str,
        font: &egui::FontId,
        max_width: f32,
    ) -> Option<String> {
        if max_width < 18.0 {
            return None;
        }
        let full_w = ui.fonts(|f| f.layout_no_wrap(text.to_owned(), font.clone(), Color32::WHITE).size().x);
        if full_w <= max_width {
            return Some(text.to_owned());
        }
        let chars: Vec<char> = text.chars().collect();
        if chars.len() <= 3 {
            return None;
        }
        let mut lo = 1usize;
        let mut hi = chars.len();
        let mut best: Option<String> = None;
        while lo <= hi {
            let mid = (lo + hi) / 2;
            let mut candidate: String = chars[..mid].iter().collect();
            candidate.push_str("...");
            let w = ui.fonts(|f| {
                f.layout_no_wrap(candidate.clone(), font.clone(), Color32::WHITE)
                    .size()
                    .x
            });
            if w <= max_width {
                best = Some(candidate);
                lo = mid + 1;
            } else {
                if mid == 0 {
                    break;
                }
                hi = mid - 1;
            }
        }
        best
    }

    fn draw_treemap_panel(&mut self, ui: &mut egui::Ui, full_avail: Rect) {
        if self.report.is_none() {
            return;
        }

        let legend_font = egui::FontId::monospace(10.5);
        let legend_fg = Color32::from_rgb(163, 163, 163);
        let mut legend = Vec::with_capacity(CATEGORY_LEGEND.len());
        let mut x = 8.0;
        let mut y = 29.0;
        for (label, color) in CATEGORY_LEGEND {
            let galley = ui.fonts(|fonts| {
                fonts.layout_no_wrap(label.to_owned(), legend_font.clone(), legend_fg)
            });
            let item_width = 13.0 + galley.size().x;
            if x > 8.0 && x + item_width + 8.0 > full_avail.width() {
                x = 8.0;
                y += 16.0;
            }
            legend.push((Vec2::new(x, y), galley, color));
            x += item_width + 12.0;
        }
        let legend_height = y + 11.0;
        let (avail, footer_rect) = if full_avail.height() > legend_height + 28.0 {
            let split = full_avail.bottom() - legend_height;
            (
                Rect::from_min_max(full_avail.min, Pos2::new(full_avail.right(), split)),
                Some(Rect::from_min_max(
                    Pos2::new(full_avail.left(), split),
                    full_avail.max,
                )),
            )
        } else {
            (full_avail, None)
        };

        if self.last_cam_zoom_node != self.zoom_node_id {
            self.cam_zoom = 1.0;
            self.cam_pan_x = 0.0;
            self.cam_pan_y = 0.0;
            self.last_cam_zoom_node = self.zoom_node_id;
        }
        self.cam_zoom = self.cam_zoom.clamp(1.0, 50_000.0);
        let (cx, cy) = clamp_cam_pan_f64(self.cam_pan_x, self.cam_pan_y, avail.size(), self.cam_zoom);
        self.cam_pan_x = cx;
        self.cam_pan_y = cy;

        let resp = ui.interact(
            avail,
            ui.id().with("treemap_canvas"),
            Sense::click_and_drag(),
        );
        let pointer_hover = ui.input(|i| i.pointer.hover_pos());
        let pointer_in_map = pointer_hover.is_some_and(|p| avail.contains(p));
        if resp.hovered() || pointer_in_map {
            let (raw_y, smooth_y, pinch) = ui.input(|i| {
                (i.raw_scroll_delta.y, i.smooth_scroll_delta.y, i.zoom_delta())
            });
            let scroll_y = if raw_y.abs() > 0.01_f32 {
                raw_y as f64
            } else if smooth_y.abs() > 0.01_f32 {
                smooth_y as f64
            } else {
                0.0
            };
            let factor = if (pinch - 1.0_f32).abs() > 0.001_f32 {
                (pinch as f64).clamp(0.72, 1.45)
            } else if scroll_y.abs() > 0.01 {
                (1.0 + scroll_y * 0.0055).clamp(0.68, 1.45)
            } else {
                1.0
            };
            if (factor - 1.0).abs() > 0.0001 {
                let old_zoom = self.cam_zoom;
                let mut new_zoom = (old_zoom * factor).clamp(1.0, 50_000.0);
                if factor < 1.0 && new_zoom <= 1.02 {
                    new_zoom = 1.0;
                    self.cam_pan_x = 0.0;
                    self.cam_pan_y = 0.0;
                } else {
                    let cursor = pointer_hover.unwrap_or_else(|| avail.center());
                    let local_x = (cursor.x - avail.min.x) as f64;
                    let local_y = (cursor.y - avail.min.y) as f64;
                    let ratio = new_zoom / old_zoom;
                    let new_pan_x = local_x - (local_x - self.cam_pan_x) * ratio;
                    let new_pan_y = local_y - (local_y - self.cam_pan_y) * ratio;
                    let (ncx, ncy) = clamp_cam_pan_f64(new_pan_x, new_pan_y, avail.size(), new_zoom);
                    self.cam_pan_x = ncx;
                    self.cam_pan_y = ncy;
                }
                self.cam_zoom = new_zoom;
            }
        }

        if self.cam_zoom > 1.0 {
            if resp.dragged_by(egui::PointerButton::Primary) {
                ui.ctx().set_cursor_icon(CursorIcon::Grabbing);
                let delta = resp.drag_delta();
                let (ncx, ncy) = clamp_cam_pan_f64(
                    self.cam_pan_x + delta.x as f64,
                    self.cam_pan_y + delta.y as f64,
                    avail.size(),
                    self.cam_zoom,
                );
                self.cam_pan_x = ncx;
                self.cam_pan_y = ncy;
            } else if resp.hovered() {
                ui.ctx().set_cursor_icon(CursorIcon::Grab);
            }
        }

        let pan_dx = self.cached_cam_pan_x - self.cam_pan_x;
        let pan_dy = self.cached_cam_pan_y - self.cam_pan_y;
        let cur_ram_cap = ram_limit_mb();
        let cam_changed = self.cached_zoom_id != self.zoom_node_id
            || self.cached_report_gen != self.report_gen
            || self.cached_ram_cap != cur_ram_cap
            || self.cached_bounds != avail
            || ((self.cached_cam_zoom - self.cam_zoom) / self.cam_zoom.max(1.0)).abs() > 0.00005
            || (pan_dx * pan_dx + pan_dy * pan_dy) > 0.01;
        if cam_changed {
            let report_ref = self.report.as_ref().unwrap();
            let v_min_x = avail.min.x as f64 + self.cam_pan_x;
            let v_min_y = avail.min.y as f64 + self.cam_pan_y;
            let v_w = (avail.size().x as f64) * self.cam_zoom;
            let v_h = (avail.size().y as f64) * self.cam_zoom;
            self.cached_tiles = compute_treemap_viewport_f64(
                report_ref,
                self.zoom_node_id,
                v_min_x,
                v_min_y,
                v_w,
                v_h,
                avail,
                32,
            );
            self.cached_report_gen = self.report_gen;
            self.cached_ram_cap = cur_ram_cap;
            self.cached_zoom_id = self.zoom_node_id;
            self.cached_bounds = avail;
            self.cached_cam_zoom = self.cam_zoom;
            self.cached_cam_pan_x = self.cam_pan_x;
            self.cached_cam_pan_y = self.cam_pan_y;
        }

        let painter = ui.painter().with_clip_rect(avail);
        painter.rect_filled(avail, Rounding::ZERO, Color32::BLACK);

        if self.protected_tiles_gen != self.report_gen || self.protected_tiles.len() > 16_384 {
            self.protected_tiles.clear();
            self.protected_tiles_gen = self.report_gen;
        }
        let pointer_pos = ui.input(|i| i.pointer.hover_pos())
            .filter(|p| avail.contains(*p));
        let mut hovered_tile_idx: Option<usize> = None;
        if let Some(p) = pointer_pos {
            for (idx, tile) in self.cached_tiles.iter().enumerate().rev() {
                if tile.rect.contains(p) {
                    hovered_tile_idx = Some(idx);
                    break;
                }
            }
        }
        let hovered_node_id = hovered_tile_idx.map(|i| self.cached_tiles[i].node_id);

        {
            let report_ref = self.report.as_ref().unwrap();
            let active_ext = self.ext_filter.as_deref();
            let search_active =
                !self.search_cache_query.is_empty() && self.search_pending.is_empty();
            let has_filter = active_ext.is_some() || search_active;

            for (idx, tile) in self.cached_tiles.iter().enumerate() {
                let selected = !tile.is_aggregate && self.selected_nodes.contains(&tile.node_id);
                let active = !tile.is_aggregate && self.active_node == Some(tile.node_id);
                let is_hov = hovered_tile_idx == Some(idx);

                let ext_match = active_ext
                    .map(|ext| node_matches_ext(report_ref, tile.node_id, ext))
                    .unwrap_or(true);
                let search_match = if search_active {
                    node_matches_search(
                        report_ref,
                        tile.node_id,
                        self.zoom_node_id,
                        &self.search_match_ids,
                        &self.search_ancestor_ids,
                    )
                } else {
                    true
                };
                let is_match = ext_match && search_match;

                let min_dim = tile.rect.width().min(tile.rect.height());
                let seam = ((min_dim - 6.0_f32) * 0.125_f32).clamp(0.0_f32, 0.5_f32);
                let block = if seam > 0.05_f32 {
                    tile.rect.shrink(seam)
                } else {
                    tile.rect
                };
                if block.width() < 0.5_f32 || block.height() < 0.5_f32 {
                    continue;
                }

                let protected = self.protected_tiles
                    .entry(tile.node_id)
                    .or_insert_with(|| protected_node_reason(report_ref, tile.node_id))
                    .is_some();
                let base_color = if protected {
                    lerp_color32(PROTECTED_COLOR, Color32::BLACK, 0.55)
                } else {
                    tile.color
                };
                let raw_fill = if tile.is_aggregate {
                    lerp_color32(base_color, Color32::BLACK, 0.26_f32)
                } else {
                    base_color
                };
                let fill_color = if is_match {
                    raw_fill
                } else {
                    lerp_color32(Color32::BLACK, raw_fill, 0.24_f32)
                };

                if block.width() >= 10.0_f32 && block.height() >= 10.0_f32 && is_match {
                    let (top, mid, bot) = if !tile.is_aggregate {
                        (
                            lerp_color32(fill_color, Color32::WHITE, 0.11_f32),
                            lerp_color32(fill_color, Color32::WHITE, 0.02_f32),
                            lerp_color32(fill_color, Color32::BLACK, 0.16_f32),
                        )
                    } else {
                        (
                            lerp_color32(fill_color, Color32::WHITE, 0.05_f32),
                            fill_color,
                            lerp_color32(fill_color, Color32::BLACK, 0.10_f32),
                        )
                    };
                    paint_gradient_rect(&painter, block, top, mid, bot);
                    painter.rect_stroke(
                        block.shrink(0.5_f32),
                        Rounding::ZERO,
                        Stroke::new(1.0_f32, lerp_color32(fill_color, Color32::WHITE, 0.11_f32)),
                    );
                } else {
                    painter.rect_filled(block, Rounding::ZERO, fill_color);
                }

                if selected || active {
                    painter.rect_stroke(
                        block.shrink(1.0_f32),
                        Rounding::ZERO,
                        Stroke::new(2.0_f32, Color32::WHITE),
                    );
                } else if is_hov
                    || (has_filter && is_match && block.width() >= 6.0_f32 && block.height() >= 6.0_f32)
                {
                    painter.rect_stroke(
                        block.shrink(0.75_f32),
                        Rounding::ZERO,
                        Stroke::new(1.5_f32, Color32::WHITE),
                    );
                }

                let vis_block = block.intersect(avail);
                let label_rect = vis_block.shrink2(Vec2::new(6.0, 4.0));
                if label_rect.width() >= 28.0 && label_rect.height() >= 16.0 {
                    let node = &report_ref.nodes[tile.node_id as usize];
                    let font = egui::FontId::monospace(10.5);
                    let fg = if protected {
                        PROTECTED_TEXT
                    } else if is_match {
                        Color32::WHITE
                    } else {
                        Color32::from_white_alpha(95)
                    };
                    let node_name = report_ref.node_name(tile.node_id);
                    let (name_line, size_val) = if tile.is_aggregate {
                        (
                            format!("{node_name} (+{} items)", tile.hidden_count),
                            tile.hidden_bytes,
                        )
                    } else {
                        (node_name.to_string(), node.size)
                    };
                    let two_lines = label_rect.height() >= 30.0;
                    let primary = if two_lines {
                        name_line
                    } else {
                        format!("{} ({})", name_line, format_bytes(size_val))
                    };
                    let paint_line = |text, pos, color| {
                        let mut job = egui::text::LayoutJob::simple(
                            text,
                            font.clone(),
                            color,
                            label_rect.width(),
                        );
                        job.wrap.max_rows = 1;
                        job.wrap.break_anywhere = true;
                        let galley = ui.fonts(|fonts| fonts.layout_job(job));
                        painter.galley(pos, galley, color);
                    };
                    paint_line(primary, label_rect.min, fg);
                    if two_lines {
                        let size_color = if protected { PROTECTED_TEXT } else { Color32::from_white_alpha(if is_match { 195 } else { 70 }) };
                        paint_line(
                            format_bytes(size_val),
                            label_rect.min + Vec2::new(0.0, 14.0),
                            size_color,
                        );
                    }
                }
            }
        }

        if resp.hovered() && ui.input(|i| i.pointer.secondary_pressed()) {
            let pos = ui
                .input(|i| i.pointer.interact_pos().or_else(|| i.pointer.latest_pos()))
                .unwrap_or_else(|| resp.rect.center());
            if let Some(nid) = hovered_node_id {
                self.reveal_in_tree(nid);
                self.open_node_context_menu(ui.ctx(), pos, nid);
            } else {
                self.open_workspace_context_menu(ui.ctx(), pos);
            }
        }

        let mut clicked_node: Option<(u32, bool)> = None;
        let mut hover_summary: Option<String> = None;
        let mut hovered_protected = false;
        if let Some(tile_idx) = hovered_tile_idx {
            let tile = &self.cached_tiles[tile_idx];
            let nid = tile.node_id;
            let report_ref = self.report.as_ref().unwrap();
            let node = &report_ref.nodes[nid as usize];
            let rel = report_ref.node_rel_path(nid);
            let protection = protected_node_reason(report_ref, nid);
            hovered_protected = protection.is_some();
            let cat = if let Some(reason) = protection
            {
                reason
            } else if node.is_dir {
                "Folder"
            } else {
                category_name(report_ref.node_ext(nid))
            };
            hover_summary = if tile.is_aggregate {
                Some(format!(
                    "{rel} · +{} smaller items ({}) · {cat}",
                    tile.hidden_count,
                    format_bytes(tile.hidden_bytes)
                ))
            } else {
                Some(format!("{rel} · {} · {cat}", format_bytes(node.size)))
            };

            if resp.double_clicked() {
                clicked_node = Some((nid, true));
            } else if resp.clicked() {
                clicked_node = Some((nid, false));
            }
        }



        if let Some((nid, is_double)) = clicked_node {
            let (is_dir, parent) = {
                let n = &self.report.as_ref().unwrap().nodes[nid as usize];
                (n.is_dir, n.parent)
            };
            if is_double {
                if is_dir {
                    self.zoom_node_id = nid;
                    self.expanded_dirs.insert(nid);
                    self.tree_rows_key = None;
                    self.active_node = Some(nid);
                } else if parent != NO_PARENT {
                    self.zoom_node_id = parent;
                    self.expanded_dirs.insert(parent);
                    self.tree_rows_key = None;
                }
            } else {
                if parent != NO_PARENT {
                    if self.selected_nodes.contains(&nid) {
                        self.selected_nodes.remove(&nid);
                    } else {
                        self.selected_nodes.insert(nid);
                    }
                }
                self.reveal_in_tree(nid);
            }
        }

        if let Some(f_rect) = footer_rect {
            let fp = ui.painter().with_clip_rect(f_rect);
            fp.rect_filled(f_rect, Rounding::ZERO, Color32::BLACK);
            fp.line_segment(
                [f_rect.left_top(), f_rect.right_top()],
                Stroke::new(1.0_f32, Color32::from_rgb(24, 24, 24)),
            );

            let hint_text = hover_summary
                .as_deref()
                .unwrap_or("Click tile to select · Scroll to zoom · Drag to pan · Double-click folder");
            let hint_fg = if hovered_protected {
                PROTECTED_TEXT
            } else if hover_summary.is_some() {
                Color32::from_rgb(228, 228, 228)
            } else {
                Color32::from_rgb(150, 150, 150)
            };
            if let Some(fitted) =
                Self::fit_text_with_ellipsis(ui, hint_text, &legend_font, f_rect.width() - 16.0)
            {
                let galley = ui.fonts(|fonts| fonts.layout_no_wrap(fitted, legend_font, hint_fg));
                let pos = f_rect.min + Vec2::new(8.0, 11.0 - galley.size().y * 0.5);
                fp.galley(pos, galley, hint_fg);
            }
            for (offset, galley, color) in legend {
                let pos = f_rect.min + offset;
                let swatch = Rect::from_min_size(pos - Vec2::new(0.0, 4.0), Vec2::splat(8.0));
                fp.rect_filled(swatch, Rounding::ZERO, color);
                let text_pos = pos + Vec2::new(13.0, -galley.size().y * 0.5);
                fp.galley(text_pos, galley, legend_fg);
            }
        }
    }
}

fn collect_visible_tree_rows(
    report: &ScanReport,
    expanded_dirs: &HashSet<u32>,
    node_id: u32,
    depth: usize,
    cap: usize,
    out: &mut Vec<(u32, usize)>,
) {
    out.push((node_id, depth));
    if out.len() >= cap {
        return;
    }
    let node = &report.nodes[node_id as usize];
    if node.is_dir && expanded_dirs.contains(&node_id) {
        for &cid in report.node_children(node_id) {
            collect_visible_tree_rows(report, expanded_dirs, cid, depth + 1, cap, out);
            if out.len() >= cap {
                break;
            }
        }
    }
}

impl eframe::App for QuotaApp {
    fn on_exit(&mut self, _gl: Option<&eframe::glow::Context>) {
        if let Some(c) = &self.counters {
            c.request_cancel();
        }
        if let Some(progress) = &self.duplicate_progress {
            progress.cancelled.store(true, Ordering::Relaxed);
        }
        if let Some(cancel) = &self.cleanup_cancel {
            cancel.store(true, Ordering::Relaxed);
        }
        self.fs_watcher = None;
        std::mem::forget(self.report.take());
        std::mem::forget(self.dup_report.take());
        std::mem::forget(std::mem::take(&mut self.cached_tiles));
    }

    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        if !self.title_bar_initialized {
            self.title_bar_initialized = true;
            apply_dark_title_bar();
        }

        if let Some(drives) = self.drive_refresh.as_ref().and_then(|rx| rx.try_recv().ok()) {
            if self.target_path.is_empty() {
                self.target_path = drives.first().map(|drive| drive.root.clone()).unwrap_or_default();
            }
            self.drives = drives;
            self.drive_refresh = None;
        }
        self.poll_worker(ctx);
        if self.busy {
            let interval = if self.counters.is_some() { 100 } else { 33 };
            ctx.request_repaint_after(std::time::Duration::from_millis(interval));
        }

        let dropped_dir = ctx.input(|i| {
            i.raw
                .dropped_files
                .iter()
                .filter_map(|f| f.path.clone())
                .find(|p| p.is_dir())
        });
        if let Some(dir) = dropped_dir {
            self.start_scan(dir);
        }

        let screen_rect = ctx.screen_rect();
        let is_dragging = ctx.input(|i| !i.raw.hovered_files.is_empty());
        egui::CentralPanel::default()
            .frame(egui::Frame::none().fill(Color32::BLACK).inner_margin(8.0))
            .show(ctx, |ui| {
                let frame_rect = ui.max_rect().intersect(screen_rect);
                let frame_color = if is_dragging {
                    Color32::WHITE
                } else {
                    Color32::from_rgb(38, 38, 38)
                };
                ui.painter()
                    .rect_stroke(frame_rect, Rounding::ZERO, Stroke::new(1.0_f32, frame_color));
                let inner = frame_rect.shrink(1.0_f32);
                let mut ui = ui.new_child(egui::UiBuilder::new().max_rect(inner));
                ui.set_clip_rect(inner);

                // Header
                ui.allocate_ui_with_layout(
                    Vec2::new(ui.available_width(), 48.0),
                    egui::Layout::left_to_right(Align::Center),
                    |ui| {
                    ui.set_min_height(48.0);
                    ui.add_space(16.0);
                    let title_font = if self.has_serif {
                        egui::FontId::new(24.0, FontFamily::Name("EditorialSerif".into()))
                    } else {
                        egui::FontId::proportional(22.0)
                    };
                    ui.label(egui::RichText::new("Quota").font(title_font).color(Color32::WHITE));

                    ui.with_layout(egui::Layout::right_to_left(Align::Center).with_main_wrap(true), |ui| {
                        ui.add_space(16.0);
                        if Self::ui_button(ui, "Browse Folder", BtnStyle::OutlineInvert, !self.busy, 32.0)
                            .clicked()
                        {
                            if let Some(folder) = rfd::FileDialog::new().pick_folder() {
                                self.start_scan(folder);
                            }
                        }

                        if !self.elevated {
                            let admin_resp = Self::ui_button(
                                ui,
                                "Admin (MFT)",
                                BtnStyle::Outline,
                                !self.busy,
                                32.0,
                            );
                            let admin_clicked = admin_resp.clicked();
                            admin_resp.on_hover_text(
                                "Relaunch Quota as Administrator for fast NTFS $MFT drive scans. Note: Windows UIPI blocks non-elevated PrintScreen tools while elevated (Win+Shift+S still works).",
                            );
                            if admin_clicked {
                                let target = if self.report.is_some() && !self.target_path.is_empty()
                                {
                                    Some(self.target_path.as_str())
                                } else {
                                    None
                                };
                                match relaunch_as_admin(target) {
                                    Ok(()) => {
                                        if let Some(c) = &self.counters {
                                            c.request_cancel();
                                        }
                                        ctx.send_viewport_cmd(egui::ViewportCommand::Close);
                                    }
                                    Err(err) => {
                                        self.push_log(err);
                                    }
                                }
                            }
                        }

                        if !self.target_path.is_empty()
                            && Self::ui_button(ui, "Rescan", BtnStyle::Ghost, !self.busy, 32.0)
                                .clicked()
                        {
                            let p = PathBuf::from(&self.target_path);
                            if p.is_dir() {
                                self.start_scan(p);
                            }
                        }

                        let drives = self.drives.clone();
                        for d in drives.into_iter().rev() {
                            let active = self.target_path == d.root;
                            let style = if active {
                                BtnStyle::ActiveOutline
                            } else {
                                BtnStyle::Outline
                            };
                            let lbl = if d.total_bytes > 0 {
                                format!("{} ({} free)", d.root, format_bytes(d.free_bytes))
                            } else {
                                d.root.clone()
                            };
                            if Self::ui_button(ui, &lbl, style, !self.busy, 32.0).clicked() {
                                self.start_scan(PathBuf::from(&d.root));
                            }
                        }
                    });
                });

                Self::draw_hline(&mut ui, Color32::from_rgb(38, 38, 38));

                // Toolbar
                let mut export_action: Option<ExportAction> = None;
                ui.allocate_ui_with_layout(
                    Vec2::new(ui.available_width(), 44.0),
                    egui::Layout::left_to_right(Align::Center).with_main_wrap(true),
                    |ui| {
                    ui.set_min_height(44.0);
                    ui.add_space(16.0);
                    let (ext_tab_lbl, large_tab_lbl, dup_tab_lbl) =
                        if let Some(report) = &self.report {
                            let d_count = self
                                .dup_report
                                .as_ref()
                                .map(|d| d.groups.len())
                                .unwrap_or(0);
                            (
                                format!("Extensions ({})", report.extensions.len()),
                                format!("Large Files ({})", report.largest_files.len()),
                                format!("Duplicates ({d_count})"),
                            )
                        } else {
                            (
                                "Extensions".to_string(),
                                "Large Files".to_string(),
                                "Duplicates".to_string(),
                            )
                        };
                    Self::ui_segmented(
                        ui,
                        &mut self.tab,
                        &[
                            (ViewTab::Treemap, "Treemap".to_string()),
                            (ViewTab::Extensions, ext_tab_lbl),
                            (ViewTab::LargeFiles, large_tab_lbl),
                            (ViewTab::Duplicates, dup_tab_lbl),
                            (ViewTab::Cleanup, "Cleanup".to_string()),
                        ],
                        32.0,
                    );

                    let recycle_lbl = if self.permanent_delete {
                        "Delete: Permanent"
                    } else {
                        "Delete: Recycle Bin"
                    };
                    if Self::ui_button(
                        ui,
                        recycle_lbl,
                        if self.permanent_delete {
                            BtnStyle::ActiveOutline
                        } else {
                            BtnStyle::Outline
                        },
                        !self.busy || self.duplicate_progress.is_some(),
                        32.0,
                    )
                    .clicked()
                    {
                        self.permanent_delete = !self.permanent_delete;
                    }

                    let any_capped = self.disk_limit_mbps < 1010
                        || self.cpu_limit_pct < 100
                        || self.ram_limit_mb < 2048;
                    let res_resp = Self::ui_button(
                        ui,
                        "Resources",
                        if any_capped {
                            BtnStyle::ActiveOutline
                        } else {
                            BtnStyle::Outline
                        },
                        true,
                        32.0,
                    );
                    let resources_popup_id = ui.make_persistent_id("resources_popup");
                    if res_resp.clicked() {
                        ui.memory_mut(|m| m.toggle_popup(resources_popup_id));
                    }
                    let mut should_save_res = false;
                    egui::popup_below_widget(
                        ui,
                        resources_popup_id,
                        &res_resp,
                        egui::PopupCloseBehavior::CloseOnClickOutside,
                        |ui| {
                            ui.spacing_mut().item_spacing = Vec2::new(8.0_f32, 0.0_f32);
                            ui.set_min_width(228.0_f32);
                            ui.horizontal(|ui| {
                                ui.label(
                                    egui::RichText::new("Resource Limits")
                                        .size(11.5_f32)
                                        .color(Color32::WHITE)
                                        .strong(),
                                );
                                if any_capped {
                                    ui.with_layout(
                                        egui::Layout::right_to_left(Align::Center),
                                        |ui| {
                                            if Self::ui_button(
                                                ui,
                                                "Reset Max",
                                                BtnStyle::Ghost,
                                                true,
                                                20.0_f32,
                                            )
                                            .clicked()
                                            {
                                                self.disk_limit_mbps = 1020;
                                                self.cpu_limit_pct = 100;
                                                self.ram_limit_mb = 2048;
                                                disk_limiter().set_limit_mbps(1020);
                                                set_cpu_limit_pct(100);
                                                set_ram_limit_mb(2048);
                                                self.cached_zoom_id = u32::MAX;
                                                should_save_res = true;
                                            }
                                        },
                                    );
                                }
                            });
                            ui.add_space(8.0_f32);

                            let prev_disk = self.disk_limit_mbps;
                            let disk_lbl = if self.disk_limit_mbps >= 1010 {
                                "Disk: Max".to_string()
                            } else {
                                format!("Disk: {} MB/s", self.disk_limit_mbps)
                            };
                            let d_resp = Self::ui_resource_slider(
                                ui,
                                &mut self.disk_limit_mbps,
                                20,
                                1020,
                                10,
                                1010,
                                disk_lbl,
                                228.0_f32,
                                28.0_f32,
                            );
                            if self.disk_limit_mbps != prev_disk {
                                disk_limiter().set_limit_mbps(self.disk_limit_mbps);
                                if !d_resp.dragged() {
                                    should_save_res = true;
                                }
                            }
                            if d_resp.drag_stopped() {
                                should_save_res = true;
                            }
                            d_resp.on_hover_text("Limit disk read throughput (20–1000 MB/s or Max)");

                            ui.add_space(6.0_f32);
                            let prev_cpu = self.cpu_limit_pct;
                            let cpu_lbl = if self.cpu_limit_pct >= 100 {
                                "CPU: Max".to_string()
                            } else {
                                format!("CPU: {}%", self.cpu_limit_pct)
                            };
                            let c_resp = Self::ui_resource_slider(
                                ui,
                                &mut self.cpu_limit_pct,
                                10,
                                100,
                                5,
                                100,
                                cpu_lbl,
                                228.0_f32,
                                28.0_f32,
                            );
                            if self.cpu_limit_pct != prev_cpu {
                                set_cpu_limit_pct(self.cpu_limit_pct);
                                if !c_resp.dragged() {
                                    should_save_res = true;
                                }
                            }
                            if c_resp.drag_stopped() {
                                should_save_res = true;
                            }
                            c_resp.on_hover_text(
                                "Cap worker thread count and OS process priority (10–100%)",
                            );

                            ui.add_space(6.0_f32);
                            let prev_ram = self.ram_limit_mb;
                            let ram_lbl = if self.ram_limit_mb >= 2048 {
                                "RAM: Max".to_string()
                            } else {
                                format!("RAM: {} MB", self.ram_limit_mb)
                            };
                            let r_resp = Self::ui_resource_slider(
                                ui,
                                &mut self.ram_limit_mb,
                                128,
                                2048,
                                128,
                                2048,
                                ram_lbl,
                                228.0_f32,
                                28.0_f32,
                            );
                            if self.ram_limit_mb != prev_ram {
                                set_ram_limit_mb(self.ram_limit_mb);
                                self.cached_zoom_id = u32::MAX;
                                if !r_resp.dragged() {
                                    should_save_res = true;
                                    trim_working_set();
                                }
                            }
                            if r_resp.drag_stopped() {
                                should_save_res = true;
                                trim_working_set();
                            }
                            r_resp.on_hover_text(
                                "Cap tile/tree caches & trim Windows working set (128–2048 MB)",
                            );

                            ui.add_space(6.0);
                            if Self::ui_sharp_checkbox(ui, &mut self.live_scan, "Live scanning", true)
                                .on_hover_text("Watch for new file changes after a scan. Use Rescan to pick up changes made while live scanning was off.")
                                .changed()
                            {
                                self.update_fs_watcher(ctx);
                                should_save_res = true;
                            }
                        },
                    );
                    if should_save_res {
                        save_resource_settings(ResourceSettings {
                            disk_limit_mbps: self.disk_limit_mbps,
                            cpu_limit_pct: self.cpu_limit_pct,
                            ram_limit_mb: self.ram_limit_mb,
                            live_scan: self.live_scan,
                        });
                    }

                    let exp_resp = Self::ui_button(
                        ui,
                        "Export",
                        BtnStyle::Outline,
                        (!self.busy || self.duplicate_progress.is_some()) && self.report.is_some(),
                        32.0,
                    );
                    let export_popup_id = ui.make_persistent_id("export_popup");
                    if exp_resp.clicked() {
                        ui.memory_mut(|m| m.toggle_popup(export_popup_id));
                    }
                    let has_dups = self
                        .dup_report
                        .as_ref()
                        .is_some_and(|d| !d.groups.is_empty());
                    let has_cleanup = !self.busy && self.cleanup_result.is_some();
                    egui::popup_below_widget(
                        ui,
                        export_popup_id,
                        &exp_resp,
                        egui::PopupCloseBehavior::CloseOnClickOutside,
                        |ui| {
                            ui.spacing_mut().item_spacing = Vec2::ZERO;
                            ui.set_width(176.0_f32);
                            if Self::ui_menu_item(ui, "Treemap as CSV", true).clicked() {
                                export_action = Some(ExportAction::TreemapCsv);
                                ui.memory_mut(|m| m.close_popup());
                            }
                            if Self::ui_menu_item(ui, "Treemap as JSON", true).clicked() {
                                export_action = Some(ExportAction::TreemapJson);
                                ui.memory_mut(|m| m.close_popup());
                            }
                            ui.add_space(4.0);
                            Self::draw_hline(ui, Color32::from_rgb(38, 38, 38));
                            ui.add_space(4.0);
                            if Self::ui_menu_item(ui, "Duplicates as CSV", has_dups).clicked() {
                                export_action = Some(ExportAction::DuplicatesCsv);
                                ui.memory_mut(|m| m.close_popup());
                            }
                            if Self::ui_menu_item(ui, "Duplicates as JSON", has_dups).clicked() {
                                export_action = Some(ExportAction::DuplicatesJson);
                                ui.memory_mut(|m| m.close_popup());
                            }
                            ui.add_space(4.0);
                            Self::draw_hline(ui, Color32::from_rgb(38, 38, 38));
                            ui.add_space(4.0);
                            if Self::ui_menu_item(ui, "Cleanup as CSV", has_cleanup).clicked() {
                                export_action = Some(ExportAction::CleanupCsv);
                                ui.memory_mut(|m| m.close_popup());
                            }
                            if Self::ui_menu_item(ui, "Cleanup as JSON", has_cleanup).clicked() {
                                export_action = Some(ExportAction::CleanupJson);
                                ui.memory_mut(|m| m.close_popup());
                            }
                        },
                    );

                    if self.tab == ViewTab::Duplicates {
                        if Self::ui_button(
                            ui,
                            "Find Duplicates",
                            BtnStyle::Outline,
                            !self.busy,
                            32.0,
                        )
                        .clicked()
                        {
                            self.start_duplicates();
                        }
                        self.draw_duplicate_exclusions(ui);
                        if let Some(dup) = &self.dup_report {
                            if !dup.groups.is_empty()
                                && Self::ui_button(
                                    ui,
                                    "Select Copies (Keep 1st)",
                                    BtnStyle::Ghost,
                                    !self.busy || self.duplicate_progress.is_some(),
                                    32.0,
                                )
                                .clicked()
                            {
                                self.selected_nodes.clear();
                                self.cleanup_empty_selected.clear();
                                for g in &dup.groups {
                                    for &id in g.node_ids.iter().skip(1) {
                                        self.selected_nodes.insert(id);
                                    }
                                }
                            }
                        }
                    }

                    {
                        let sel_count = self.selected_nodes.len();
                        let sel_size = self.selected_bytes();
                        let del_label = if sel_count > 0 {
                            format!("Delete Selected ({sel_count} · {})", format_bytes(sel_size))
                        } else {
                            "Delete Selected (0)".to_string()
                        };
                        if Self::ui_button(
                            ui,
                            &del_label,
                            BtnStyle::Primary,
                            !self.busy && sel_count > 0,
                            32.0,
                        )
                        .clicked()
                        {
                            self.prepare_delete_selected();
                        }

                        if sel_count > 0
                            && Self::ui_button(ui, "Clear", BtnStyle::Ghost, !self.busy || self.duplicate_progress.is_some(), 32.0)
                                .clicked()
                        {
                            self.selected_nodes.clear();
                            self.cleanup_empty_selected.clear();
                        }
                    }
                });
                if let Some(act) = export_action {
                    self.handle_export(act);
                }

                Self::draw_hline(&mut ui, Color32::from_rgb(24, 24, 24));

                // Status strip
                ui.allocate_ui_with_layout(
                    Vec2::new(ui.available_width(), 28.0),
                    egui::Layout::right_to_left(Align::Center),
                    |ui| {
                    ui.set_min_height(28.0);
                    ui.add_space(16.0);
                    if let Some(progress) = &self.duplicate_progress {
                        if Self::ui_button(ui, "Cancel", BtnStyle::Outline, !progress.cancelled.load(Ordering::Relaxed), 22.0)
                            .on_hover_text("Cancel duplicate check").clicked()
                        {
                            progress.cancelled.store(true, Ordering::Relaxed);
                            self.busy_label = "Cancelling duplicate check...".to_string();
                        }
                    }
                    let status_job = {
                        let mono = egui::FontId::monospace(11.0_f32);
                        let mut job = egui::text::LayoutJob::default();
                        let muted = Color32::from_rgb(163, 163, 163);
                        let sep = Color32::from_rgb(82, 82, 82);
                        if self.busy && self.duplicate_progress.is_none() {
                            let text = if let Some(counters) = &self.counters {
                                if Self::ui_button(ui, "Cancel", BtnStyle::Outline, true, 22.0).clicked() {
                                    counters.request_cancel();
                                    self.busy_label = "Cancelling scan...".to_string();
                                }
                                let files = counters.files.load(Ordering::Relaxed);
                                let dirs = counters.dirs.load(Ordering::Relaxed);
                                let bytes = counters.bytes.load(Ordering::Relaxed);
                                let phase = if counters.is_cancelled() {
                                    "Cancelling scan...".to_owned()
                                } else {
                                    match counters.phase() {
                                        crate::scanner::ScanPhase::ReadingMft => {
                                            let done = counters.mft_records.load(Ordering::Relaxed);
                                            let total = counters.mft_total.load(Ordering::Relaxed);
                                            format!("Reading NTFS metadata ({}%)", done.saturating_mul(100).checked_div(total).unwrap_or(0).min(100))
                                        }
                                        crate::scanner::ScanPhase::BuildingTree => "Building file tree...".to_owned(),
                                        crate::scanner::ScanPhase::Indexing => "Indexing files and extensions...".to_owned(),
                                        crate::scanner::ScanPhase::Enumerating => "Scanning folders...".to_owned(),
                                    }
                                };
                                format!("{phase}   {files} files · {dirs} dirs · {}", format_bytes(bytes))
                            } else {
                                if let Some(cancel) = &self.cleanup_cancel {
                                    if Self::ui_button(ui, "Cancel", BtnStyle::Outline, !cancel.load(Ordering::Relaxed), 22.0).clicked() {
                                        cancel.store(true, Ordering::Relaxed);
                                        self.busy_label = "Cancelling cleanup review...".into();
                                    }
                                }
                                self.busy_label.clone()
                            };
                            job.append(&text, 0.0, egui::TextFormat::simple(mono, Color32::WHITE));
                        } else if let Some(report) = &self.report {
                            if self.cam_zoom > 1.01 {
                                let label = if self.cam_zoom >= 100.0 {
                                    format!("Reset {:.0}x", self.cam_zoom)
                                } else {
                                    format!("Reset {:.1}x", self.cam_zoom)
                                };
                                if Self::ui_button(ui, &label, BtnStyle::Ghost, true, 24.0).clicked() {
                                    self.cam_zoom = 1.0;
                                    self.cam_pan_x = 0.0;
                                    self.cam_pan_y = 0.0;
                                }
                            }
                            if self.zoom_node_id != 0 {
                                if Self::ui_button(ui, "Zoom Out", BtnStyle::Ghost, true, 24.0).clicked() {
                                    let parent = report.nodes[self.zoom_node_id as usize].parent;
                                    self.zoom_node_id = if parent == NO_PARENT { 0 } else { parent };
                                }
                                if Self::ui_button(ui, "Root", BtnStyle::Ghost, true, 24.0).clicked() {
                                    self.zoom_node_id = 0;
                                }
                            }
                            if let Some(ext) = &self.ext_filter {
                                let label = if ext.is_empty() { "Clear Highlight (no ext)".to_string() }
                                    else { format!("Clear .{ext}") };
                                let short = Self::fit_text_with_ellipsis(ui, &label,
                                    &egui::FontId::proportional(12.0), ui.available_width().min(220.0))
                                    .unwrap_or_else(|| "Clear Highlight".to_string());
                                if Self::ui_button(ui, &short, BtnStyle::Ghost, true, 24.0)
                                    .on_hover_text(label).clicked()
                                {
                                    self.ext_filter = None;
                                }
                            }
                            if let Some(progress) = &self.duplicate_progress {
                                let hash_total = progress.total_bytes.load(Ordering::Relaxed);
                                let (stage, done, total) = if hash_total > 0 {
                                    ("Hashing duplicates", progress.bytes_hashed.load(Ordering::Relaxed), hash_total)
                                } else {
                                    ("Sampling candidates", progress.bytes_sampled.load(Ordering::Relaxed),
                                        progress.total_sample_bytes.load(Ordering::Relaxed))
                                };
                                let prefix = if total == 0 || progress.cancelled.load(Ordering::Relaxed) {
                                    self.busy_label.clone()
                                } else {
                                    let done = done.min(total);
                                    format!("{stage}: {} / {} ({:.0}%)",
                                        format_bytes(done), format_bytes(total), 100.0 * done as f64 / total as f64)
                                };
                                job.append(&prefix, 0.0, egui::TextFormat::simple(mono.clone(), Color32::WHITE));
                                job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                            }
                            job.append(&format!("Files: {}", report.total_files), 0.0, egui::TextFormat::simple(mono.clone(), muted));
                            job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                            job.append(&format!("Folders: {}", report.total_dirs), 0.0, egui::TextFormat::simple(mono.clone(), muted));
                            job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                            job.append(&format!("Total: {}", format_bytes(report.total_bytes)), 0.0, egui::TextFormat::simple(mono.clone(), muted));
                            if let Some(dup) = &self.dup_report {
                                job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                                job.append(&format!("Wasted: {}", format_bytes(dup.total_wasted_bytes)), 0.0, egui::TextFormat::simple(mono.clone(), muted));
                            }
                            job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                            job.append(&format!("Scan: {} ms", report.duration_ms), 0.0, egui::TextFormat::simple(mono.clone(), muted));
                            job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                            let (active_text, active_normal, target_id) = if let Some(aid) = self.active_node {
                                (
                                    format!("Selected: {} ({})", report.node_rel_path(aid),
                                        format_bytes(report.nodes[aid as usize].size)),
                                    Color32::WHITE,
                                    aid,
                                )
                            } else {
                                (
                                    format!("View: {}", report.node_rel_path(self.zoom_node_id)),
                                    Color32::from_rgb(212, 212, 212),
                                    self.zoom_node_id,
                                )
                            };
                            job.append(&active_text, 0.0, egui::TextFormat::simple(mono, system_text_color(report, target_id, active_normal)));
                        } else {
                            job.append("Idle — choose a drive or folder to start scanning.", 0.0, egui::TextFormat::simple(mono, Color32::from_rgb(115, 115, 115)));
                        }
                        job
                    };
                    ui.with_layout(egui::Layout::left_to_right(Align::Center), |ui| {
                        ui.add_space(16.0);
                        ui.add(egui::Label::new(status_job).truncate());
                    });
                });

                Self::draw_hline(&mut ui, Color32::from_rgb(24, 24, 24));

                let log_height = if self.show_log { 120.0 } else { 30.0 };
                let work_h = (ui.available_height() - log_height - ui.spacing().item_spacing.y - 1.0).max(0.0);
                let work_rect = Rect::from_min_size(
                    ui.cursor().min,
                    Vec2::new(ui.available_width(), work_h),
                );
                ui.allocate_rect(work_rect, Sense::hover());

                let mut work_ui = ui.new_child(egui::UiBuilder::new().max_rect(work_rect));
                work_ui.set_clip_rect(work_rect.intersect(inner));

                let mut pending_ctx_node: Option<(Pos2, u32)> = None;
                if self.counters.is_some() {
                    work_ui.centered_and_justified(|ui| {
                        ui.label(egui::RichText::new(&self.busy_label).size(13.0).color(Color32::from_rgb(163, 163, 163)));
                    });
                } else if self.report.is_none() {
                    let pad_top = ((work_rect.height() - 64.0_f32) * 0.5_f32).max(24.0_f32);
                    work_ui.add_space(pad_top);
                    work_ui.vertical_centered(|ui| {
                        let h_font = if self.has_serif {
                            egui::FontId::new(28.0, FontFamily::Name("EditorialSerif".into()))
                        } else {
                            egui::FontId::proportional(24.0)
                        };
                        ui.label(
                            egui::RichText::new("Drop a folder to analyze")
                                .font(h_font)
                                .color(Color32::WHITE),
                        );
                        ui.add_space(8.0);
                        ui.label(
                            egui::RichText::new("Inspect local disk usage with an interactive treemap, duplicate finder, and cleanup review.")
                                .size(12.0)
                                .color(Color32::from_rgb(163, 163, 163)),
                        );
                    });
                } else {
                    match self.tab {
                        ViewTab::Treemap if work_rect.height() < 12.0 => {}
                        ViewTab::Treemap => {
                            let left_w = (work_rect.width() * self.split_ratio)
                                .clamp(200.0, (work_rect.width() - 220.0).max(200.0));
                            let divider_x = work_rect.left() + left_w;
                            let left_rect = Rect::from_min_size(
                                work_rect.min,
                                Vec2::new(left_w, work_rect.height()),
                            );
                            let drag_rect = Rect::from_min_size(
                                Pos2::new(divider_x - 4.0, work_rect.top()),
                                Vec2::new(8.0, work_rect.height()),
                            );
                            let right_rect = Rect::from_min_max(
                                Pos2::new(divider_x + 1.0, work_rect.top()),
                                work_rect.max,
                            );

                            let drag_resp = work_ui.interact(
                                drag_rect,
                                work_ui.id().with("split_divider"),
                                Sense::drag(),
                            );
                            if drag_resp.hovered() || drag_resp.dragged() {
                                work_ui.ctx().set_cursor_icon(CursorIcon::ResizeHorizontal);
                            }
                            if drag_resp.dragged() {
                                if let Some(pos) = drag_resp.interact_pointer_pos() {
                                    let ratio = ((pos.x - work_rect.left()) / work_rect.width())
                                        .clamp(0.18, 0.78);
                                    self.split_ratio = ratio;
                                }
                            }
                            if drag_resp.drag_stopped() {
                                save_split_ratio(self.split_ratio);
                            }

                            let div_color = if drag_resp.hovered() || drag_resp.dragged() {
                                Color32::WHITE
                            } else {
                                Color32::from_rgb(38, 38, 38)
                            };
                            work_ui.painter().line_segment(
                                [
                                    Pos2::new(divider_x, work_rect.top()),
                                    Pos2::new(divider_x, work_rect.bottom()),
                                ],
                                Stroke::new(1.0_f32, div_color),
                            );

                            let mut tree_ui =
                                work_ui.new_child(egui::UiBuilder::new().max_rect(left_rect));
                            tree_ui.set_clip_rect(left_rect);

                            tree_ui.add_space(6.0_f32);
                            tree_ui.horizontal(|ui| {
                                ui.add_space(12.0_f32);
                                let width = (ui.available_width() - 12.0).max(0.0);
                                Self::search_field(ui, &mut self.search_filter, width, "Search tree & map...");
                            });
                            tree_ui.add_space(6.0_f32);
                            Self::draw_hline(&mut tree_ui, Color32::from_rgb(24, 24, 24));
                            self.refresh_search_cache(Some(ctx));
                            if !self.search_cache_query.is_empty() && self.search_pending.is_empty() {
                                tree_ui.add_space(2.0_f32);
                                tree_ui.horizontal(|ui| {
                                    ui.add_space(12.0);
                                    if Self::ui_button(ui, "Select All Matches", BtnStyle::Ghost, !self.busy && !self.search_match_ids.is_empty(), 24.0)
                                        .on_hover_text("Select matching files and folders, including folder contents").clicked()
                                    {
                                        let report = self.report.as_ref().unwrap();
                                        for &id in &self.search_match_ids {
                                            let mut parent = report.nodes[id as usize].parent;
                                            let mut covered = false;
                                            while parent != NO_PARENT {
                                                if self.search_match_ids.contains(&parent) {
                                                    covered = true;
                                                    break;
                                                }
                                                parent = report.nodes[parent as usize].parent;
                                            }
                                            if !covered {
                                                self.selected_nodes.insert(id);
                                            }
                                        }
                                    }
                                });
                            }

                            {
                                let report_ref = self.report.as_ref().unwrap();
                                let searching = !self.search_cache_query.is_empty();
                                let cap = effective_tree_row_cap();
                                let key = (self.report_gen, self.zoom_node_id, cap);
                                if !searching && self.tree_rows_key != Some(key) {
                                    self.tree_rows.clear();
                                    collect_visible_tree_rows(report_ref, &self.expanded_dirs,
                                        self.zoom_node_id, 0, cap, &mut self.tree_rows);
                                    self.tree_rows_key = Some(key);
                                }
                                let rows = if searching { &self.search_rows } else { &self.tree_rows };
                                let search_match_ids = &self.search_match_ids;
                                let search_ancestor_ids = &self.search_ancestor_ids;
                                let zoom_size =
                                    report_ref.nodes[self.zoom_node_id as usize].size.max(1);
                                let selected_nodes = &mut self.selected_nodes;
                                let expanded_dirs = &mut self.expanded_dirs;
                                let zoom_node_id = &mut self.zoom_node_id;
                                let active_node = &mut self.active_node;
                                let tree_rows_key = &mut self.tree_rows_key;
                                const ROW_HEIGHT: f32 = 26.0;
                                let mut scroll = egui::ScrollArea::vertical().id_salt("tree_scroll");
                                if let Some(nid) = self.scroll_to_node.take() {
                                    if let Some(index) = rows.iter().position(|&(id, _)| id == nid) {
                                        let pitch = ROW_HEIGHT + tree_ui.spacing().item_spacing.y;
                                        scroll = scroll.vertical_scroll_offset(
                                            (index as f32 * pitch - tree_ui.available_height() * 0.5).max(0.0),
                                        );
                                    }
                                }
                                if searching && rows.is_empty() {
                                    tree_ui.add_space(12.0);
                                    tree_ui.label(egui::RichText::new(if self.search_pending.is_empty() { "No matching files or folders." } else { "Searching…" })
                                        .size(12.0).color(Color32::from_rgb(120, 120, 120)));
                                }
                                scroll.show_rows(&mut tree_ui, ROW_HEIGHT, rows.len(), |ui, range| {
                                        for &(nid, depth) in &rows[range] {
                                            let node = &report_ref.nodes[nid as usize];
                                            let is_sel = selected_nodes.contains(&nid);
                                            let is_active = *active_node == Some(nid);
                                            let is_hit =
                                                searching && search_match_ids.contains(&nid);
                                            let pct = (node.size as f64 / zoom_size as f64) * 100.0;

                                            ui.push_id(nid, |ui| ui.horizontal(|ui| {
                                                ui.set_min_height(ROW_HEIGHT);
                                                let row_rect = Rect::from_min_size(
                                                    ui.cursor().min,
                                                    Vec2::new(ui.available_width(), ROW_HEIGHT),
                                                );
                                                if is_active {
                                                    ui.painter().rect_filled(
                                                        row_rect,
                                                        Rounding::ZERO,
                                                        Color32::from_rgb(23, 23, 23),
                                                    );
                                                } else if ui.rect_contains_pointer(row_rect) {
                                                    ui.painter().rect_filled(
                                                        row_rect,
                                                        Rounding::ZERO,
                                                        Color32::from_rgb(10, 10, 10),
                                                    );
                                                }
                                                ui.painter().line_segment(
                                                    [row_rect.left_bottom(), row_rect.right_bottom()],
                                                    Stroke::new(1.0_f32, Color32::from_rgb(16, 16, 16)),
                                                );
                                                ui.add_space((10.0 + depth as f32 * 14.0).min(ui.available_width() * 0.25));
                                                if node.parent != NO_PARENT {
                                                    let mut checked = is_sel;
                                                    if Self::ui_sharp_checkbox(ui, &mut checked, "", true).changed() {
                                                        if checked {
                                                            selected_nodes.insert(nid);
                                                        } else {
                                                            selected_nodes.remove(&nid);
                                                        }
                                                        *active_node = Some(nid);
                                                    }
                                                } else {
                                                    ui.allocate_exact_size(Vec2::new(18.0, ROW_HEIGHT), Sense::hover());
                                                }
                                                if node.is_dir {
                                                    let exp = if searching {
                                                        nid == *zoom_node_id
                                                            || search_ancestor_ids.contains(&nid)
                                                    } else {
                                                        expanded_dirs.contains(&nid)
                                                    };
                                                    let sym = if exp { "[-]" } else { "[+]" };
                                                    if ui
                                                        .add_sized(
                                                            [26.0, ROW_HEIGHT],
                                                            egui::Button::new(
                                                                egui::RichText::new(sym)
                                                                    .monospace()
                                                                    .size(11.0)
                                                                    .color(Color32::from_rgb(163, 163, 163)),
                                                            )
                                                            .frame(false),
                                                        )
                                                        .clicked()
                                                    {
                                                        *tree_rows_key = None;
                                                        if expanded_dirs.contains(&nid) {
                                                            expanded_dirs.remove(&nid);
                                                        } else {
                                                            expanded_dirs.insert(nid);
                                                        }
                                                    }
                                                } else {
                                                    ui.allocate_exact_size(Vec2::new(26.0, ROW_HEIGHT), Sense::hover());
                                                }
                                                let label_color = if protected_node_reason(report_ref, nid).is_some() {
                                                    PROTECTED_TEXT
                                                } else if is_hit || is_active {
                                                    Color32::WHITE
                                                } else if searching {
                                                    Color32::from_rgb(135, 135, 135)
                                                } else if node.is_dir {
                                                    Color32::WHITE
                                                } else {
                                                    Color32::from_rgb(212, 212, 212)
                                                };
                                                let metrics = egui::RichText::new(format!(
                                                    "{} ({pct:.1}%)", format_bytes(node.size)
                                                )).monospace().size(11.0).color(Color32::from_rgb(163, 163, 163));
                                                let name_resp = Self::label_with_trailing(ui, metrics, egui::FontId::monospace(11.0),
                                                    egui::Label::new(
                                                        egui::RichText::new(report_ref.node_name(nid))
                                                            .size(12.0)
                                                            .color(label_color),
                                                    )
                                                    .truncate()
                                                    .sense(Sense::click()),
                                                );
                                                if name_resp.double_clicked() && node.is_dir {
                                                    *zoom_node_id = nid;
                                                    expanded_dirs.insert(nid);
                                                    *tree_rows_key = None;
                                                } else if name_resp.clicked() {
                                                    *active_node = Some(nid);
                                                }
                                                if name_resp.hovered()
                                                    && ui.input(|i| i.pointer.secondary_pressed())
                                                {
                                                    let pos = ui
                                                        .input(|i| {
                                                            i.pointer
                                                                .interact_pos()
                                                                .or_else(|| i.pointer.latest_pos())
                                                        })
                                                        .unwrap_or_else(|| name_resp.rect.center());
                                                    pending_ctx_node = Some((pos, nid));
                                                }
                                            }));
                                        }
                                    },
                                );
                            }

                            let mut map_ui =
                                work_ui.new_child(egui::UiBuilder::new().max_rect(right_rect));
                            map_ui.set_clip_rect(right_rect);
                            self.draw_treemap_panel(&mut map_ui, right_rect.shrink(4.0));
                        }
                        ViewTab::Extensions => {
                            let mut switch_treemap: Option<String> = None;
                            let mut select_ext: Option<String> = None;
                            {
                                let report_ref = self.report.as_ref().unwrap();
                                let total_bytes = report_ref.total_bytes.max(1);
                                let rows = &report_ref.extensions[..report_ref.extensions.len().min(250)];
                                egui::ScrollArea::vertical().id_salt("ext_scroll").show_rows(&mut work_ui, 36.0, rows.len(), |ui, range| {
                                    for (index, st) in rows[range.clone()].iter().enumerate() {
                                        let pct = (st.total_bytes as f64 / total_bytes as f64) * 100.0;
                                        let ext_display = if st.ext.is_empty() {
                                            "(no ext)".to_string()
                                        } else {
                                            format!(".{}", st.ext)
                                        };
                                        let is_hl = self.ext_filter.as_deref() == Some(st.ext.as_ref());
                                        ui.push_id(range.start + index, |ui| ui.horizontal(|ui| {
                                            ui.set_min_height(36.0);
                                            let row_rect = Rect::from_min_size(
                                                ui.cursor().min,
                                                Vec2::new(ui.available_width(), 36.0),
                                            );
                                            if ui.rect_contains_pointer(row_rect) {
                                                ui.painter().rect_filled(
                                                    row_rect,
                                                    Rounding::ZERO,
                                                    Color32::from_rgb(10, 10, 10),
                                                );
                                            }
                                            ui.painter().line_segment(
                                                [row_rect.left_bottom(), row_rect.right_bottom()],
                                                Stroke::new(1.0_f32, Color32::from_rgb(23, 23, 23)),
                                            );
                                            ui.add_space(16.0);
                                            let (sq, _) = ui.allocate_exact_size(Vec2::splat(10.0), Sense::hover());
                                            ui.painter().rect_filled(sq, Rounding::ZERO, category_color(&st.ext));
                                            ui.add_space(6.0);
                                            ui.allocate_ui_with_layout([120.0, 36.0].into(), egui::Layout::left_to_right(Align::Center), |ui| {
                                                ui.set_width(120.0);
                                                ui.add(egui::Label::new(egui::RichText::new(&ext_display)
                                                    .monospace().size(12.0).color(Color32::WHITE)).truncate())
                                                    .on_hover_text(&ext_display);
                                            });
                                            ui.label(
                                                egui::RichText::new(format!("{:<18}", st.category))
                                                    .size(11.5)
                                                    .color(Color32::from_rgb(163, 163, 163)),
                                            );
                                            ui.label(
                                                egui::RichText::new(format!(
                                                    "{:>7} files  ·  {:>10} ({pct:.1}%)",
                                                    st.file_count,
                                                    format_bytes(st.total_bytes)
                                                ))
                                                .monospace()
                                                .size(11.5)
                                                .color(Color32::from_rgb(212, 212, 212)),
                                            );
                                            ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                                                ui.add_space(16.0);
                                                if Self::ui_button(ui, "Select All", BtnStyle::Ghost, !self.busy, 26.0).clicked() {
                                                    select_ext = Some(st.ext.to_string());
                                                }
                                                let hl_lbl = if is_hl { "Highlighted" } else { "Highlight" };
                                                if Self::ui_button(
                                                    ui,
                                                    hl_lbl,
                                                    if is_hl { BtnStyle::Primary } else { BtnStyle::Ghost },
                                                    true,
                                                    26.0,
                                                )
                                                .clicked()
                                                {
                                                    switch_treemap = Some(st.ext.to_string());
                                                }
                                            });
                                        }));
                                    }
                                });
                            }
                            if let Some(ext) = switch_treemap {
                                self.ext_filter = Some(ext);
                                self.tab = ViewTab::Treemap;
                            }
                            if let Some(ext) = select_ext {
                                if let Some(report_ref) = &self.report {
                                    for &fid in &report_ref.largest_files {
                                        let node_ext = report_ref.node_ext(fid);
                                        if (ext.is_empty() && node_ext.is_empty())
                                            || (!ext.is_empty() && node_ext.eq_ignore_ascii_case(&ext))
                                        {
                                            self.selected_nodes.insert(fid);
                                        }
                                    }
                                }
                            }
                        }
                        ViewTab::LargeFiles => {
                            let mut select_listed = false;
                            {
                                let report_ref = self.report.as_ref().unwrap();
                                work_ui.add_space(6.0);
                                work_ui.horizontal(|ui| {
                                    ui.add_space(16.0);
                                    ui.label(
                                        egui::RichText::new("Filter path:")
                                            .size(12.0)
                                            .color(Color32::from_rgb(163, 163, 163)),
                                    );
                                    let width = (ui.available_width() - 130.0).clamp(120.0, 320.0);
                                    Self::search_field(
                                        ui,
                                        &mut self.search_filter,
                                        width,
                                        "Filter by folder, filename, or .ext...",
                                    );
                                    let ready = self.large_files_key.as_ref().is_some_and(|(gen, query)| *gen == self.report_gen && *query == self.search_filter.to_ascii_lowercase())
                                        && (self.large_files_rows.len() == 500 || self.large_files_cursor >= report_ref.largest_files.len());
                                    select_listed = Self::ui_button(ui, "Select All (listed)", BtnStyle::Ghost, !self.busy && ready && !self.large_files_rows.is_empty(), 30.0)
                                        .on_hover_text("Select all files in this filtered list (up to 500)").clicked();
                                });
                                work_ui.add_space(6.0);
                                Self::draw_hline(&mut work_ui, Color32::from_rgb(24, 24, 24));
                                let needle = self.search_filter.to_ascii_lowercase();
                                let key = (self.report_gen, needle);
                                if self.large_files_key.as_ref() != Some(&key) {
                                    self.large_files_key = Some(key);
                                    self.large_files_cursor = 0;
                                    self.large_files_rows.clear();
                                }
                                let needle = &self.large_files_key.as_ref().unwrap().1;
                                let deadline = std::time::Instant::now() + std::time::Duration::from_millis(3);
                                let files = &report_ref.largest_files;
                                while self.large_files_rows.len() < 500 && self.large_files_cursor < files.len() {
                                    let fid = files[self.large_files_cursor];
                                    self.large_files_cursor += 1;
                                    let node = &report_ref.nodes[fid as usize];
                                    if (node.parent != NO_PARENT || fid == 0)
                                        && (needle.is_empty() || contains_ignore_case(&report_ref.node_rel_path(fid), needle))
                                    {
                                        self.large_files_rows.push(fid);
                                    }
                                    if self.large_files_cursor % 128 == 0 && std::time::Instant::now() >= deadline {
                                        ctx.request_repaint();
                                        break;
                                    }
                                }
                                let selected_nodes = &mut self.selected_nodes;
                                let rows = &self.large_files_rows;
                                if select_listed { selected_nodes.extend(rows.iter().copied()); }
                                egui::ScrollArea::vertical().id_salt("large_scroll").show_rows(&mut work_ui, 30.0, rows.len(), |ui, range| {
                                    for &fid in &rows[range] {
                                        let node = &report_ref.nodes[fid as usize];
                                        let rel = report_ref.node_rel_path(fid);
                                        ui.push_id(fid, |ui| ui.horizontal(|ui| {
                                            ui.set_min_height(30.0);
                                            let row_rect = Rect::from_min_size(
                                                ui.cursor().min,
                                                Vec2::new(ui.available_width(), 30.0),
                                            );
                                            if ui.rect_contains_pointer(row_rect) {
                                                ui.painter().rect_filled(
                                                    row_rect,
                                                    Rounding::ZERO,
                                                    Color32::from_rgb(10, 10, 10),
                                                );
                                            }
                                            ui.painter().line_segment(
                                                [row_rect.left_bottom(), row_rect.right_bottom()],
                                                Stroke::new(1.0_f32, Color32::from_rgb(23, 23, 23)),
                                            );
                                            ui.add_space(16.0);
                                            let mut checked = selected_nodes.contains(&fid);
                                            if Self::ui_sharp_checkbox(ui, &mut checked, "", true).changed() {
                                                if checked {
                                                    selected_nodes.insert(fid);
                                                } else {
                                                    selected_nodes.remove(&fid);
                                                }
                                            }
                                            ui.label(
                                                egui::RichText::new(format!("{:>10}", format_bytes(node.size)))
                                                    .monospace()
                                                    .size(12.0)
                                                    .color(Color32::WHITE),
                                            );
                                            ui.add_space(12.0);
                                            let category = egui::RichText::new(category_name(report_ref.node_ext(fid)))
                                                .size(11.5).color(Color32::from_rgb(140, 140, 140));
                                            let lbl_resp = Self::label_with_trailing(ui, category, egui::FontId::proportional(11.5),
                                                egui::Label::new(
                                                    egui::RichText::new(rel)
                                                        .monospace()
                                                        .size(12.0)
                                                        .color(system_text_color(report_ref, fid, Color32::from_rgb(212, 212, 212))),
                                                )
                                                .truncate()
                                                .sense(Sense::click()),
                                            );
                                            if lbl_resp.hovered()
                                                && ui.input(|i| i.pointer.secondary_pressed())
                                            {
                                                let pos = ui
                                                    .input(|i| {
                                                        i.pointer
                                                            .interact_pos()
                                                            .or_else(|| i.pointer.latest_pos())
                                                    })
                                                    .unwrap_or_else(|| lbl_resp.rect.center());
                                                pending_ctx_node = Some((pos, fid));
                                            }
                                        }));
                                    }
                                });
                            }
                        }
                        ViewTab::Cleanup => {
                            let mut analyze = false;
                            let previous = (self.cleanup_kind, self.cleanup_min_mb, self.cleanup_min_days);
                            work_ui.add_space(6.0);
                            work_ui.horizontal_wrapped(|ui| {
                                ui.spacing_mut().interact_size.y = 30.0;
                                ui.add_space(16.0);
                                ui.add_enabled_ui(!self.busy, |ui| {
                                    let kind_options: Vec<(CleanupKind, &'static str)> =
                                        CleanupKind::ALL
                                            .iter()
                                            .map(|&k| (k, k.label()))
                                            .collect();
                                    Self::ui_sharp_select(
                                        ui,
                                        ui.make_persistent_id("cleanup_kind_select"),
                                        &mut self.cleanup_kind,
                                        &kind_options,
                                        !self.busy,
                                    );
                                    if self.cleanup_kind != CleanupKind::EmptyFolders {
                                        ui.label(egui::RichText::new("Min MB").size(12.0).color(Color32::from_rgb(163, 163, 163)));
                                        Self::ui_number_box(ui, &mut self.cleanup_min_mb, 0..=1_048_576, !self.busy);
                                    }
                                    if self.cleanup_kind == CleanupKind::OldFiles {
                                        ui.label(egui::RichText::new("Min days").size(12.0).color(Color32::from_rgb(163, 163, 163)));
                                        Self::ui_number_box(ui, &mut self.cleanup_min_days, 1..=36500, !self.busy);
                                    }
                                    analyze = Self::ui_button(ui, "Find Candidates", BtnStyle::Outline, !self.busy, 30.0).clicked();
                                });
                            });
                            work_ui.add_space(6.0);
                            if previous != (self.cleanup_kind, self.cleanup_min_mb, self.cleanup_min_days) {
                                self.cleanup_result = None;
                            }
                            if analyze {
                                self.start_cleanup(ctx);
                            }
                            Self::draw_hline(&mut work_ui, Color32::from_rgb(24, 24, 24));
                            if let Some(result) = &self.cleanup_result {
                                let report = self.report.as_ref().unwrap();
                                work_ui.allocate_ui_with_layout(
                                    Vec2::new(work_ui.available_width(), 26.0),
                                    egui::Layout::left_to_right(Align::Center),
                                    |ui| {
                                    ui.set_min_height(26.0);
                                    ui.add_space(16.0);
                                    ui.label(egui::RichText::new(format!(
                                        "{} candidates · {} potential space · {} unreadable",
                                        result.rows.len(), format_bytes(result.bytes), result.unreadable
                                    )).monospace().size(12.0).color(Color32::from_rgb(163, 163, 163)));
                                    if Self::ui_button(ui, "Select All", BtnStyle::Ghost, !self.busy && !result.rows.is_empty(), 22.0).clicked() {
                                        for row in &result.rows {
                                            self.selected_nodes.insert(row.id);
                                            if self.cleanup_kind == CleanupKind::EmptyFolders {
                                                self.cleanup_empty_selected.insert(report.node_path(row.id));
                                            }
                                        }
                                    }
                                    if self.cleanup_gen != self.report_gen {
                                        ui.label(egui::RichText::new("Scan changed · refresh candidates").size(11.5).color(Color32::from_rgb(163, 163, 163)));
                                    }
                                });
                                let rows = &result.rows;
                                egui::ScrollArea::vertical().id_salt("cleanup_scroll").show_rows(&mut work_ui, 30.0, rows.len(), |ui, range| {
                                    for row in &rows[range] {
                                        let id = row.id;
                                        let node = &report.nodes[id as usize];
                                        ui.push_id(id, |ui| ui.horizontal(|ui| {
                                            ui.set_min_height(30.0);
                                            let row_rect = Rect::from_min_size(
                                                ui.cursor().min,
                                                Vec2::new(ui.available_width(), 30.0),
                                            );
                                            if ui.rect_contains_pointer(row_rect) {
                                                ui.painter().rect_filled(
                                                    row_rect,
                                                    Rounding::ZERO,
                                                    Color32::from_rgb(10, 10, 10),
                                                );
                                            }
                                            ui.painter().line_segment(
                                                [row_rect.left_bottom(), row_rect.right_bottom()],
                                                Stroke::new(1.0_f32, Color32::from_rgb(23, 23, 23)),
                                            );
                                            ui.add_space(16.0);
                                            let mut checked = self.selected_nodes.contains(&id);
                                            if Self::ui_sharp_checkbox(ui, &mut checked, "", !self.busy).changed() {
                                                if checked {
                                                    self.selected_nodes.insert(id);
                                                    if self.cleanup_kind == CleanupKind::EmptyFolders {
                                                        self.cleanup_empty_selected.insert(report.node_path(id));
                                                    }
                                                } else {
                                                    self.selected_nodes.remove(&id);
                                                    self.cleanup_empty_selected.remove(&report.node_path(id));
                                                }
                                            }
                                            ui.label(egui::RichText::new(format!("{:>10}", format_bytes(node.size))).monospace().size(12.0).color(Color32::WHITE));
                                            ui.add_space(12.0);
                                            let response = Self::label_with_trailing(ui,
                                                egui::RichText::new(&row.reason).size(11.5).color(Color32::from_rgb(140, 140, 140)),
                                                egui::FontId::proportional(11.5),
                                                egui::Label::new(egui::RichText::new(report.node_rel_path(id)).monospace().size(12.0).color(system_text_color(report, id, Color32::from_rgb(212, 212, 212)))).truncate().sense(Sense::click()),
                                            );
                                            if response.hovered()
                                                && ui.input(|i| i.pointer.secondary_pressed())
                                            {
                                                let pos = ui
                                                    .input(|i| {
                                                        i.pointer
                                                            .interact_pos()
                                                            .or_else(|| i.pointer.latest_pos())
                                                    })
                                                    .unwrap_or_else(|| response.rect.center());
                                                pending_ctx_node = Some((pos, id));
                                            }
                                        }));
                                    }
                                });
                                if rows.is_empty() {
                                    work_ui.centered_and_justified(|ui| {
                                        ui.label(egui::RichText::new("No candidates match these filters.").size(13.0).color(Color32::from_rgb(163, 163, 163)));
                                    });
                                }
                            } else {
                                work_ui.centered_and_justified(|ui| {
                                    ui.label(egui::RichText::new(if self.cleanup_cancel.is_some() {
                                        self.busy_label.as_str()
                                    } else {
                                        "Choose a category and Find Candidates to review possible cleanup items."
                                    }).size(13.0).color(Color32::from_rgb(163, 163, 163)));
                                });
                            }
                        }
                        ViewTab::Duplicates => {
                            if let Some(dup) = &self.dup_report {
                                if dup.groups.is_empty() {
                                    work_ui.centered_and_justified(|ui| {
                                        ui.label(
                                            egui::RichText::new("No duplicate files matched the current threshold.")
                                                .size(13.0)
                                                .color(Color32::from_rgb(163, 163, 163)),
                                        );
                                    });
                                } else {
                                    let report_ref = self.report.as_ref().unwrap();
                                    let selected_nodes = &mut self.selected_nodes;
                                    let groups = &dup.groups[..dup.groups.len().min(300)];
                                    let mut group_offsets = Vec::with_capacity(groups.len() + 1);
                                    group_offsets.push(0);
                                    for group in groups {
                                        group_offsets.push(group_offsets.last().unwrap() + 1 + group.node_ids.len());
                                    }
                                    let row_count = *group_offsets.last().unwrap();
                                    egui::ScrollArea::vertical().id_salt("dup_scroll").show_rows(&mut work_ui, 26.0, row_count, |ui, range| {
                                        for row_index in range {
                                            let group_index = group_offsets.partition_point(|&offset| offset <= row_index) - 1;
                                            let g = &groups[group_index];
                                            let offset = row_index - group_offsets[group_index];
                                            if offset == 0 {
                                                ui.horizontal(|ui| {
                                                    ui.set_min_height(26.0);
                                                    let hdr_rect = Rect::from_min_size(
                                                        ui.cursor().min,
                                                        Vec2::new(ui.available_width(), 26.0),
                                                    );
                                                    if group_index > 0 {
                                                        ui.painter().line_segment(
                                                            [hdr_rect.left_top(), hdr_rect.right_top()],
                                                            Stroke::new(1.0_f32, Color32::from_rgb(23, 23, 23)),
                                                        );
                                                    }
                                                    ui.add_space(16.0);
                                                    let mono = egui::FontId::monospace(12.0_f32);
                                                    let mut job = egui::text::LayoutJob::default();
                                                    job.append(
                                                        &format!(
                                                            "{} copies x {} = {} wasted",
                                                            g.node_ids.len(),
                                                            format_bytes(g.size),
                                                            format_bytes(g.wasted_bytes)
                                                        ),
                                                        0.0,
                                                        egui::TextFormat::simple(mono.clone(), Color32::WHITE),
                                                    );
                                                    job.append(
                                                        &format!("   [sha256:{}]", g.hash_hex),
                                                        0.0,
                                                        egui::TextFormat::simple(mono, Color32::from_rgb(115, 115, 115)),
                                                    );
                                                    ui.add(egui::Label::new(job).truncate());
                                                });
                                            } else {
                                                let idx = offset - 1;
                                                let nid = g.node_ids[idx];
                                                let rel = report_ref.node_rel_path(nid);
                                                ui.push_id(nid, |ui| ui.horizontal(|ui| {
                                                    ui.set_min_height(26.0);
                                                    let row_rect = Rect::from_min_size(
                                                        ui.cursor().min,
                                                        Vec2::new(ui.available_width(), 26.0),
                                                    );
                                                    if ui.rect_contains_pointer(row_rect) {
                                                        ui.painter().rect_filled(
                                                            row_rect,
                                                            Rounding::ZERO,
                                                            Color32::from_rgb(10, 10, 10),
                                                        );
                                                    }
                                                    ui.add_space(32.0);
                                                    let mut checked = selected_nodes.contains(&nid);
                                                    if Self::ui_sharp_checkbox(ui, &mut checked, "", true).changed() {
                                                        if checked {
                                                            selected_nodes.insert(nid);
                                                        } else {
                                                            selected_nodes.remove(&nid);
                                                        }
                                                    }
                                                    let role = egui::RichText::new(if idx == 0 { "Original" } else { "Duplicate" })
                                                        .size(11.0).color(Color32::from_rgb(115, 115, 115));
                                                    let lbl_resp = Self::label_with_trailing(ui, role, egui::FontId::proportional(11.0),
                                                        egui::Label::new(
                                                            egui::RichText::new(rel)
                                                                .monospace()
                                                                .size(11.5)
                                                                .color(system_text_color(report_ref, nid, Color32::from_rgb(180, 180, 180))),
                                                        )
                                                        .truncate()
                                                        .sense(Sense::click()),
                                                    );
                                                    if lbl_resp.hovered()
                                                        && ui.input(|i| i.pointer.secondary_pressed())
                                                    {
                                                        let pos = ui
                                                            .input(|i| {
                                                                i.pointer
                                                                    .interact_pos()
                                                                    .or_else(|| i.pointer.latest_pos())
                                                            })
                                                            .unwrap_or_else(|| lbl_resp.rect.center());
                                                        pending_ctx_node = Some((pos, nid));
                                                    }
                                                }));
                                            }
                                        }
                                    });
                                }
                            } else {
                                work_ui.centered_and_justified(|ui| {
                                    ui.label(
                                        egui::RichText::new(if self.duplicate_progress.is_some() {
                                                self.busy_label.as_str()
                                            } else {
                                                "Click \"Find Duplicates\" above to check this scan."
                                            })
                                            .size(13.0)
                                            .color(Color32::from_rgb(163, 163, 163)),
                                    );
                                });
                            }
                        }
                    }
                }

                if let Some((pos, node_id)) = pending_ctx_node {
                    self.open_node_context_menu(ctx, pos, node_id);
                }
                Self::draw_hline(&mut ui, Color32::from_rgb(38, 38, 38));

                // Toggleable Summary Log footer strip
                let latest_log = self
                    .logs
                    .last()
                    .map(|s| s.as_str())
                    .unwrap_or("Summary Log");
                let footer_resp = ui.allocate_ui_with_layout(
                    Vec2::new(ui.available_width(), 26.0),
                    egui::Layout::left_to_right(Align::Center),
                    |ui| {
                        ui.set_min_height(26.0);
                        ui.add_space(16.0);
                        let msg_w = (ui.available_width() - 128.0_f32).max(0.0_f32);
                        ui.allocate_ui_with_layout(
                            Vec2::new(msg_w, 20.0_f32),
                            egui::Layout::left_to_right(Align::Center),
                            |ui| {
                                ui.add(
                                    egui::Label::new(
                                        egui::RichText::new(latest_log)
                                            .monospace()
                                            .size(11.0)
                                            .color(Color32::from_rgb(115, 115, 115)),
                                    )
                                    .truncate(),
                                );
                            },
                        );
                        ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                            ui.add_space(16.0);
                            let toggle_text = if self.show_log {
                                "Hide Log"
                            } else {
                                "Summary Log"
                            };
                            let font_id = egui::FontId::monospace(11.0_f32);
                            let text_w = ui.fonts(|f| {
                                f.layout_no_wrap(
                                    toggle_text.to_owned(),
                                    font_id.clone(),
                                    Color32::WHITE,
                                )
                                .size()
                                .x
                            });
                            let (tog_rect, tog_resp) = ui.allocate_exact_size(
                                Vec2::new(text_w + 16.0_f32, 20.0_f32),
                                Sense::click(),
                            );
                            let tog_color = if tog_resp.hovered() {
                                ui.ctx().set_cursor_icon(CursorIcon::PointingHand);
                                Color32::from_rgb(212, 212, 212)
                            } else {
                                Color32::from_rgb(115, 115, 115)
                            };
                            let galley = ui.fonts(|f| {
                                f.layout_no_wrap(toggle_text.to_owned(), font_id, tog_color)
                            });
                            ui.painter().galley(
                                Pos2::new(
                                    tog_rect.left(),
                                    tog_rect.center().y - galley.size().y * 0.5_f32,
                                ),
                                galley,
                                tog_color,
                            );
                            let chev_c = Pos2::new(tog_rect.right() - 5.0_f32, tog_rect.center().y);
                            let chev_s = Stroke::new(1.25_f32, tog_color);
                            if self.show_log {
                                ui.painter().line_segment(
                                    [
                                        Pos2::new(chev_c.x - 3.5_f32, chev_c.y - 1.5_f32),
                                        Pos2::new(chev_c.x, chev_c.y + 2.0_f32),
                                    ],
                                    chev_s,
                                );
                                ui.painter().line_segment(
                                    [
                                        Pos2::new(chev_c.x, chev_c.y + 2.0_f32),
                                        Pos2::new(chev_c.x + 3.5_f32, chev_c.y - 1.5_f32),
                                    ],
                                    chev_s,
                                );
                            } else {
                                ui.painter().line_segment(
                                    [
                                        Pos2::new(chev_c.x - 3.5_f32, chev_c.y + 1.5_f32),
                                        Pos2::new(chev_c.x, chev_c.y - 2.0_f32),
                                    ],
                                    chev_s,
                                );
                                ui.painter().line_segment(
                                    [
                                        Pos2::new(chev_c.x, chev_c.y - 2.0_f32),
                                        Pos2::new(chev_c.x + 3.5_f32, chev_c.y + 1.5_f32),
                                    ],
                                    chev_s,
                                );
                            }
                            if tog_resp.clicked() {
                                self.show_log = !self.show_log;
                            }
                        });
                    },
                );
                let _ = footer_resp;
                if self.show_log {
                    Self::draw_hline(&mut ui, Color32::from_rgb(23, 23, 23));
                    ui.add_space(6.0);
                    let scroll_h = (ui.available_height() - 4.0).max(0.0);
                    egui::ScrollArea::vertical()
                        .id_salt("log_scroll")
                        .max_height(scroll_h)
                        .stick_to_bottom(true)
                        .show(&mut ui, |ui| {
                            ui.spacing_mut().item_spacing.y = 3.0;
                            ui.add_space(2.0);
                            for entry in &self.logs {
                                ui.horizontal(|ui| {
                                    ui.add_space(16.0);
                                    ui.label(
                                        egui::RichText::new(entry)
                                            .monospace()
                                            .size(11.0)
                                            .color(Color32::from_rgb(212, 212, 212)),
                                    );
                                });
                            }
                            ui.add_space(6.0);
                        });
                }

                if is_dragging {
                    ui.painter().rect_filled(
                        inner,
                        Rounding::ZERO,
                        Color32::from_rgba_unmultiplied(0, 0, 0, 217),
                    );
                    let drag_g = ui.fonts(|f| {
                        f.layout_no_wrap(
                            "DROP FOLDER TO SCAN".to_owned(),
                            egui::FontId::monospace(12.0_f32),
                            Color32::WHITE,
                        )
                    });
                    let pos = Pos2::new(
                        inner.center().x - drag_g.size().x * 0.5_f32,
                        inner.center().y - drag_g.size().y * 0.5_f32,
                    );
                    ui.painter().galley(pos, drag_g, Color32::WHITE);
                }
            });

        if self.pending_delete.is_none()
            && !self
                .context_menu
                .as_ref()
                .is_some_and(|s| s.just_opened)
            && ctx.input(|i| i.pointer.secondary_pressed())
        {
            if let Some(pos) = ctx.input(|i| i.pointer.interact_pos().or_else(|| i.pointer.latest_pos())) {
                let in_open_menu = self
                    .context_menu
                    .as_ref()
                    .and_then(|s| s.last_rect)
                    .is_some_and(|r| r.contains(pos));
                if !in_open_menu {
                    self.open_workspace_context_menu(ctx, pos);
                }
            }
        }
        self.render_context_menu(ctx);

        if self.pending_delete.is_some() {
            let mut confirm_items: Option<Vec<(PathBuf, u64, bool)>> = None;
            let mut cancel_modal = false;
            let mut exclude_protected = false;

            egui::Area::new(egui::Id::new("confirm_delete_backdrop"))
                .order(egui::Order::Middle)
                .fixed_pos(Pos2::ZERO)
                .show(ctx, |ui| {
                    let (rect, resp) = ui.allocate_exact_size(screen_rect.size(), Sense::click());
                    ui.painter().rect_filled(
                        rect,
                        Rounding::ZERO,
                        Color32::from_rgba_unmultiplied(0, 0, 0, 204),
                    );
                    if resp.clicked() {
                        cancel_modal = true;
                    }
                });

            egui::Window::new("confirm_delete")
                .id(egui::Id::new("confirm_delete_modal"))
                .order(egui::Order::Foreground)
                .title_bar(false)
                .collapsible(false)
                .resizable(false)
                .anchor(egui::Align2::CENTER_CENTER, Vec2::ZERO)
                .frame(
                    egui::Frame::none()
                        .fill(Color32::BLACK)
                        .stroke(Stroke::new(1.0_f32, Color32::WHITE))
                        .inner_margin(20.0),
                )
                .show(ctx, |ui| {
                    let pending = self.pending_delete.as_ref().unwrap();
                    ui.set_min_width(420.0);
                    ui.set_max_width(460.0);

                    let heading = if pending.protected_warnings.is_empty() {
                        "CONFIRM DELETION"
                    } else {
                        "SYSTEM FILE WARNING"
                    };
                    ui.label(
                        egui::RichText::new(heading)
                            .size(13.5)
                            .color(if pending.protected_warnings.is_empty() { Color32::WHITE } else { PROTECTED_TEXT })
                            .strong(),
                    );
                    ui.add_space(6.0);
                    ui.label(
                        egui::RichText::new(format!(
                            "{} item{} ({}) · {}",
                            pending.items.len(),
                            if pending.items.len() == 1 { "" } else { "s" },
                            format_bytes(pending.total_bytes),
                            if self.permanent_delete {
                                "Permanent"
                            } else {
                                "Recycle Bin"
                            }
                        ))
                        .monospace()
                        .size(12.0)
                        .color(Color32::from_rgb(212, 212, 212)),
                    );

                    if !pending.protected_warnings.is_empty() {
                        ui.add_space(12.0);
                        egui::Frame::none()
                            .fill(Color32::BLACK)
                            .stroke(Stroke::new(1.0_f32, Color32::from_rgb(38, 38, 38)))
                            .inner_margin(12.0)
                            .show(ui, |ui| {
                                ui.set_width(ui.available_width());
                                ui.label(
                                    egui::RichText::new("Protected OS directories/files detected:")
                                        .size(12.0)
                                        .color(Color32::WHITE),
                                );
                                ui.add_space(6.0);
                                for (path, reason) in pending.protected_warnings.iter().take(6) {
                                    ui.add(
                                        egui::Label::new(
                                            egui::RichText::new(format!("{path} [{reason}]"))
                                                .monospace()
                                                .size(11.0)
                                                .color(PROTECTED_TEXT),
                                        )
                                        .truncate(),
                                    );
                                }
                            });
                    }

                    ui.add_space(16.0);
                    ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                        if Self::ui_button(
                            ui,
                            "Confirm Delete",
                            BtnStyle::Primary,
                            true,
                            32.0,
                        )
                        .clicked()
                        {
                            confirm_items = Some(pending.items.clone());
                        }
                        if !pending.protected_warnings.is_empty()
                            && pending.protected_warnings.len() < pending.items.len()
                            && Self::ui_button(
                                ui,
                                "Exclude System Paths",
                                BtnStyle::OutlineInvert,
                                true,
                                32.0,
                            )
                            .clicked()
                        {
                            exclude_protected = true;
                        }
                        if Self::ui_button(ui, "Cancel", BtnStyle::Outline, true, 32.0).clicked() {
                            cancel_modal = true;
                        }
                    });
                });

            if cancel_modal {
                self.pending_delete = None;
            } else if exclude_protected {
                if let Some(mut pending) = self.pending_delete.take() {
                    pending
                        .items
                        .retain(|(p, _, _)| is_protected_system_path(p).is_none());
                    pending.protected_warnings.clear();
                    pending.total_bytes = pending.items.iter().map(|(_, s, _)| *s).sum();
                    if !pending.items.is_empty() {
                        self.pending_delete = Some(pending);
                    }
                }
            } else if let Some(items) = confirm_items {
                self.pending_delete = None;
                self.execute_delete(items);
            }
        }
    }
}

#[inline]
fn lerp_color32(a: Color32, b: Color32, t: f32) -> Color32 {
    let k = t.clamp(0.0_f32, 1.0_f32);
    let r = (a.r() as f32 + (b.r() as f32 - a.r() as f32) * k).round() as u8;
    let g = (a.g() as f32 + (b.g() as f32 - a.g() as f32) * k).round() as u8;
    let bl = (a.b() as f32 + (b.b() as f32 - a.b() as f32) * k).round() as u8;
    Color32::from_rgb(r, g, bl)
}

#[inline]
fn paint_gradient_rect(
    painter: &egui::Painter,
    rect: Rect,
    top: Color32,
    mid: Color32,
    bot: Color32,
) {
    let mid_y = (rect.top() + rect.bottom()) * 0.5_f32;
    let uv = egui::epaint::WHITE_UV;
    let mut mesh = egui::Mesh::default();
    mesh.vertices = vec![
        egui::epaint::Vertex {
            pos: Pos2::new(rect.left(), rect.top()),
            uv,
            color: top,
        },
        egui::epaint::Vertex {
            pos: Pos2::new(rect.right(), rect.top()),
            uv,
            color: top,
        },
        egui::epaint::Vertex {
            pos: Pos2::new(rect.left(), mid_y),
            uv,
            color: mid,
        },
        egui::epaint::Vertex {
            pos: Pos2::new(rect.right(), mid_y),
            uv,
            color: mid,
        },
        egui::epaint::Vertex {
            pos: Pos2::new(rect.left(), rect.bottom()),
            uv,
            color: bot,
        },
        egui::epaint::Vertex {
            pos: Pos2::new(rect.right(), rect.bottom()),
            uv,
            color: bot,
        },
    ];
    mesh.indices = vec![0, 1, 3, 0, 3, 2, 2, 3, 5, 2, 5, 4];
    painter.add(egui::Shape::mesh(mesh));
}

#[cfg(test)]
mod cleanup_export_tests {
    use super::*;

    #[test]
    fn exports_cleanup_candidates_and_selection() -> Result<(), String> {
        let stamp = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos();
        let root = std::env::temp_dir().join(format!("quota-cleanup-export-{stamp}"));
        std::fs::create_dir_all(&root).map_err(|err| err.to_string())?;
        let result = (|| -> Result<(), String> {
            std::fs::write(root.join("logs, test.log"), b"log").map_err(|err| err.to_string())?;
            std::fs::write(root.join("=SUM.log"), b"abc").map_err(|err| err.to_string())?;
            let report = scan_path(&root, &ScanCounters::new());
            let mut cleanup = find_cleanup_candidates(
                &report, CleanupKind::Logs, 0, 1, &AtomicBool::new(false),
            ).unwrap();
            assert_eq!(cleanup.rows.len(), 2);
            let id = cleanup.rows.iter().find(|row| report.node_name(row.id) == "logs, test.log").unwrap().id;
            cleanup.rows.iter_mut().find(|row| row.id == id).unwrap().reason = "Log, \"review\"".into();
            let selected = HashSet::from([id]);
            let csv = root.join("cleanup.csv");
            let json = root.join("cleanup.json");
            assert_eq!(write_cleanup_export(&csv, &report, &cleanup, CleanupKind::Logs, &selected, false, false)?, 2);
            assert_eq!(write_cleanup_export(&json, &report, &cleanup, CleanupKind::Logs, &selected, true, true)?, 2);
            let csv_text = std::fs::read_to_string(csv).map_err(|err| err.to_string())?;
            let json_text = std::fs::read_to_string(json).map_err(|err| err.to_string())?;
            assert!(csv_text.contains("\"logs, test.log\""));
            assert!(csv_text.contains("'=SUM.log"));
            assert!(csv_text.contains("\"Log, \"\"review\"\"\",true,false"));
            assert!(json_text.contains("\"candidate_count\": 2"));
            assert!(json_text.contains("\"potential_bytes\": 6"));
            assert!(json_text.contains("\"stale\": true"));
            assert!(json_text.contains("\"selected\":true"));
            assert!(json_text.contains("\"path\":\"=SUM.log\""));
            Ok(())
        })();
        std::fs::remove_dir_all(root).map_err(|err| err.to_string())?;
        result
    }
}

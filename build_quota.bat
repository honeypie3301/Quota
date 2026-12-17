@echo off
setlocal EnableExtensions
:: Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

set "SCRIPT_DIR=%~dp0"
if "%SCRIPT_DIR:~-1%"=="\" set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"

if exist "%SCRIPT_DIR%\package.json" (
  set "WORKDIR=%SCRIPT_DIR%\rust"
) else if exist "%SCRIPT_DIR%\Cargo.toml" (
  set "WORKDIR=%SCRIPT_DIR%"
) else (
  set "WORKDIR=%SCRIPT_DIR%\quota-build"
)

if not exist "%WORKDIR%\src" mkdir "%WORKDIR%\src"
if not exist "%WORKDIR%\assets" mkdir "%WORKDIR%\assets"

echo Syncing Quota Rust project files...
set "QUOTA_BAT=%~f0"
set "QUOTA_WORKDIR=%WORKDIR%"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$self=[IO.File]::ReadAllText($env:QUOTA_BAT,[Text.Encoding]::UTF8);$utf8=[Text.UTF8Encoding]::new($false);$p1='

###__QUOTA_FILE_BEGIN:Cargo.toml__###
# Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

[package]
name = "quota"
version = "1.0.0"
edition = "2021"
build = "build.rs"
description = "Blazingly fast Windows desktop and CLI disk space analyzer with a colorful treemap, large-file cleanup, and duplicate file finder."

[dependencies]
clap = { version = "4.5", features = ["derive"] }
eframe = { version = "0.29", default-features = false, features = ["glow"] }
rayon = "1.10"
rfd = "0.15"
sha2 = "0.10"
trash = "5.1"
walkdir = "2.5"

[build-dependencies]
winresource = "0.1"

[profile.release]
opt-level = 3
lto = "thin"
codegen-units = 1
strip = true
panic = "abort"
###__QUOTA_FILE_END__###

###__QUOTA_FILE_BEGIN:build.rs__###
fn main() {
    println!("cargo:rerun-if-changed=assets/icon.ico");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        let mut res = winresource::WindowsResource::new();
        res.set_icon("assets/icon.ico");
        res.compile().expect("Failed to compile Windows icon resource");
    }
}
###__QUOTA_FILE_END__###

###__QUOTA_FILE_BEGIN:src/main.rs__###
// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod duplicates;
mod gui;
mod scanner;
mod treemap;

use clap::Parser;
use duplicates::find_duplicates;
use scanner::{format_bytes, scan_path, ScanCounters};
use std::path::PathBuf;

#[derive(Parser)]
#[command(
    name = "quota",
    version,
    about = "Blazingly fast Windows disk space analyzer, treemap visualizer, and duplicate finder"
)]
struct Cli {
    #[arg(help = "Drive or folder path to analyze (launches GUI if omitted)")]
    target: Option<PathBuf>,
    #[arg(long, default_value_t = 25, help = "Number of largest files to list")]
    top: usize,
    #[arg(long, help = "Scan for duplicate files using 3-stage parallel SHA-256")]
    duplicates: bool,
    #[arg(long, default_value_t = 1, help = "Minimum file size in MB for duplicate search")]
    min_mb: u64,
}

#[cfg(windows)]
fn attach_parent_console() {
    extern "system" {
        fn AttachConsole(dw_process_id: u32) -> i32;
    }
    unsafe {
        let _ = AttachConsole(u32::MAX);
    }
}

fn main() {
    let cli = Cli::parse();
    if let Some(target) = cli.target {
        #[cfg(windows)]
        attach_parent_console();

        if !target.is_dir() {
            eprintln!("Directory not found: {}", target.display());
            std::process::exit(1);
        }

        let counters = ScanCounters::new();
        let report = scan_path(&target, &counters);
        println!(
            "Scanned {} files across {} dirs ({}) in {} ms (skipped {})",
            report.total_files,
            report.total_dirs,
            format_bytes(report.total_bytes),
            report.duration_ms,
            report.skipped_entries
        );

        println!("\nTop {} largest files:", cli.top);
        for &fid in report.largest_files.iter().take(cli.top) {
            let node = &report.nodes[fid as usize];
            println!("  {:>10}  {}", format_bytes(node.size), report.node_rel_path(fid));
        }

        if cli.duplicates {
            let dup = find_duplicates(&report, cli.min_mb.saturating_mul(1024 * 1024));
            println!(
                "\nDuplicates: {} groups, {} reclaimable (hashed {} candidates in {} ms)",
                dup.groups.len(),
                format_bytes(dup.total_wasted_bytes),
                dup.hashed_candidates,
                dup.duration_ms
            );
            for g in dup.groups.iter().take(20) {
                println!(
                    "  [{} x {} = {} wasted] sha256:{}",
                    g.node_ids.len(),
                    format_bytes(g.size),
                    format_bytes(g.wasted_bytes),
                    g.hash_hex
                );
                for &id in &g.node_ids {
                    println!("      {}", report.node_rel_path(id));
                }
            }
        }
        return;
    }

    let icon = std::sync::Arc::new(eframe::egui::IconData {
        rgba: include_bytes!("../assets/icon_64.rgba").to_vec(),
        width: 64,
        height: 64,
    });

    let options = eframe::NativeOptions {
        renderer: eframe::Renderer::Glow,
        depth_buffer: 0,
        stencil_buffer: 0,
        multisampling: 0,
        viewport: eframe::egui::ViewportBuilder::default()
            .with_title("Quota")
            .with_icon(icon)
            .with_maximized(true)
            .with_min_inner_size([860.0, 640.0]),
        ..Default::default()
    };

    let _ = eframe::run_native(
        "Quota",
        options,
        Box::new(|cc| Ok(Box::new(gui::QuotaApp::new(cc)))),
    );
}
###__QUOTA_FILE_END__###

###__QUOTA_FILE_BEGIN:src/scanner.rs__###
// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use rayon::prelude::*;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Instant;

pub const NO_PARENT: u32 = u32::MAX;

#[derive(Clone, Debug)]
pub struct DriveInfo {
    pub root: String,
    pub total_bytes: u64,
    pub free_bytes: u64,
}

#[derive(Clone, Debug)]
pub struct FsNode {
    pub parent: u32,
    pub is_dir: bool,
    pub name: Box<str>,
    pub size: u64,
    pub file_count: u32,
    pub dir_count: u32,
    pub children: Box<[u32]>,
}

impl FsNode {
    pub fn ext(&self) -> &str {
        if self.is_dir {
            return "";
        }
        match self.name.rfind('.') {
            Some(idx) if idx > 0 && idx + 1 < self.name.len() => &self.name[idx + 1..],
            _ => "",
        }
    }
}

#[derive(Clone, Debug)]
pub struct ScanReport {
    pub root: PathBuf,
    pub nodes: Vec<FsNode>,
    pub largest_files: Vec<u32>,
    pub total_bytes: u64,
    pub total_files: u64,
    pub total_dirs: u64,
    pub skipped_entries: u64,
    pub duration_ms: u64,
}

impl ScanReport {
    pub fn node_path(&self, mut id: u32) -> PathBuf {
        let mut parts: Vec<&str> = Vec::new();
        while let Some(node) = self.nodes.get(id as usize) {
            if node.parent == NO_PARENT {
                break;
            }
            parts.push(&node.name);
            id = node.parent;
        }
        let mut out = self.root.clone();
        for part in parts.into_iter().rev() {
            out.push(part);
        }
        out
    }

    pub fn node_rel_path(&self, mut id: u32) -> String {
        let mut parts: Vec<&str> = Vec::new();
        while let Some(node) = self.nodes.get(id as usize) {
            if node.parent == NO_PARENT {
                break;
            }
            parts.push(&node.name);
            id = node.parent;
        }
        parts.reverse();
        if parts.is_empty() {
            self.root.display().to_string()
        } else {
            parts.join(std::path::MAIN_SEPARATOR_STR)
        }
    }
}

pub struct ScanCounters {
    pub files: AtomicU64,
    pub dirs: AtomicU64,
    pub bytes: AtomicU64,
}

impl ScanCounters {
    pub fn new() -> Self {
        Self {
            files: AtomicU64::new(0),
            dirs: AtomicU64::new(0),
            bytes: AtomicU64::new(0),
        }
    }
}

struct RawFile {
    name: Box<str>,
    size: u64,
}

struct RawDirTree {
    name: Box<str>,
    files: Vec<RawFile>,
    subdirs: Vec<RawDirTree>,
    skipped: u64,
}

#[cfg(windows)]
mod win_fast {
    use super::RawFile;
    use std::os::windows::ffi::OsStrExt;
    use std::path::Path;

    const INVALID_HANDLE_VALUE: isize = -1;
    const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x400;
    const FIND_EX_INFO_BASIC: i32 = 1;
    const FIND_EX_SEARCH_NAME_MATCH: i32 = 0;
    const FIND_FIRST_EX_LARGE_FETCH: u32 = 2;
    const DRIVE_FIXED: u32 = 3;
    const DRIVE_REMOVABLE: u32 = 2;
    const DRIVE_REMOTE: u32 = 4;

    #[repr(C)]
    struct FileTime {
        low: u32,
        high: u32,
    }

    #[repr(C)]
    struct Win32FindDataW {
        file_attributes: u32,
        creation_time: FileTime,
        last_access_time: FileTime,
        last_write_time: FileTime,
        file_size_high: u32,
        file_size_low: u32,
        reserved0: u32,
        reserved1: u32,
        file_name: [u16; 260],
        alternate_file_name: [u16; 14],
    }

    extern "system" {
        fn FindFirstFileExW(
            lp_file_name: *const u16,
            f_info_level_id: i32,
            lp_find_file_data: *mut Win32FindDataW,
            f_search_op: i32,
            lp_search_filter: *const u16,
            dw_additional_flags: u32,
        ) -> isize;
        fn FindNextFileW(h_find_file: isize, lp_find_file_data: *mut Win32FindDataW) -> i32;
        fn FindClose(h_find_file: isize) -> i32;
        fn GetLogicalDrives() -> u32;
        fn GetDriveTypeW(lp_root_path_name: *const u16) -> u32;
        fn GetDiskFreeSpaceExW(
            lp_directory_name: *const u16,
            lp_free_bytes_available_to_caller: *mut u64,
            lp_total_number_of_bytes: *mut u64,
            lp_total_number_of_free_bytes: *mut u64,
        ) -> i32;
    }

    fn to_wide(s: &str) -> Vec<u16> {
        std::ffi::OsStr::new(s)
            .encode_wide()
            .chain(std::iter::once(0))
            .collect()
    }

    pub fn list_drives() -> Vec<super::DriveInfo> {
        let mask = unsafe { GetLogicalDrives() };
        let mut drives = Vec::new();
        for idx in 0..26u8 {
            if (mask & (1 << idx)) == 0 {
                continue;
            }
            let letter = (b'A' + idx) as char;
            let root = format!("{letter}:\\");
            let wide = to_wide(&root);
            let dtype = unsafe { GetDriveTypeW(wide.as_ptr()) };
            if dtype != DRIVE_FIXED && dtype != DRIVE_REMOVABLE && dtype != DRIVE_REMOTE {
                continue;
            }
            let mut avail = 0u64;
            let mut total = 0u64;
            let mut free = 0u64;
            let ok = unsafe {
                GetDiskFreeSpaceExW(wide.as_ptr(), &mut avail, &mut total, &mut free)
            };
            if ok == 0 || total == 0 {
                continue;
            }
            drives.push(super::DriveInfo {
                root,
                total_bytes: total,
                free_bytes: free,
            });
        }
        drives
    }

    #[inline]
    fn is_dot_or_dotdot(slice: &[u16]) -> bool {
        (slice.len() == 1 && slice[0] == 46)
            || (slice.len() == 2 && slice[0] == 46 && slice[1] == 46)
    }

    pub fn read_dir_fast(path: &Path) -> Result<(Vec<RawFile>, Vec<Box<str>>, u64), ()> {
        let raw_os = path.as_os_str();
        let mut wide: Vec<u16> = Vec::with_capacity(raw_os.len() + 8);
        wide.extend(raw_os.encode_wide());
        if let Some(&last) = wide.last() {
            if last != (b'\\' as u16) && last != (b'/' as u16) {
                wide.push(b'\\' as u16);
            }
        }
        wide.push(b'*' as u16);
        wide.push(0);

        let mut data = std::mem::MaybeUninit::<Win32FindDataW>::uninit();
        let handle = unsafe {
            FindFirstFileExW(
                wide.as_ptr(),
                FIND_EX_INFO_BASIC,
                data.as_mut_ptr(),
                FIND_EX_SEARCH_NAME_MATCH,
                std::ptr::null(),
                FIND_FIRST_EX_LARGE_FETCH,
            )
        };
        if handle == INVALID_HANDLE_VALUE {
            return Err(());
        }

        let mut files = Vec::new();
        let mut dirs = Vec::new();
        let mut skipped = 0u64;
        loop {
            let fd = unsafe { data.assume_init_ref() };
            let mut len = 0usize;
            while len < fd.file_name.len() && fd.file_name[len] != 0 {
                len += 1;
            }
            let name_u16 = &fd.file_name[..len];

            if !is_dot_or_dotdot(name_u16) {
                if (fd.file_attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 {
                    skipped += 1;
                } else {
                    let name = String::from_utf16_lossy(name_u16).into_boxed_str();
                    if (fd.file_attributes & FILE_ATTRIBUTE_DIRECTORY) != 0 {
                        dirs.push(name);
                    } else {
                        let size = ((fd.file_size_high as u64) << 32) | (fd.file_size_low as u64);
                        files.push(RawFile { name, size });
                    }
                }
            }

            if unsafe { FindNextFileW(handle, data.as_mut_ptr()) } == 0 {
                break;
            }
        }
        unsafe {
            FindClose(handle);
        }
        Ok((files, dirs, skipped))
    }
}

#[cfg(not(windows))]
mod win_fast {
    use super::RawFile;
    use std::fs;
    use std::path::Path;

    pub fn list_drives() -> Vec<super::DriveInfo> {
        vec![super::DriveInfo {
            root: "/".to_string(),
            total_bytes: 0,
            free_bytes: 0,
        }]
    }

    pub fn read_dir_fast(path: &Path) -> Result<(Vec<RawFile>, Vec<Box<str>>, u64), ()> {
        let Ok(rd) = fs::read_dir(path) else {
            return Err(());
        };
        let mut files = Vec::new();
        let mut dirs = Vec::new();
        let mut skipped = 0u64;
        for item in rd {
            let Ok(entry) = item else {
                skipped += 1;
                continue;
            };
            let Ok(meta) = fs::symlink_metadata(entry.path()) else {
                skipped += 1;
                continue;
            };
            if meta.file_type().is_symlink() {
                skipped += 1;
                continue;
            }
            let name = entry.file_name().to_string_lossy().into_owned().into_boxed_str();
            if meta.is_dir() {
                dirs.push(name);
            } else {
                files.push(RawFile { name, size: meta.len() });
            }
        }
        Ok((files, dirs, skipped))
    }
}

pub fn list_drives() -> Vec<DriveInfo> {
    win_fast::list_drives()
}

fn scan_dir_recursive(path: &Path, name: Box<str>, counters: &ScanCounters) -> RawDirTree {
    let Ok((files, dir_names, skipped)) = win_fast::read_dir_fast(path) else {
        return RawDirTree {
            name,
            files: Vec::new(),
            subdirs: Vec::new(),
            skipped: 1,
        };
    };

    let dir_bytes: u64 = files.iter().map(|f| f.size).sum();
    counters.dirs.fetch_add(1, Ordering::Relaxed);
    if !files.is_empty() {
        counters.files.fetch_add(files.len() as u64, Ordering::Relaxed);
        counters.bytes.fetch_add(dir_bytes, Ordering::Relaxed);
    }

    let subdirs: Vec<RawDirTree> = if dir_names.len() > 1 {
        dir_names
            .into_par_iter()
            .map(|sub_name| {
                let sub_path = path.join(sub_name.as_ref());
                scan_dir_recursive(&sub_path, sub_name, counters)
            })
            .collect()
    } else {
        dir_names
            .into_iter()
            .map(|sub_name| {
                let sub_path = path.join(sub_name.as_ref());
                scan_dir_recursive(&sub_path, sub_name, counters)
            })
            .collect()
    };

    RawDirTree {
        name,
        files,
        subdirs,
        skipped,
    }
}

fn flatten_tree(
    raw: RawDirTree,
    parent: u32,
    nodes: &mut Vec<FsNode>,
    file_ids: &mut Vec<u32>,
    skipped_total: &mut u64,
) -> u32 {
    *skipped_total += raw.skipped;
    let id = nodes.len() as u32;
    nodes.push(FsNode {
        parent,
        is_dir: true,
        name: raw.name,
        size: 0,
        file_count: 0,
        dir_count: 0,
        children: Box::default(),
    });

    let mut total_size = 0u64;
    let mut total_files = 0u32;
    let mut total_dirs = 0u32;
    let mut child_ids: Vec<u32> = Vec::with_capacity(raw.files.len() + raw.subdirs.len());

    for sub in raw.subdirs {
        let child_id = flatten_tree(sub, id, nodes, file_ids, skipped_total);
        let child = &nodes[child_id as usize];
        total_size += child.size;
        total_files = total_files.saturating_add(child.file_count);
        total_dirs = total_dirs.saturating_add(1 + child.dir_count);
        child_ids.push(child_id);
    }

    for f in raw.files {
        let fid = nodes.len() as u32;
        total_size += f.size;
        total_files = total_files.saturating_add(1);
        nodes.push(FsNode {
            parent: id,
            is_dir: false,
            name: f.name,
            size: f.size,
            file_count: 1,
            dir_count: 0,
            children: Box::default(),
        });
        file_ids.push(fid);
        child_ids.push(fid);
    }

    child_ids.sort_unstable_by(|&a, &b| nodes[b as usize].size.cmp(&nodes[a as usize].size));
    let node = &mut nodes[id as usize];
    node.size = total_size;
    node.file_count = total_files;
    node.dir_count = total_dirs;
    node.children = child_ids.into_boxed_slice();
    id
}

pub fn scan_path(root: &Path, counters: &ScanCounters) -> ScanReport {
    let started = Instant::now();
    let root_name: Box<str> = root
        .file_name()
        .and_then(|n| n.to_str())
        .filter(|s| !s.is_empty())
        .map(|s| s.to_owned().into_boxed_str())
        .unwrap_or_else(|| root.display().to_string().into_boxed_str());

    // Higher thread count saturates NVMe / NTFS metadata queue depth
    let threads = std::thread::available_parallelism()
        .map(|n| (n.get() * 2).clamp(8, 32))
        .unwrap_or(12);

    let raw = match rayon::ThreadPoolBuilder::new().num_threads(threads).build() {
        Ok(pool) => pool.install(|| scan_dir_recursive(root, root_name, counters)),
        Err(_) => scan_dir_recursive(root, root_name, counters),
    };

    let estimated_nodes = (counters.files.load(Ordering::Relaxed)
        + counters.dirs.load(Ordering::Relaxed)
        + 16) as usize;
    let mut nodes = Vec::with_capacity(estimated_nodes.min(2_000_000));
    let mut file_ids = Vec::with_capacity(
        (counters.files.load(Ordering::Relaxed) as usize).min(2_000_000),
    );
    let mut skipped_entries = 0u64;

    flatten_tree(raw, NO_PARENT, &mut nodes, &mut file_ids, &mut skipped_entries);

    file_ids.par_sort_unstable_by(|&a, &b| nodes[b as usize].size.cmp(&nodes[a as usize].size));
    nodes.shrink_to_fit();
    file_ids.shrink_to_fit();

    let total_bytes = nodes.first().map(|n| n.size).unwrap_or(0);
    let total_files = nodes.first().map(|n| n.file_count as u64).unwrap_or(0);
    let total_dirs = nodes.first().map(|n| n.dir_count as u64).unwrap_or(0);

    ScanReport {
        root: root.to_path_buf(),
        nodes,
        largest_files: file_ids,
        total_bytes,
        total_files,
        total_dirs,
        skipped_entries,
        duration_ms: started.elapsed().as_millis() as u64,
    }
}

pub struct DeleteResult {
    pub deleted_count: usize,
    pub freed_bytes: u64,
    pub errors: Vec<String>,
}

pub fn delete_targets(items: &[(PathBuf, u64, bool)], permanent: bool) -> DeleteResult {
    let mut deleted_count = 0usize;
    let mut freed_bytes = 0u64;
    let mut errors = Vec::new();

    if !permanent {
        for (path, size, _) in items {
            match trash::delete(path) {
                Ok(()) => {
                    deleted_count += 1;
                    freed_bytes += *size;
                }
                Err(e) => errors.push(format!("{}: {e}", path.display())),
            }
        }
    } else {
        for (path, size, is_dir) in items {
            let res = if *is_dir {
                std::fs::remove_dir_all(path)
            } else {
                std::fs::remove_file(path)
            };
            match res {
                Ok(()) => {
                    deleted_count += 1;
                    freed_bytes += *size;
                }
                Err(e) => errors.push(format!("{}: {e}", path.display())),
            }
        }
    }

    DeleteResult {
        deleted_count,
        freed_bytes,
        errors,
    }
}

pub fn format_bytes(bytes: u64) -> String {
    const KB: f64 = 1024.0;
    const MB: f64 = KB * 1024.0;
    const GB: f64 = MB * 1024.0;
    const TB: f64 = GB * 1024.0;
    let b = bytes as f64;
    if bytes < 1024 {
        format!("{bytes} B")
    } else if b < MB {
        format!("{:.1} KB", b / KB)
    } else if b < GB {
        format!("{:.1} MB", b / MB)
    } else if b < TB {
        format!("{:.2} GB", b / GB)
    } else {
        format!("{:.2} TB", b / TB)
    }
}
###__QUOTA_FILE_END__###

###__QUOTA_FILE_BEGIN:src/treemap.rs__###
// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::scanner::{FsNode, ScanReport};
use eframe::egui::{Color32, Pos2, Rect};

#[derive(Clone, Debug)]
pub struct TreemapTile {
    pub node_id: u32,
    pub rect: Rect,
    pub color: Color32,
}

pub fn category_color(ext: &str) -> Color32 {
    if ext.eq_ignore_ascii_case("mp4")
        || ext.eq_ignore_ascii_case("mkv")
        || ext.eq_ignore_ascii_case("avi")
        || ext.eq_ignore_ascii_case("mov")
        || ext.eq_ignore_ascii_case("webm")
        || ext.eq_ignore_ascii_case("wmv")
        || ext.eq_ignore_ascii_case("flv")
        || ext.eq_ignore_ascii_case("m4v")
    {
        return Color32::from_rgb(184, 61, 61);
    }
    if ext.eq_ignore_ascii_case("zip")
        || ext.eq_ignore_ascii_case("7z")
        || ext.eq_ignore_ascii_case("rar")
        || ext.eq_ignore_ascii_case("tar")
        || ext.eq_ignore_ascii_case("gz")
        || ext.eq_ignore_ascii_case("xz")
        || ext.eq_ignore_ascii_case("zst")
        || ext.eq_ignore_ascii_case("iso")
        || ext.eq_ignore_ascii_case("img")
        || ext.eq_ignore_ascii_case("vhd")
        || ext.eq_ignore_ascii_case("vhdx")
        || ext.eq_ignore_ascii_case("vmdk")
    {
        return Color32::from_rgb(184, 123, 36);
    }
    if ext.eq_ignore_ascii_case("exe")
        || ext.eq_ignore_ascii_case("dll")
        || ext.eq_ignore_ascii_case("msi")
        || ext.eq_ignore_ascii_case("sys")
        || ext.eq_ignore_ascii_case("bin")
        || ext.eq_ignore_ascii_case("so")
        || ext.eq_ignore_ascii_case("dylib")
        || ext.eq_ignore_ascii_case("appx")
        || ext.eq_ignore_ascii_case("msix")
    {
        return Color32::from_rgb(47, 104, 189);
    }
    if ext.eq_ignore_ascii_case("rs")
        || ext.eq_ignore_ascii_case("ts")
        || ext.eq_ignore_ascii_case("tsx")
        || ext.eq_ignore_ascii_case("js")
        || ext.eq_ignore_ascii_case("jsx")
        || ext.eq_ignore_ascii_case("py")
        || ext.eq_ignore_ascii_case("c")
        || ext.eq_ignore_ascii_case("cpp")
        || ext.eq_ignore_ascii_case("h")
        || ext.eq_ignore_ascii_case("hpp")
        || ext.eq_ignore_ascii_case("go")
        || ext.eq_ignore_ascii_case("java")
        || ext.eq_ignore_ascii_case("cs")
        || ext.eq_ignore_ascii_case("rlib")
        || ext.eq_ignore_ascii_case("pdb")
        || ext.eq_ignore_ascii_case("obj")
        || ext.eq_ignore_ascii_case("lib")
        || ext.eq_ignore_ascii_case("wasm")
    {
        return Color32::from_rgb(27, 140, 98);
    }
    if ext.eq_ignore_ascii_case("png")
        || ext.eq_ignore_ascii_case("jpg")
        || ext.eq_ignore_ascii_case("jpeg")
        || ext.eq_ignore_ascii_case("webp")
        || ext.eq_ignore_ascii_case("gif")
        || ext.eq_ignore_ascii_case("bmp")
        || ext.eq_ignore_ascii_case("psd")
        || ext.eq_ignore_ascii_case("svg")
        || ext.eq_ignore_ascii_case("raw")
        || ext.eq_ignore_ascii_case("tiff")
        || ext.eq_ignore_ascii_case("heic")
    {
        return Color32::from_rgb(110, 73, 184);
    }
    if ext.eq_ignore_ascii_case("mp3")
        || ext.eq_ignore_ascii_case("wav")
        || ext.eq_ignore_ascii_case("flac")
        || ext.eq_ignore_ascii_case("ogg")
        || ext.eq_ignore_ascii_case("aac")
        || ext.eq_ignore_ascii_case("m4a")
        || ext.eq_ignore_ascii_case("opus")
    {
        return Color32::from_rgb(22, 135, 156);
    }
    if ext.eq_ignore_ascii_case("pdf")
        || ext.eq_ignore_ascii_case("doc")
        || ext.eq_ignore_ascii_case("docx")
        || ext.eq_ignore_ascii_case("xls")
        || ext.eq_ignore_ascii_case("xlsx")
        || ext.eq_ignore_ascii_case("ppt")
        || ext.eq_ignore_ascii_case("pptx")
        || ext.eq_ignore_ascii_case("csv")
        || ext.eq_ignore_ascii_case("json")
        || ext.eq_ignore_ascii_case("xml")
        || ext.eq_ignore_ascii_case("db")
        || ext.eq_ignore_ascii_case("sqlite")
        || ext.eq_ignore_ascii_case("sqlite3")
        || ext.eq_ignore_ascii_case("log")
        || ext.eq_ignore_ascii_case("txt")
        || ext.eq_ignore_ascii_case("md")
        || ext.eq_ignore_ascii_case("pak")
    {
        return Color32::from_rgb(75, 91, 112);
    }
    Color32::from_rgb(88, 90, 99)
}

pub fn category_name(ext: &str) -> &'static str {
    if ext.eq_ignore_ascii_case("mp4")
        || ext.eq_ignore_ascii_case("mkv")
        || ext.eq_ignore_ascii_case("avi")
        || ext.eq_ignore_ascii_case("mov")
        || ext.eq_ignore_ascii_case("webm")
        || ext.eq_ignore_ascii_case("wmv")
        || ext.eq_ignore_ascii_case("flv")
        || ext.eq_ignore_ascii_case("m4v")
    {
        return "Video";
    }
    if ext.eq_ignore_ascii_case("zip")
        || ext.eq_ignore_ascii_case("7z")
        || ext.eq_ignore_ascii_case("rar")
        || ext.eq_ignore_ascii_case("tar")
        || ext.eq_ignore_ascii_case("gz")
        || ext.eq_ignore_ascii_case("xz")
        || ext.eq_ignore_ascii_case("zst")
        || ext.eq_ignore_ascii_case("iso")
        || ext.eq_ignore_ascii_case("img")
        || ext.eq_ignore_ascii_case("vhd")
        || ext.eq_ignore_ascii_case("vhdx")
        || ext.eq_ignore_ascii_case("vmdk")
    {
        return "Archive / Image";
    }
    if ext.eq_ignore_ascii_case("exe")
        || ext.eq_ignore_ascii_case("dll")
        || ext.eq_ignore_ascii_case("msi")
        || ext.eq_ignore_ascii_case("sys")
        || ext.eq_ignore_ascii_case("bin")
        || ext.eq_ignore_ascii_case("so")
        || ext.eq_ignore_ascii_case("dylib")
        || ext.eq_ignore_ascii_case("appx")
        || ext.eq_ignore_ascii_case("msix")
    {
        return "Binary / Library";
    }
    if ext.eq_ignore_ascii_case("rs")
        || ext.eq_ignore_ascii_case("ts")
        || ext.eq_ignore_ascii_case("tsx")
        || ext.eq_ignore_ascii_case("js")
        || ext.eq_ignore_ascii_case("jsx")
        || ext.eq_ignore_ascii_case("py")
        || ext.eq_ignore_ascii_case("c")
        || ext.eq_ignore_ascii_case("cpp")
        || ext.eq_ignore_ascii_case("h")
        || ext.eq_ignore_ascii_case("hpp")
        || ext.eq_ignore_ascii_case("go")
        || ext.eq_ignore_ascii_case("java")
        || ext.eq_ignore_ascii_case("cs")
        || ext.eq_ignore_ascii_case("rlib")
        || ext.eq_ignore_ascii_case("pdb")
        || ext.eq_ignore_ascii_case("obj")
        || ext.eq_ignore_ascii_case("lib")
        || ext.eq_ignore_ascii_case("wasm")
    {
        return "Code / Build";
    }
    if ext.eq_ignore_ascii_case("png")
        || ext.eq_ignore_ascii_case("jpg")
        || ext.eq_ignore_ascii_case("jpeg")
        || ext.eq_ignore_ascii_case("webp")
        || ext.eq_ignore_ascii_case("gif")
        || ext.eq_ignore_ascii_case("bmp")
        || ext.eq_ignore_ascii_case("psd")
        || ext.eq_ignore_ascii_case("svg")
        || ext.eq_ignore_ascii_case("raw")
        || ext.eq_ignore_ascii_case("tiff")
        || ext.eq_ignore_ascii_case("heic")
    {
        return "Image";
    }
    if ext.eq_ignore_ascii_case("mp3")
        || ext.eq_ignore_ascii_case("wav")
        || ext.eq_ignore_ascii_case("flac")
        || ext.eq_ignore_ascii_case("ogg")
        || ext.eq_ignore_ascii_case("aac")
        || ext.eq_ignore_ascii_case("m4a")
        || ext.eq_ignore_ascii_case("opus")
    {
        return "Audio";
    }
    if ext.eq_ignore_ascii_case("pdf")
        || ext.eq_ignore_ascii_case("doc")
        || ext.eq_ignore_ascii_case("docx")
        || ext.eq_ignore_ascii_case("xls")
        || ext.eq_ignore_ascii_case("xlsx")
        || ext.eq_ignore_ascii_case("ppt")
        || ext.eq_ignore_ascii_case("pptx")
        || ext.eq_ignore_ascii_case("csv")
        || ext.eq_ignore_ascii_case("json")
        || ext.eq_ignore_ascii_case("xml")
        || ext.eq_ignore_ascii_case("db")
        || ext.eq_ignore_ascii_case("sqlite")
        || ext.eq_ignore_ascii_case("sqlite3")
        || ext.eq_ignore_ascii_case("log")
        || ext.eq_ignore_ascii_case("txt")
        || ext.eq_ignore_ascii_case("md")
        || ext.eq_ignore_ascii_case("pak")
    {
        return "Document / Data";
    }
    "Other"
}

pub fn compute_treemap(report: &ScanReport, root_id: u32, bounds: Rect) -> Vec<TreemapTile> {
    let mut out = Vec::with_capacity(512);
    if bounds.width() < 4.0 || bounds.height() < 4.0 {
        return out;
    }
    let Some(root_node) = report.nodes.get(root_id as usize) else {
        return out;
    };
    if root_node.size == 0 {
        return out;
    }
    layout_node(&report.nodes, root_id, bounds, 0, &mut out);
    out.shrink_to_fit();
    out
}

fn layout_node(
    nodes: &[FsNode],
    node_id: u32,
    rect: Rect,
    depth: usize,
    out: &mut Vec<TreemapTile>,
) {
    let node = &nodes[node_id as usize];
    if rect.width() < 3.0 || rect.height() < 3.0 || node.size == 0 {
        return;
    }

    if !node.is_dir
        || node.children.is_empty()
        || depth >= 5
        || rect.width() < 12.0
        || rect.height() < 12.0
    {
        let color = if node.is_dir {
            dominant_dir_color(nodes, node_id)
        } else {
            category_color(node.ext())
        };
        out.push(TreemapTile {
            node_id,
            rect,
            color,
        });
        return;
    }

    let items: Vec<(u32, f64)> = node
        .children
        .iter()
        .copied()
        .filter(|&cid| nodes[cid as usize].size > 0)
        .map(|cid| (cid, nodes[cid as usize].size as f64))
        .collect();

    if items.is_empty() {
        return;
    }

    let mut placed: Vec<(u32, Rect)> = Vec::with_capacity(items.len());
    squarify(&items, rect, &mut placed);

    for (cid, child_rect) in placed {
        let inset = if nodes[cid as usize].is_dir
            && child_rect.width() > 14.0
            && child_rect.height() > 14.0
        {
            child_rect.shrink(1.0)
        } else {
            child_rect
        };
        layout_node(nodes, cid, inset, depth + 1, out);
    }
}

fn dominant_dir_color(nodes: &[FsNode], dir_id: u32) -> Color32 {
    let mut cur = dir_id;
    for _ in 0..4 {
        let Some(&first) = nodes[cur as usize].children.first() else {
            break;
        };
        if !nodes[first as usize].is_dir {
            return category_color(nodes[first as usize].ext());
        }
        cur = first;
    }
    Color32::from_rgb(94, 102, 118)
}

fn squarify(items: &[(u32, f64)], bounds: Rect, out: &mut Vec<(u32, Rect)>) {
    let total: f64 = items.iter().map(|(_, v)| *v).sum();
    if total <= 0.0 {
        return;
    }

    let area_rem = (bounds.width() as f64) * (bounds.height() as f64);
    let scale = area_rem / total;

    let mut cur_rect = bounds;
    let mut idx = 0usize;

    while idx < items.len() {
        let w = cur_rect.width().min(cur_rect.height()) as f64;
        if w <= 0.5 || cur_rect.width() < 2.0 || cur_rect.height() < 2.0 {
            break;
        }

        let mut row: Vec<(u32, f64)> = Vec::new();
        let mut row_area = 0.0;
        let mut best_ratio = f64::INFINITY;

        while idx < items.len() {
            let (cid, val) = items[idx];
            let a = val * scale;
            row.push((cid, a));
            row_area += a;
            let ratio = worst_aspect(&row, row_area, w);
            if row.len() == 1 || ratio <= best_ratio {
                best_ratio = ratio;
                idx += 1;
            } else {
                row.pop();
                row_area -= a;
                break;
            }
        }

        let horizontal_split = cur_rect.width() >= cur_rect.height();
        let span = if horizontal_split {
            cur_rect.height() as f64
        } else {
            cur_rect.width() as f64
        };
        let thickness = if span > 0.0 { (row_area / span) as f32 } else { 0.0 };

        let mut cursor = if horizontal_split {
            cur_rect.top()
        } else {
            cur_rect.left()
        };

        for (cid, a) in &row {
            let len = if thickness > 0.0 {
                (*a as f32) / thickness
            } else {
                0.0
            };
            let tile_rect = if horizontal_split {
                Rect::from_min_max(
                    Pos2::new(cur_rect.left(), cursor),
                    Pos2::new(
                        (cur_rect.left() + thickness).min(cur_rect.right()),
                        (cursor + len).min(cur_rect.bottom()),
                    ),
                )
            } else {
                Rect::from_min_max(
                    Pos2::new(cursor, cur_rect.top()),
                    Pos2::new(
                        (cursor + len).min(cur_rect.right()),
                        (cur_rect.top() + thickness).min(cur_rect.bottom()),
                    ),
                )
            };
            cursor += len;
            if tile_rect.width() >= 2.0 && tile_rect.height() >= 2.0 {
                out.push((*cid, tile_rect));
            }
        }

        cur_rect = if horizontal_split {
            Rect::from_min_max(
                Pos2::new((cur_rect.left() + thickness).min(cur_rect.right()), cur_rect.top()),
                cur_rect.max,
            )
        } else {
            Rect::from_min_max(
                Pos2::new(cur_rect.left(), (cur_rect.top() + thickness).min(cur_rect.bottom())),
                cur_rect.max,
            )
        };
    }
}

fn worst_aspect(row: &[(u32, f64)], sum: f64, width: f64) -> f64 {
    if row.is_empty() || sum <= 0.0 || width <= 0.0 {
        return f64::INFINITY;
    }
    let w2 = width * width;
    let s2 = sum * sum;
    let mut worst = 0.0_f64;
    for &(_, a) in row {
        if a <= 0.0 {
            continue;
        }
        let r1 = (w2 * a) / s2;
        let r2 = s2 / (w2 * a);
        worst = worst.max(r1.max(r2));
    }
    worst
}
###__QUOTA_FILE_END__###

###__QUOTA_FILE_BEGIN:src/duplicates.rs__###
// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::scanner::ScanReport;
use rayon::prelude::*;
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::Path;
use std::time::Instant;

#[derive(Clone, Debug)]
pub struct DuplicateGroup {
    pub size: u64,
    pub hash_hex: String,
    pub wasted_bytes: u64,
    pub node_ids: Vec<u32>,
}

#[derive(Clone, Debug)]
pub struct DuplicateReport {
    pub groups: Vec<DuplicateGroup>,
    pub total_wasted_bytes: u64,
    pub hashed_candidates: usize,
    pub duration_ms: u64,
}

fn partial_hash(path: &Path, size: u64) -> Option<[u8; 32]> {
    let mut file = File::open(path).ok()?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 4096];

    let n1 = file.read(&mut buf).ok()?;
    hasher.update(&buf[..n1]);

    if size > 4096 {
        let tail_start = size.saturating_sub(4096);
        if file.seek(SeekFrom::Start(tail_start)).is_ok() {
            if let Ok(n2) = file.read(&mut buf) {
                hasher.update(&buf[..n2]);
            }
        }
    }

    hasher.update(size.to_le_bytes());
    Some(hasher.finalize().into())
}

fn full_hash(path: &Path) -> Option<[u8; 32]> {
    let mut file = File::open(path).ok()?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 65536];
    loop {
        let n = file.read(&mut buf).ok()?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Some(hasher.finalize().into())
}

fn to_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut s = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        s.push(HEX[(b >> 4) as usize] as char);
        s.push(HEX[(b & 0xf) as usize] as char);
    }
    s
}

pub fn find_duplicates(report: &ScanReport, min_bytes: u64) -> DuplicateReport {
    let started = Instant::now();

    let mut by_size: HashMap<u64, Vec<u32>> = HashMap::new();
    for &fid in &report.largest_files {
        let node = &report.nodes[fid as usize];
        if node.size < min_bytes || node.size == 0 {
            continue;
        }
        by_size.entry(node.size).or_default().push(fid);
    }

    let size_candidates: Vec<(u32, u64)> = by_size
        .into_iter()
        .filter(|(_, ids)| ids.len() >= 2)
        .flat_map(|(sz, ids)| ids.into_iter().map(move |id| (id, sz)))
        .collect();

    let partial_hashed: Vec<(u32, u64, [u8; 32])> = size_candidates
        .par_iter()
        .filter_map(|&(fid, sz)| {
            let p = report.node_path(fid);
            partial_hash(&p, sz).map(|h| (fid, sz, h))
        })
        .collect();

    let mut by_partial: HashMap<(u64, [u8; 32]), Vec<u32>> = HashMap::new();
    for (fid, sz, ph) in partial_hashed {
        by_partial.entry((sz, ph)).or_default().push(fid);
    }

    let full_candidates: Vec<(u32, u64)> = by_partial
        .into_iter()
        .filter(|(_, ids)| ids.len() >= 2)
        .flat_map(|((sz, _), ids)| ids.into_iter().map(move |id| (id, sz)))
        .collect();

    let hashed_candidates = full_candidates.len();
    let full_hashed: Vec<(u32, u64, [u8; 32])> = full_candidates
        .par_iter()
        .filter_map(|&(fid, sz)| {
            let p = report.node_path(fid);
            full_hash(&p).map(|h| (fid, sz, h))
        })
        .collect();

    let mut by_full: HashMap<(u64, [u8; 32]), Vec<u32>> = HashMap::new();
    for (fid, sz, fh) in full_hashed {
        by_full.entry((sz, fh)).or_default().push(fid);
    }

    let mut groups: Vec<DuplicateGroup> = by_full
        .into_iter()
        .filter(|(_, ids)| ids.len() >= 2)
        .map(|((size, fh), mut node_ids)| {
            node_ids.sort_unstable();
            let wasted_bytes = size.saturating_mul((node_ids.len() - 1) as u64);
            DuplicateGroup {
                size,
                hash_hex: to_hex(&fh[..8]),
                wasted_bytes,
                node_ids,
            }
        })
        .collect();

    groups.sort_unstable_by(|a, b| b.wasted_bytes.cmp(&a.wasted_bytes));
    let total_wasted_bytes: u64 = groups.iter().map(|g| g.wasted_bytes).sum();

    DuplicateReport {
        groups,
        total_wasted_bytes,
        hashed_candidates,
        duration_ms: started.elapsed().as_millis() as u64,
    }
}
###__QUOTA_FILE_END__###

###__QUOTA_FILE_BEGIN:src/gui.rs__###
// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::duplicates::{find_duplicates, DuplicateReport};
use crate::scanner::{
    delete_targets, format_bytes, list_drives, scan_path, DeleteResult, DriveInfo, ScanCounters,
    ScanReport, NO_PARENT,
};
use crate::treemap::{category_name, compute_treemap, TreemapTile};
use eframe::egui::{
    self, Align, Color32, CursorIcon, FontData, FontDefinitions, FontFamily, Pos2, Rect, Rounding,
    Sense, Stroke, Vec2,
};
use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::atomic::Ordering;
use std::sync::mpsc::{self, Receiver};
use std::sync::Arc;
use std::thread;

#[derive(Clone, Copy, PartialEq, Eq)]
enum ViewTab {
    Treemap,
    LargeFiles,
    Duplicates,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum BtnStyle {
    Primary,
    Outline,
    ActiveOutline,
    Ghost,
}

enum WorkerMsg {
    Scanned(ScanReport),
    Duplicates(DuplicateReport),
    Deleted(DeleteResult),
}

pub struct QuotaApp {
    drives: Vec<DriveInfo>,
    target_path: String,
    report: Option<ScanReport>,
    dup_report: Option<DuplicateReport>,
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
    busy: bool,
    busy_label: String,
    counters: Option<Arc<ScanCounters>>,
    rx: Option<Receiver<WorkerMsg>>,
    logs: Vec<String>,
    cached_tiles: Vec<TreemapTile>,
    cached_zoom_id: u32,
    cached_bounds: Rect,
    show_log: bool,
    has_serif: bool,
    startup_trimmed: bool,
    was_focused: bool,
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

impl QuotaApp {
    pub fn new(cc: &eframe::CreationContext<'_>) -> Self {
        let has_serif = Self::configure_fonts(&cc.egui_ctx);
        Self::configure_theme(&cc.egui_ctx);
        let drives = list_drives();
        let default_target = drives.first().map(|d| d.root.clone()).unwrap_or_default();

        Self {
            drives,
            target_path: default_target,
            report: None,
            dup_report: None,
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
            busy: false,
            busy_label: String::new(),
            counters: None,
            rx: None,
            logs: vec!["Select a drive above or Browse Folder to scan disk space.".to_string()],
            cached_tiles: Vec::new(),
            cached_zoom_id: u32::MAX,
            cached_bounds: Rect::NOTHING,
            show_log: true,
            has_serif,
            startup_trimmed: false,
            was_focused: true,
        }
    }

    fn push_log(&mut self, msg: String) {
        self.logs.push(msg);
        if self.logs.len() > 120 {
            let excess = self.logs.len() - 120;
            self.logs.drain(0..excess);
        }
    }

    fn configure_fonts(ctx: &egui::Context) -> bool {
        let mut fonts = FontDefinitions::empty();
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
                    .push("editorial_serif".to_owned());
                has_serif = true;
                break;
            }
        }
        for name in ["segoeui.ttf", "arial.ttf"] {
            let path = format!("{windir}\\Fonts\\{name}");
            if let Ok(bytes) = std::fs::read(&path) {
                fonts
                    .font_data
                    .insert("ui_sans".to_owned(), FontData::from_owned(bytes));
                fonts
                    .families
                    .entry(FontFamily::Proportional)
                    .or_default()
                    .push("ui_sans".to_owned());
                break;
            }
        }
        for name in ["consola.ttf", "cour.ttf"] {
            let path = format!("{windir}\\Fonts\\{name}");
            if let Ok(bytes) = std::fs::read(&path) {
                fonts
                    .font_data
                    .insert("ui_mono".to_owned(), FontData::from_owned(bytes));
                fonts
                    .families
                    .entry(FontFamily::Monospace)
                    .or_default()
                    .push("ui_mono".to_owned());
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
        let thumb_hover = Color32::from_rgb(82, 82, 82);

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
        visuals.window_stroke = Stroke::new(1.0_f32, Color32::from_rgb(38, 38, 38));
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
            ..Default::default()
        };
        ctx.set_style(style);
    }

    fn start_scan(&mut self, path: PathBuf) {
        if self.busy {
            return;
        }
        self.target_path = path.display().to_string();
        self.busy = true;
        self.busy_label = format!("Scanning {}...", self.target_path);
        self.dup_report = None;
        self.selected_nodes.clear();
        self.active_node = None;
        self.scroll_to_node = None;
        self.cached_tiles.clear();
        self.cached_zoom_id = u32::MAX;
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

    fn start_duplicates(&mut self) {
        let Some(report) = self.report.clone() else {
            return;
        };
        if self.busy {
            return;
        }
        self.busy = true;
        self.busy_label = "Hashing duplicate candidates...".to_string();
        self.push_log(format!("Searching duplicates (>= {} MB)...", self.min_dup_mb));
        let min_bytes = self.min_dup_mb.saturating_mul(1024 * 1024);
        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);

        thread::spawn(move || {
            let dup = find_duplicates(&report, min_bytes);
            let _ = tx.send(WorkerMsg::Duplicates(dup));
        });
    }

    fn start_delete_selected(&mut self) {
        let Some(report) = &self.report else {
            return;
        };
        if self.busy || self.selected_nodes.is_empty() {
            return;
        }
        let mut items = Vec::new();
        for &id in &self.selected_nodes {
            if let Some(node) = report.nodes.get(id as usize) {
                if node.parent != NO_PARENT {
                    items.push((report.node_path(id), node.size, node.is_dir));
                }
            }
        }
        if items.is_empty() {
            return;
        }
        let permanent = self.permanent_delete;
        self.busy = true;
        self.busy_label = format!("Deleting {} items...", items.len());
        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);

        thread::spawn(move || {
            let res = delete_targets(&items, permanent);
            let _ = tx.send(WorkerMsg::Deleted(res));
        });
    }

    fn poll_worker(&mut self) {
        let mut rescan_root: Option<PathBuf> = None;
        let mut finished: Option<WorkerMsg> = None;

        if let Some(rx) = &self.rx {
            if let Ok(msg) = rx.try_recv() {
                finished = Some(msg);
            }
        }

        match finished {
            Some(WorkerMsg::Scanned(report)) => {
                self.push_log(format!(
                    "Scanned {} files across {} dirs ({}) in {} ms (skipped {})",
                    report.total_files,
                    report.total_dirs,
                    format_bytes(report.total_bytes),
                    report.duration_ms,
                    report.skipped_entries
                ));
                self.report = Some(report);
                self.zoom_node_id = 0;
                self.active_node = None;
                self.scroll_to_node = None;
                self.expanded_dirs = HashSet::from([0]);
                self.cached_tiles.clear();
                self.cached_zoom_id = u32::MAX;
                self.busy = false;
                self.busy_label.clear();
                self.counters = None;
                self.rx = None;
                trim_working_set();
            }
            Some(WorkerMsg::Duplicates(dup)) => {
                self.push_log(format!(
                    "Found {} duplicate groups ({} reclaimable, hashed {} candidates) in {} ms",
                    dup.groups.len(),
                    format_bytes(dup.total_wasted_bytes),
                    dup.hashed_candidates,
                    dup.duration_ms
                ));
                self.dup_report = Some(dup);
                self.busy = false;
                self.busy_label.clear();
                self.rx = None;
                trim_working_set();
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
                self.selected_nodes.clear();
                self.active_node = None;
                self.drives = list_drives();
                self.busy = false;
                self.busy_label.clear();
                self.rx = None;
                rescan_root = self.report.as_ref().map(|r| r.root.clone());
                trim_working_set();
            }
            None => {}
        }

        if let Some(root) = rescan_root {
            self.start_scan(root);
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
                rect.center().y - galley.size().y * 0.5_f32,
            );
            ui.painter().galley(text_pos, galley, text_color);
        }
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
            let resp = ui.interact(rect, ui.id().with(("seg", label, idx)), Sense::click());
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
                    rect.center().y - g.size().y * 0.5_f32,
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

    fn draw_treemap_panel(&mut self, ui: &mut egui::Ui, avail: Rect) {
        let Some(report) = self.report.as_ref() else {
            return;
        };

        if self.cached_zoom_id != self.zoom_node_id || self.cached_bounds != avail {
            self.cached_tiles = compute_treemap(report, self.zoom_node_id, avail);
            self.cached_zoom_id = self.zoom_node_id;
            self.cached_bounds = avail;
        }

        let painter = ui.painter().with_clip_rect(avail);
        painter.rect_filled(avail, Rounding::ZERO, Color32::BLACK);

        let pointer_pos = ui.input(|i| i.pointer.hover_pos());
        let mut hovered_node_id: Option<u32> = None;

        for tile in &self.cached_tiles {
            let selected = self.selected_nodes.contains(&tile.node_id);
            let active = self.active_node == Some(tile.node_id);
            let is_hov = pointer_pos.map(|p| tile.rect.contains(p)).unwrap_or(false);
            if is_hov {
                hovered_node_id = Some(tile.node_id);
            }

            let block = if tile.rect.width() > 6.0 && tile.rect.height() > 6.0 {
                tile.rect.shrink(1.0)
            } else {
                tile.rect
            };

            painter.rect_filled(block, Rounding::ZERO, tile.color);

            if block.width() > 6.0 && block.height() > 6.0 {
                let top_band = Rect::from_min_max(
                    block.min,
                    Pos2::new(block.right(), (block.top() + block.height() * 0.45).min(block.bottom())),
                );
                painter.rect_filled(
                    top_band,
                    Rounding::ZERO,
                    Color32::from_rgba_unmultiplied(255, 255, 255, 16),
                );
                painter.rect_stroke(
                    block,
                    Rounding::ZERO,
                    Stroke::new(1.0, Color32::from_rgba_unmultiplied(255, 255, 255, 28)),
                );
            }

            if selected || active {
                painter.rect_stroke(
                    block,
                    Rounding::ZERO,
                    Stroke::new(2.0, Color32::WHITE),
                );
            } else if is_hov {
                painter.rect_stroke(
                    block,
                    Rounding::ZERO,
                    Stroke::new(1.5, Color32::WHITE),
                );
            }

            let inner_w = block.width() - 12.0;
            let inner_h = block.height() - 8.0;
            if inner_w >= 26.0 && inner_h >= 16.0 {
                let node = &report.nodes[tile.node_id as usize];
                let font = egui::FontId::monospace(10.5);
                let size_str = format_bytes(node.size);

                if inner_h >= 30.0 {
                    if let Some(fitted_name) = Self::fit_text_with_ellipsis(ui, &node.name, &font, inner_w) {
                        let g1 = ui.fonts(|f| f.layout_no_wrap(fitted_name, font.clone(), Color32::WHITE));
                        let p1 = Pos2::new(block.left() + 6.0, block.top() + 5.0);
                        painter.galley(p1, g1, Color32::WHITE);

                        if let Some(fitted_sz) = Self::fit_text_with_ellipsis(ui, &size_str, &font, inner_w) {
                            let g2 = ui.fonts(|f| {
                                f.layout_no_wrap(
                                    fitted_sz,
                                    font.clone(),
                                    Color32::from_rgba_unmultiplied(255, 255, 255, 195),
                                )
                            });
                            let p2 = Pos2::new(block.left() + 6.0, block.top() + 19.0);
                            painter.galley(
                                p2,
                                g2,
                                Color32::from_rgba_unmultiplied(255, 255, 255, 195),
                            );
                        }
                    }
                } else {
                    let combined = format!("{} ({})", node.name, size_str);
                    let chosen = Self::fit_text_with_ellipsis(ui, &combined, &font, inner_w)
                        .or_else(|| Self::fit_text_with_ellipsis(ui, &node.name, &font, inner_w));
                    if let Some(label) = chosen {
                        let g = ui.fonts(|f| f.layout_no_wrap(label, font, Color32::WHITE));
                        let pos = Pos2::new(block.left() + 6.0, block.top() + 4.0);
                        painter.galley(pos, g, Color32::WHITE);
                    }
                }
            }
        }

        let resp = ui.interact(avail, ui.id().with("treemap_canvas"), Sense::click());
        let mut clicked_node: Option<(u32, bool)> = None;
        if let Some(nid) = hovered_node_id {
            let node = &report.nodes[nid as usize];
            let rel = report.node_rel_path(nid);
            let cat = if node.is_dir {
                "Folder"
            } else {
                category_name(node.ext())
            };
            resp.clone().on_hover_text(format!(
                "{rel}\n{} · {cat}\nClick: Select & locate in tree · Double-click: Zoom",
                format_bytes(node.size)
            ));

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
                    self.active_node = Some(nid);
                } else if parent != NO_PARENT {
                    self.zoom_node_id = parent;
                    self.expanded_dirs.insert(parent);
                }
            } else {
                if self.selected_nodes.contains(&nid) {
                    self.selected_nodes.remove(&nid);
                } else {
                    self.selected_nodes.insert(nid);
                }
                self.reveal_in_tree(nid);
            }
        }
    }
}

fn collect_visible_tree_rows(
    report: &ScanReport,
    expanded_dirs: &HashSet<u32>,
    node_id: u32,
    depth: usize,
    out: &mut Vec<(u32, usize)>,
) {
    out.push((node_id, depth));
    if out.len() > 2500 {
        return;
    }
    let node = &report.nodes[node_id as usize];
    if node.is_dir && expanded_dirs.contains(&node_id) {
        for &cid in node.children.iter() {
            collect_visible_tree_rows(report, expanded_dirs, cid, depth + 1, out);
            if out.len() > 2500 {
                break;
            }
        }
    }
}

impl eframe::App for QuotaApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        if !self.startup_trimmed {
            self.startup_trimmed = true;
            apply_dark_title_bar();
            trim_working_set();
        }
        let is_focused = ctx.input(|i| i.focused);
        if self.was_focused && !is_focused {
            trim_working_set();
        }
        self.was_focused = is_focused;

        self.poll_worker();
        if self.busy {
            ctx.request_repaint();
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
        egui::CentralPanel::default()
            .frame(egui::Frame::none().fill(Color32::BLACK).inner_margin(0.0))
            .show(ctx, |ui| {
                let inner = screen_rect;
                let mut ui = ui.new_child(egui::UiBuilder::new().max_rect(inner));
                ui.set_clip_rect(inner);

                // Header
                ui.horizontal(|ui| {
                    ui.add_space(16.0);
                    ui.set_height(48.0);
                    let title_font = if self.has_serif {
                        egui::FontId::new(24.0, FontFamily::Name("EditorialSerif".into()))
                    } else {
                        egui::FontId::proportional(22.0)
                    };
                    ui.label(egui::RichText::new("Quota").font(title_font).color(Color32::WHITE));

                    ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                        ui.add_space(16.0);
                        if Self::ui_button(ui, "Browse Folder", BtnStyle::Outline, !self.busy, 32.0)
                            .clicked()
                        {
                            if let Some(folder) = rfd::FileDialog::new().pick_folder() {
                                self.start_scan(folder);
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
                ui.horizontal(|ui| {
                    ui.add_space(16.0);
                    ui.set_height(44.0);
                    let prev_tab = self.tab;
                    Self::ui_segmented(
                        &mut ui,
                        &mut self.tab,
                        &[
                            (ViewTab::Treemap, "Treemap".to_string()),
                            (ViewTab::LargeFiles, "Large Files".to_string()),
                            (ViewTab::Duplicates, "Duplicates".to_string()),
                        ],
                        30.0,
                    );
                    if prev_tab == ViewTab::Treemap && self.tab != ViewTab::Treemap {
                        self.cached_tiles.clear();
                        self.cached_zoom_id = u32::MAX;
                        trim_working_set();
                    }

                    ui.add_space(8.0);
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
                        !self.busy,
                        30.0,
                    )
                    .clicked()
                    {
                        self.permanent_delete = !self.permanent_delete;
                    }

                    if self.tab == ViewTab::Duplicates {
                        ui.add_space(4.0);
                        if Self::ui_button(
                            ui,
                            "Find Duplicates",
                            BtnStyle::Outline,
                            !self.busy && self.report.is_some(),
                            30.0,
                        )
                        .clicked()
                        {
                            self.start_duplicates();
                        }
                        if let Some(dup) = &self.dup_report {
                            if !dup.groups.is_empty()
                                && Self::ui_button(
                                    ui,
                                    "Select Copies (Keep 1st)",
                                    BtnStyle::Ghost,
                                    !self.busy,
                                    30.0,
                                )
                                .clicked()
                            {
                                self.selected_nodes.clear();
                                for g in &dup.groups {
                                    for &id in g.node_ids.iter().skip(1) {
                                        self.selected_nodes.insert(id);
                                    }
                                }
                            }
                        }
                    }

                    ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                        ui.add_space(16.0);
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
                            30.0,
                        )
                        .clicked()
                        {
                            self.start_delete_selected();
                        }

                        if sel_count > 0
                            && Self::ui_button(ui, "Clear Selection", BtnStyle::Ghost, !self.busy, 30.0)
                                .clicked()
                        {
                            self.selected_nodes.clear();
                        }
                    });
                });

                Self::draw_hline(&mut ui, Color32::from_rgb(24, 24, 24));

                // Status strip
                ui.horizontal(|ui| {
                    ui.add_space(16.0);
                    ui.set_height(28.0);
                    let mono = egui::FontId::monospace(11.5);
                    if self.busy {
                        if let Some(c) = &self.counters {
                            let f = c.files.load(Ordering::Relaxed);
                            let d = c.dirs.load(Ordering::Relaxed);
                            let b = c.bytes.load(Ordering::Relaxed);
                            ui.label(
                                egui::RichText::new(format!(
                                    "{}   {f} files · {d} dirs · {}",
                                    self.busy_label,
                                    format_bytes(b)
                                ))
                                .font(mono)
                                .color(Color32::WHITE),
                            );
                        } else {
                            ui.label(
                                egui::RichText::new(&self.busy_label)
                                    .font(mono)
                                    .color(Color32::WHITE),
                            );
                        }
                    } else if let Some(report) = &self.report {
                        let active_text = if let Some(aid) = self.active_node {
                            let n = &report.nodes[aid as usize];
                            format!(
                                "Selected: {} ({})",
                                report.node_rel_path(aid),
                                format_bytes(n.size)
                            )
                        } else {
                            format!("View: {}", report.node_rel_path(self.zoom_node_id))
                        };
                        ui.label(
                            egui::RichText::new(format!(
                                "Files: {}  ·  Total: {}  ·  Scan: {} ms  ·  {}",
                                report.total_files,
                                format_bytes(report.total_bytes),
                                report.duration_ms,
                                active_text
                            ))
                            .font(mono)
                            .color(Color32::from_rgb(180, 180, 180)),
                        );
                        if self.zoom_node_id != 0 {
                            ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                                ui.add_space(16.0);
                                if Self::ui_button(ui, "Zoom Out", BtnStyle::Ghost, true, 24.0)
                                    .clicked()
                                {
                                    let p = report.nodes[self.zoom_node_id as usize].parent;
                                    self.zoom_node_id = if p == NO_PARENT { 0 } else { p };
                                }
                                if Self::ui_button(ui, "Root", BtnStyle::Ghost, true, 24.0).clicked()
                                {
                                    self.zoom_node_id = 0;
                                }
                            });
                        }
                    } else {
                        ui.label(
                            egui::RichText::new("Idle — choose a drive or folder to start scanning.")
                                .font(mono)
                                .color(Color32::from_rgb(115, 115, 115)),
                        );
                    }
                });

                Self::draw_hline(&mut ui, Color32::from_rgb(24, 24, 24));

                let log_height = if self.show_log { 88.0 } else { 28.0 };
                let work_h = (ui.available_height() - log_height - 1.0).max(180.0);
                let work_rect = Rect::from_min_size(
                    ui.cursor().min,
                    Vec2::new(ui.available_width(), work_h),
                );
                ui.allocate_rect(work_rect, Sense::hover());

                let mut work_ui = ui.new_child(egui::UiBuilder::new().max_rect(work_rect));
                work_ui.set_clip_rect(work_rect);

                if self.report.is_none() {
                    work_ui.centered_and_justified(|ui| {
                        ui.label(
                            egui::RichText::new("Click a drive button (e.g. C:\\) or drop any folder here to visualize disk space.")
                                .size(13.0)
                                .color(Color32::from_rgb(163, 163, 163)),
                        );
                    });
                } else {
                    match self.tab {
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
                                Stroke::new(1.0, div_color),
                            );

                            let mut tree_ui =
                                work_ui.new_child(egui::UiBuilder::new().max_rect(left_rect));
                            tree_ui.set_clip_rect(left_rect);

                            {
                                let report_ref = self.report.as_ref().unwrap();
                                let mut rows = Vec::new();
                                collect_visible_tree_rows(
                                    report_ref,
                                    &self.expanded_dirs,
                                    self.zoom_node_id,
                                    0,
                                    &mut rows,
                                );
                                let zoom_size = report_ref.nodes[self.zoom_node_id as usize].size.max(1);
                                let selected_nodes = &mut self.selected_nodes;
                                let expanded_dirs = &mut self.expanded_dirs;
                                let zoom_node_id = &mut self.zoom_node_id;
                                let active_node = &mut self.active_node;
                                let scroll_to_node = &mut self.scroll_to_node;

                                egui::ScrollArea::vertical().id_salt("tree_scroll").show(&mut tree_ui, |ui| {
                                    for (nid, depth) in rows {
                                        let node = &report_ref.nodes[nid as usize];
                                        let is_sel = selected_nodes.contains(&nid);
                                        let is_active = *active_node == Some(nid);
                                        let pct = (node.size as f64 / zoom_size as f64) * 100.0;

                                        let row_resp = ui.horizontal(|ui| {
                                            if is_active {
                                                let bg = Rect::from_min_size(
                                                    ui.cursor().min,
                                                    Vec2::new(left_rect.width(), 22.0),
                                                );
                                                ui.painter().rect_filled(
                                                    bg,
                                                    Rounding::ZERO,
                                                    Color32::from_rgb(24, 24, 24),
                                                );
                                                ui.painter().line_segment(
                                                    [bg.left_top(), bg.left_bottom()],
                                                    Stroke::new(2.0, Color32::WHITE),
                                                );
                                            }
                                            ui.add_space(10.0 + (depth as f32) * 14.0);
                                            if node.parent != NO_PARENT {
                                                let mut checked = is_sel;
                                                if ui.checkbox(&mut checked, "").changed() {
                                                    if checked {
                                                        selected_nodes.insert(nid);
                                                    } else {
                                                        selected_nodes.remove(&nid);
                                                    }
                                                    *active_node = Some(nid);
                                                }
                                            }
                                            if node.is_dir {
                                                let exp = expanded_dirs.contains(&nid);
                                                let sym = if exp { "[-]" } else { "[+]" };
                                                if ui
                                                    .add(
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
                                                    if exp {
                                                        expanded_dirs.remove(&nid);
                                                    } else {
                                                        expanded_dirs.insert(nid);
                                                    }
                                                }
                                            }
                                            let name_resp = ui.add(
                                                egui::Label::new(
                                                    egui::RichText::new(node.name.as_ref())
                                                        .size(12.0)
                                                        .color(if is_active || node.is_dir {
                                                            Color32::WHITE
                                                        } else {
                                                            Color32::from_rgb(212, 212, 212)
                                                        }),
                                                )
                                                .truncate()
                                                .sense(Sense::click()),
                                            );
                                            if name_resp.double_clicked() && node.is_dir {
                                                *zoom_node_id = nid;
                                                expanded_dirs.insert(nid);
                                            } else if name_resp.clicked() {
                                                *active_node = Some(nid);
                                            }
                                            ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                                                ui.add_space(12.0);
                                                ui.label(
                                                    egui::RichText::new(format!(
                                                        "{} ({pct:.1}%)",
                                                        format_bytes(node.size)
                                                    ))
                                                    .monospace()
                                                    .size(11.0)
                                                    .color(Color32::from_rgb(163, 163, 163)),
                                                );
                                            });
                                        }).response;

                                        if *scroll_to_node == Some(nid) {
                                            row_resp.scroll_to_me(Some(Align::Center));
                                            *scroll_to_node = None;
                                        }
                                    }
                                });
                            }

                            let mut map_ui =
                                work_ui.new_child(egui::UiBuilder::new().max_rect(right_rect));
                            map_ui.set_clip_rect(right_rect);
                            self.draw_treemap_panel(&mut map_ui, right_rect.shrink(4.0));
                        }
                        ViewTab::LargeFiles => {
                            let report_ref = self.report.as_ref().unwrap();
                            work_ui.horizontal(|ui| {
                                ui.add_space(16.0);
                                ui.label(
                                    egui::RichText::new("Filter path:")
                                        .size(12.0)
                                        .color(Color32::from_rgb(163, 163, 163)),
                                );
                                ui.add(
                                    egui::TextEdit::singleline(&mut self.search_filter)
                                        .desired_width(260.0),
                                );
                            });
                            Self::draw_hline(&mut work_ui, Color32::from_rgb(24, 24, 24));
                            let needle = self.search_filter.to_ascii_lowercase();
                            egui::ScrollArea::vertical().id_salt("large_scroll").show(&mut work_ui, |ui| {
                                let mut shown = 0usize;
                                for &fid in &report_ref.largest_files {
                                    let node = &report_ref.nodes[fid as usize];
                                    let rel = report_ref.node_rel_path(fid);
                                    if !needle.is_empty() && !rel.to_ascii_lowercase().contains(&needle) {
                                        continue;
                                    }
                                    shown += 1;
                                    if shown > 500 {
                                        break;
                                    }
                                    ui.horizontal(|ui| {
                                        ui.add_space(16.0);
                                        let mut checked = self.selected_nodes.contains(&fid);
                                        if ui.checkbox(&mut checked, "").changed() {
                                            if checked {
                                                self.selected_nodes.insert(fid);
                                            } else {
                                                self.selected_nodes.remove(&fid);
                                            }
                                        }
                                        ui.label(
                                            egui::RichText::new(format!("{:>10}", format_bytes(node.size)))
                                                .monospace()
                                                .size(12.0)
                                                .color(Color32::WHITE),
                                        );
                                        ui.add_space(12.0);
                                        ui.add(
                                            egui::Label::new(
                                                egui::RichText::new(rel)
                                                    .monospace()
                                                    .size(12.0)
                                                    .color(Color32::from_rgb(212, 212, 212)),
                                            )
                                            .truncate(),
                                        );
                                    });
                                }
                            });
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
                                    egui::ScrollArea::vertical().id_salt("dup_scroll").show(&mut work_ui, |ui| {
                                        for g in dup.groups.iter().take(300) {
                                            ui.add_space(8.0);
                                            ui.horizontal(|ui| {
                                                ui.add_space(16.0);
                                                ui.label(
                                                    egui::RichText::new(format!(
                                                        "{} copies x {} = {} wasted   [sha256:{}]",
                                                        g.node_ids.len(),
                                                        format_bytes(g.size),
                                                        format_bytes(g.wasted_bytes),
                                                        g.hash_hex
                                                    ))
                                                    .monospace()
                                                    .size(12.0)
                                                    .color(Color32::WHITE),
                                                );
                                            });
                                            for &nid in &g.node_ids {
                                                let rel = report_ref.node_rel_path(nid);
                                                ui.horizontal(|ui| {
                                                    ui.add_space(32.0);
                                                    let mut checked = self.selected_nodes.contains(&nid);
                                                    if ui.checkbox(&mut checked, "").changed() {
                                                        if checked {
                                                            self.selected_nodes.insert(nid);
                                                        } else {
                                                            self.selected_nodes.remove(&nid);
                                                        }
                                                    }
                                                    ui.label(
                                                        egui::RichText::new(rel)
                                                            .monospace()
                                                            .size(11.5)
                                                            .color(Color32::from_rgb(180, 180, 180)),
                                                    );
                                                });
                                            }
                                        }
                                    });
                                }
                            } else {
                                work_ui.centered_and_justified(|ui| {
                                    ui.label(
                                        egui::RichText::new("Click \"Find Duplicates\" above to run 3-stage parallel SHA-256 duplicate detection.")
                                            .size(13.0)
                                            .color(Color32::from_rgb(163, 163, 163)),
                                    );
                                });
                            }
                        }
                    }
                }

                Self::draw_hline(&mut ui, Color32::from_rgb(38, 38, 38));

                // Toggleable Summary Log footer
                ui.add_space(4.0);
                ui.horizontal(|ui| {
                    ui.add_space(16.0);
                    ui.label(
                        egui::RichText::new("Summary Log")
                            .size(11.5)
                            .color(Color32::from_rgb(163, 163, 163)),
                    );
                    ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                        ui.add_space(16.0);
                        let toggle_lbl = if self.show_log { "Hide" } else { "Show" };
                        if Self::ui_button(ui, toggle_lbl, BtnStyle::Ghost, true, 20.0).clicked() {
                            self.show_log = !self.show_log;
                        }
                    });
                });
                if self.show_log {
                    ui.add_space(2.0);
                    egui::ScrollArea::vertical()
                        .id_salt("log_scroll")
                        .stick_to_bottom(true)
                        .show(&mut ui, |ui| {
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
                        });
                }
            });
    }
}
###__QUOTA_FILE_END__###

###__QUOTA_BIN_BEGIN:assets/icon.ico__###
AAABAAQAEBAAAAEAIABoBAAARgAAACAgAAABACAAqBAAAK4EAAAwMAAAAQAgAKglAABWFQAAAAAA
AAEAIABsCQAA/joAACgAAAAQAAAAIAAAAAEAIAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAQEBD/
DAwM/wwMDP8MDAz/DAwM/wwMDP8MDAz/DAwM/wwMDP8MDAz/DAwM/wwMDP8MDAz/DAwM/wwMDP8Q
EBD/DAwM/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/DAwM/wwMDP8AAAD/AAAA/wEBAf97e3v/nZ2d/42Njf+Ghob/hoaG/4WFhf+ampr/goKC
/wAAAP8AAAD/AAAA/wwMDP8MDAz/AAAA/wEBAf8AAAD/ICAg/wkJCf8xMTH/XV1d/2ZmZv9aWlr/
FhYW/wMDA/8CAgL/AAAA/wAAAP8MDAz/DAwM/wAAAP8EBAT/AAAA/3d3d//CwsL/hYWF/0pKSv88
PDz/hoaG/93d3f8wMDD/AAAA/wICAv8AAAD/DAwM/wwMDP8AAAD/BAQE/wAAAP+NjY3/nJyc/wAA
AP8CAgL/AwMD/wAAAP+0tLT/v7+//wAAAP8DAwP/AAAA/wwMDP8MDAz/AAAA/wMDA/8AAAD/ZWVl
/yIiIv8AAAD/AgIC/wICAv8AAAD/wcHB/7u7u/8AAAD/AwMD/wAAAP8MDAz/DAwM/wAAAP8AAAD/
AAAA/wcHB/8CAgL/AAAA/w8PD/9MTEz/w8PD//j4+P83Nzf/AAAA/wMDA/8AAAD/DAwM/wwMDP8A
AAD/AAAA/wEBAf8AAAD/Li4u/7q6uv/p6en/1tbW/5OTk/8fHx//AAAA/wEBAf8AAAD/AAAA/wwM
DP8MDAz/AAAA/wICAv8AAAD/Kioq//v7+/+ysrL/JSUl/wAAAP8AAAD/AQEB/wICAv8AAAD/AAAA
/wAAAP8MDAz/DAwM/wAAAP8EBAT/AAAA/4SEhP/l5eX/AAAA/wAAAP8GBgb/AAAA/1dXV/8eHh7/
AAAA/wEBAf8AAAD/DAwM/wwMDP8AAAD/BAQE/wAAAP9ZWVn/+Pj4/yEhIf8AAAD/AAAA/yIiIv/P
z8//GBgY/wAAAP8BAQH/AAAA/wwMDP8MDAz/AAAA/wAAAP8BAQH/AAAA/3Nzc/+3t7f/dHR0/3V1
df+ZmZn/o6Oj/xYWFv8AAAD/AQEB/wAAAP8MDAz/DAwM/wAAAP8AAAD/AAAA/wEBAf8AAAD/CQkJ
/yMjI/8fHx//AwMD/wUFBf8DAwP/AAAA/wEBAf8AAAD/DAwM/wwMDP8AAAD/AAAA/wAAAP8AAAD/
AgIC/wAAAP8AAAD/AAAA/wEBAf8CAgL/AAAA/wAAAP8AAAD/AAAA/wwMDP8QEBD/DAwM/wwMDP8M
DAz/DAwM/wwMDP8MDAz/DQ0N/w0NDf8MDAz/DAwM/wwMDP8MDAz/DAwM/wwMDP8QEBD/AAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
ACgAAAAgAAAAQAAAAAEAIAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAANDQ3/FxcX/xUVFf8VFRX/
FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8V
FRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8XFxf/DQ0N/xcX
F/8NDQ3/BQUF/wcHB/8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG
/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8HBwf/
BQUF/w0NDf8XFxf/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/AwMD/wMDA/8D
AwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8CAgL/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BwcH/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8HBwf/FRUV/xUVFf8GBgb/AAAA/wAAAP8A
AAD/AAAA/wEBAf8AAAD/aWlp/5WVlf+Li4v/jY2N/42Njf+NjY3/jY2N/42Njf+NjY3/jY2N/42N
jf+NjY3/jY2N/4uLi/+VlZX/aWlp/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV
/wYGBv8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP+bm5v/3t7e/87Ozv/Q0ND/0dHR/9PT0//U1NT/
1NTU/9TU1P/U1NT/1NTU/9TU1P/R0dH/zc3N/9vb2/+ampr/AAAA/wICAv8AAAD/AAAA/wAAAP8A
AAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
DAwM/0tLS/8CAgL/AAAA/wUFBf8+Pj7/gICA/6SkpP+ysrL/r6+v/5aWlv9bW1v/Gxsb/wAAAP8E
BAT/AgIC/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAA
AP8AAAD/AQEB/wAAAP8SEhL/7e3t/0VFRf9mZmb/7e3t/+/v7/+wsLD/gYGB/3BwcP+Dg4P/x8fH
///////29vb/kZGR/woKCv8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/
BgYG/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xEREf/r6+v/+fn5//////+MjIz/CgoK/wAAAP8B
AQH/AAAA/wICAv8AAAD/QkJC//Dw8P//////sLCw/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAA
AP8GBgb/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/ERER/+zs7P//////V1dX
/wAAAP8DAwP/AwMD/wQEBP8EBAT/BAQE/wYGBv8AAAD/c3Nz////////////RUVF/wAAAP8DAwP/
AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8O
Dg7//Pz8/5iYmP8AAAD/BgYG/wEBAf8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP8zMzP/////////
//96enr/AAAA/wQEBP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA
/wAAAP8BAQH/AAAA/xMTE//p6en/LCws/wAAAP8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8FBQX/
AAAA/zw8PP///////////3Z2dv8AAAD/BAQE/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8G
Bgb/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/Ghoa/7Kysv8EBAT/AAAA/wAAAP8AAAD/AAAA/wIC
Av8EBAT/AwMD/wEBAf8AAAD/pqam////////////QUFB/wAAAP8DAwP/AAAA/wAAAP8AAAD/AAAA
/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/DAwM/wAAAP8AAAD/
AgIC/wQEBP8BAQH/AAAA/wEBAf8AAAD/Hh4e/6mpqf///////////7u7u/8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AgIC/wMDA/8AAAD/AAAA/wEBAf8fHx//WVlZ/6mpqf/09PT////////////FxcX/FxcX
/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wICAv8CAgL/AAAA/ykpKf+Dg4P/ysrK//n5+f///////v7+///////V
1dX/aWlp/wUFBf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYG
Bv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xEREf+goKD//Pz8////////////9PT0
/7q6uv94eHj/Nzc3/wUFBf8AAAD/AgIC/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8SEhL/z8/P////////
////1dXV/2ZmZv8YGBj/AAAA/wEBAf8AAAD/AQEB/wQEBP8CAgL/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/AAAA
/5KSkv///////////5qamv8EBAT/AAAA/wAAAP8CAgL/BAQE/wMDA/8AAAD/AQEB/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8A
AAD/AQEB/wAAAP8GBgb/2tra///////U1NT/BQUF/wAAAP8FBQX/AgIC/wAAAP8AAAD/AAAA/wAA
AP8BAQH/ioqK/xUVFf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG
/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xEREf/n5+f//////6Ghof8AAAD/BQUF/wAAAP8AAAD/
AAAA/wAAAP8BAQH/AAAA/x0dHf/e3t7/FRUV/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8G
Bgb/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/AgIC/9PT0///////vr6+/wAA
AP8FBQX/AwMD/wEBAf8BAQH/AwMD/wcHB/8AAAD/enp6//r6+v8ODg7/AAAA/wEBAf8AAAD/AAAA
/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8AAAD/
cHBw////////////UFBQ/wAAAP8DAwP/AAAA/wAAAP8CAgL/AAAA/0RERP/9/f3/7u7u/xAQEP8A
AAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wEBAf8AAAD/hoaG///////+/v7/l5eX/zU1Nf8ZGRn/Ghoa/zw8PP+jo6P/////
/+Li4v/m5ub/ExMT/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8GBgb/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wICAv8AAAD/Li4u/5CQkP/b29v/6Ojo/97e3v/b
29v/3d3d/729vf9WVlb/ERER/729vf8YGBj/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wYG
Bv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wMDA/8AAAD/AAAA
/wAAAP8ICAj/FhYW/xISEv8CAgL/AAAA/wAAAP8AAAD/DAwM/wICAv8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wICAv8EBAT/AQEB/wAAAP8AAAD/AAAA/wAAAP8DAwP/BAQE/wEBAf8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8HBwf/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wEBAf8BAQH/AQEB/wAAAP8AAAD/
AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wcHB/8VFRX/FRUV/wYGBv8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/BgYG
/xUVFf8XFxf/DQ0N/wUFBf8HBwf/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/
BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8G
Bgb/BwcH/wUFBf8NDQ3/FxcX/w0NDf8XFxf/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUV
Ff8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV
/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xcXF/8NDQ3/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAoAAAAMAAAAGAA
AAABACAAAAAAAAAkAAAAAAAAAAAAAAAAAAAAAAAAAwMD/w8PD/8RERH/EBAQ/xAQEP8QEBD/EBAQ
/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/
EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8Q
EBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/ERER/w8PD/8DAwP/Dw8P/yUl
Jf8XFxf/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ
/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/
GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8Z
GRn/FxcX/yUlJf8PDw//EBAQ/xgYGP8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xgYGP8QEBD/EBAQ/xkZGf8AAAD/AQEB/wEBAf8B
AQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEB
Af8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB
/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AAAA/xkZGf8QEBD/
EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wMDA/8D
AwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMD
A/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/Jycn/0JCQv89PT3/Pj4+/z4+Pv8+Pj7/
Pj4+/z4+Pv8+Pj7/Pj4+/z4+Pv8+Pj7/Pj4+/z4+Pv8+Pj7/Pj4+/z4+Pv8+Pj7/Pj4+/z4+Pv8+
Pj7/PT09/0JCQv8nJyf/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZ
Gf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wQEBP8AAAD/n5+f
///////7+/v/////////////////////////////////////////////////////////////////
////////////////////////////////+/v7//////+fn5//AAAA/wQEBP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wICAv8AAAD/YmJi/6ioqP+bm5v/nZ2d/52dnf+dnZ3/nZ2d/52dnf+dnZ3/nZ2d
/52dnf+enp7/np6e/56env+enp7/nZ2d/52dnf+dnZ3/nZ2d/52dnf+dnZ3/m5ub/6ioqP9iYmL/
AAAA/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8A
AAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/
AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AwMD/wICAv8AAAD/BQUF/wQEBP8HBwf/BgYG/wAAAP8AAAD/AAAA/wAAAP8BAQH/BwcH/wgI
CP8EBAT/AAAA/wAAAP8AAAD/AAAA/wUFBf8HBwf/BAQE/wQEBP8CAgL/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/AAAA/09PT/93d3f/AAAA/wMDA/8AAAD/AAAA/xsbG/9b
W1v/m5ub/8vLy//m5ub/9fX1//b29v/q6ur/0NDQ/6enp/91dXX/MDAw/wEBAf8AAAD/AwMD/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ
/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/4CAgP//////
LCws/wAAAP9OTk7/t7e3//v7+///////+vr6/87Ozv+np6f/lpaW/5ycnP+9vb3/8fHx///////+
/v7//v7+/8TExP88PDz/AAAA/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8EBAT/AAAA/3t7e///////srKy/7S0tP///////////8vLy/9SUlL/DQ0N/wAAAP8AAAD/
AAAA/wEBAf8AAAD/CQkJ/19fX//l5eX///////39/f//////cHBw/wAAAP8CAgL/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/4CAgP//////+fn5///////39/f/Z2dn
/wAAAP8BAQH/AAAA/wICAv8EBAT/BAQE/wQEBP8CAgL/AgIC/wAAAP8hISH/4ODg///////7+/v/
/////05OTv8AAAD/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8Q
EBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/39/
f///////+vr6//b29v9FRUX/AAAA/wQEBP8EBAT/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB
/wcHB/8AAAD/TU1N///////6+vr//////8jIyP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8EBAT/AAAA/39/f////////////2FhYf8AAAD/BgYG/wEBAf8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/BQUF/9nZ2f///////v7+//r6+v8nJyf/AAAA
/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/
AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/319ff//////sLCw/wAAAP8D
AwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/AAAA/7i4
uP//////+vr6//////9BQUH/AAAA/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA
/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/
AAAA/319ff//////QUFB/wAAAP8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8CAgL/AAAA/8LCwv//////+/v7//////89PT3/AAAA/wMDA/8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/4eHh//y8vL/BQUF/wAAAP8BAQH/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8AAAD/Hh4e//Ly8v////////////X19f8f
Hx//AAAA/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZ
Gf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/4WFhf+4uLj/AAAA
/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/BAQE/wEBAf8AAAD/
pKSk///////5+fn//////8PDw/8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8B
AQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/woKCv8MDAz/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8DAwP/BAQE
/wICAv8BAQH/AAAA/xUVFf+srKz///////z8/P/6+vr//////1VVVf8AAAD/AwMD/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEB
Af8EBAT/AwMD/wAAAP8AAAD/AQEB/wAAAP8jIyP/hISE/+zs7P//////+fn5//v7+///////lJSU
/wAAAP8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/
EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8B
AQH/AAAA/wAAAP8CAgL/AwMD/wAAAP8AAAD/AAAA/wkJCf82Njb/d3d3/8HBwf/4+Pj///////z8
/P/6+vr///////////+Ghob/AAAA/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wMDA/8BAQH/AAAA/xQUFP9eXl7/qamp/+Li4v//
////////////////////////////////////wcHB/zs7O/8AAAD/AwMD/wEBAf8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AwMD/wAAAP8jIyP/
mZmZ//Dw8P///////v7+///////////////////////9/f3/29vb/5KSkv83Nzf/AAAA/wAAAP8D
AwP/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZ
Gf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8CAgL/AAAA/3Z2dv/4+Pj///////39/f/7+/v////////////s7Oz/sLCw/2xsbP8uLi7/
BQUF/wAAAP8AAAD/AgIC/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/mpqa///////8/Pz/+fn5///////8/Pz/t7e3
/1RUVP8QEBD/AAAA/wEBAf8AAAD/AAAA/wQEBP8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8A
AAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/wAAAP90dHT///////n5
+f/7+/v//////8XFxf8zMzP/AAAA/wEBAf8AAAD/AwMD/wQEBP8CAgL/AQEB/wAAAP8AAAD/AAAA
/wEBAf8EBAT/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/
AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8B
AQH/AAAA/xMTE//o6Oj///////v7+///////oaGh/wAAAP8AAAD/AwMD/wQEBP8BAQH/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/AAAA/1JSUv//////+vr6///////a2tr/CgoK/wAAAP8E
BAT/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/AAAA/yQkJP+YmJj/CgoK/wAA
AP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ
/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/3t7e///////
9/f3//////+Li4v/AAAA/wUFBf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8D
AwP/AAAA/1tbW//8/Pz/Dg4O/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8EBAT/AAAA/39/f///////9/f3//////9xcXH/AAAA/wQEBP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/6CgoP/7+/v/DQ0N/wAAAP8BAQH/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/2NjY///////9/f3//////+SkpL/AAAA
/wUFBf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wICAv8AAAD/HR0d//T09P/y8vL/
EBAQ/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8Q
EBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/AAAA/yAg
IP/z8/P//v7+///////f39//Dg4O/wAAAP8EBAT/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD
/wMDA/8AAAD/pqam///////r6+v/ERER/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AwMD/wAAAP+BgYH///////f39///////np6e/wAAAP8BAQH/AQEB/wQE
BP8EBAT/BAQE/wQEBP8BAQH/AAAA/wAAAP+NjY3////////////u7u7/ERER/wAAAP8BAQH/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/
AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/mJiY///////8
/Pz//////7e3t/8tLS3/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/Nzc3/7+/v////////Pz8////
///t7e3/ERER/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA
/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8CAgL/AAAA/1dXV//Z2dn///////7+/v//////19fX/6CgoP+Ghob/h4eH/6ampv/h
4eH////////////l5eX/Xl5e/5eXl///////Dg4O/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AwMD/wAAAP8GBgb/Q0ND/4iIiP+9vb3/
5eXl//r6+v///////Pz8/+3t7f/Kysr/j4+P/0hISP8ODg7/AAAA/01NTf/p6en/DQ0N/wAAAP8B
AQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZ
Gf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wMDA/8BAQH/AAAA/wAAAP8AAAD/AgIC/wkJCf8NDQ3/CgoK/wICAv8AAAD/AAAA/wAAAP8BAQH/
AwMD/wQEBP8QEBD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8B
AQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AwMD/wQEBP8CAgL/AAAA/wAAAP8AAAD/AAAA
/wAAAP8CAgL/BAQE/wMDA/8BAQH/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AQEB/wEBAf8BAQH/AQEB/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/
EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB
/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/
AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8B
AQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AAAA/xkZ
Gf8QEBD/EBAQ/xgYGP8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8BAQH/AAAA/xgYGP8QEBD/Dw8P/yUlJf8XFxf/GRkZ/xkZGf8ZGRn/GRkZ/xkZ
Gf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ
/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/
GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/FxcX/yUlJf8PDw//AwMD/w8PD/8R
ERH/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQ
EP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ
/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/
ERER/w8PD/8DAwP/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAiVBO
Rw0KGgoAAAANSUhEUgAAAQAAAAEACAAAAAB5Gfe6AAAJM0lEQVR42u2dPWLbNhTHn9sM3YRM7Sb0
AhG6ZRN8gjAnEL1lM32C0CewvHUTdQLRYyeBYydTmboZ3trJ1NZM6qDIiVtAIsUHPrDCf1IeiOeH
X0AQBPEBEBQUdMo6AwB4Qx0FkT4BwHfUQVArAKAOgFqvdj8+UUfSsXbt3snXgACAOgBqBQDUAVAr
AKAOgFoBAHUA1AoAqAOgVgBAHQC1AgDqAKgVAFAHQK0AgDoAagUA1AFQKwCgDoBaAQB1ANQKAKgD
oFYAQB0AtQIA6gCoFQBQB0CtAIA6AGoFANQBUCsAoA6AWq/au2imEROMCQAmnk0KQGtQUOzNOFYA
8GVycz8BDIWQnBsS5O6H1kqXK0v2yE1UHQEYSSnZwas4lwBVqZSpLsjeAhjIKDpc+GcxKaFSeb7+
lxfRUwDvGpV+ByGKIH/JIHIUn1sAgyTmx+aNIsiyr/eCdBSiy8fgcFalR5cfACBW95P+AhjOdNza
icgetghG3FGYrm6BQZKwPcmlLrWGcnuTDzlIJoT5ep6lceGuAmz15s0b5HVT44eNVcuPY2Oe4WT2
ZM6xGMJi99tJmdEB3FhLv5gM9mUc3RgZPE02fQIwvLeU/unj8HDuyXKzT9gAHDSCo1IY7VXKrx8P
Z5+fS4UflFX4ACaKGe1Tfr2u56E4l2V/AUwyY/m1vKpZfACA4pek6imAcWY056Jo5udWqF4CGOVG
c/q+wX//Vo/naQ8BDHJmMsfXxzi7jqveAci4sfzz47zNZQcEUAG8i0zW7MjyA6w6IIAJYJCZrOXF
8R47IIAJwPj6U0VtXK5kjwAMU5M1rdH520cg7g8AY6j6tqXX+bQ3ABKTMW3t9qrsCYAJMxj10U+A
r4p7AiAyGTMEx6u0HwCkKwBwrfsAYMwMRt3uEbBT0gcA0mRUOL7vkPw4BSBMxhLJedoDAMwlgEL7
D0CajGhxp/4DMAqnDQSAvOonADSt8xMHACcP4K7qJYAaH4LqSvUSAD91AOKEAFSOAayq1i7cAihN
RokYadnag1sA2mTkoxMHgPkiq1t7cAtAGa3RoJmXPSo9B2COjyVuwvYQwNpMIEXrCxVnZ2dnZ9iT
xRH7AVkjszfCA5CbzfIjdRG7AvBYmu3ppJGb/gKAqc2O2BnwGoBt1Iapd9Sl7AbAempJYLnHdwHm
2+C0sqVkM7wOkccA1qk1KVa+NgSo4wG3pTVJlJ4+DnEHROI9aemDl20hLoBVsieR58txXUd9BQC3
2b5UqfxDgD0mmJR7k6VaevZIxAawPjTTXWYPdZZN9BbAYQLAU73wpz3EHxY/TAAgyp9mnnQMHHwX
qEMAWFw+3PjAwMWHkbXM6lzGk/JpRn4vOPkytL5I6l3I4nyzuCRtE59Pm0M+aWqUifoXa5WrxktK
WmpXZlffBldyWv9iHufV/Q1NH8lVDYCGlQAAAFSuVg2zHC3XNQAAVr80XfQjp+XTYtJtk+D08/ic
pw0RAIsy3enz8XsAgB8B4C8X3j8Xv/4tfmiai739EPM/nQT0VbsyuwWwRcBZ42zs7YeY/+HyydAV
AIDPxa1mvHk+9jaR4K5N3JW5k1li83NuHzDdI5nVWnDfSh1Nk3u8eh1lR+RjqZ65RdDdPMG7CxYf
M+M1dougy4mS6/n711Gm/ULgsCdoU719xV6qmh61/nqPdmUmAAAAMJZSNsuh44Y7EPgNAAAGUkrR
JMM0xewX0AMAABhKKXntq3WE2C3wAwAAwEjKqO61SduFuD4CgCY7DmYt1uKbAXixXmB9d/FaTHWN
K+Ml9nd2LwAAAKyufpZZdfAyqZAJeAMAAIqL17E6dJFAJuATAKj12oRMwP3rcEOtfzs0gPDTT3cI
f6e78YDG+lzcasvuiluJ6nc8AJ7dAl80F3sHE6eII+h+AoD1Nc/2JGd4zYCnAADWF1JbE3n6/wcA
UIjMmpagDZx7DADWF7E1bXoKAADmorKkSKx2EA0A7panO9k3E0t8A7AV+hdeK4EIaZgQGQDDBgCr
yJKQeAlAoAOAwlLSyEsAEh8A3CqjGWlVqv81wDoFO/IRAHPxZf8xM5qljwDcbIOfnjoASxVAeeb2
AoBlUabwEQBzMvXTPATEfATg6DgcZTJKPwE4WSCnWnvoDACLXISpTUbuJQA3G7/1CQD3bl1UxwBc
bv/YDwBogzV9BdCvKuACgCRfB0MMAKbofQFmMipvAfAE26NwEaY7AJBiDwsYAZT+AsD8eGcHoD0G
IKao7obcZC09BgAx6iLxyGhFmTrq7NMY6u5BscmYo7h2BoAhbpsyFj0EAAyvIYyNVt8B4E3nGhsB
ZDhTp11+HscikBqtGU6QTucHiBKjHbiUJqtCWj7geGdp1f7VeJQazWkjJ1QAgKnLlh4G5iM8c6z1
I86nyEwX7RqCXJisVYwVn/s5QlHZ5jaYSaM5Rls908EkKa5ujq0Eg/vYaM8wZgt3BgAg0ce9GYyU
MNrbnOFIAgBYdsxWcpe28kvE0FwAUIZTk3l+37AWDJdTZik/+rJ6jMPXvzkffQyDhenc9IfL+m3B
cGY7ff0ep3uJfvr81wiXAABj8wn0NTcRsxd/M0MpvlMAX556kwdjAQ7vkjK4vLcW/wltnMUdgOWz
yYJgs7mfTSwvCYPxR3vpN5sl3iryXZnRFk4+TxOW33RSJ4mwZih1WZXP41oDAZwLbr8cAKoUb+Ho
yzJj1oDlS/N4scHS0d0pM4AvZUZ/DKYv/1m856lGcFtl/MrJpjLYAP77mv54/bOosSR0r3TKL9BO
rnsp7DZAWl5T38mIH+m5ynO8rv+z0FePbwGoc/sVIxnJxm61clF6dwDkgXGKsRT19w/RpXK3u9yu
zK+wHNY7/aQoAIZcCib3X1fqsiwd3fUvhQagvh4fCwAYCCZAsG+nO2oNoDWUVdnh9pIEALZaF+Dm
5m4ov5fNBQABQAAQAAQAAUAAEAAEAAFAAOBKCC9D6NtGNFD7I0hPvgYEANQBUCsAoA6AWgEAdQDU
CgCoA6AWQk8Q/UD4TnXyNSAAoA6AWgEAdQDUCgCoA6BWAEAdALUCAOoAqBUAUAdArQCAOgBqBQDU
AVArAKAOgFoBAHUA1AoAqAOgVgBAHQC1AgDqAKj1/G2w9drZnurka0AAQB1AUFBQEKX+Abl8DOP5
YSWMAAAAAElFTkSuQmCC
###__QUOTA_BIN_END__###

###__QUOTA_BIN_BEGIN:assets/icon_64.rgba__###
AAAA/wICAv8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8E
BAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQE
BP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE
/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/
BAQE/wQEBP8EBAT/BAQE/wQEBP8CAgL/AAAA/wICAv8mJib/KCgo/ycnJ/8nJyf/Jycn/ycnJ/8n
Jyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycn
J/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn
/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/
Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8oKCj/JiYm/wICAv8E
BAT/KCgo/wcHB/8CAgL/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMD
A/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD
/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/
AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8D
AwP/AwMD/wMDA/8CAgL/BwcH/ygoKP8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQE
BP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE
/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/
Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wEBAf8BAQH/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8n
Jyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/BAQE/wICAv8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/wQEBP8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC
/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wcHB/8ODg7/Dw8P/w0NDf8FBQX/AAAA/wAAAP8AAAD/
AAAA/wAAAP8DAwP/AQEB/wAAAP8ICAj/EBAQ/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycn
J/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP8AAAD/DAwM/0VFRf+AgID/rq6u/8rKyv/e3t7/
7u7u//Pz8//v7+//39/f/8fHx/+ioqL/dHR0/zc3N/8FBQX/AAAA/wMDA/8AAAD/oqKi/+3t7f8M
DAz/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/wAAAP8hISH/
kJCQ/+bm5v///////v7+//7+/v/+/v7///////v7+//y8vL/9PT0//39/f///////v7+///////9
/f3/2dnZ/4GBgf8VFRX/BQUF/+Xl5f/19fX/Dg4O/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn
/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AQEB/wAAAP93d3f/9vb2///////9/f3//f39///////Ly8v/dnZ2/zw8PP8e
Hh7/EBAQ/xAQEP8gICD/QUFB/39/f//W1tb///////39/f//////5ubm/5WVlf/9/f3/7u7u/xAQ
EP8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wICAv+mpqb///////z8/P/5
+fn//////+jo6P9VVVX/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/BQUF/2Nj
Y//p6en///////z8/P/9/f3//////+7u7v8QEBD/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/
AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AgIC/wAAAP+Ojo7///////n5+f/8/Pz//////9zc3P8gICD/AAAA/wICAv8EBAT/AgIC/wEB
Af8BAQH/AQEB/wEBAf8DAwP/AwMD/wICAv8AAAD/Hx8f/9DQ0P//////+Pj4///////u7u7/EBAQ
/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP85OTn///////z8/P/9/f3///////7+
/v88PDz/AAAA/wUFBf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/BAQE
/wAAAP8XFxf/2tra////////////7u7u/xAQEP8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8D
AwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMD
A/8AAAD/nZ2d///////7+/v/+/v7//////+rq6v/AAAA/wQEBP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/z4+Pv/9/f3//////+7u7v8QEBD/
AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/9fX1////////f39//v7+///////ZGRk
/wAAAP8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wMDA/8AAAD/n5+f///////r6+v/EBAQ/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMD
A/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA
/xAQEP/t7e3///////39/f/8/Pz//////0JCQv8AAAD/AgIC/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/AAAA/zo6Ov//////7e3t/xAQEP8A
AAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8QEBD/7e3t///////9/f3//Pz8//////9OTk7/
AAAA/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8EBAT/2tra//Ly8v8ODg7/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
CAgI/97e3v///////f39//v7+///////hoaG/wAAAP8EBAT/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/AAAA/66urv/9/f3/DQ0N/wAA
AP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP+zs7P///////v7+//9/f3//////+Pj4/8S
EhL/AAAA/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AQEB/wAAAP9ISEj/gICA/wYGBv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8A
AAD/ZGRk///////6+vr///////z8/P//////qqqq/wAAAP8AAAD/BAQE/wEBAf8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wwMDP/a2tr///////z8/P///////Pz8////
//+7u7v/HBwc/wAAAP8BAQH/AwMD/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wICAv8EBAT/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wIC
Av8AAAD/SUlJ///////9/f3//Pz8///////8/Pz//////+/v7/9/f3//FhYW/wAAAP8AAAD/AAAA
/wMDA/8DAwP/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP9eXl7///////7+/v/6+vr//v7+
//z8/P/9/f3//////+/v7/+fn5//RERE/wkJCf8AAAD/AAAA/wAAAP8AAAD/AwMD/wMDA/8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8DAwP/AAAA/0ZGRv/k5OT///////39/f/7+/v/+/v7//v7+//+/v7//v7+///////k5OT/
oqKi/15eXv8iIiL/AQEB/wAAAP8AAAD/AAAA/wMDA/8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8AAAD/EhIS/42Njf/z8/P/
//////7+/v/9/f3/+fn5//j4+P/8/Pz///////7+/v//////+fn5/87Ozv+QkJD/RUVF/wkJCf8A
AAD/AAAA/wMDA/8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AgIC/wEBAf8AAAD/Gxsb/3x8fP/X19f///////7+/v/+/v7///////r6+v/3
9/f/+fn5//7+/v///////v7+///////h4eH/iYmJ/yIiIv8AAAD/AQEB/wICAv8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AwMD/wAAAP8A
AAD/BQUF/zg4OP+BgYH/wcHB//Pz8////////v7+///////9/f3/+Pj4//n5+f/9/f3//v7+////
///29vb/k5OT/xMTE/8AAAD/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AwMD/wAAAP8AAAD/AAAA/wAAAP8YGBj/UFBQ/5KS
kv/W1tb//f39///////+/v7/+/v7//v7+//7+/v//f39///////m5ub/RkZG/wAAAP8DAwP/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AgIC/wQEBP8BAQH/AAAA/wAAAP8AAAD/AwMD/zIyMv+JiYn/5OTk///////9/f3//Pz8
//7+/v/6+vr//v7+//7+/v9dXV3/AAAA/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8DAwP/AwMD
/wAAAP8AAAD/AAAA/wsLC/9qamr/5ubm///////7+/v///////z8/P/9/f3/+/v7/z4+Pv8AAAD/
AgIC/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8D
AwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8QEBD/CAgI/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wMDA/8BAQH/AAAA/xMTE/+vr6//
//////z8/P//////+/v7///////Ozs7/BQUF/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8LCwv/7+/v
/4yMjP8AAAD/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AQEB/wQEBP8AAAD/AAAA/6enp////////Pz8///////7+/v//////1VVVf8A
AAD/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMD
A/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wEBAf8AAAD/DQ0N//v7+//FxcX/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP8S
EhL/5eXl///////9/f3/+/v7//////+kpKT/AAAA/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/w8PD//w8PD/
9PT0/xoaGv8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/4uLi///////+/v7//z8/P//////0tLS/wEB
Af8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD
/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AQEB/wAAAP8QEBD/6+vr//////9oaGj/AAAA/wMDA/8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/wAA
AP9YWFj///////v7+//9/f3//////+rq6v8ODg7/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/EBAQ/+zs7P//
////0tLS/wcHB/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8AAAD/T09P///////8/Pz//f39///////t7e3/EBAQ
/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/
Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8BAQH/AAAA/xAQEP/u7u7///////////94eHj/AAAA/wUFBf8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/AAAA
/2dnZ///////+/v7//39/f//////29vb/wYGBv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8QEBD/7u7u////
///+/v7/+fn5/z8/P/8AAAD/BQUF/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/wAAAP+mpqb///////v7+//7+/v//////6+vr/8AAAD/
AgIC/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8n
Jyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wEBAf8AAAD/EBAQ/+7u7v//////+/v7///////p6en/MzMz/wAAAP8EBAT/AgIC
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/BAQE/wAAAP8uLi7/
9/f3///////+/v7/+vr6//////9aWlr/AAAA/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xAQEP/u7u7/////
//39/f/7+/v//f39//Ly8v9XV1f/AAAA/wEBAf8CAgL/AwMD/wICAv8AAAD/AAAA/wAAAP8AAAD/
AAAA/wEBAf8DAwP/BAQE/wAAAP8LCwv/xsbG///////8/Pz/+vr6///////IyMj/AwMD/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycn
J/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AQEB/wAAAP8QEBD/7u7u///////z8/P/7+/v///////+/v7//////6qqqv8qKir/
AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/AgIC/wAAAP8AAAD/AQEB/wAAAP8mJib/ysrK///////6
+vr/+vr6///////o6Oj/Kioq/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/EBAQ/+jo6P//////
mJiY/xUVFf+pqan/+/v7//7+/v//////+Pj4/7Gxsf9dXV3/JiYm/wcHB/8AAAD/AAAA/wAAAP8A
AAD/Dg4O/z09Pf+YmJj/9PT0//7+/v/6+vr//f39///////Q0ND/KCgo/wAAAP8CAgL/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn
/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8BAQH/AAAA/w8PD//w8PD//f39/yoqKv8AAAD/AAAA/ysrK/+SkpL/4eHh///////+
/v7///////7+/v/l5eX/ycnJ/7y8vP+7u7v/ysrK/+rq6v///////v7+//7+/v/+/v7//////+Hh
4f9zc3P/CAgI/wAAAP8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8JCQn/vLy8/4WFhf8A
AAD/BAQE/wICAv8AAAD/AAAA/wsLC/9DQ0P/hISE/7m5uf/i4uL//Pz8///////+/v7//v7+//7+
/v//////+Pj4/+Xl5f/Hx8f/k5OT/0lJSf8JCQn/AAAA/wICAv8CAgL/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/
BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8AAAD/AgIC/wMDA/8AAAD/AAAA/wAA
AP8AAAD/BwcH/xwcHP8vLy//Ozs7/z8/P/89PT3/MjIy/yMjI/8NDQ3/AAAA/wAAAP8AAAD/AAAA
/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wQEBP8GBgb/BgYG/wQE
BP8EBAT/BAQE/wQEBP8EBAT/BQUF/wcHB/8ICAj/BgYG/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wUFBf8ICAj/BwcH/wUFBf8EBAT/BAQE/wQEBP8EBAT/BAQE/wICAv8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8E
BAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP8/Pz//h4eH/3x8fP9+fn7/fn5+
/35+fv9+fn7/fn5+/35+fv9+fn7/fn5+/35+fv9+fn7/fn5+/35+fv9+fn7/fn5+/35+fv9+fn7/
fn5+/35+fv9+fn7/fn5+/35+fv9+fn7/fn5+/35+fv9+fn7/fn5+/3x8fP+Hh4f/Pz8//wAAAP8C
AgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQE
BP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wQEBP8AAAD/f39////////6+vr/////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////
///////////////6+vr//////39/f/8AAAD/BAQE/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/3V1df/7+/v/5ubm/+rq6v/q6ur/
6urq/+rq6v/q6ur/6urq/+rq6v/q6ur/6urq/+rq6v/q6ur/6urq/+rq6v/q6ur/6urq/+rq6v/q
6ur/6urq/+rq6v/q6ur/6urq/+rq6v/q6ur/6urq/+rq6v/q6ur/5ubm//v7+/91dXX/AAAA/wQE
BP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE
/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8ICAj/ERER/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8Q
EBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQ
EP8QEBD/EBAQ/xAQEP8RERH/CAgI/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/
BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEB
Af8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB
/wEBAf8BAQH/AQEB/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8E
BAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA
/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8A
AAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQE
BP8oKCj/BwcH/wICAv8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD
/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/
AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8D
AwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMD
A/8DAwP/AwMD/wICAv8HBwf/KCgo/wQEBP8CAgL/JiYm/ygoKP8nJyf/Jycn/ycnJ/8nJyf/Jycn
/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/
Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8n
Jyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycn
J/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/KCgo/yYmJv8CAgL/AAAA
/wICAv8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/
BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8E
BAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQE
BP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE
/wQEBP8EBAT/BAQE/wQEBP8CAgL/AAAA/w==
###__QUOTA_BIN_END__###

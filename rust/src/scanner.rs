// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::treemap::category_name;
use rayon::prelude::*;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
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
    pub size: u64,
    pub file_count: u32,
    pub dir_count: u32,
    pub(crate) name_chunk: u16,
    pub(crate) name_len: u16,
    pub(crate) name_off: u32,
    pub(crate) children_start: u32,
    pub(crate) children_len: u32,
}

impl FsNode {
    #[inline]
    pub fn has_children(&self) -> bool {
        self.children_len > 0
    }
}

#[inline]
fn ext_from_name(name: &str) -> &str {
    match name.rfind('.') {
        Some(idx) if idx > 0 && idx + 1 < name.len() => &name[idx + 1..],
        _ => "",
    }
}

#[derive(Clone, Debug)]
pub struct ExtensionStat {
    pub ext: Box<str>,
    pub category: &'static str,
    pub file_count: u32,
    pub total_bytes: u64,
}

#[derive(Clone, Debug)]
pub struct ScanReport {
    pub root: PathBuf,
    pub nodes: Vec<FsNode>,
    pub(crate) name_chunks: Vec<String>,
    pub(crate) children_arena: Vec<u32>,
    pub largest_files: Vec<u32>,
    pub extensions: Vec<ExtensionStat>,
    pub total_bytes: u64,
    pub total_files: u64,
    pub total_dirs: u64,
    pub skipped_entries: u64,
    pub duration_ms: u64,
    pub scan_engine: &'static str,
    pub cancelled: bool,
}

impl ScanReport {
    #[inline]
    pub fn node_name(&self, id: u32) -> &str {
        let Some(node) = self.nodes.get(id as usize) else {
            return "";
        };
        let Some(chunk) = self.name_chunks.get(node.name_chunk as usize) else {
            return "";
        };
        let start = node.name_off as usize;
        let end = start.saturating_add(node.name_len as usize);
        chunk.get(start..end).unwrap_or("")
    }

    #[inline]
    pub fn node_ext(&self, id: u32) -> &str {
        let Some(node) = self.nodes.get(id as usize) else {
            return "";
        };
        if node.is_dir {
            return "";
        }
        ext_from_name(self.node_name(id))
    }

    #[inline]
    pub fn node_children(&self, id: u32) -> &[u32] {
        let Some(node) = self.nodes.get(id as usize) else {
            return &[];
        };
        let start = node.children_start as usize;
        let end = start.saturating_add(node.children_len as usize);
        self.children_arena.get(start..end).unwrap_or(&[])
    }

    pub fn node_path(&self, mut id: u32) -> PathBuf {
        let mut parts: Vec<&str> = Vec::new();
        while let Some(node) = self.nodes.get(id as usize) {
            if node.parent == NO_PARENT {
                break;
            }
            parts.push(self.node_name(id));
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
            parts.push(self.node_name(id));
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

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CleanupKind {
    Suggestions,
    Developer,
    OldFiles,
    SimilarNames,
    EmptyFolders,
    Downloads,
    Backups,
    Caches,
    Logs,
}

impl CleanupKind {
    pub const ALL: [Self; 9] = [
        Self::Suggestions, Self::Developer, Self::Downloads, Self::Backups, Self::Caches, Self::Logs,
        Self::OldFiles, Self::SimilarNames, Self::EmptyFolders,
    ];

    pub fn label(self) -> &'static str {
        match self {
            Self::Suggestions => "Cleanup suggestions",
            Self::Developer => "Developer cleanup",
            Self::OldFiles => "Old files",
            Self::SimilarNames => "Similar filenames",
            Self::EmptyFolders => "Empty folders",
            Self::Downloads => "Downloads & installers",
            Self::Backups => "Backups & archives",
            Self::Caches => "App & game caches",
            Self::Logs => "Logs & reports",
        }
    }
}

pub struct CleanupRow {
    pub id: u32,
    pub reason: String,
}

pub struct CleanupResult {
    pub rows: Vec<CleanupRow>,
    pub bytes: u64,
    pub unreadable: usize,
}

fn cleanup_allowed(path: &Path) -> bool {
    cleanup_allowed_with_install_cache(path, false)
}

fn cleanup_allowed_with_install_cache(path: &Path, allow_install_cache: bool) -> bool {
    if is_protected_system_path(path).is_some() {
        return false;
    }
    !path.components().any(|part| {
        let name = part.as_os_str().to_string_lossy();
        if allow_install_cache && (name.eq_ignore_ascii_case("program files") || name.eq_ignore_ascii_case("program files (x86)")) {
            return false;
        }
        ["windows", "program files", "program files (x86)", "programdata", "$recycle.bin",
            "system volume information", ".git", ".svn", ".hg"].iter()
            .any(|protected| name.eq_ignore_ascii_case(protected))
    })
}

fn has_named_child(report: &ScanReport, id: u32, names: &[&str]) -> bool {
    report.node_children(id).iter().any(|&child| {
        names.iter().any(|name| report.node_name(child).eq_ignore_ascii_case(name))
    })
}

fn ancestor_named(report: &ScanReport, mut id: u32, name: &str) -> bool {
    while let Some(node) = report.nodes.get(id as usize) {
        if report.node_name(id).eq_ignore_ascii_case(name) {
            return true;
        }
        id = node.parent;
    }
    false
}

fn cleanup_reason(report: &ScanReport, id: u32, kind: CleanupKind) -> Option<&'static str> {
    let node = &report.nodes[id as usize];
    let name = report.node_name(id);
    let name = name.to_ascii_lowercase();
    let parent = report.node_name(node.parent).to_ascii_lowercase();
    if kind == CleanupKind::Developer {
        if !node.is_dir {
            return None;
        }
        return match name.as_str() {
            "node_modules" => Some("Installed Node dependencies"),
            ".gradle" if has_named_child(report, node.parent, &["gradlew", "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"]) => Some("Gradle project cache"),
            "caches" if parent == ".gradle" => Some("Gradle dependency cache"),
            "target" if has_named_child(report, node.parent, &["Cargo.toml"]) => Some("Rust build artifacts"),
            "target" if has_named_child(report, node.parent, &["pom.xml"]) => Some("Maven build output"),
            "dist" | ".turbo" | ".nuxt" | ".svelte-kit" if has_named_child(report, node.parent, &["package.json"]) => Some("JavaScript build output"),
            "_cacache" if parent == ".npm" || parent == "npm-cache" => Some("npm package cache"),
            "cache" if parent == "registry" && ancestor_named(report, node.parent, ".cargo") => Some("Cargo package cache"),
            "build" | "cmake-build-debug" | "cmake-build-release" if has_named_child(report, node.parent, &["CMakeLists.txt"]) => Some("CMake build output"),
            "build" if has_named_child(report, node.parent, &["build.gradle", "build.gradle.kts"]) => Some("Gradle build artifacts"),
            ".next" if has_named_child(report, node.parent, &["package.json"]) => Some("Next.js build output"),
            "__pycache__" | ".pytest_cache" | ".mypy_cache" | ".ruff_cache" => Some("Python cache"),
            _ => None,
        };
    }
    let ext = report.node_ext(id).to_ascii_lowercase();
    match kind {
        CleanupKind::Downloads => {
            return (!node.is_dir && ancestor_named(report, node.parent, "Downloads"))
                .then_some("Downloaded file; review before deleting");
        }
        CleanupKind::Backups => {
            return if node.is_dir { None } else if matches!(ext.as_str(),
                "bak" | "backup" | "old" | "orig" | "bkp") {
                Some("Backup or older copy; review")
            } else if matches!(ext.as_str(), "zip" | "7z" | "rar" | "tar" | "gz" | "iso" | "img") {
                Some("Archive or disk image; review")
            } else { None };
        }
        CleanupKind::Caches => {
            if !node.is_dir { return None; }
            return if matches!(name.as_str(), "cache" | "code cache" | "gpucache" | "shadercache" | "dawncache" | "grshadercache" | "d3dscache")
                && (ancestor_named(report, node.parent, "AppData") || ancestor_named(report, node.parent, "steamapps")) {
                Some("Application or game cache")
            } else if name == "downloading" && parent == "steamapps" {
                Some("Steam download staging; review")
            } else if name == "webcache" && ancestor_named(report, node.parent, "AppData") {
                Some("Application web cache")
            } else { None };
        }
        CleanupKind::Logs => {
            return if !node.is_dir && (matches!(ext.as_str(), "log" | "dmp" | "mdmp" | "etl")
                || (matches!(parent.as_str(), "logs" | "crashreports" | "crash-reports")
                    && matches!(ext.as_str(), "txt" | "json" | "gz"))) {
                Some("Log or diagnostic report; review")
            } else { None };
        }
        _ => {}
    }
    if node.is_dir {
        return match name.as_str() {
            "cache" | "code cache" | "gpucache" if parent == "default" || parent == "profile 1" || parent == "electron" => Some("Application cache"),
            "crashdumps" if parent == "local" => Some("Crash dumps"),
            "temp" if parent == "local" => Some("Temporary files"),
            _ => None,
        };
    }
    if ["tmp", "temp", "dmp", "mdmp"].iter().any(|e| ext.eq_ignore_ascii_case(e)) {
        return Some(if ext.eq_ignore_ascii_case("dmp") || ext.eq_ignore_ascii_case("mdmp") { "Crash dump" } else { "Temporary file" });
    }
    if ancestor_named(report, node.parent, "Downloads") && (ext.eq_ignore_ascii_case("msi") || ext.eq_ignore_ascii_case("msix")
        || (ext.eq_ignore_ascii_case("exe") && (name.contains("setup") || name.contains("install")))) {
        return Some("Downloaded installer");
    }
    None
}

fn numbered_copy_base(name: &str) -> Option<String> {
    let (stem, extension) = match name.rsplit_once('.') {
        Some((stem, ext)) if !stem.is_empty() => (stem, Some(ext)),
        _ => (name, None),
    };
    let stem = stem.strip_suffix(')')?;
    let (base, count) = stem.rsplit_once(" (")?;
    if base.is_empty() || count.is_empty() || !count.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    Some(match extension {
        Some(ext) => format!("{base}.{ext}"),
        None => base.to_owned(),
    }.to_ascii_lowercase())
}

pub fn is_empty_cleanup_directory(path: &Path) -> std::io::Result<bool> {
    let meta = std::fs::symlink_metadata(path)?;
    if !meta.is_dir() || meta.file_type().is_symlink() {
        return Ok(false);
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if meta.file_attributes() & 0x400 != 0 {
            return Ok(false);
        }
    }
    match std::fs::read_dir(path)?.next() {
        None => Ok(true),
        Some(Ok(_)) => Ok(false),
        Some(Err(error)) => Err(error),
    }
}

pub fn find_cleanup_candidates(
    report: &ScanReport,
    kind: CleanupKind,
    min_bytes: u64,
    min_days: u32,
    cancelled: &AtomicBool,
) -> Option<CleanupResult> {
    let mut rows = Vec::new();
    let mut unreadable = 0;
    match kind {
        CleanupKind::Suggestions | CleanupKind::Developer | CleanupKind::Downloads | CleanupKind::Backups | CleanupKind::Caches | CleanupKind::Logs => {
            // A selected directory includes its descendants, so never list both.
            let mut stack = Vec::new();
            stack.extend_from_slice(report.node_children(0));
            while let Some(id) = stack.pop() {
                if cancelled.load(Ordering::Relaxed) { return None; }
                let node = &report.nodes[id as usize];
                if node.parent == NO_PARENT || node.size < min_bytes { continue; }
                if let Some(reason) = cleanup_reason(report, id, kind) {
                    let steam_cache = kind == CleanupKind::Caches
                        && node.is_dir
                        && report.node_name(node.parent).eq_ignore_ascii_case("steamapps")
                        && ancestor_named(report, node.parent, "Steam")
                        && ["shadercache", "downloading"].iter().any(|name| report.node_name(id).eq_ignore_ascii_case(name));
                    if cleanup_allowed_with_install_cache(&report.node_path(id), steam_cache) {
                        rows.push(CleanupRow { id, reason: reason.into() });
                        continue;
                    }
                }
                if node.is_dir { stack.extend_from_slice(report.node_children(id)); }
            }
        }
        CleanupKind::SimilarNames => {
            // Index only parents that contain numbered copies, and inspect each parent once.
            let mut parents: HashMap<u32, Vec<(u32, String)>> = HashMap::new();
            for &id in &report.largest_files {
                if cancelled.load(Ordering::Relaxed) { return None; }
                let node = &report.nodes[id as usize];
                if node.parent != NO_PARENT && node.size >= min_bytes {
                    if let Some(base) = numbered_copy_base(report.node_name(id)) {
                        parents.entry(node.parent).or_default().push((id, base));
                    }
                }
            }
            for (parent, copies) in parents {
                if cancelled.load(Ordering::Relaxed) { return None; }
                let originals: std::collections::HashSet<_> = report.node_children(parent).iter()
                    .filter(|&&id| !report.nodes[id as usize].is_dir)
                    .map(|&id| report.node_name(id).to_ascii_lowercase()).collect();
                let mut counts = HashMap::new();
                for (_, base) in &copies {
                    *counts.entry(base.clone()).or_insert(0usize) += 1;
                }
                for (id, base) in copies {
                    if (originals.contains(&base) || counts[&base] > 1) && cleanup_allowed(&report.node_path(id)) {
                        rows.push(CleanupRow { id, reason: "Numbered copy; compare contents".into() });
                    }
                }
            }
        }
        CleanupKind::OldFiles => {
            let now = std::time::SystemTime::now();
            for &id in &report.largest_files {
                if cancelled.load(Ordering::Relaxed) { return None; }
                let node = &report.nodes[id as usize];
                if node.size < min_bytes { continue; }
                if node.parent == NO_PARENT { continue; }
                let path = report.node_path(id);
                if !cleanup_allowed(&path) { continue; }
                match std::fs::symlink_metadata(&path).and_then(|m| {
                    if !m.is_file() || m.file_type().is_symlink() {
                        return Err(std::io::Error::other("File changed"));
                    }
                    m.modified()
                }) {
                    Ok(modified) => {
                        if let Ok(age) = now.duration_since(modified) {
                            let days = age.as_secs() / 86400;
                            if days >= min_days as u64 {
                                rows.push(CleanupRow { id, reason: format!("Modified {days} days ago") });
                            }
                        }
                    }
                    Err(_) => unreadable += 1,
                }
            }
        }
        CleanupKind::EmptyFolders => {
            for (id, node) in report.nodes.iter().enumerate().skip(1) {
                if cancelled.load(Ordering::Relaxed) { return None; }
                if !node.is_dir || node.parent == NO_PARENT || node.has_children() { continue; }
                let path = report.node_path(id as u32);
                if !cleanup_allowed(&path) { continue; }
                match is_empty_cleanup_directory(&path) {
                    Ok(true) => rows.push(CleanupRow { id: id as u32, reason: "Empty folder".into() }),
                    Ok(false) => {},
                    Err(_) => unreadable += 1,
                }
            }
        }
    }
    rows.sort_unstable_by_key(|row| (std::cmp::Reverse(report.nodes[row.id as usize].size), row.id));
    let bytes = rows.iter().map(|row| report.nodes[row.id as usize].size).sum();
    Some(CleanupResult { rows, bytes, unreadable })
}

#[derive(Clone, Copy)]
pub enum ScanPhase {
    Enumerating,
    ReadingMft,
    BuildingTree,
    Indexing,
}

pub struct ScanCounters {
    phase: AtomicU32,
    pub mft_records: AtomicU64,
    pub mft_total: AtomicU64,
    pub files: AtomicU64,
    pub dirs: AtomicU64,
    pub bytes: AtomicU64,
    pub cancel: AtomicBool,
    pub(crate) tree_ready_ms: AtomicU64,
    pub(crate) directory_walk_ms: AtomicU64,
}

impl ScanCounters {
    pub fn new() -> Self {
        Self {
            phase: AtomicU32::new(0),
            mft_records: AtomicU64::new(0),
            mft_total: AtomicU64::new(0),
            files: AtomicU64::new(0),
            dirs: AtomicU64::new(0),
            bytes: AtomicU64::new(0),
            cancel: AtomicBool::new(false),
            tree_ready_ms: AtomicU64::new(0),
            directory_walk_ms: AtomicU64::new(0),
        }
    }

    fn set_phase(&self, phase: ScanPhase) {
        self.phase.store(phase as u32, Ordering::Relaxed);
    }

    pub fn phase(&self) -> ScanPhase {
        match self.phase.load(Ordering::Relaxed) {
            1 => ScanPhase::ReadingMft,
            2 => ScanPhase::BuildingTree,
            3 => ScanPhase::Indexing,
            _ => ScanPhase::Enumerating,
        }
    }

    fn record_files(&self, count: usize, bytes: u64) {
        if count != 0 {
            self.files.fetch_add(count as u64, Ordering::Relaxed);
            self.bytes.fetch_add(bytes, Ordering::Relaxed);
        }
    }

    #[inline]
    pub fn request_cancel(&self) {
        self.cancel.store(true, Ordering::Relaxed);
    }

    #[inline]
    pub fn is_cancelled(&self) -> bool {
        self.cancel.load(Ordering::Relaxed)
    }
}

pub fn is_protected_system_path(path: &Path) -> Option<&'static str> {
    let normalized = path
        .to_string_lossy()
        .replace('/', "\\")
        .to_ascii_lowercase();
    let trimmed = normalized.trim_end_matches('\\');

    if trimmed.len() <= 3 && trimmed.ends_with(':') {
        return Some("Drive root directory");
    }

    let rooted = trimmed.trim_start_matches('\\');
    let drive_relative = rooted.split_once(":\\").map_or(rooted, |(_, tail)| tail);
    let top = drive_relative.split('\\').next().unwrap_or("");
    if matches!(drive_relative, "program files" | "program files (x86)" | "programdata") {
        return Some("Windows application directory");
    }
    if matches!(top, "windows" | "boot" | "efi" | "recovery" | "system volume information" | "$recycle.bin" | "$extend" | "$winreagent" | "config.msi") {
        return Some("Protected Windows system directory");
    }

    let protected_segments = [
        ("\\windows\\system32", "Windows System32 directory"),
        ("\\windows\\syswow64", "Windows SysWOW64 directory"),
        ("\\windows\\winsxs", "Windows WinSxS component store"),
        ("\\windows\\boot", "Windows Boot files"),
        ("\\windows\\servicing", "Windows Servicing store"),
        ("\\windows\\softwaredistribution", "Windows Update files"),
        ("\\program files\\windowsapps", "WindowsApps system directory"),
        ("\\system volume information", "System Volume Information"),
        ("\\$recycle.bin", "System Recycle Bin folder"),
        ("\\boot\\bcd", "Boot Configuration Data"),
    ];
    for (seg, reason) in protected_segments {
        if trimmed.match_indices(seg).any(|(start, _)| {
            let end = start + seg.len();
            end == trimmed.len() || trimmed.as_bytes()[end] == b'\\'
        }) {
            return Some(reason);
        }
    }

    if let Some(name) = path.file_name().and_then(|n| n.to_str()) {
        let lower = name.to_ascii_lowercase();
        if matches!(
            lower.as_str(),
            "pagefile.sys"
                | "hiberfil.sys"
                | "swapfile.sys"
                | "bootmgr"
                | "bootnxt"
                | "ntldr"
                | "$mft" | "$mftmirr" | "$logfile" | "$bitmap" | "$boot" | "$badclus"
                | "$secure" | "$upcase" | "$volume" | "$attrdef" | "$extend"
                | "dumpstack.log.tmp" | "dumpstack.log"
        ) {
            return Some("Critical Windows system file");
        }
        if lower == "windows" && trimmed.ends_with(":\\windows") {
            return Some("Windows OS root folder");
        }
    }
    None
}

#[inline]
fn push_u16_to_string(dst: &mut String, slice: &[u16]) -> (u32, u16) {
    let off = dst.len().min(u32::MAX as usize) as u32;
    let ascii_prefix = slice.iter().position(|&c| c >= 0x80).unwrap_or(slice.len());
    if ascii_prefix != 0 {
        let vec = unsafe { dst.as_mut_vec() };
        vec.reserve(slice.len());
        vec.extend(slice[..ascii_prefix].iter().map(|&c| c as u8));
    }
    for ch in std::char::decode_utf16(slice[ascii_prefix..].iter().copied()) {
        dst.push(ch.unwrap_or(char::REPLACEMENT_CHARACTER));
    }
    let len = (dst.len().saturating_sub(off as usize)).min(u16::MAX as usize) as u16;
    (off, len)
}

#[derive(Clone, Copy)]
struct RawFile {
    name_off: u32,
    name_len: u16,
    size: u64,
}

struct RawDirTree {
    name_off: u32,
    name_len: u16,
    dir_names: String,
    files: Vec<RawFile>,
    subdirs: Vec<RawDirTree>,
    skipped: u64,
    size: u64,
    sorted_children: Vec<u32>,
}

impl RawDirTree {
    #[inline]
    fn empty(name_off: u32, name_len: u16, skipped: u64) -> Self {
        Self {
            name_off,
            name_len,
            dir_names: String::new(),
            files: Vec::new(),
            subdirs: Vec::new(),
            skipped,
            size: 0,
            sorted_children: Vec::new(),
        }
    }
}

#[cfg(windows)]
mod win_fast {
    use super::{push_u16_to_string, RawDirTree, RawFile, ScanCounters};
    use rayon::prelude::*;
    use std::cell::RefCell;
    use std::os::windows::ffi::OsStrExt;
    use std::path::Path;
    use std::sync::atomic::Ordering;

    const INVALID_HANDLE_VALUE: isize = -1;
    const FILE_LIST_DIRECTORY: u32 = 0x0001;
    const SYNCHRONIZE: u32 = 0x0010_0000;
    const FILE_SHARE_ALL: u32 = 0x1 | 0x2 | 0x4;
    const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x400;
    const FIND_EX_INFO_BASIC: i32 = 1;
    const FIND_EX_SEARCH_NAME_MATCH: i32 = 0;
    const FIND_FIRST_EX_LARGE_FETCH: u32 = 2;
    const FILE_DIRECTORY_INFORMATION_CLASS: i32 = 1;
    const STATUS_NO_MORE_FILES: i32 = 0x8000_0006u32 as i32;
    const OBJ_CASE_INSENSITIVE: u32 = 0x0000_0040;
    const FILE_DIRECTORY_FILE: u32 = 0x0000_0001;
    const FILE_SYNCHRONOUS_IO_NONALERT: u32 = 0x0000_0020;
    const FILE_OPEN_FOR_BACKUP_INTENT: u32 = 0x0000_4000;
    const FILE_OPEN_REPARSE_POINT: u32 = 0x0020_0000;
    const DRIVE_FIXED: u32 = 3;
    const DRIVE_REMOVABLE: u32 = 2;
    const DRIVE_REMOTE: u32 = 4;

    #[repr(C)]
    struct FileTime {
        low: u32,
        high: u32,
    }

    #[repr(C)]
    #[allow(dead_code)]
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

    #[repr(C)]
    struct IoStatusBlock {
        #[allow(dead_code)]
        status: usize,
        information: usize,
    }

    #[repr(C)]
    struct UnicodeString {
        length: u16,
        maximum_length: u16,
        buffer: *const u16,
    }

    #[repr(C)]
    struct ObjectAttributes {
        length: u32,
        root_directory: isize,
        object_name: *const UnicodeString,
        attributes: u32,
        security_descriptor: *const std::ffi::c_void,
        security_quality_of_service: *const std::ffi::c_void,
    }

    #[repr(C)]
    struct FileDirectoryInformation {
        next_entry_offset: u32,
        #[allow(dead_code)]
        file_index: u32,
        #[allow(dead_code)]
        creation_time: i64,
        #[allow(dead_code)]
        last_access_time: i64,
        #[allow(dead_code)]
        last_write_time: i64,
        #[allow(dead_code)]
        change_time: i64,
        end_of_file: i64,
        #[allow(dead_code)]
        allocation_size: i64,
        file_attributes: u32,
        file_name_length: u32,
        file_name: [u16; 1],
    }

    #[link(name = "ntdll")]
    extern "system" {
        fn NtOpenFile(
            file_handle: *mut isize,
            desired_access: u32,
            object_attributes: *const ObjectAttributes,
            io_status_block: *mut IoStatusBlock,
            share_access: u32,
            open_options: u32,
        ) -> i32;
        fn NtQueryDirectoryFile(
            file_handle: isize,
            event: isize,
            apc_routine: *const std::ffi::c_void,
            apc_context: *mut std::ffi::c_void,
            io_status_block: *mut IoStatusBlock,
            file_information: *mut std::ffi::c_void,
            length: u32,
            file_information_class: i32,
            return_single_entry: u8,
            file_name: *const std::ffi::c_void,
            restart_scan: u8,
        ) -> i32;
    }

    extern "system" {
        fn CloseHandle(h_object: isize) -> i32;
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
        fn GetFullPathNameW(
            lp_file_name: *const u16,
            n_buffer_length: u32,
            lp_buffer: *mut u16,
            lp_file_part: *mut *mut u16,
        ) -> u32;
        fn GetLogicalDrives() -> u32;
        fn GetDriveTypeW(lp_root_path_name: *const u16) -> u32;
        fn GetDiskFreeSpaceExW(
            lp_directory_name: *const u16,
            lp_free_bytes_available_to_caller: *mut u64,
            lp_total_number_of_bytes: *mut u64,
            lp_total_number_of_free_bytes: *mut u64,
        ) -> i32;
    }

    struct HandleGuard(isize);
    impl Drop for HandleGuard {
        fn drop(&mut self) {
            if self.0 != INVALID_HANDLE_VALUE && self.0 != 0 {
                unsafe {
                    CloseHandle(self.0);
                }
            }
        }
    }

    thread_local! {
        // Reuse a 256 KiB aligned buffer so large directories need fewer kernel calls.
        static NT_DIR_BUF: RefCell<Vec<u64>> = RefCell::new(vec![0u64; 32_768]);
    }

    pub fn to_wide(s: &str) -> Vec<u16> {
        std::ffi::OsStr::new(s)
            .encode_wide()
            .chain(std::iter::once(0))
            .collect()
    }

    pub fn root_to_extended_wide(path: &Path) -> Vec<u16> {
        let mut src: Vec<u16> = path.as_os_str().encode_wide().collect();
        src.push(0);
        let mut buf = vec![0u16; 1024];
        let len = unsafe {
            GetFullPathNameW(
                src.as_ptr(),
                buf.len() as u32,
                buf.as_mut_ptr(),
                std::ptr::null_mut(),
            )
        } as usize;
        let full: &[u16] = if len > 0 && len < buf.len() {
            &buf[..len]
        } else {
            &src[..src.len().saturating_sub(1)]
        };

        let mut out = Vec::with_capacity(full.len() + 12);
        let has_ext = full.len() >= 4
            && full[0] == b'\\' as u16
            && full[1] == b'\\' as u16
            && full[2] == b'?' as u16
            && full[3] == b'\\' as u16;
        if has_ext {
            out.extend_from_slice(full);
        } else if full.len() >= 2 && full[0] == b'\\' as u16 && full[1] == b'\\' as u16 {
            out.extend_from_slice(&[
                b'\\' as u16,
                b'\\' as u16,
                b'?' as u16,
                b'\\' as u16,
                b'U' as u16,
                b'N' as u16,
                b'C' as u16,
                b'\\' as u16,
            ]);
            out.extend_from_slice(&full[2..]);
        } else {
            out.extend_from_slice(&[b'\\' as u16, b'\\' as u16, b'?' as u16, b'\\' as u16]);
            out.extend_from_slice(full);
        }
        for u in &mut out {
            if *u == b'/' as u16 {
                *u = b'\\' as u16;
            }
        }
        if out.last().copied() != Some(b'\\' as u16) {
            out.push(b'\\' as u16);
        }
        out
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

    struct NtDirEntries {
        names_utf8: String,
        files: Vec<RawFile>,
        dirs: Vec<(u32, u16, Vec<u16>)>,
        first_suffix: [u16; 260],
        first_len: usize,
        has_trailing_slash: bool,
        skipped: u64,
        bytes: u64,
    }

    fn enum_dir_handle_nt_paths(handle: isize, dir_nt_wide: &[u16], counters: &ScanCounters) -> Result<NtDirEntries, ()> {
        let base_len = dir_nt_wide.len();
        let has_trailing_slash = dir_nt_wide.last().copied() == Some(b'\\' as u16);
        let extra = usize::from(!has_trailing_slash);
        let mut out = NtDirEntries {
            names_utf8: String::new(),
            files: Vec::new(),
            dirs: Vec::new(),
            first_suffix: [0u16; 260],
            first_len: 0,
            has_trailing_slash,
            skipped: 0,
            bytes: 0,
        };
        let mut failed_first = false;

        NT_DIR_BUF.with(|cell| {
            let mut buf = cell.borrow_mut();
            let buf_bytes = buf.len() * std::mem::size_of::<u64>();
            let buf_ptr = buf.as_mut_ptr() as *mut u8;
            let mut query_bytes = buf_bytes.min(32 * 1024);
            let mut first_call = true;
            let mut reported_files = 0;
            let mut reported_bytes = 0;

            loop {
                if counters.is_cancelled() { break; }
                let mut iosb = IoStatusBlock {
                    status: 0,
                    information: 0,
                };
                let status = unsafe {
                    NtQueryDirectoryFile(
                        handle,
                        0,
                        std::ptr::null(),
                        std::ptr::null_mut(),
                        &mut iosb,
                        buf_ptr as *mut std::ffi::c_void,
                        query_bytes as u32,
                        FILE_DIRECTORY_INFORMATION_CLASS,
                        0,
                        std::ptr::null(),
                        if first_call { 1 } else { 0 },
                    )
                };

                if status == STATUS_NO_MORE_FILES {
                    break;
                }
                if status < 0 {
                    if first_call {
                        failed_first = true;
                    }
                    break;
                }
                first_call = false;
                if iosb.information == 0 {
                    break;
                }
                // Small directories avoid large kernel buffers; grow for dense listings.
                if iosb.information >= query_bytes / 2 {
                    query_bytes = buf_bytes;
                }

                let mut off = 0usize;
                loop {
                    if off + 64 > iosb.information {
                        break;
                    }
                    let info = unsafe { &*(buf_ptr.add(off) as *const FileDirectoryInformation) };
                    let name_chars = (info.file_name_length as usize) / 2;
                    let name_ptr = std::ptr::addr_of!(info.file_name) as *const u16;
                    let name_end = (name_ptr as usize)
                        .saturating_sub(buf_ptr as usize)
                        .saturating_add(name_chars * 2);
                    if name_end > iosb.information {
                        break;
                    }
                    let name_u16 = unsafe { std::slice::from_raw_parts(name_ptr, name_chars) };

                    if !is_dot_or_dotdot(name_u16) {
                        if (info.file_attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 {
                            out.skipped += 1;
                        } else {
                            let (utf8_off, utf8_len) =
                                push_u16_to_string(&mut out.names_utf8, name_u16);
                            if (info.file_attributes & FILE_ATTRIBUTE_DIRECTORY) != 0 {
                                if out.dirs.is_empty() && name_chars <= out.first_suffix.len() {
                                    out.first_suffix[..name_chars].copy_from_slice(name_u16);
                                    out.first_len = name_chars;
                                    out.dirs.push((utf8_off, utf8_len, Vec::new()));
                                } else {
                                    let mut child_nt =
                                        Vec::with_capacity(base_len + extra + name_chars);
                                    child_nt.extend_from_slice(dir_nt_wide);
                                    if !has_trailing_slash {
                                        child_nt.push(b'\\' as u16);
                                    }
                                    child_nt.extend_from_slice(name_u16);
                                    out.dirs.push((utf8_off, utf8_len, child_nt));
                                }
                            } else {
                                let size = info.end_of_file.max(0) as u64;
                                out.bytes += size;
                                out.files.push(RawFile {
                                    name_off: utf8_off,
                                    name_len: utf8_len,
                                    size,
                                });
                            }
                        }
                    }

                    if info.next_entry_offset == 0 {
                        break;
                    }
                    off += info.next_entry_offset as usize;
                }
                if out.files.len() - reported_files >= 512 {
                    counters.record_files(out.files.len() - reported_files, out.bytes - reported_bytes);
                    reported_files = out.files.len();
                    reported_bytes = out.bytes;
                }
            }
            counters.record_files(out.files.len() - reported_files, out.bytes - reported_bytes);
        });

        if failed_first {
            Err(())
        } else {
            Ok(out)
        }
    }

    #[inline]
    fn nt_open_dir_handle(nt_wide: &[u16]) -> Option<HandleGuard> {
        let byte_len = (nt_wide.len() * 2).min(u16::MAX as usize) as u16;
        let uni = UnicodeString {
            length: byte_len,
            maximum_length: byte_len,
            buffer: nt_wide.as_ptr(),
        };
        let oa = ObjectAttributes {
            length: std::mem::size_of::<ObjectAttributes>() as u32,
            root_directory: 0,
            object_name: &uni,
            attributes: OBJ_CASE_INSENSITIVE,
            security_descriptor: std::ptr::null(),
            security_quality_of_service: std::ptr::null(),
        };
        let mut handle: isize = 0;
        let mut iosb = IoStatusBlock {
            status: 0,
            information: 0,
        };
        let status = unsafe {
            NtOpenFile(
                &mut handle,
                FILE_LIST_DIRECTORY | SYNCHRONIZE,
                &oa,
                &mut iosb,
                FILE_SHARE_ALL,
                FILE_DIRECTORY_FILE
                    | FILE_SYNCHRONOUS_IO_NONALERT
                    | FILE_OPEN_FOR_BACKUP_INTENT
                    | FILE_OPEN_REPARSE_POINT,
            )
        };
        if status < 0 || handle == 0 || handle == INVALID_HANDLE_VALUE {
            None
        } else {
            Some(HandleGuard(handle))
        }
    }

    fn wide_to_nt_path(wide_ext: &[u16]) -> Option<Vec<u16>> {
        if wide_ext.len() < 6
            || wide_ext[0] != b'\\' as u16
            || wide_ext[1] != b'\\' as u16
            || wide_ext[2] != b'?' as u16
            || wide_ext[3] != b'\\' as u16
        {
            return None;
        }
        let mut nt = wide_ext.to_vec();
        nt[1] = b'?' as u16;
        let is_drive_root = nt.len() == 7 && nt[5] == b':' as u16 && nt[6] == b'\\' as u16;
        if !is_drive_root && nt.last().copied() == Some(b'\\' as u16) {
            nt.pop();
        }
        Some(nt)
    }

    fn finish_nt_dir(
        mut dir_nt_wide: Vec<u16>,
        mut entries: NtDirEntries,
        name_off: u32,
        name_len: u16,
        counters: &ScanCounters,
    ) -> RawDirTree {
        if let Some((_, _, first)) = entries.dirs.first_mut() {
            if entries.first_len > 0 {
                let mut f = std::mem::take(&mut dir_nt_wide);
                if !entries.has_trailing_slash {
                    f.push(b'\\' as u16);
                }
                f.extend_from_slice(&entries.first_suffix[..entries.first_len]);
                *first = f;
            }
        } else {
            drop(dir_nt_wide);
        }

        counters.dirs.fetch_add(1, Ordering::Relaxed);

        let subdirs: Vec<RawDirTree> = if entries.dirs.len() > 1 {
            entries
                .dirs
                .into_par_iter()
                .map(|(off, len, sub_nt)| scan_dir_nt_path(sub_nt, off, len, counters))
                .collect()
        } else {
            entries
                .dirs
                .into_iter()
                .map(|(off, len, sub_nt)| scan_dir_nt_path(sub_nt, off, len, counters))
                .collect()
        };

        let size = entries.bytes + subdirs.iter().map(|d| d.size).sum::<u64>();
        let count = subdirs.len() + entries.files.len();
        let sorted_children = if count >= 64 && count <= u32::MAX as usize {
            let mut children: Vec<u32> = (0..count as u32).collect();
            let key = |&index: &u32| {
                let index = index as usize;
                std::cmp::Reverse(if index < subdirs.len() {
                    subdirs[index].size
                } else {
                    entries.files[index - subdirs.len()].size
                })
            };
            if count >= 8192 {
                children.par_sort_unstable_by_key(key);
            } else {
                children.sort_unstable_by_key(key);
            }
            children
        } else {
            Vec::new()
        };

        RawDirTree {
            name_off,
            name_len,
            dir_names: entries.names_utf8,
            files: entries.files,
            subdirs,
            skipped: entries.skipped,
            size,
            sorted_children,
        }
    }

    fn scan_dir_nt_path(
        dir_nt_wide: Vec<u16>,
        name_off: u32,
        name_len: u16,
        counters: &ScanCounters,
    ) -> RawDirTree {
        if counters.is_cancelled() {
            return RawDirTree::empty(name_off, name_len, 0);
        }
        super::disk_limiter().throttle(32 * 1024);

        let Some(guard) = nt_open_dir_handle(&dir_nt_wide) else {
            return RawDirTree::empty(name_off, name_len, 1);
        };
        let entries_res = enum_dir_handle_nt_paths(guard.0, &dir_nt_wide, counters);
        drop(guard);
        let Ok(entries) = entries_res else {
            return RawDirTree::empty(name_off, name_len, 1);
        };

        finish_nt_dir(dir_nt_wide, entries, name_off, name_len, counters)
    }

    fn scan_dir_win32_fallback(
        mut dir_wide_slash: Vec<u16>,
        name_off: u32,
        name_len: u16,
        counters: &ScanCounters,
    ) -> RawDirTree {
        if counters.is_cancelled() {
            return RawDirTree::empty(name_off, name_len, 0);
        }
        super::disk_limiter().throttle(32 * 1024);

        let base_len = dir_wide_slash.len();
        dir_wide_slash.push(b'*' as u16);
        dir_wide_slash.push(0);

        let mut data = std::mem::MaybeUninit::<Win32FindDataW>::uninit();
        let handle = unsafe {
            FindFirstFileExW(
                dir_wide_slash.as_ptr(),
                FIND_EX_INFO_BASIC,
                data.as_mut_ptr(),
                FIND_EX_SEARCH_NAME_MATCH,
                std::ptr::null(),
                FIND_FIRST_EX_LARGE_FETCH,
            )
        };
        dir_wide_slash.truncate(base_len);

        if handle == INVALID_HANDLE_VALUE {
            return RawDirTree::empty(name_off, name_len, 1);
        }

        let mut dir_names = String::new();
        let mut files = Vec::new();
        let mut dir_entries: Vec<(u32, u16, Vec<u16>)> = Vec::new();
        let mut skipped = 0u64;
        let mut dir_bytes = 0u64;
        let mut first_suffix = [0u16; 260];
        let mut first_len = 0usize;

        let mut reported_files = 0;
        let mut reported_bytes = 0;
        loop {
            if counters.is_cancelled() { break; }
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
                    let (n_off, n_len) = push_u16_to_string(&mut dir_names, name_u16);
                    if (fd.file_attributes & FILE_ATTRIBUTE_DIRECTORY) != 0 {
                        if dir_entries.is_empty() && len <= first_suffix.len() {
                            first_suffix[..len].copy_from_slice(name_u16);
                            first_len = len;
                            dir_entries.push((n_off, n_len, Vec::new()));
                        } else {
                            let mut child_wide = Vec::with_capacity(base_len + len + 1);
                            child_wide.extend_from_slice(&dir_wide_slash);
                            child_wide.extend_from_slice(name_u16);
                            child_wide.push(b'\\' as u16);
                            dir_entries.push((n_off, n_len, child_wide));
                        }
                    } else {
                        let size = ((fd.file_size_high as u64) << 32) | (fd.file_size_low as u64);
                        dir_bytes += size;
                        files.push(RawFile {
                            name_off: n_off,
                            name_len: n_len,
                            size,
                        });
                    }
                }
            }

            if files.len() - reported_files >= 256 {
                counters.record_files(files.len() - reported_files, dir_bytes - reported_bytes);
                reported_files = files.len();
                reported_bytes = dir_bytes;
            }
            if unsafe { FindNextFileW(handle, data.as_mut_ptr()) } == 0 {
                break;
            }
        }
        unsafe {
            FindClose(handle);
        }
        if let Some((_, _, first)) = dir_entries.first_mut() {
            if first_len > 0 {
                *first = std::mem::take(&mut dir_wide_slash);
                first.extend_from_slice(&first_suffix[..first_len]);
                first.push(b'\\' as u16);
            }
        }

        counters.dirs.fetch_add(1, Ordering::Relaxed);
        counters.record_files(files.len() - reported_files, dir_bytes - reported_bytes);

        let subdirs: Vec<RawDirTree> = if dir_entries.len() > 1 {
            dir_entries
                .into_par_iter()
                .map(|(off, len, sub_wide)| scan_dir_win32_fallback(sub_wide, off, len, counters))
                .collect()
        } else {
            dir_entries
                .into_iter()
                .map(|(off, len, sub_wide)| scan_dir_win32_fallback(sub_wide, off, len, counters))
                .collect()
        };

        let size = dir_bytes + subdirs.iter().map(|d| d.size).sum::<u64>();
        let count = subdirs.len() + files.len();
        let sorted_children = if count >= 64 && count <= u32::MAX as usize {
            let mut children: Vec<u32> = (0..count as u32).collect();
            let key = |&index: &u32| {
                let index = index as usize;
                std::cmp::Reverse(if index < subdirs.len() {
                    subdirs[index].size
                } else {
                    files[index - subdirs.len()].size
                })
            };
            if count >= 8192 {
                children.par_sort_unstable_by_key(key);
            } else {
                children.sort_unstable_by_key(key);
            }
            children
        } else {
            Vec::new()
        };

        RawDirTree {
            name_off,
            name_len,
            dir_names,
            files,
            subdirs,
            skipped,
            size,
            sorted_children,
        }
    }

    pub fn scan_tree(root: &Path, counters: &ScanCounters) -> RawDirTree {
        let wide_root = root_to_extended_wide(root);
        if counters.is_cancelled() {
            return RawDirTree::empty(0, 0, 0);
        }
        super::disk_limiter().throttle(32 * 1024);

        if let Some(nt_root) = wide_to_nt_path(&wide_root) {
            if let Some(guard) = nt_open_dir_handle(&nt_root) {
                let entries_res = enum_dir_handle_nt_paths(guard.0, &nt_root, counters);
                drop(guard);
                if let Ok(entries) = entries_res {
                    return finish_nt_dir(nt_root, entries, 0, 0, counters);
                }
            }
        }

        scan_dir_win32_fallback(wide_root, 0, 0, counters)
    }
}

#[cfg(windows)]
mod ntfs_mft {
    use rayon::prelude::ParallelSliceMut;
    use super::{win_fast::to_wide, FsNode, ScanCounters, NO_PARENT};
    use std::path::Path;
    use std::sync::atomic::Ordering;
    use std::sync::mpsc;
    use std::time::Instant;

    const INVALID_HANDLE_VALUE: isize = -1;
    const GENERIC_READ: u32 = 0x8000_0000;
    const FILE_SHARE_ALL: u32 = 0x1 | 0x2 | 0x4;
    const OPEN_EXISTING: u32 = 3;
    const FILE_FLAG_SEQUENTIAL_SCAN: u32 = 0x0800_0000;
    const FILE_BEGIN: u32 = 0;
    const FSCTL_GET_NTFS_VOLUME_DATA: u32 = 0x0009_0064;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x0400;

    #[repr(C)]
    #[allow(dead_code)]
    struct NtfsVolumeDataBuffer {
        volume_serial_number: i64,
        number_sectors: i64,
        total_clusters: i64,
        free_clusters: i64,
        total_reserved: i64,
        bytes_per_sector: u32,
        bytes_per_cluster: u32,
        bytes_per_file_record_segment: u32,
        clusters_per_file_record_segment: u32,
        mft_valid_data_length: i64,
        mft_start_lcn: i64,
        mft2_start_lcn: i64,
        mft_zone_start: i64,
        mft_zone_end: i64,
    }

    extern "system" {
        fn GetVolumeInformationW(
            lp_root_path_name: *const u16,
            lp_volume_name_buffer: *mut u16,
            n_volume_name_size: u32,
            lp_volume_serial_number: *mut u32,
            lp_maximum_component_length: *mut u32,
            lp_file_system_flags: *mut u32,
            lp_file_system_name_buffer: *mut u16,
            n_file_system_name_size: u32,
        ) -> i32;
        fn CreateFileW(
            lp_file_name: *const u16,
            dw_desired_access: u32,
            dw_share_mode: u32,
            lp_security_attributes: *const std::ffi::c_void,
            dw_creation_disposition: u32,
            dw_flags_and_attributes: u32,
            h_template_file: isize,
        ) -> isize;
        fn DeviceIoControl(
            h_device: isize,
            dw_io_control_code: u32,
            lp_in_buffer: *const std::ffi::c_void,
            n_in_buffer_size: u32,
            lp_out_buffer: *mut std::ffi::c_void,
            n_out_buffer_size: u32,
            lp_bytes_returned: *mut u32,
            lp_overlapped: *mut std::ffi::c_void,
        ) -> i32;
        fn SetFilePointerEx(
            h_file: isize,
            li_distance_to_move: i64,
            lp_new_file_pointer: *mut i64,
            dw_move_method: u32,
        ) -> i32;
        fn ReadFile(
            h_file: isize,
            lp_buffer: *mut u8,
            n_number_of_bytes_to_read: u32,
            lp_number_of_bytes_read: *mut u32,
            lp_overlapped: *mut std::ffi::c_void,
        ) -> i32;
        fn CloseHandle(h_object: isize) -> i32;
    }

    struct VolumeHandle(isize);
    impl Drop for VolumeHandle {
        fn drop(&mut self) {
            if self.0 != INVALID_HANDLE_VALUE && self.0 != 0 {
                unsafe {
                    CloseHandle(self.0);
                }
            }
        }
    }

    #[inline]
    fn u16_le(b: &[u8], off: usize) -> u16 {
        u16::from_le_bytes([b[off], b[off + 1]])
    }

    #[inline]
    fn u32_le(b: &[u8], off: usize) -> u32 {
        u32::from_le_bytes([b[off], b[off + 1], b[off + 2], b[off + 3]])
    }

    #[inline]
    fn u64_le(b: &[u8], off: usize) -> u64 {
        u64::from_le_bytes([
            b[off],
            b[off + 1],
            b[off + 2],
            b[off + 3],
            b[off + 4],
            b[off + 5],
            b[off + 6],
            b[off + 7],
        ])
    }

    #[inline]
    fn push_le_u16_to_string(dst: &mut String, slice: &[u8], chars: usize) -> (u32, u16) {
        let off = dst.len().min(u32::MAX as usize) as u32;
        let byte_len = chars * 2;
        let bytes_slice = &slice[..byte_len];
        if bytes_slice.chunks_exact(2).all(|c| c[1] == 0 && c[0] < 0x80) {
            let vec = unsafe { dst.as_mut_vec() };
            vec.reserve(chars);
            for c in bytes_slice.chunks_exact(2) {
                vec.push(c[0]);
            }
        } else {
            let iter = bytes_slice
                .chunks_exact(2)
                .map(|c| u16::from_le_bytes([c[0], c[1]]));
            for ch in std::char::decode_utf16(iter) {
                dst.push(ch.unwrap_or(char::REPLACEMENT_CHARACTER));
            }
        }
        let len = (dst.len().saturating_sub(off as usize)).min(u16::MAX as usize) as u16;
        (off, len)
    }

    #[inline]
    fn apply_usa_fixup(rec: &mut [u8], sector_size: usize) -> bool {
        if rec.len() < 48 || &rec[0..4] != b"FILE" || sector_size < 512 {
            return false;
        }
        let usa_off = u16_le(rec, 4) as usize;
        let usa_cnt = u16_le(rec, 6) as usize;
        if usa_cnt < 2 || usa_off + usa_cnt * 2 > rec.len() {
            return false;
        }
        let usn = u16_le(rec, usa_off);
        let sectors = usa_cnt - 1;
        if sectors * sector_size > rec.len() {
            return false;
        }
        for s in 0..sectors {
            let end_off = (s + 1) * sector_size - 2;
            if u16_le(rec, end_off) != usn {
                return false;
            }
            let fix_off = usa_off + 2 + s * 2;
            rec[end_off] = rec[fix_off];
            rec[end_off + 1] = rec[fix_off + 1];
        }
        true
    }

    fn decode_data_runs(runs: &[u8]) -> Option<Vec<(u64, u64)>> {
        let mut out = Vec::new();
        let mut idx = 0usize;
        let mut cur_lcn: i64 = 0;
        while idx < runs.len() {
            let header = runs[idx];
            idx += 1;
            if header == 0 {
                break;
            }
            let len_bytes = (header & 0x0F) as usize;
            let off_bytes = ((header >> 4) & 0x0F) as usize;
            if len_bytes == 0 || len_bytes > 8 || off_bytes > 8 || idx + len_bytes + off_bytes > runs.len() {
                return None;
            }
            let mut len_val = 0u64;
            for i in 0..len_bytes {
                len_val |= (runs[idx + i] as u64) << (i * 8);
            }
            idx += len_bytes;

            if off_bytes > 0 {
                let mut rel = 0i64;
                for i in 0..off_bytes {
                    rel |= (runs[idx + i] as i64) << (i * 8);
                }
                let shift = 64 - off_bytes * 8;
                if shift > 0 {
                    rel = (rel << shift) >> shift;
                }
                cur_lcn = cur_lcn.checked_add(rel)?;
                if cur_lcn < 0 {
                    return None;
                }
                out.push((cur_lcn as u64, len_val));
            }
            idx += off_bytes;
        }
        Some(out)
    }

    fn read_exact_at(handle: isize, offset: u64, buf: &mut [u8]) -> bool {
        let mut new_pos = 0i64;
        let ok_seek = unsafe { SetFilePointerEx(handle, offset as i64, &mut new_pos, FILE_BEGIN) };
        if ok_seek == 0 {
            return false;
        }
        let mut done = 0usize;
        while done < buf.len() {
            let mut read = 0u32;
            let to_read = (buf.len() - done).min(u32::MAX as usize) as u32;
            let ok = unsafe {
                ReadFile(
                    handle,
                    buf[done..].as_mut_ptr(),
                    to_read,
                    &mut read,
                    std::ptr::null_mut(),
                )
            };
            if ok == 0 || read == 0 {
                return false;
            }
            done += read as usize;
        }
        true
    }

    fn read_aligned_range(
        handle: isize,
        disk_off: u64,
        out: &mut [u8],
        sector_size: usize,
        scratch: &mut Vec<u8>,
    ) -> bool {
        let sec = sector_size as u64;
        let aligned_off = (disk_off / sec) * sec;
        let lead = (disk_off - aligned_off) as usize;
        let aligned_len = ((lead + out.len() + sector_size - 1) / sector_size) * sector_size;
        if scratch.len() < aligned_len {
            scratch.resize(aligned_len, 0);
        }
        if !read_exact_at(handle, aligned_off, &mut scratch[..aligned_len]) {
            return false;
        }
        out.copy_from_slice(&scratch[lead..lead + out.len()]);
        true
    }

    fn read_virtual_from_runs(
        handle: isize,
        runs: &[(u64, u64)],
        cluster_size: usize,
        sector_size: usize,
        mut v_off: u64,
        out: &mut [u8],
        scratch: &mut Vec<u8>,
    ) -> bool {
        let mut cursor = 0usize;
        let mut run_v_start = 0u64;
        for &(lcn, clusters) in runs {
            let run_bytes = clusters.saturating_mul(cluster_size as u64);
            let run_v_end = run_v_start.saturating_add(run_bytes);
            if v_off >= run_v_start && v_off < run_v_end {
                let in_run = v_off - run_v_start;
                let avail = (run_bytes - in_run) as usize;
                let take = avail.min(out.len() - cursor);
                let disk_off = lcn.saturating_mul(cluster_size as u64).saturating_add(in_run);
                if !read_aligned_range(
                    handle,
                    disk_off,
                    &mut out[cursor..cursor + take],
                    sector_size,
                    scratch,
                ) {
                    return false;
                }
                cursor += take;
                v_off += take as u64;
                if cursor >= out.len() {
                    return true;
                }
            }
            run_v_start = run_v_end;
        }
        cursor >= out.len()
    }

    #[derive(Clone, Copy)]
    struct MftSlot {
        size: u64,
        parent: u32,
        first_child_p1: u32,
        next_sibling_p1: u32,
        child_count: u32,
        name_off: u32,
        name_len: u16,
        name_chunk: u16,
        flags: u8,
    }

    impl MftSlot {
        const EMPTY: Self = Self {
            size: 0,
            parent: 0,
            first_child_p1: 0,
            next_sibling_p1: 0,
            child_count: 0,
            name_off: 0,
            name_len: 0,
            name_chunk: 0,
            flags: 0,
        };
    }

    enum MftParseOutcome {
        Empty,
        SkippedReparse,
        ExtData(u64, u64),
        Entry {
            slot: MftSlot,
            is_dir: bool,
            data_size: u64,
        },
    }

    #[inline]
    fn parse_mft_record_into(
        raw: &mut [u8],
        record_num: u64,
        sector_size: usize,
        name_chunk: u16,
        names_out: &mut String,
    ) -> MftParseOutcome {
        if raw.len() < 48 || &raw[0..4] != b"FILE" {
            return MftParseOutcome::Empty;
        }
        let flags = u16_le(raw, 22);
        if (flags & 0x0001) == 0 {
            return MftParseOutcome::Empty;
        }
        let base_record = u64_le(raw, 32) & 0x0000_FFFF_FFFF_FFFF;
        if base_record == 0 && record_num < 16 && record_num != 5 {
            return MftParseOutcome::Empty;
        }
        if !apply_usa_fixup(raw, sector_size) {
            return MftParseOutcome::Empty;
        }

        let is_dir_flag = (flags & 0x0002) != 0;
        let first_attr = u16_le(raw, 20) as usize;
        if first_attr < 42 || first_attr >= raw.len() {
            return MftParseOutcome::Empty;
        }

        let mut offset = first_attr;
        let mut best_ns: i32 = -1;
        let mut best_abs_off: usize = 0;
        let mut best_chars: usize = 0;
        let mut best_parent: u64 = u64::MAX;
        let mut is_reparse = false;
        let mut is_dir = is_dir_flag;
        let mut data_size = 0u64;
        let mut has_data = false;

        while offset + 8 <= raw.len() {
            let attr_type = u32_le(raw, offset);
            if attr_type == 0xFFFF_FFFF {
                break;
            }
            if base_record != 0 {
                if attr_type > 0x80 {
                    break;
                }
            } else if is_dir && attr_type > 0x30 {
                break;
            } else if attr_type > 0x80 {
                break;
            }

            let attr_len = u32_le(raw, offset + 4) as usize;
            if attr_len < 16 || offset + attr_len > raw.len() {
                break;
            }

            let form = raw[offset + 8];
            let name_len = raw[offset + 9];

            if attr_type == 0x10 && base_record == 0 && form == 0 && offset + 24 <= raw.len() {
                let val_len = u32_le(raw, offset + 16) as usize;
                let val_off = u16_le(raw, offset + 20) as usize;
                let abs_off = offset + val_off;
                if val_len >= 36 && abs_off + val_len <= offset + attr_len {
                    let std_attrs = u32_le(raw, abs_off + 32);
                    if (std_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 && record_num != 5 {
                        return MftParseOutcome::SkippedReparse;
                    }
                }
            } else if attr_type == 0x30 && base_record == 0 && form == 0 && offset + 24 <= raw.len() {
                let val_len = u32_le(raw, offset + 16) as usize;
                let val_off = u16_le(raw, offset + 20) as usize;
                let abs_off = offset + val_off;
                if val_len >= 66 && abs_off + val_len <= offset + attr_len {
                    let fn_data = &raw[abs_off..abs_off + val_len];
                    let parent_ref = u64_le(fn_data, 0) & 0x0000_FFFF_FFFF_FFFF;
                    let fn_attrs = u32_le(fn_data, 56);
                    let fn_chars = fn_data[64] as usize;
                    let ns = fn_data[65];
                    if (fn_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 {
                        is_reparse = true;
                        if record_num != 5 {
                            return MftParseOutcome::SkippedReparse;
                        }
                    }
                    if (fn_attrs & 0x1000_0000) != 0 {
                        is_dir = true;
                    }
                    let rank = match ns {
                        3 => 4,
                        1 => 3,
                        0 => 2,
                        _ => 1,
                    };
                    if rank > best_ns && fn_chars <= 255 && 66 + fn_chars * 2 <= val_len {
                        best_abs_off = abs_off;
                        best_chars = fn_chars;
                        best_parent = parent_ref;
                        best_ns = rank;
                    }
                }
            } else if attr_type == 0x80 && name_len == 0 && !(is_dir && base_record == 0) {
                if form == 0 && offset + 22 <= raw.len() {
                    let vlen = u32_le(raw, offset + 16) as u64;
                    if !has_data || vlen > data_size {
                        data_size = vlen;
                        has_data = true;
                    }
                } else if form == 1 && offset + 56 <= raw.len() {
                    let lowest_vcn = u64_le(raw, offset + 16);
                    if lowest_vcn == 0 {
                        let fsize = u64_le(raw, offset + 48);
                        if !has_data || fsize > data_size {
                            data_size = fsize;
                            has_data = true;
                        }
                    }
                }
            }

            offset += attr_len;
        }

        if base_record != 0 {
            return if has_data {
                MftParseOutcome::ExtData(base_record, data_size)
            } else {
                MftParseOutcome::Empty
            };
        }
        if best_ns < 0 {
            return MftParseOutcome::Empty;
        }
        if is_reparse && record_num != 5 {
            return MftParseOutcome::SkippedReparse;
        }

        let (name_off, name_len) = if best_chars > 0 {
            push_le_u16_to_string(names_out, &raw[best_abs_off + 66..], best_chars)
        } else {
            (0, 0)
        };
        let sz = if is_dir { 0 } else { data_size };
        MftParseOutcome::Entry {
            slot: MftSlot {
                size: sz,
                parent: best_parent.min((u32::MAX - 1) as u64) as u32,
                first_child_p1: 0,
                next_sibling_p1: 0,
                child_count: 0,
                name_off,
                name_len,
                name_chunk,
                flags: 1 | if is_dir { 2 } else { 0 },
            },
            is_dir,
            data_size: sz,
        }
    }

    fn is_ntfs_drive_root(root: &Path) -> Option<char> {
        let s = root.to_string_lossy();
        let bytes = s.as_bytes();
        if bytes.len() < 2 || bytes[1] != b':' {
            return None;
        }
        let rest = s[2..].trim_matches('\\');
        if !rest.is_empty() {
            return None;
        }
        let letter = (bytes[0] as char).to_ascii_uppercase();
        let root_str = format!("{letter}:\\");
        let wide_root = to_wide(&root_str);
        let mut fs_name = [0u16; 32];
        let ok = unsafe {
            GetVolumeInformationW(
                wide_root.as_ptr(),
                std::ptr::null_mut(),
                0,
                std::ptr::null_mut(),
                std::ptr::null_mut(),
                std::ptr::null_mut(),
                fs_name.as_mut_ptr(),
                fs_name.len() as u32,
            )
        };
        if ok == 0 {
            return None;
        }
        let len = fs_name.iter().position(|&c| c == 0).unwrap_or(fs_name.len());
        let fs_str = String::from_utf16_lossy(&fs_name[..len]);
        if fs_str.eq_ignore_ascii_case("NTFS") {
            Some(letter)
        } else {
            None
        }
    }

    fn extract_mft_runs_and_bitmap(
        handle_raw: isize,
        rec0_buf: &mut [u8],
        sector_size: usize,
        cluster_size: usize,
        rec_size: usize,
        scratch: &mut Vec<u8>,
    ) -> Option<(Vec<(u64, u64)>, Option<Vec<u8>>)> {
        if !apply_usa_fixup(rec0_buf, sector_size) {
            return None;
        }
        let mut data_segments: Vec<(u64, Vec<(u64, u64)>)> = Vec::new();
        let mut attr_list_bytes: Option<Vec<u8>> = None;
        let mut attr_list_runs: Option<(Vec<(u64, u64)>, usize)> = None;
        let mut bitmap_bytes: Option<Vec<u8>> = None;
        let mut bitmap_runs: Option<(Vec<(u64, u64)>, usize)> = None;

        let mut offset = u16_le(rec0_buf, 20) as usize;
        while offset + 8 <= rec0_buf.len() {
            let attr_type = u32_le(rec0_buf, offset);
            if attr_type == 0xFFFF_FFFF {
                break;
            }
            let attr_len = u32_le(rec0_buf, offset + 4) as usize;
            if attr_len < 16 || offset + attr_len > rec0_buf.len() {
                break;
            }
            let form = rec0_buf[offset + 8];
            let name_len = rec0_buf[offset + 9];

            if attr_type == 0x80 && form == 1 && name_len == 0 && attr_len >= 56 {
                let lowest_vcn = u64_le(rec0_buf, offset + 16);
                let pairs_off = u16_le(rec0_buf, offset + 32) as usize;
                if pairs_off < attr_len {
                    if let Some(runs) = decode_data_runs(&rec0_buf[offset + pairs_off..offset + attr_len]) {
                        data_segments.push((lowest_vcn, runs));
                    }
                }
            } else if attr_type == 0x20 && name_len == 0 {
                if form == 0 && offset + 24 <= rec0_buf.len() {
                    let vlen = u32_le(rec0_buf, offset + 16) as usize;
                    let voff = u16_le(rec0_buf, offset + 20) as usize;
                    if offset + voff + vlen <= offset + attr_len {
                        attr_list_bytes = Some(rec0_buf[offset + voff..offset + voff + vlen].to_vec());
                    }
                } else if form == 1 && attr_len >= 56 {
                    let real_size = u64_le(rec0_buf, offset + 48) as usize;
                    let pairs_off = u16_le(rec0_buf, offset + 32) as usize;
                    if pairs_off < attr_len && real_size <= 2 * 1024 * 1024 {
                        if let Some(runs) = decode_data_runs(&rec0_buf[offset + pairs_off..offset + attr_len]) {
                            attr_list_runs = Some((runs, real_size));
                        }
                    }
                }
            } else if attr_type == 0xB0 && name_len == 0 {
                if form == 0 && offset + 24 <= rec0_buf.len() {
                    let vlen = u32_le(rec0_buf, offset + 16) as usize;
                    let voff = u16_le(rec0_buf, offset + 20) as usize;
                    if offset + voff + vlen <= offset + attr_len {
                        bitmap_bytes = Some(rec0_buf[offset + voff..offset + voff + vlen].to_vec());
                    }
                } else if form == 1 && attr_len >= 56 {
                    let real_size = u64_le(rec0_buf, offset + 48) as usize;
                    let pairs_off = u16_le(rec0_buf, offset + 32) as usize;
                    if pairs_off < attr_len && real_size > 0 && real_size <= 32 * 1024 * 1024 {
                        if let Some(runs) = decode_data_runs(&rec0_buf[offset + pairs_off..offset + attr_len]) {
                            bitmap_runs = Some((runs, real_size));
                        }
                    }
                }
            }
            offset += attr_len;
        }

        if let Some((al_runs, al_len)) = attr_list_runs {
            if attr_list_bytes.is_none() && al_len > 0 {
                let mut buf = vec![0u8; al_len];
                if read_virtual_from_runs(handle_raw, &al_runs, cluster_size, sector_size, 0, &mut buf, scratch) {
                    attr_list_bytes = Some(buf);
                } else {
                    return None;
                }
            }
        }

        if let Some(al) = attr_list_bytes {
            if data_segments.is_empty() {
                return None;
            }
            let base_runs = data_segments[0].1.clone();
            let mut ext_recs: Vec<u64> = Vec::new();
            let mut al_off = 0usize;
            while al_off + 26 <= al.len() {
                let a_type = u32_le(&al, al_off);
                let rec_len = u16_le(&al, al_off + 4) as usize;
                let a_name_len = al[al_off + 6];
                if rec_len < 26 || al_off + rec_len > al.len() {
                    break;
                }
                if (a_type == 0x80 || a_type == 0xB0) && a_name_len == 0 {
                    let seg_rec = u64_le(&al, al_off + 16) & 0x0000_FFFF_FFFF_FFFF;
                    if seg_rec != 0 && !ext_recs.contains(&seg_rec) {
                        ext_recs.push(seg_rec);
                    }
                }
                al_off += rec_len;
            }
            let mut ext_buf = vec![0u8; rec_size];
            for ext_rec in ext_recs {
                let v_off = ext_rec.checked_mul(rec_size as u64)?;
                if !read_virtual_from_runs(
                    handle_raw,
                    &base_runs,
                    cluster_size,
                    sector_size,
                    v_off,
                    &mut ext_buf,
                    scratch,
                ) {
                    return None;
                }
                if !apply_usa_fixup(&mut ext_buf, sector_size) {
                    return None;
                }
                let mut e_off = u16_le(&ext_buf, 20) as usize;
                while e_off + 8 <= ext_buf.len() {
                    let e_type = u32_le(&ext_buf, e_off);
                    if e_type == 0xFFFF_FFFF {
                        break;
                    }
                    let e_len = u32_le(&ext_buf, e_off + 4) as usize;
                    if e_len < 16 || e_off + e_len > ext_buf.len() {
                        break;
                    }
                    let form = ext_buf[e_off + 8];
                    let name_len = ext_buf[e_off + 9];
                    if e_type == 0x80 && form == 1 && name_len == 0 && e_len >= 56 {
                        let lowest_vcn = u64_le(&ext_buf, e_off + 16);
                        let pairs_off = u16_le(&ext_buf, e_off + 32) as usize;
                        if pairs_off < e_len {
                            if let Some(runs) = decode_data_runs(&ext_buf[e_off + pairs_off..e_off + e_len]) {
                                data_segments.push((lowest_vcn, runs));
                            }
                        }
                    } else if e_type == 0xB0 && name_len == 0 && bitmap_bytes.is_none() && bitmap_runs.is_none() {
                        if form == 0 && e_off + 24 <= ext_buf.len() {
                            let vlen = u32_le(&ext_buf, e_off + 16) as usize;
                            let voff = u16_le(&ext_buf, e_off + 20) as usize;
                            if e_off + voff + vlen <= e_off + e_len {
                                bitmap_bytes = Some(ext_buf[e_off + voff..e_off + voff + vlen].to_vec());
                            }
                        } else if form == 1 && e_len >= 56 {
                            let real_size = u64_le(&ext_buf, e_off + 48) as usize;
                            let pairs_off = u16_le(&ext_buf, e_off + 32) as usize;
                            if pairs_off < e_len && real_size > 0 && real_size <= 32 * 1024 * 1024 {
                                if let Some(runs) = decode_data_runs(&ext_buf[e_off + pairs_off..e_off + e_len]) {
                                    bitmap_runs = Some((runs, real_size));
                                }
                            }
                        }
                    }
                    e_off += e_len;
                }
            }
        }

        if data_segments.is_empty() {
            return None;
        }
        data_segments.sort_unstable_by_key(|(vcn, _)| *vcn);
        data_segments.dedup_by_key(|(vcn, _)| *vcn);
        let mut flat_runs = Vec::new();
        for (_, seg) in data_segments {
            flat_runs.extend(seg);
        }

        if bitmap_bytes.is_none() {
            if let Some((b_runs, b_len)) = bitmap_runs {
                let mut b_buf = vec![0u8; b_len];
                if read_virtual_from_runs(handle_raw, &b_runs, cluster_size, sector_size, 0, &mut b_buf, scratch) {
                    bitmap_bytes = Some(b_buf);
                }
            }
        }

        Some((flat_runs, bitmap_bytes))
    }

    #[inline]
    fn chunk_has_any_live_record(bitmap: &[u8], start_rec: u64, count: u64) -> bool {
        if count == 0 {
            return false;
        }
        let first_byte = (start_rec / 8) as usize;
        if first_byte >= bitmap.len() {
            return true;
        }
        let last_rec = start_rec.saturating_add(count - 1);
        let last_byte = ((last_rec / 8) as usize).min(bitmap.len() - 1);
        bitmap[first_byte..=last_byte].iter().any(|&b| b != 0)
    }

    #[derive(Clone, Copy)]
    struct MftReadSpec {
        disk_offset: u64,
        to_read: usize,
        valid_len: usize,
        start_rec: u64,
    }

    struct MftReadJob<'a> {
        spec: MftReadSpec,
        slot_slice: &'a mut [MftSlot],
    }

    pub fn try_scan_ntfs(
        root: &Path,
        root_name: &str,
        counters: &ScanCounters,
    ) -> Option<(Vec<FsNode>, Vec<String>, Vec<u32>, Vec<u32>, u64)> {
        let letter = is_ntfs_drive_root(root)?;
        let vol_path = to_wide(&format!("\\\\.\\{letter}:"));
        let handle_raw = unsafe {
            CreateFileW(
                vol_path.as_ptr(),
                GENERIC_READ,
                FILE_SHARE_ALL,
                std::ptr::null(),
                OPEN_EXISTING,
                FILE_FLAG_SEQUENTIAL_SCAN,
                0,
            )
        };
        if handle_raw == INVALID_HANDLE_VALUE {
            return None;
        }
        let _vol = VolumeHandle(handle_raw);

        let mut vdata = std::mem::MaybeUninit::<NtfsVolumeDataBuffer>::uninit();
        let mut returned = 0u32;
        let ok_ioctl = unsafe {
            DeviceIoControl(
                handle_raw,
                FSCTL_GET_NTFS_VOLUME_DATA,
                std::ptr::null(),
                0,
                vdata.as_mut_ptr() as *mut std::ffi::c_void,
                std::mem::size_of::<NtfsVolumeDataBuffer>() as u32,
                &mut returned,
                std::ptr::null_mut(),
            )
        };
        if ok_ioctl == 0 {
            return None;
        }
        let vd = unsafe { vdata.assume_init() };
        let sector_size = vd.bytes_per_sector as usize;
        let cluster_size = vd.bytes_per_cluster as usize;
        let rec_size = vd.bytes_per_file_record_segment as usize;
        if sector_size < 512
            || cluster_size < sector_size
            || (cluster_size % sector_size) != 0
            || rec_size < 512
            || (cluster_size % rec_size) != 0
            || vd.mft_start_lcn <= 0
            || vd.mft_valid_data_length <= 0
        {
            return None;
        }
        let total_mft_bytes = vd.mft_valid_data_length as u64;
        if (total_mft_bytes % rec_size as u64) != 0 {
            return None;
        }

        let mut scratch = vec![0u8; (cluster_size * 4).max(256 * 1024)];
        let rec0_read_len = cluster_size.max(rec_size);
        let mut rec0_buf = vec![0u8; rec0_read_len];
        let rec0_offset = (vd.mft_start_lcn as u64).checked_mul(cluster_size as u64)?;
        if !read_exact_at(handle_raw, rec0_offset, &mut rec0_buf) {
            return None;
        }

        let (flat_runs, mft_bitmap) = extract_mft_runs_and_bitmap(
            handle_raw,
            &mut rec0_buf[..rec_size],
            sector_size,
            cluster_size,
            rec_size,
            &mut scratch,
        )?;
        drop(scratch);

        let mut runs: Vec<(u64, u64)> = Vec::with_capacity(flat_runs.len());
        for (lcn, clusters) in flat_runs {
            if clusters == 0 {
                continue;
            }
            if let Some(last) = runs.last_mut() {
                if last.0.saturating_add(last.1) == lcn {
                    last.1 = last.1.saturating_add(clusters);
                    continue;
                }
            }
            runs.push((lcn, clusters));
        }

        let target_chunk = if super::ram_limit_mb() < 512 {
            1024 * 1024
        } else {
            8 * 1024 * 1024
        };
        let chunk_max = ((target_chunk / cluster_size.max(1)).max(1)) * cluster_size;
        let sub_block = ((1024 * 1024) / cluster_size.max(1)).max(1) * cluster_size;
        let bm_usable = (chunk_max % rec_size == 0) && (sub_block % rec_size == 0);

        let mut specs: Vec<MftReadSpec> =
            Vec::with_capacity((total_mft_bytes / chunk_max as u64) as usize + 32);
        let mut bytes_processed: u64 = 0;

        for (lcn, clusters) in runs {
            if bytes_processed >= total_mft_bytes {
                break;
            }
            let run_bytes = (clusters * cluster_size as u64).min(total_mft_bytes - bytes_processed);
            let mut run_pos = 0u64;
            let base_disk_off = lcn.saturating_mul(cluster_size as u64);

            if bm_usable {
                if let Some(ref bm) = mft_bitmap {
                    while run_pos < run_bytes {
                        let rem = (run_bytes - run_pos) as usize;
                        let block_len = rem.min(sub_block);
                        let start_rec = bytes_processed / rec_size as u64;
                        let rec_count = (block_len / rec_size) as u64;
                        if chunk_has_any_live_record(bm, start_rec, rec_count) {
                            let mut inner_pos = 0usize;
                            while inner_pos < block_len {
                                let valid_len = (block_len - inner_pos).min(chunk_max);
                                let to_read =
                                    ((valid_len + sector_size - 1) / sector_size) * sector_size;
                                let inner_rec = start_rec + (inner_pos / rec_size) as u64;
                                specs.push(MftReadSpec {
                                    disk_offset: base_disk_off + run_pos + inner_pos as u64,
                                    to_read,
                                    valid_len,
                                    start_rec: inner_rec,
                                });
                                inner_pos += valid_len;
                            }
                        }
                        run_pos += block_len as u64;
                        bytes_processed += block_len as u64;
                    }
                    continue;
                }
            }

            while run_pos < run_bytes {
                let rem = (run_bytes - run_pos) as usize;
                let valid_len = rem.min(chunk_max);
                let to_read = ((valid_len + sector_size - 1) / sector_size) * sector_size;
                let start_rec = bytes_processed / rec_size as u64;
                specs.push(MftReadSpec {
                    disk_offset: base_disk_off + run_pos,
                    to_read,
                    valid_len,
                    start_rec,
                });
                run_pos += valid_len as u64;
                bytes_processed += valid_len as u64;
            }
        }

        // Merge consecutive live bitmap blocks into larger sequential reads.
        let mut coalesced: Vec<MftReadSpec> = Vec::with_capacity(specs.len());
        for spec in specs {
            if let Some(last) = coalesced.last_mut() {
                if last.disk_offset + last.to_read as u64 == spec.disk_offset
                    && last.start_rec + (last.valid_len / rec_size) as u64 == spec.start_rec
                    && last.valid_len == last.to_read
                    && last.to_read + spec.to_read <= chunk_max
                {
                    last.valid_len += spec.valid_len;
                    last.to_read += spec.to_read;
                    continue;
                }
            }
            coalesced.push(spec);
        }
        let specs = coalesced;
        counters.mft_total.store(
            specs.iter().map(|spec| (spec.valid_len / rec_size) as u64).sum(),
            Ordering::Relaxed,
        );
        counters.set_phase(super::ScanPhase::ReadingMft);
        let total_records = (total_mft_bytes / rec_size as u64) as usize;
        let mut slots: Vec<MftSlot> = vec![MftSlot::EMPTY; total_records];

        let num_workers = super::effective_worker_threads(false).clamp(1, 16);
        let buf_count = (num_workers + 2).min((super::ram_limit_mb() as usize * 1024 * 1024 / 8 / chunk_max).max(3));
        let buf_alloc_size = chunk_max + sector_size;

        let mut name_chunks: Vec<String> = Vec::with_capacity(num_workers + 1);
        let mut ext_records: Vec<(u64, u64)> = Vec::new();
        let mut skipped = 0u64;
        let mut valid_nodes_count = 0usize;
        let mut valid_files_count = 0usize;

        let parse_started = Instant::now();
        let mut scan_ok = true;

        std::thread::scope(|scope| {
            let mut job_slices: Vec<MftReadJob<'_>> = Vec::with_capacity(specs.len());
            {
                let mut rem_slots = slots.as_mut_slice();
                let mut cursor_rec = 0usize;
                for spec in specs {
                    let s = spec.start_rec as usize;
                    let cnt = spec.valid_len / rec_size;
                    let skip = s.saturating_sub(cursor_rec);
                    if skip <= rem_slots.len() {
                        let (_, after_skip) = rem_slots.split_at_mut(skip);
                        let take = cnt.min(after_skip.len());
                        let (slice, rest) = after_skip.split_at_mut(take);
                        rem_slots = rest;
                        cursor_rec = s + take;
                        job_slices.push(MftReadJob {
                            spec,
                            slot_slice: slice,
                        });
                    }
                }
            }

            let (chunk_tx, chunk_rx) =
                mpsc::sync_channel::<(Vec<u8>, usize, u64, &mut [MftSlot])>(buf_count);
            let (recycle_tx, recycle_rx) = mpsc::sync_channel::<Vec<u8>>(buf_count);
            let chunk_rx_shared = std::sync::Arc::new(std::sync::Mutex::new(chunk_rx));

            let reader_handle = scope.spawn(move || -> bool {
                let mut free_bufs: Vec<Vec<u8>> = (0..buf_count)
                    .map(|_| vec![0u8; buf_alloc_size])
                    .collect();

                for job in job_slices {
                    if counters.is_cancelled() {
                        return false;
                    }
                    let mut buf = if let Some(b) = free_bufs.pop() {
                        b
                    } else if let Ok(b) = recycle_rx.recv() {
                        b
                    } else {
                        return false;
                    };
                    super::disk_limiter().throttle(job.spec.valid_len as u64);
                    if !read_exact_at(handle_raw, job.spec.disk_offset, &mut buf[..job.spec.to_read]) {
                        return false;
                    }
                    if chunk_tx
                        .send((buf, job.spec.valid_len, job.spec.start_rec, job.slot_slice))
                        .is_err()
                    {
                        return false;
                    }
                }
                true
            });

            let mut worker_handles = Vec::with_capacity(num_workers);
            for w_idx in 0..num_workers {
                let rx_shared = std::sync::Arc::clone(&chunk_rx_shared);
                let recycle_tx_w = recycle_tx.clone();
                let chunk_id = w_idx as u16;
                worker_handles.push(scope.spawn(move || {
                    let mut local_names = String::with_capacity(2 * 1024 * 1024);
                    let mut local_ext: Vec<(u64, u64)> = Vec::new();
                    let mut local_skipped = 0u64;
                    let mut local_nodes = 0usize;
                    let mut local_files = 0usize;

                    loop {
                        let item = {
                            let Ok(rx) = rx_shared.lock() else {
                                break;
                            };
                            rx.recv().ok()
                        };
                        let Some((mut buf, valid_len, start_rec, slot_slice)) = item else {
                            break;
                        };
                        if counters.is_cancelled() {
                            let _ = recycle_tx_w.send(buf);
                            continue;
                        }

                        let raw_slice = &mut buf[..valid_len];
                        let mut batch_files = 0u64;
                        let mut batch_dirs = 0u64;
                        let mut batch_bytes = 0u64;

                        for (i, (rec_raw, dst_slot)) in raw_slice
                            .chunks_exact_mut(rec_size)
                            .zip(slot_slice.iter_mut())
                            .enumerate()
                        {
                            let rec_num = start_rec + i as u64;
                            match parse_mft_record_into(
                                rec_raw,
                                rec_num,
                                sector_size,
                                chunk_id,
                                &mut local_names,
                            ) {
                                MftParseOutcome::Empty => {}
                                MftParseOutcome::SkippedReparse => {
                                    local_skipped += 1;
                                }
                                MftParseOutcome::ExtData(base_rec, data_sz) => {
                                    local_ext.push((base_rec, data_sz));
                                }
                                MftParseOutcome::Entry {
                                    slot,
                                    is_dir,
                                    data_size,
                                } => {
                                    *dst_slot = slot;
                                    local_nodes += 1;
                                    if is_dir {
                                        batch_dirs += 1;
                                    } else {
                                        batch_files += 1;
                                        batch_bytes += data_size;
                                        local_files += 1;
                                    }
                                }
                            }
                        }

                        counters.mft_records.fetch_add((valid_len / rec_size) as u64, Ordering::Relaxed);
                        let _ = recycle_tx_w.send(buf);

                        if batch_files > 0 {
                            counters.files.fetch_add(batch_files, Ordering::Relaxed);
                            counters.bytes.fetch_add(batch_bytes, Ordering::Relaxed);
                        }
                        if batch_dirs > 0 {
                            counters.dirs.fetch_add(batch_dirs, Ordering::Relaxed);
                        }
                    }

                    (local_names, local_ext, local_skipped, local_nodes, local_files)
                }));
            }
            drop(recycle_tx);

            if let Ok(reader_ok) = reader_handle.join() {
                if !reader_ok {
                    scan_ok = false;
                }
            } else {
                scan_ok = false;
            }

            for wh in worker_handles {
                match wh.join() {
                    Ok((w_names, w_ext, w_skip, w_nodes, w_files)) => {
                        name_chunks.push(w_names);
                        ext_records.extend(w_ext);
                        skipped += w_skip;
                        valid_nodes_count += w_nodes;
                        valid_files_count += w_files;
                    }
                    Err(_) => {
                        name_chunks.push(String::new());
                        scan_ok = false;
                    }
                }
            }
        });

        if counters.is_cancelled() || !scan_ok {
            return None;
        }

        counters
            .directory_walk_ms
            .store(parse_started.elapsed().as_millis() as u64, Ordering::Relaxed);

        counters.set_phase(super::ScanPhase::BuildingTree);
        for (base_rec, data_size) in ext_records {
            if let Some(slot) = slots.get_mut(base_rec as usize) {
                if (slot.flags & 1) != 0 && (slot.flags & 2) == 0 && data_size > slot.size {
                    slot.size = data_size;
                }
            }
        }

        let root_idx = 5usize;
        if slots.get(root_idx).is_none_or(|s| (s.flags & 1) == 0) {
            return None;
        }

        let n_slots = slots.len();
        for rec_id in 0..n_slots {
            if rec_id % 16384 == 0 && counters.is_cancelled() { return None; }
            if rec_id == root_idx {
                continue;
            }
            let s = slots[rec_id];
            if (s.flags & 1) == 0 || s.name_len == 0 {
                continue;
            }
            let parent = s.parent as usize;
            if parent < n_slots && (slots[parent].flags & 1) != 0 {
                let prev_head_p1 = slots[parent].first_child_p1;
                slots[parent].first_child_p1 = (rec_id + 1) as u32;
                slots[parent].child_count = slots[parent].child_count.saturating_add(1);
                slots[rec_id].next_sibling_p1 = prev_head_p1;
            }
        }

        let root_chunk = name_chunks.len().min(u16::MAX as usize) as u16;
        name_chunks.push(root_name.to_owned());
        let root_name_len = root_name.len().min(u16::MAX as usize) as u16;

        let mut nodes: Vec<FsNode> = Vec::with_capacity(valid_nodes_count + 1);
        let mut children_arena: Vec<u32> = Vec::with_capacity(valid_nodes_count + 1);
        let mut file_ids: Vec<u32> = Vec::with_capacity(valid_files_count + 1);

        fn build_node(
            rec_id: usize,
            parent_id: u32,
            override_name: Option<(u16, u16)>,
            depth: usize,
            slots: &[MftSlot],
            nodes: &mut Vec<FsNode>,
            children_arena: &mut Vec<u32>,
            file_ids: &mut Vec<u32>,
        ) -> Option<u32> {
            if depth > 256 || rec_id >= slots.len() {
                return None;
            }
            let s = slots[rec_id];
            if (s.flags & 1) == 0 {
                return None;
            }
            let is_dir = (s.flags & 2) != 0;
            let (name_chunk, name_off, name_len) = match override_name {
                Some((chunk, len)) => (chunk, 0, len),
                None => (s.name_chunk, s.name_off, s.name_len),
            };
            let id = nodes.len() as u32;
            nodes.push(FsNode {
                parent: parent_id,
                is_dir,
                size: s.size,
                file_count: if is_dir { 0 } else { 1 },
                dir_count: 0,
                name_chunk,
                name_len,
                name_off,
                children_start: 0,
                children_len: 0,
            });
            if !is_dir {
                file_ids.push(id);
                return Some(id);
            }

            let c_start = children_arena.len();
            let cap = s.child_count as usize;
            children_arena.resize(c_start + cap, 0);
            let mut written = 0usize;
            let mut total_size = 0u64;
            let mut total_files = 0u32;
            let mut total_dirs = 0u32;

            let mut cur_p1 = s.first_child_p1;
            while cur_p1 != 0 {
                let child_rec = (cur_p1 - 1) as usize;
                let next_p1 = slots[child_rec].next_sibling_p1;
                if let Some(cid) = build_node(
                    child_rec,
                    id,
                    None,
                    depth + 1,
                    slots,
                    nodes,
                    children_arena,
                    file_ids,
                ) {
                    let c = &nodes[cid as usize];
                    total_size += c.size;
                    total_files = total_files.saturating_add(c.file_count);
                    if c.is_dir {
                        total_dirs = total_dirs.saturating_add(1 + c.dir_count);
                    }
                    if written < cap {
                        children_arena[c_start + written] = cid;
                        written += 1;
                    } else {
                        children_arena.insert(c_start + written, cid);
                        written += 1;
                    }
                }
                cur_p1 = next_p1;
            }

            let nodes_ref = &nodes;
            let children = &mut children_arena[c_start..c_start + written];
            let compare = |&a: &u32, &b: &u32| nodes_ref[b as usize].size.cmp(&nodes_ref[a as usize].size);
            if written >= 8192 && super::cpu_limit_pct() >= 100 {
                children.par_sort_unstable_by(compare);
            } else {
                children.sort_unstable_by(compare);
            }

            let node = &mut nodes[id as usize];
            node.size = total_size;
            node.file_count = total_files;
            node.dir_count = total_dirs;
            node.children_start = c_start as u32;
            node.children_len = written as u32;
            Some(id)
        }

        build_node(
            root_idx,
            NO_PARENT,
            Some((root_chunk, root_name_len)),
            0,
            &slots,
            &mut nodes,
            &mut children_arena,
            &mut file_ids,
        )?;

        Some((nodes, name_chunks, children_arena, file_ids, skipped))
    }
}

#[cfg(not(windows))]
mod ntfs_mft {
    use super::{FsNode, ScanCounters};
    use std::path::Path;

    pub fn try_scan_ntfs(
        _root: &Path,
        _root_name: &str,
        _counters: &ScanCounters,
    ) -> Option<(Vec<FsNode>, Vec<String>, Vec<u32>, Vec<u32>, u64)> {
        None
    }
}

#[cfg(not(windows))]
mod win_fast {
    use super::{RawDirTree, RawFile, ScanCounters};
    use std::fs;
    use std::path::Path;
    use std::sync::atomic::Ordering;

    pub fn list_drives() -> Vec<super::DriveInfo> {
        vec![super::DriveInfo {
            root: "/".to_string(),
            total_bytes: 0,
            free_bytes: 0,
        }]
    }

    fn scan_dir_posix(path: &Path, name_off: u32, name_len: u16, counters: &ScanCounters) -> RawDirTree {
        if counters.is_cancelled() {
            return RawDirTree::empty(name_off, name_len, 0);
        }
        let Ok(rd) = fs::read_dir(path) else {
            return RawDirTree::empty(name_off, name_len, 1);
        };
        let mut dir_names = String::new();
        let mut files = Vec::new();
        let mut sub_entries = Vec::new();
        let mut skipped = 0u64;
        let mut bytes = 0u64;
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
            let n_str = entry.file_name().to_string_lossy().into_owned();
            let off = dir_names.len().min(u32::MAX as usize) as u32;
            dir_names.push_str(&n_str);
            let len = (dir_names.len().saturating_sub(off as usize)).min(u16::MAX as usize) as u16;
            if meta.is_dir() {
                sub_entries.push((entry.path(), off, len));
            } else {
                let sz = meta.len();
                bytes += sz;
                files.push(RawFile {
                    name_off: off,
                    name_len: len,
                    size: sz,
                });
            }
        }
        counters.dirs.fetch_add(1, Ordering::Relaxed);
        if !files.is_empty() {
            counters.files.fetch_add(files.len() as u64, Ordering::Relaxed);
            counters.bytes.fetch_add(bytes, Ordering::Relaxed);
        }
        let subdirs: Vec<RawDirTree> = sub_entries
            .into_iter()
            .map(|(p, o, l)| scan_dir_posix(&p, o, l, counters))
            .collect();
        let size = bytes + subdirs.iter().map(|d| d.size).sum::<u64>();
        RawDirTree {
            name_off,
            name_len,
            dir_names,
            files,
            subdirs,
            skipped,
            size,
            sorted_children: Vec::new(),
        }
    }

    pub fn scan_tree(root: &Path, counters: &ScanCounters) -> RawDirTree {
        scan_dir_posix(root, 0, 0, counters)
    }
}

pub fn list_drives() -> Vec<DriveInfo> {
    win_fast::list_drives()
}

struct SubtreeArena {
    nodes: Vec<FsNode>,
    names: String,
    children: Vec<u32>,
    file_ids: Vec<u32>,
    skipped: u64,
}

fn flatten_subtree_into(
    raw: RawDirTree,
    parent: u32,
    name_off: u32,
    name_len: u16,
    name_chunk: u16,
    out: &mut SubtreeArena,
) -> u32 {
    out.skipped += raw.skipped;
    let id = out.nodes.len() as u32;
    out.nodes.push(FsNode {
        parent,
        is_dir: true,
        size: raw.size,
        file_count: 0,
        dir_count: 0,
        name_chunk,
        name_len,
        name_off,
        children_start: 0,
        children_len: 0,
    });

    let base_name_off = out.names.len() as u32;
    out.names.push_str(&raw.dir_names);

    let count = raw.subdirs.len() + raw.files.len();
    let c_start = out.children.len();
    out.children.resize(c_start + count, 0);

    let mut total_files = 0u32;
    let mut total_dirs = 0u32;
    let mut child_idx = 0usize;

    for sub in raw.subdirs {
        let s_off = base_name_off.saturating_add(sub.name_off);
        let s_len = sub.name_len;
        let child_id = flatten_subtree_into(sub, id, s_off, s_len, name_chunk, out);
        let child = &out.nodes[child_id as usize];
        total_files = total_files.saturating_add(child.file_count);
        total_dirs = total_dirs.saturating_add(1 + child.dir_count);
        out.children[c_start + child_idx] = child_id;
        child_idx += 1;
    }

    for f in raw.files {
        let fid = out.nodes.len() as u32;
        total_files = total_files.saturating_add(1);
        out.nodes.push(FsNode {
            parent: id,
            is_dir: false,
            size: f.size,
            file_count: 1,
            dir_count: 0,
            name_chunk,
            name_len: f.name_len,
            name_off: base_name_off.saturating_add(f.name_off),
            children_start: 0,
            children_len: 0,
        });
        out.file_ids.push(fid);
        out.children[c_start + child_idx] = fid;
        child_idx += 1;
    }

    if raw.sorted_children.is_empty() {
        let nodes_ref = &out.nodes;
        out.children[c_start..c_start + count]
            .sort_unstable_by(|&a, &b| nodes_ref[b as usize].size.cmp(&nodes_ref[a as usize].size));
    } else {
        let mut perm = raw.sorted_children;
        for slot in &mut perm {
            *slot = out.children[c_start + *slot as usize];
        }
        out.children[c_start..c_start + count].copy_from_slice(&perm);
    }

    let node = &mut out.nodes[id as usize];
    node.file_count = total_files;
    node.dir_count = total_dirs;
    node.children_start = c_start as u32;
    node.children_len = count as u32;
    id
}

fn flatten_raw_parallel(
    mut raw: RawDirTree,
    root_name: &str,
) -> (Vec<FsNode>, Vec<String>, Vec<u32>, Vec<u32>, u64) {
    let mut skipped_total = raw.skipped;
    let root_subdirs = std::mem::take(&mut raw.subdirs);
    let root_files = std::mem::take(&mut raw.files);
    let mut root_names = std::mem::take(&mut raw.dir_names);
    root_names.reserve(root_name.len());
    let root_n_off = root_names.len() as u32;
    root_names.push_str(root_name);
    let root_n_len = root_name.len().min(u16::MAX as usize) as u16;

    if root_subdirs.len() <= 1 {
        let mut out = SubtreeArena {
            nodes: Vec::with_capacity(1024),
            names: String::with_capacity(root_names.len() + 4096),
            children: Vec::with_capacity(1024),
            file_ids: Vec::with_capacity(512),
            skipped: 0,
        };
        raw.subdirs = root_subdirs;
        raw.files = root_files;
        raw.dir_names = root_names;
        flatten_subtree_into(raw, NO_PARENT, root_n_off, root_n_len, 0, &mut out);
        return (
            out.nodes,
            vec![out.names],
            out.children,
            out.file_ids,
            out.skipped,
        );
    }

    let sub_arenas: Vec<(u32, u16, SubtreeArena)> = root_subdirs
        .into_par_iter()
        .map(|sub| {
            let mut out = SubtreeArena {
                nodes: Vec::with_capacity(256),
                names: String::with_capacity(4096),
                children: Vec::with_capacity(256),
                file_ids: Vec::with_capacity(128),
                skipped: 0,
            };
            let s_off = sub.name_off;
            let s_len = sub.name_len;
            flatten_subtree_into(sub, NO_PARENT, s_off, s_len, 0, &mut out);
            (s_off, s_len, out)
        })
        .collect();

    let top_count = sub_arenas.len() + root_files.len();
    let total_nodes = 1
        + root_files.len()
        + sub_arenas
            .iter()
            .map(|(_, _, a)| a.nodes.len())
            .sum::<usize>();
    let total_children = top_count
        + sub_arenas
            .iter()
            .map(|(_, _, a)| a.children.len())
            .sum::<usize>();
    let total_files_est = root_files.len()
        + sub_arenas
            .iter()
            .map(|(_, _, a)| a.file_ids.len())
            .sum::<usize>();

    let mut nodes = Vec::with_capacity(total_nodes);
    let mut name_chunks = Vec::with_capacity(1 + sub_arenas.len());
    name_chunks.push(root_names);
    let mut children_arena = Vec::with_capacity(total_children);
    let mut file_ids = Vec::with_capacity(total_files_est);

    nodes.push(FsNode {
        parent: NO_PARENT,
        is_dir: true,
        size: raw.size,
        file_count: 0,
        dir_count: 0,
        name_chunk: 0,
        name_len: root_n_len,
        name_off: root_n_off,
        children_start: 0,
        children_len: top_count as u32,
    });
    children_arena.resize(top_count, 0);

    let mut total_files = 0u32;
    let mut total_dirs = 0u32;
    let mut top_idx = 0usize;

    for (orig_off, orig_len, sub) in sub_arenas {
        skipped_total += sub.skipped;
        let chunk_idx = name_chunks.len() as u16;
        let mut sub_names = sub.names;
        let root_slice_in_0 = name_chunks[0]
            .get(orig_off as usize..orig_off as usize + orig_len as usize)
            .unwrap_or("")
            .to_owned();
        let sub_root_name_off = sub_names.len() as u32;
        sub_names.push_str(&root_slice_in_0);
        name_chunks.push(sub_names);

        let node_base = nodes.len() as u32;
        let child_base = children_arena.len() as u32;
        children_arena[top_idx] = node_base;
        top_idx += 1;

        if let Some(sub_root) = sub.nodes.first() {
            total_files = total_files.saturating_add(sub_root.file_count);
            total_dirs = total_dirs.saturating_add(1 + sub_root.dir_count);
        }

        for (i, mut n) in sub.nodes.into_iter().enumerate() {
            if i == 0 {
                n.parent = 0;
                n.name_chunk = chunk_idx;
                n.name_off = sub_root_name_off;
                n.name_len = orig_len;
            } else {
                n.parent += node_base;
                n.name_chunk = chunk_idx;
            }
            if n.children_len > 0 {
                n.children_start += child_base;
            }
            nodes.push(n);
        }
        for cid in sub.children {
            children_arena.push(cid + node_base);
        }
        for fid in sub.file_ids {
            file_ids.push(fid + node_base);
        }
    }

    for f in root_files {
        let fid = nodes.len() as u32;
        total_files = total_files.saturating_add(1);
        nodes.push(FsNode {
            parent: 0,
            is_dir: false,
            size: f.size,
            file_count: 1,
            dir_count: 0,
            name_chunk: 0,
            name_len: f.name_len,
            name_off: f.name_off,
            children_start: 0,
            children_len: 0,
        });
        file_ids.push(fid);
        children_arena[top_idx] = fid;
        top_idx += 1;
    }

    if raw.sorted_children.len() == top_count {
        let mut permutation = raw.sorted_children;
        for slot in &mut permutation {
            *slot = children_arena[*slot as usize];
        }
        children_arena[..top_count].copy_from_slice(&permutation);
    } else {
        let nodes_ref = &nodes;
        children_arena[..top_count]
            .sort_unstable_by(|&a, &b| nodes_ref[b as usize].size.cmp(&nodes_ref[a as usize].size));
    }
    nodes[0].file_count = total_files;
    nodes[0].dir_count = total_dirs;

    (nodes, name_chunks, children_arena, file_ids, skipped_total)
}

#[inline]
fn pack_ext_key(ext: &str) -> Option<u64> {
    let bytes = ext.as_bytes();
    if bytes.len() > 7 {
        return None;
    }
    let mut k = (bytes.len() as u64) << 56;
    for (i, &b) in bytes.iter().enumerate() {
        if b >= 0x80 {
            return None;
        }
        k |= (b.to_ascii_lowercase() as u64) << (i * 8);
    }
    Some(k)
}

#[inline]
fn unpack_ext_key(k: u64) -> String {
    let len = ((k >> 56) & 0x0F) as usize;
    let mut buf = [0u8; 7];
    for (i, b) in buf.iter_mut().take(len).enumerate() {
        *b = ((k >> (i * 8)) & 0xFF) as u8;
    }
    String::from_utf8_lossy(&buf[..len]).into_owned()
}

struct ExtBucket {
    fast: HashMap<u64, (u32, u64)>,
    slow: HashMap<String, (u32, u64)>,
}

impl ExtBucket {
    fn with_capacity(cap: usize) -> Self {
        Self {
            fast: HashMap::with_capacity(cap),
            slow: HashMap::new(),
        }
    }

    #[inline]
    fn add(&mut self, ext: &str, size: u64) {
        if let Some(k) = pack_ext_key(ext) {
            let e = self.fast.entry(k).or_insert((0, 0));
            e.0 = e.0.saturating_add(1);
            e.1 += size;
        } else {
            let key = ext.to_ascii_lowercase();
            let e = self.slow.entry(key).or_insert((0, 0));
            e.0 = e.0.saturating_add(1);
            e.1 += size;
        }
    }

    fn merge(&mut self, mut other: Self) {
        if self.fast.len() < other.fast.len() {
            std::mem::swap(&mut self.fast, &mut other.fast);
        }
        if self.slow.len() < other.slow.len() {
            std::mem::swap(&mut self.slow, &mut other.slow);
        }
        for (k, (c, s)) in other.fast {
            let e = self.fast.entry(k).or_insert((0, 0));
            e.0 = e.0.saturating_add(c);
            e.1 += s;
        }
        for (k, (c, s)) in other.slow {
            let e = self.slow.entry(k).or_insert((0, 0));
            e.0 = e.0.saturating_add(c);
            e.1 += s;
        }
    }
}

pub(crate) fn compute_extension_stats(
    nodes: &[FsNode],
    name_chunks: &[String],
    file_ids: &[u32],
) -> Vec<ExtensionStat> {
    let acc_chunk = |chunk: &[u32]| {
        let mut local = ExtBucket::with_capacity(128);
        for &fid in chunk {
            let Some(node) = nodes.get(fid as usize) else {
                continue;
            };
            if node.parent == NO_PARENT {
                continue;
            }
            let name = name_chunks
                .get(node.name_chunk as usize)
                .and_then(|c| {
                    let s = node.name_off as usize;
                    c.get(s..s + node.name_len as usize)
                })
                .unwrap_or("");
            local.add(ext_from_name(name), node.size);
        }
        local
    };

    let merged = if file_ids.len() >= 8192 {
        let chunk_size = (file_ids.len() / (rayon::current_num_threads() * 4).max(1)).max(16_384);
        file_ids
            .par_chunks(chunk_size)
            .map(acc_chunk)
            .reduce(
                || ExtBucket::with_capacity(128),
                |mut a, b| {
                    a.merge(b);
                    a
                },
            )
    } else {
        acc_chunk(file_ids)
    };

    let mut stats: Vec<ExtensionStat> =
        Vec::with_capacity(merged.fast.len() + merged.slow.len());
    for (k, (file_count, total_bytes)) in merged.fast {
        let ext = unpack_ext_key(k);
        let category = category_name(&ext);
        stats.push(ExtensionStat {
            ext: ext.into_boxed_str(),
            category,
            file_count,
            total_bytes,
        });
    }
    for (ext, (file_count, total_bytes)) in merged.slow {
        let category = category_name(&ext);
        stats.push(ExtensionStat {
            ext: ext.into_boxed_str(),
            category,
            file_count,
            total_bytes,
        });
    }
    stats.sort_unstable_by(|a, b| b.total_bytes.cmp(&a.total_bytes));
    stats
}

pub fn scan_path(root: &Path, counters: &ScanCounters) -> ScanReport {
    let started = Instant::now();
    let root_name: Box<str> = root
        .file_name()
        .and_then(|n| n.to_str())
        .filter(|s| !s.is_empty())
        .map(|s| s.to_owned().into_boxed_str())
        .unwrap_or_else(|| root.display().to_string().into_boxed_str());

    let mut scan_engine = "NtQueryDirectoryFile";
    let (mut nodes, name_chunks, children_arena, mut file_ids, skipped_entries) =
        if let Some(mft_res) = ntfs_mft::try_scan_ntfs(root, &root_name, counters) {
            scan_engine = "NTFS $MFT";
            mft_res
        } else if !counters.is_cancelled() {
            counters.set_phase(ScanPhase::Enumerating);
            counters.files.store(0, Ordering::Relaxed);
            counters.dirs.store(0, Ordering::Relaxed);
            counters.bytes.store(0, Ordering::Relaxed);

            let threads = effective_worker_threads(true);
            let walk_started = Instant::now();
            let raw = match rayon::ThreadPoolBuilder::new().num_threads(threads).build() {
                Ok(pool) => pool.install(|| win_fast::scan_tree(root, counters)),
                Err(_) => win_fast::scan_tree(root, counters),
            };
            counters
                .directory_walk_ms
                .store(walk_started.elapsed().as_millis() as u64, Ordering::Relaxed);
            counters.set_phase(ScanPhase::BuildingTree);
            if counters.is_cancelled() {
                (Vec::new(), Vec::new(), Vec::new(), Vec::new(), 0)
            } else {
                run_in_cpu_pool(false, || flatten_raw_parallel(raw, &root_name))
            }
        } else {
            (Vec::new(), Vec::new(), Vec::new(), Vec::new(), 0)
        };

    let cancelled = counters.is_cancelled();
    if cancelled {
        return ScanReport {
            root: root.to_path_buf(),
            nodes: Vec::new(),
            name_chunks: Vec::new(),
            children_arena: Vec::new(),
            largest_files: Vec::new(),
            extensions: Vec::new(),
            total_bytes: 0,
            total_files: 0,
            total_dirs: 0,
            skipped_entries: 0,
            duration_ms: started.elapsed().as_millis() as u64,
            scan_engine,
            cancelled: true,
        };
    }

    counters
        .tree_ready_ms
        .store(started.elapsed().as_millis() as u64, Ordering::Relaxed);
    counters.set_phase(ScanPhase::Indexing);
    let (extensions, pairs) = run_in_cpu_pool(false, || {
        let extensions = || compute_extension_stats(&nodes, &name_chunks, &file_ids);
        let sorted_pairs = || {
            let mut pairs: Vec<(u64, u32)> = file_ids
                .par_iter()
                .map(|&id| (nodes[id as usize].size, id))
                .collect();
            pairs.par_sort_unstable_by(|a, b| b.0.cmp(&a.0));
            pairs
        };
        if file_ids.len() >= 250_000 {
            rayon::join(extensions, sorted_pairs)
        } else {
            (extensions(), sorted_pairs())
        }
    });
    for (id, (_, sorted_id)) in file_ids.iter_mut().zip(pairs) {
        *id = sorted_id;
    }
    if ram_limit_mb() < 2048 {
        nodes.shrink_to_fit();
        file_ids.shrink_to_fit();
    }

    let total_bytes = nodes.first().map(|n| n.size).unwrap_or(0);
    let total_files = nodes.first().map(|n| n.file_count as u64).unwrap_or(0);
    let total_dirs = nodes.first().map(|n| n.dir_count as u64).unwrap_or(0);

    ScanReport {
        root: root.to_path_buf(),
        nodes,
        name_chunks,
        children_arena,
        largest_files: file_ids,
        extensions,
        total_bytes,
        total_files,
        total_dirs,
        skipped_entries,
        duration_ms: started.elapsed().as_millis() as u64,
        scan_engine,
        cancelled: counters.is_cancelled(),
    }
}

fn rel_components_from_root(root: &Path, full: &Path) -> Option<Vec<String>> {
    if let Ok(rel) = full.strip_prefix(root) {
        let comps: Vec<String> = rel
            .components()
            .filter_map(|c| match c {
                std::path::Component::Normal(s) => Some(s.to_string_lossy().into_owned()),
                _ => None,
            })
            .collect();
        return Some(comps);
    }
    let root_s = root
        .to_string_lossy()
        .replace('/', "\\")
        .trim_end_matches('\\')
        .to_string();
    let full_s = full.to_string_lossy().replace('/', "\\");
    let full_s = full_s.trim_end_matches('\\');
    if full_s.eq_ignore_ascii_case(&root_s) {
        return Some(Vec::new());
    }
    let (prefix, rest) = (full_s.get(..root_s.len())?, full_s.get(root_s.len()..)?);
    if !prefix.eq_ignore_ascii_case(&root_s) || !rest.starts_with('\\') {
        return None;
    }
    let comps: Vec<String> = rest[1..]
        .split('\\')
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .collect();
    Some(comps)
}

impl ScanReport {
    pub(crate) fn excluded_folder_id(&self, path: &Path) -> Option<u32> {
        if rel_components_from_root(path, &self.root).is_some() {
            return self.nodes.first().map(|_| 0);
        }
        let mut id = 0;
        for component in rel_components_from_root(&self.root, path)? {
            id = self.find_child(id, &component)?;
        }
        self.nodes
            .get(id as usize)
            .filter(|node| node.is_dir)
            .map(|_| id)
    }

    fn push_name(&mut self, s: &str) -> (u16, u32, u16) {
        let need_new = self
            .name_chunks
            .last()
            .is_none_or(|c| c.len().saturating_add(s.len()) > 128 * 1024 * 1024);
        if need_new {
            self.name_chunks.push(String::with_capacity(s.len().max(4096)));
        }
        let chunk_idx = (self.name_chunks.len() - 1) as u16;
        let chunk = &mut self.name_chunks[chunk_idx as usize];
        let off = chunk.len() as u32;
        chunk.push_str(s);
        let len = s.len().min(u16::MAX as usize) as u16;
        (chunk_idx, off, len)
    }

    fn set_node_children(&mut self, id: u32, kids: &[u32]) {
        let old_start = self.nodes[id as usize].children_start as usize;
        let old_len = self.nodes[id as usize].children_len as usize;
        if kids.len() <= old_len {
            self.children_arena[old_start..old_start + kids.len()].copy_from_slice(kids);
            self.nodes[id as usize].children_len = kids.len() as u32;
        } else {
            let new_start = self.children_arena.len() as u32;
            self.children_arena.extend_from_slice(kids);
            self.nodes[id as usize].children_start = new_start;
            self.nodes[id as usize].children_len = kids.len() as u32;
        }
    }

    fn find_child(&self, dir_id: u32, name: &str) -> Option<u32> {
        for &cid in self.node_children(dir_id) {
            if self.nodes.get(cid as usize).is_some()
                && self.node_name(cid).eq_ignore_ascii_case(name)
            {
                return Some(cid);
            }
        }
        None
    }

    fn sort_dir_children(&mut self, dir_id: u32) {
        let start = self.nodes[dir_id as usize].children_start as usize;
        let len = self.nodes[dir_id as usize].children_len as usize;
        let nodes_ref = &self.nodes;
        if let Some(slice) = self.children_arena.get_mut(start..start + len) {
            slice.sort_unstable_by(|&a, &b| nodes_ref[b as usize].size.cmp(&nodes_ref[a as usize].size));
        }
    }

    fn propagate_delta_up(&mut self, start_dir: u32, size_delta: i64, file_delta: i64, dir_delta: i64) {
        let mut cur = start_dir;
        loop {
            let Some(node) = self.nodes.get_mut(cur as usize) else {
                break;
            };
            if size_delta >= 0 {
                node.size = node.size.saturating_add(size_delta as u64);
            } else {
                node.size = node.size.saturating_sub(size_delta.unsigned_abs());
            }
            if file_delta >= 0 {
                node.file_count = node.file_count.saturating_add(file_delta as u32);
            } else {
                node.file_count = node.file_count.saturating_sub(file_delta.unsigned_abs() as u32);
            }
            if dir_delta >= 0 {
                node.dir_count = node.dir_count.saturating_add(dir_delta as u32);
            } else {
                node.dir_count = node.dir_count.saturating_sub(dir_delta.unsigned_abs() as u32);
            }
            let parent = node.parent;
            self.sort_dir_children(cur);
            if parent == NO_PARENT {
                break;
            }
            cur = parent;
        }
        if let Some(root_node) = self.nodes.first() {
            self.total_bytes = root_node.size;
            self.total_files = root_node.file_count as u64;
            self.total_dirs = root_node.dir_count as u64;
        }
    }

    fn tombstone_subtree(&mut self, root_id: u32) {
        let mut stack = vec![root_id];
        while let Some(id) = stack.pop() {
            if let Some(node) = self.nodes.get_mut(id as usize) {
                let s = node.children_start as usize;
                let e = s + node.children_len as usize;
                if let Some(kids) = self.children_arena.get(s..e) {
                    stack.extend_from_slice(kids);
                }
                node.parent = NO_PARENT;
                node.size = 0;
                node.file_count = 0;
                node.dir_count = 0;
                node.children_len = 0;
            }
        }
    }

    fn remove_node_id(&mut self, target_id: u32) -> bool {
        let Some(node) = self.nodes.get(target_id as usize) else {
            return false;
        };
        let parent = node.parent;
        if parent == NO_PARENT {
            return false;
        }
        let rm_size = node.size as i64;
        let rm_files = node.file_count as i64;
        let rm_dirs = node.dir_count as i64 + if node.is_dir { 1 } else { 0 };

        let mut kids = self.node_children(parent).to_vec();
        let before = kids.len();
        kids.retain(|&c| c != target_id);
        if before == kids.len() {
            return false;
        }
        self.set_node_children(parent, &kids);

        self.tombstone_subtree(target_id);
        self.propagate_delta_up(parent, -rm_size, -rm_files, -rm_dirs);
        true
    }

    pub fn remove_paths(&mut self, paths: &[PathBuf]) -> bool {
        if self.nodes.is_empty() || paths.is_empty() {
            return false;
        }
        let mut changed = false;
        for full in paths {
            let Some(comps) = rel_components_from_root(&self.root, full) else {
                continue;
            };
            if comps.is_empty() {
                continue;
            }
            let mut cur = 0u32;
            let mut found = true;
            for name in comps {
                if let Some(next) = self.find_child(cur, &name) {
                    cur = next;
                } else {
                    found = false;
                    break;
                }
            }
            if found && self.remove_node_id(cur) {
                changed = true;
            }
        }
        if changed {
            let nodes_ref = &self.nodes;
            self.largest_files
                .retain(|&fid| nodes_ref.get(fid as usize).is_some_and(|n| n.parent != NO_PARENT));
            self.extensions =
                compute_extension_stats(&self.nodes, &self.name_chunks, &self.largest_files);
        }
        changed
    }

    pub fn apply_fs_changes(&mut self, paths: &[PathBuf]) -> bool {
        if self.nodes.is_empty() || paths.is_empty() {
            return false;
        }
        let mut changed = false;
        let mut top_dirty = false;

        for full in paths {
            let Some(comps) = rel_components_from_root(&self.root, full) else {
                continue;
            };
            if comps.is_empty() {
                continue;
            }
            let meta_res = std::fs::symlink_metadata(full);

            let mut cur = 0u32;
            let mut missing_parent = false;
            for dir_name in &comps[..comps.len() - 1] {
                if let Some(next) = self.find_child(cur, dir_name) {
                    cur = next;
                } else if meta_res.is_ok() {
                    let (name_chunk, name_off, name_len) = self.push_name(dir_name);
                    let new_dir_id = self.nodes.len() as u32;
                    self.nodes.push(FsNode {
                        parent: cur,
                        is_dir: true,
                        size: 0,
                        file_count: 0,
                        dir_count: 0,
                        name_chunk,
                        name_len,
                        name_off,
                        children_start: 0,
                        children_len: 0,
                    });
                    let mut kids = self.node_children(cur).to_vec();
                    kids.push(new_dir_id);
                    self.set_node_children(cur, &kids);
                    self.propagate_delta_up(cur, 0, 0, 1);
                    cur = new_dir_id;
                    changed = true;
                } else {
                    missing_parent = true;
                    break;
                }
            }
            if missing_parent {
                continue;
            }

            let leaf_name = &comps[comps.len() - 1];
            let existing = self.find_child(cur, leaf_name);

            match meta_res {
                Err(_) => {
                    if let Some(nid) = existing {
                        if self.remove_node_id(nid) {
                            changed = true;
                            top_dirty = true;
                        }
                    }
                }
                Ok(meta) if !meta.file_type().is_symlink() => {
                    if meta.is_dir() {
                        if existing.is_none() {
                            let (name_chunk, name_off, name_len) = self.push_name(leaf_name);
                            let new_dir_id = self.nodes.len() as u32;
                            self.nodes.push(FsNode {
                                parent: cur,
                                is_dir: true,
                                size: 0,
                                file_count: 0,
                                dir_count: 0,
                                name_chunk,
                                name_len,
                                name_off,
                                children_start: 0,
                                children_len: 0,
                            });
                            let mut kids = self.node_children(cur).to_vec();
                            kids.push(new_dir_id);
                            self.set_node_children(cur, &kids);
                            self.propagate_delta_up(cur, 0, 0, 1);
                            changed = true;
                        }
                    } else {
                        let new_size = meta.len();
                        if let Some(fid) = existing {
                            if !self.nodes[fid as usize].is_dir {
                                let old_size = self.nodes[fid as usize].size;
                                if new_size != old_size {
                                    self.nodes[fid as usize].size = new_size;
                                    let delta = new_size as i64 - old_size as i64;
                                    self.propagate_delta_up(cur, delta, 0, 0);
                                    changed = true;
                                    if new_size >= 262_144 || old_size >= 262_144 {
                                        top_dirty = true;
                                    }
                                }
                            }
                        } else {
                            let (name_chunk, name_off, name_len) = self.push_name(leaf_name);
                            let new_id = self.nodes.len() as u32;
                            self.nodes.push(FsNode {
                                parent: cur,
                                is_dir: false,
                                size: new_size,
                                file_count: 1,
                                dir_count: 0,
                                name_chunk,
                                name_len,
                                name_off,
                                children_start: 0,
                                children_len: 0,
                            });
                            let mut kids = self.node_children(cur).to_vec();
                            kids.push(new_id);
                            self.set_node_children(cur, &kids);
                            self.largest_files.push(new_id);
                            self.propagate_delta_up(cur, new_size as i64, 1, 0);
                            changed = true;
                            if new_size >= 262_144 || self.largest_files.len() < 1000 {
                                top_dirty = true;
                            }
                        }
                    }
                }
                Ok(_) => {}
            }
        }

        if top_dirty {
            let nodes_ref = &self.nodes;
            self.largest_files
                .retain(|&fid| nodes_ref.get(fid as usize).is_some_and(|n| n.parent != NO_PARENT));
            self.largest_files
                .sort_unstable_by(|&a, &b| nodes_ref[b as usize].size.cmp(&nodes_ref[a as usize].size));
            self.extensions =
                compute_extension_stats(&self.nodes, &self.name_chunks, &self.largest_files);
        }
        changed
    }
}

#[cfg(windows)]
pub mod fs_watcher {
    use super::win_fast::to_wide;
    use eframe::egui;
    use std::collections::HashSet;
    use std::path::{Path, PathBuf};
    use std::sync::mpsc::{self, Receiver};
    use std::thread::{self, JoinHandle};

    const FILE_LIST_DIRECTORY: u32 = 0x0001;
    const FILE_SHARE_ALL: u32 = 0x1 | 0x2 | 0x4;
    const OPEN_EXISTING: u32 = 3;
    const FILE_FLAG_BACKUP_SEMANTICS: u32 = 0x0200_0000;
    const FILE_FLAG_OVERLAPPED: u32 = 0x4000_0000;
    const FILE_NOTIFY_CHANGE_FILE_NAME: u32 = 0x0001;
    const FILE_NOTIFY_CHANGE_DIR_NAME: u32 = 0x0002;
    const FILE_NOTIFY_CHANGE_SIZE: u32 = 0x0008;
    const WAIT_OBJECT_0: u32 = 0;
    const ERROR_IO_PENDING: u32 = 997;

    #[repr(C)]
    struct Overlapped {
        internal: usize,
        internal_high: usize,
        offset: u32,
        offset_high: u32,
        h_event: isize,
    }

    extern "system" {
        fn CreateFileW(
            lp_file_name: *const u16,
            dw_desired_access: u32,
            dw_share_mode: u32,
            lp_security_attributes: *const std::ffi::c_void,
            dw_creation_disposition: u32,
            dw_flags_and_attributes: u32,
            h_template_file: isize,
        ) -> isize;
        fn CreateEventW(
            lp_event_attributes: *const std::ffi::c_void,
            b_manual_reset: i32,
            b_initial_state: i32,
            lp_name: *const u16,
        ) -> isize;
        fn SetEvent(h_event: isize) -> i32;
        fn ResetEvent(h_event: isize) -> i32;
        fn WaitForSingleObject(h_handle: isize, dw_milliseconds: u32) -> u32;
        fn WaitForMultipleObjects(
            n_count: u32,
            lp_handles: *const isize,
            b_wait_all: i32,
            dw_milliseconds: u32,
        ) -> u32;
        fn ReadDirectoryChangesW(
            h_directory: isize,
            lp_buffer: *mut u8,
            n_buffer_length: u32,
            b_watch_subtree: i32,
            dw_notify_filter: u32,
            lp_bytes_returned: *mut u32,
            lp_overlapped: *mut Overlapped,
            lp_completion_routine: *const std::ffi::c_void,
        ) -> i32;
        fn GetOverlappedResult(
            h_file: isize,
            lp_overlapped: *const std::ffi::c_void,
            lp_number_of_bytes_transferred: *mut u32,
            b_wait: i32,
        ) -> i32;
        fn CancelIo(h_file: isize) -> i32;
        fn GetLastError() -> u32;
        fn CloseHandle(h_object: isize) -> i32;
    }

    pub struct FsWatcher {
        stop_event: isize,
        handle: Option<JoinHandle<()>>,
        pub rx: Receiver<Vec<PathBuf>>,
    }

    impl FsWatcher {
        pub fn start(root: PathBuf, ctx: egui::Context) -> Option<Self> {
            let wide = to_wide(&root.to_string_lossy());
            let dir_handle = unsafe {
                CreateFileW(
                    wide.as_ptr(),
                    FILE_LIST_DIRECTORY,
                    FILE_SHARE_ALL,
                    std::ptr::null(),
                    OPEN_EXISTING,
                    FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OVERLAPPED,
                    0,
                )
            };
            if dir_handle == -1 || dir_handle == 0 {
                return None;
            }
            let stop_event = unsafe { CreateEventW(std::ptr::null(), 1, 0, std::ptr::null()) };
            if stop_event == 0 {
                unsafe { CloseHandle(dir_handle) };
                return None;
            }
            let io_event = unsafe { CreateEventW(std::ptr::null(), 1, 0, std::ptr::null()) };
            if io_event == 0 {
                unsafe {
                    CloseHandle(stop_event);
                    CloseHandle(dir_handle);
                }
                return None;
            }

            let (tx, rx) = mpsc::channel();
            let handle = thread::spawn(move || {
                let mut buf = vec![0u8; 64 * 1024];
                let mask = FILE_NOTIFY_CHANGE_FILE_NAME
                    | FILE_NOTIFY_CHANGE_DIR_NAME
                    | FILE_NOTIFY_CHANGE_SIZE;

                loop {
                    unsafe { ResetEvent(io_event) };
                    let mut ov = Overlapped {
                        internal: 0,
                        internal_high: 0,
                        offset: 0,
                        offset_high: 0,
                        h_event: io_event,
                    };
                    let mut dummy = 0u32;
                    let ok = unsafe {
                        ReadDirectoryChangesW(
                            dir_handle,
                            buf.as_mut_ptr(),
                            buf.len() as u32,
                            1,
                            mask,
                            &mut dummy,
                            &mut ov,
                            std::ptr::null(),
                        )
                    };
                    if ok == 0 && unsafe { GetLastError() } != ERROR_IO_PENDING {
                        break;
                    }

                    let handles = [stop_event, io_event];
                    let wait = unsafe { WaitForMultipleObjects(2, handles.as_ptr(), 0, u32::MAX) };
                    if wait != WAIT_OBJECT_0 + 1 {
                        // Keep the overlapped state and buffer alive until cancellation completes.
                        let mut transferred = 0u32;
                        unsafe {
                            CancelIo(dir_handle);
                            GetOverlappedResult(
                                dir_handle,
                                &mut ov as *mut Overlapped as *const std::ffi::c_void,
                                &mut transferred,
                                1,
                            );
                        }
                        break;
                    }

                    let mut transferred = 0u32;
                    if unsafe {
                        GetOverlappedResult(
                            dir_handle,
                            &mut ov as *mut Overlapped as *const std::ffi::c_void,
                            &mut transferred,
                            0,
                        )
                    } == 0
                    {
                        break;
                    }
                    if transferred == 0 {
                        continue;
                    }

                    let mut batch: HashSet<PathBuf> = HashSet::new();
                    Self::parse_notify_buf(&root, &buf[..transferred as usize], &mut batch);

                    // Coalesce rapid bursts over 200ms without spinning CPU
                    if unsafe { WaitForSingleObject(stop_event, 200) } == WAIT_OBJECT_0 {
                        break;
                    }

                    if !batch.is_empty() {
                        let list: Vec<PathBuf> = batch.into_iter().take(512).collect();
                        if tx.send(list).is_err() {
                            break;
                        }
                        ctx.request_repaint();
                    }
                }

                unsafe {
                    CloseHandle(io_event);
                    CloseHandle(dir_handle);
                }
            });

            Some(Self {
                stop_event,
                handle: Some(handle),
                rx,
            })
        }

        fn parse_notify_buf(root: &Path, buf: &[u8], out: &mut HashSet<PathBuf>) {
            let mut off = 0usize;
            while off + 12 <= buf.len() {
                let next_off = u32::from_le_bytes([buf[off], buf[off + 1], buf[off + 2], buf[off + 3]]) as usize;
                let name_bytes = u32::from_le_bytes([buf[off + 8], buf[off + 9], buf[off + 10], buf[off + 11]]) as usize;
                let name_start = off + 12;
                let name_end = (name_start + name_bytes).min(buf.len());
                if name_end > name_start {
                    let utf16: Vec<u16> = buf[name_start..name_end]
                        .chunks_exact(2)
                        .map(|c| u16::from_le_bytes([c[0], c[1]]))
                        .collect();
                    let rel = String::from_utf16_lossy(&utf16);
                    out.insert(root.join(rel));
                }
                if next_off == 0 || off + next_off > buf.len() {
                    break;
                }
                off += next_off;
            }
        }
    }

    impl Drop for FsWatcher {
        fn drop(&mut self) {
            unsafe {
                SetEvent(self.stop_event);
            }
            if let Some(h) = self.handle.take() {
                let _ = h.join();
            }
            unsafe {
                CloseHandle(self.stop_event);
            }
        }
    }
}

#[cfg(not(windows))]
pub mod fs_watcher {
    use eframe::egui;
    use std::path::PathBuf;
    use std::sync::mpsc::{self, Receiver};

    pub struct FsWatcher {
        pub rx: Receiver<Vec<PathBuf>>,
    }

    impl FsWatcher {
        pub fn start(_root: PathBuf, _ctx: egui::Context) -> Option<Self> {
            let (_tx, rx) = mpsc::channel();
            Some(Self { rx })
        }
    }
}

pub struct DeleteResult {
    pub deleted_count: usize,
    pub freed_bytes: u64,
    pub deleted_paths: Vec<PathBuf>,
    pub errors: Vec<String>,
}

pub fn delete_targets(items: &[(PathBuf, u64, bool)], permanent: bool, empty_only: &std::collections::HashSet<PathBuf>) -> DeleteResult {
    let mut deleted_count = 0usize;
    let mut freed_bytes = 0u64;
    let mut deleted_paths = Vec::new();
    let mut errors = Vec::new();

    if !permanent {
        for (path, size, _) in items {
            if empty_only.contains(path) && !matches!(is_empty_cleanup_directory(path), Ok(true)) {
                errors.push(format!("{}: folder is no longer empty or accessible", path.display()));
                continue;
            }
            match trash::delete(path) {
                Ok(()) => {
                    deleted_count += 1;
                    freed_bytes += *size;
                    deleted_paths.push(path.clone());
                }
                Err(e) => errors.push(format!("{}: {e}", path.display())),
            }
        }
    } else {
        for (path, size, is_dir) in items {
            let res = if empty_only.contains(path) {
                match is_empty_cleanup_directory(path) {
                    Ok(true) => std::fs::remove_dir(path),
                    _ => Err(std::io::Error::other("Folder is no longer empty or accessible")),
                }
            } else if *is_dir {
                std::fs::remove_dir_all(path)
            } else {
                std::fs::remove_file(path)
            };
            match res {
                Ok(()) => {
                    deleted_count += 1;
                    freed_bytes += *size;
                    deleted_paths.push(path.clone());
                }
                Err(e) => errors.push(format!("{}: {e}", path.display())),
            }
        }
    }

    DeleteResult {
        deleted_count,
        freed_bytes,
        deleted_paths,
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

#[cfg(windows)]
pub fn is_elevated() -> bool {
    const TOKEN_QUERY: u32 = 0x0008;
    const TOKEN_ELEVATION_CLASS: u32 = 20;

    #[repr(C)]
    struct TokenElevation {
        token_is_elevated: u32,
    }

    #[link(name = "advapi32")]
    extern "system" {
        fn OpenProcessToken(
            process_handle: *mut std::ffi::c_void,
            desired_access: u32,
            token_handle: *mut *mut std::ffi::c_void,
        ) -> i32;
        fn GetTokenInformation(
            token_handle: *mut std::ffi::c_void,
            token_information_class: u32,
            token_information: *mut std::ffi::c_void,
            token_information_length: u32,
            return_length: *mut u32,
        ) -> i32;
    }
    extern "system" {
        fn GetCurrentProcess() -> *mut std::ffi::c_void;
        fn CloseHandle(h_object: isize) -> i32;
    }

    unsafe {
        let mut token: *mut std::ffi::c_void = std::ptr::null_mut();
        if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) == 0 || token.is_null() {
            return false;
        }
        let mut elevation = TokenElevation {
            token_is_elevated: 0,
        };
        let mut ret_len: u32 = 0;
        let ok = GetTokenInformation(
            token,
            TOKEN_ELEVATION_CLASS,
            &mut elevation as *mut TokenElevation as *mut std::ffi::c_void,
            std::mem::size_of::<TokenElevation>() as u32,
            &mut ret_len,
        );
        CloseHandle(token as isize);
        ok != 0 && elevation.token_is_elevated != 0
    }
}

#[cfg(not(windows))]
pub fn is_elevated() -> bool {
    false
}

#[cfg(windows)]
fn quote_win_arg(arg: &str) -> String {
    let mut out = String::with_capacity(arg.len() + 4);
    out.push('"');
    let mut backslashes = 0usize;
    for ch in arg.chars() {
        if ch == '\\' {
            backslashes += 1;
        } else if ch == '"' {
            for _ in 0..backslashes * 2 + 1 {
                out.push('\\');
            }
            backslashes = 0;
            out.push('"');
        } else {
            for _ in 0..backslashes {
                out.push('\\');
            }
            backslashes = 0;
            out.push(ch);
        }
    }
    for _ in 0..backslashes * 2 {
        out.push('\\');
    }
    out.push('"');
    out
}

#[cfg(windows)]
pub fn relaunch_as_admin(scan_target: Option<&str>) -> Result<(), String> {
    use std::os::windows::ffi::OsStrExt;
    #[link(name = "shell32")]
    extern "system" {
        fn ShellExecuteW(
            hwnd: *mut std::ffi::c_void,
            lp_operation: *const u16,
            lp_file: *const u16,
            lp_parameters: *const u16,
            lp_directory: *const u16,
            n_show_cmd: i32,
        ) -> isize;
    }

    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let op_w: Vec<u16> = "runas\0".encode_utf16().collect();
    let exe_w: Vec<u16> = exe.as_os_str().encode_wide().chain(Some(0)).collect();
    let params_str = match scan_target {
        Some(t) if !t.trim().is_empty() => format!("--gui-scan {}", quote_win_arg(t.trim())),
        _ => String::new(),
    };
    let params_w: Vec<u16> = params_str.encode_utf16().chain(Some(0)).collect();
    let params_ptr = if params_str.is_empty() {
        std::ptr::null()
    } else {
        params_w.as_ptr()
    };

    let res = unsafe {
        ShellExecuteW(
            std::ptr::null_mut(),
            op_w.as_ptr(),
            exe_w.as_ptr(),
            params_ptr,
            std::ptr::null(),
            1,
        )
    };
    if res > 32 {
        Ok(())
    } else if res == 5 || res == 1223 {
        Err("Administrator relaunch was cancelled.".to_string())
    } else {
        Err(format!("Administrator relaunch failed (code {res})."))
    }
}

#[cfg(not(windows))]
pub fn relaunch_as_admin(_scan_target: Option<&str>) -> Result<(), String> {
    Err("Administrator relaunch is only supported on Windows.".to_string())
}

pub struct DiskLimiter {
    bytes_per_sec: AtomicU64,
    next_slot_ns: std::sync::Mutex<u64>,
    epoch: Instant,
}

impl DiskLimiter {
    fn new() -> Self {
        Self {
            bytes_per_sec: AtomicU64::new(0),
            next_slot_ns: std::sync::Mutex::new(0),
            epoch: Instant::now(),
        }
    }

    pub fn set_limit_mbps(&self, mbps: u32) {
        if mbps == 0 || mbps > 1000 {
            self.bytes_per_sec.store(0, Ordering::Relaxed);
        } else {
            self.bytes_per_sec
                .store((mbps as u64).saturating_mul(1024 * 1024), Ordering::Relaxed);
        }
        if let Ok(mut next) = self.next_slot_ns.lock() {
            *next = self.epoch.elapsed().as_nanos() as u64;
        }
    }

    pub fn throttle(&self, bytes: u64) {
        let rate = self.bytes_per_sec.load(Ordering::Relaxed);
        if rate == 0 || bytes == 0 {
            return;
        }
        let now_ns = self.epoch.elapsed().as_nanos() as u64;
        let cost_ns = ((bytes as u128 * 1_000_000_000u128) / (rate as u128)).max(1) as u64;
        let scheduled = {
            let Ok(mut next) = self.next_slot_ns.lock() else {
                return;
            };
            let earliest = now_ns.saturating_sub(150_000_000);
            let s = (*next).max(earliest);
            *next = s.saturating_add(cost_ns);
            s
        };
        if scheduled > now_ns {
            let wait_ns = (scheduled - now_ns).min(2_000_000_000);
            std::thread::sleep(std::time::Duration::from_nanos(wait_ns));
        }
    }
}

pub fn disk_limiter() -> &'static DiskLimiter {
    static LIMITER: std::sync::OnceLock<DiskLimiter> = std::sync::OnceLock::new();
    LIMITER.get_or_init(DiskLimiter::new)
}

static CPU_LIMIT_PCT: AtomicU32 = AtomicU32::new(100);
static RAM_LIMIT_MB: AtomicU32 = AtomicU32::new(2048);

#[cfg(windows)]
fn apply_process_priority(pct: u32) {
    const NORMAL_PRIORITY_CLASS: u32 = 0x0000_0020;
    const IDLE_PRIORITY_CLASS: u32 = 0x0000_0040;
    const BELOW_NORMAL_PRIORITY_CLASS: u32 = 0x0000_4000;
    extern "system" {
        fn GetCurrentProcess() -> *mut std::ffi::c_void;
        fn SetPriorityClass(h_process: *mut std::ffi::c_void, dw_priority_class: u32) -> i32;
    }
    let class = if pct <= 35 {
        IDLE_PRIORITY_CLASS
    } else if pct <= 75 {
        BELOW_NORMAL_PRIORITY_CLASS
    } else {
        NORMAL_PRIORITY_CLASS
    };
    unsafe {
        let _ = SetPriorityClass(GetCurrentProcess(), class);
    }
}

#[cfg(not(windows))]
fn apply_process_priority(_pct: u32) {}

pub fn set_cpu_limit_pct(pct: u32) {
    let clamped = pct.clamp(10, 100);
    CPU_LIMIT_PCT.store(clamped, Ordering::Relaxed);
    apply_process_priority(clamped);
}

pub fn cpu_limit_pct() -> u32 {
    CPU_LIMIT_PCT.load(Ordering::Relaxed).clamp(10, 100)
}

pub fn effective_worker_threads(io_heavy: bool) -> usize {
    let cores = std::thread::available_parallelism()
        .map(|n| n.get())
        .unwrap_or(4);
    let pct = cpu_limit_pct();
    if pct >= 100 {
        if io_heavy {
            cores.clamp(8, 16)
        } else {
            cores.clamp(1, 32)
        }
    } else {
        let scaled = ((cores as f32) * (pct as f32 / 100.0)).round() as usize;
        scaled.clamp(1, cores.max(1))
    }
}

pub fn run_in_cpu_pool<F, R>(io_heavy: bool, op: F) -> R
where
    F: FnOnce() -> R + Send,
    R: Send,
{
    if cpu_limit_pct() >= 100 {
        return op();
    }
    let threads = effective_worker_threads(io_heavy);
    match rayon::ThreadPoolBuilder::new().num_threads(threads).build() {
        Ok(pool) => pool.install(op),
        Err(_) => op(),
    }
}

pub fn set_ram_limit_mb(mb: u32) {
    RAM_LIMIT_MB.store(mb.clamp(128, 2048), Ordering::Relaxed);
}

pub fn ram_limit_mb() -> u32 {
    RAM_LIMIT_MB.load(Ordering::Relaxed).clamp(128, 2048)
}

pub fn effective_treemap_tile_cap() -> usize {
    let mb = ram_limit_mb();
    if mb >= 2048 {
        4000
    } else {
        ((mb as usize * 4000) / 2048).clamp(600, 4000)
    }
}

pub fn effective_tree_row_cap() -> usize {
    let mb = ram_limit_mb();
    if mb >= 2048 {
        2500
    } else {
        ((mb as usize * 2500) / 2048).clamp(350, 2500)
    }
}

#[cfg(test)]
mod cleanup_tests {
    use super::*;
    use std::fs;
    use std::time::{Duration, SystemTime};

    #[test]
    fn cleanup_review_categories_and_empty_revalidation() -> std::io::Result<()> {
        let stamp = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH).unwrap().as_nanos();
        let root = std::env::temp_dir().join(format!("quota-cleanup-test-{stamp}"));
        fs::create_dir_all(root.join("project/target/nested"))?;
        fs::create_dir_all(root.join("project/node_modules"))?;
        fs::create_dir_all(root.join("Downloads"))?;
        fs::create_dir_all(root.join("Users/Example/AppData/Local/Browser/Cache"))?;
        fs::create_dir_all(root.join("project/dist"))?;
        fs::create_dir_all(root.join("Program Files (x86)/Steam/steamapps/shadercache"))?;
        fs::create_dir_all(root.join("Program Files (x86)/Steam/steamapps/common/Game"))?;
        fs::create_dir_all(root.join("empty"))?;
        fs::create_dir_all(root.join("not-empty"))?;
        fs::create_dir_all(root.join("Windows"))?;
        let result = (|| -> std::io::Result<()> {
            fs::write(root.join("project/Cargo.toml"), b"project")?;
            fs::write(root.join("project/package.json"), b"{}")?;
            fs::write(root.join("project/dist/bundle.js"), b"generated")?;
            fs::write(root.join("Users/Example/AppData/Local/Browser/Cache/cache.bin"), b"cache")?;
            fs::write(root.join("backup.bak"), b"backup")?;
            fs::write(root.join("application.log"), b"log")?;
            fs::write(root.join("Program Files (x86)/Steam/steamapps/shadercache/cache.bin"), b"shader")?;
            fs::write(root.join("Program Files (x86)/Steam/steamapps/common/Game/game.bin"), b"game")?;
            fs::write(root.join("project/target/nested/output.bin"), b"data")?;
            fs::write(root.join("project/node_modules/library.js"), b"data")?;
            fs::write(root.join("Downloads/setup.exe"), b"installer")?;
            fs::write(root.join("Downloads/report.pdf"), b"first")?;
            fs::write(root.join("Downloads/report (2).pdf"), b"second")?;
            fs::write(root.join("Downloads/alone (3).pdf"), b"alone")?;
            fs::write(root.join("old.txt"), b"old")?;
            fs::OpenOptions::new().write(true).open(root.join("old.txt"))?.set_times(fs::FileTimes::new().set_modified(SystemTime::now() - Duration::from_secs(400 * 86400)))?;
            fs::write(root.join("not-empty/file"), b"")?;
            fs::write(root.join("Windows/test.tmp"), b"protected")?;
            let report = scan_path(&root, &ScanCounters::new());
            let cancelled = AtomicBool::new(false);
            let find = |kind| find_cleanup_candidates(&report, kind, 0, 365, &cancelled).unwrap();
            let names = |result: &CleanupResult| result.rows.iter().map(|row| report.node_name(row.id)).collect::<Vec<_>>();
            assert_eq!(names(&find(CleanupKind::Suggestions)), vec!["setup.exe"]);
            let dev = find(CleanupKind::Developer);
            assert_eq!(dev.rows.len(), 3);
            assert!(names(&dev).contains(&"target"));
            assert!(names(&dev).contains(&"node_modules"));
            assert_eq!(dev.bytes, 17);
            assert!(names(&dev).contains(&"dist"));
            assert_eq!(find(CleanupKind::Downloads).rows.len(), 4);
            assert_eq!(names(&find(CleanupKind::Backups)), vec!["backup.bak"]);
            assert_eq!(names(&find(CleanupKind::Caches)), vec!["shadercache", "Cache"]);
            assert_eq!(names(&find(CleanupKind::Logs)), vec!["application.log"]);
            assert!(is_protected_system_path(Path::new(r"C:\Windows\System32\kernel32.dll")).is_some());
            assert!(is_protected_system_path(Path::new(r"C:\Windows\explorer.exe")).is_some());
            assert!(is_protected_system_path(Path::new(r"C:\DumpStack.log.tmp")).is_some());
            assert!(is_protected_system_path(Path::new(r"C:\Users\Example\WindowsProject\docs.txt")).is_none());
            assert_eq!(names(&find(CleanupKind::OldFiles)), vec!["old.txt"]);
            assert_eq!(names(&find(CleanupKind::SimilarNames)), vec!["report (2).pdf"]);
            let empty = find(CleanupKind::EmptyFolders);
            assert_eq!(names(&empty), vec!["empty"]);
            let empty_path = root.join("empty");
            fs::write(empty_path.join("new.txt"), b"keep")?;
            let guarded = std::collections::HashSet::from([empty_path.clone()]);
            let deletion = delete_targets(&[(empty_path.clone(), 0, true)], true, &guarded);
            assert_eq!(deletion.deleted_count, 0);
            assert!(empty_path.join("new.txt").exists());
            cancelled.store(true, Ordering::Relaxed);
            assert!(find_cleanup_candidates(&report, CleanupKind::Suggestions, 0, 365, &cancelled).is_none());
            Ok(())
        })();
        fs::remove_dir_all(root)?;
        result
    }
}

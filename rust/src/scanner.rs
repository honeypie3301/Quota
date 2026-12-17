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

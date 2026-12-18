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
    pub cancel: AtomicBool,
    pub(crate) tree_ready_ms: AtomicU64,
    pub(crate) directory_walk_ms: AtomicU64,
}

impl ScanCounters {
    pub fn new() -> Self {
        Self {
            files: AtomicU64::new(0),
            dirs: AtomicU64::new(0),
            bytes: AtomicU64::new(0),
            cancel: AtomicBool::new(false),
            tree_ready_ms: AtomicU64::new(0),
            directory_walk_ms: AtomicU64::new(0),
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

    let protected_segments = [
        ("\\windows\\system32", "Windows System32 directory"),
        ("\\windows\\syswow64", "Windows SysWOW64 directory"),
        ("\\windows\\winsxs", "Windows WinSxS component store"),
        ("\\windows\\boot", "Windows Boot files"),
        ("\\windows\\servicing", "Windows Servicing store"),
        ("\\program files\\windowsapps", "WindowsApps system directory"),
        ("\\system volume information", "System Volume Information"),
        ("\\$recycle.bin", "System Recycle Bin folder"),
        ("\\boot\\bcd", "Boot Configuration Data"),
    ];
    for (seg, reason) in protected_segments {
        if trimmed.contains(seg) {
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
                | "$mft"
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
fn u16_to_boxed_str(slice: &[u16]) -> Box<str> {
    if slice.iter().all(|&c| c < 0x80) {
        let mut bytes = Vec::with_capacity(slice.len());
        for &c in slice {
            bytes.push(c as u8);
        }
        // SAFETY: every byte < 0x80 is valid UTF-8, and len == capacity avoids shrink_to_fit realloc.
        unsafe { String::from_utf8_unchecked(bytes) }.into_boxed_str()
    } else {
        String::from_utf16_lossy(slice).into_boxed_str()
    }
}

struct RawFile {
    name: Box<str>,
    size: u64,
}

#[derive(Default)]
struct RawDirectory {
    files: Vec<RawFile>,
    dirs: Vec<(Box<str>, Vec<u16>)>,
    skipped: u64,
    bytes: u64,
}

impl RawDirectory {
    fn push_file(&mut self, name: Box<str>, size: u64) {
        self.bytes += size;
        self.files.push(RawFile { name, size });
    }
}

struct RawDirTree {
    name: Box<str>,
    files: Vec<RawFile>,
    subdirs: Vec<RawDirTree>,
    skipped: u64,
    size: u64,
    sorted_children: Vec<u32>,
}

#[cfg(windows)]
mod win_fast {
    use super::{u16_to_boxed_str, RawDirectory};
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

    pub fn read_dir_fast_wide(
        dir_wide_slash: &mut Vec<u16>,
    ) -> Result<RawDirectory, ()> {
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
            return Err(());
        }

        let mut entries = RawDirectory::default();
        let mut first_suffix = [0u16; 260];
        let mut first_len = 0;
        loop {
            let fd = unsafe { data.assume_init_ref() };
            let mut len = 0usize;
            while len < fd.file_name.len() && fd.file_name[len] != 0 {
                len += 1;
            }
            let name_u16 = &fd.file_name[..len];

            if !is_dot_or_dotdot(name_u16) {
                if (fd.file_attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 {
                    entries.skipped += 1;
                } else {
                    let name = u16_to_boxed_str(name_u16);
                    if (fd.file_attributes & FILE_ATTRIBUTE_DIRECTORY) != 0 {
                        if entries.dirs.is_empty() {
                            first_suffix[..len].copy_from_slice(name_u16);
                            first_len = len;
                            entries.dirs.push((name, Vec::new()));
                        } else {
                            let mut child_wide = Vec::with_capacity(base_len + len + 1);
                            child_wide.extend_from_slice(dir_wide_slash);
                            child_wide.extend_from_slice(name_u16);
                            child_wide.push(b'\\' as u16);
                            entries.dirs.push((name, child_wide));
                        }
                    } else {
                        let size = ((fd.file_size_high as u64) << 32) | (fd.file_size_low as u64);
                        entries.push_file(name, size);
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
        if let Some((_, first)) = entries.dirs.first_mut() {
            // Most scans have many directories with one child. Reuse the parent
            // path buffer for that child after the enumeration handle is closed.
            *first = std::mem::take(dir_wide_slash);
            first.extend_from_slice(&first_suffix[..first_len]);
            first.push(b'\\' as u16);
        }
        Ok(entries)
    }
}

#[cfg(windows)]
mod ntfs_mft {
    use super::{win_fast::to_wide, FsNode, ScanCounters, NO_PARENT};
    use rayon::prelude::*;
    use std::collections::HashMap;
    use std::path::Path;
    use std::sync::atomic::Ordering;

    const INVALID_HANDLE_VALUE: isize = -1;
    const GENERIC_READ: u32 = 0x8000_0000;
    const FILE_SHARE_ALL: u32 = 0x1 | 0x2 | 0x4;
    const OPEN_EXISTING: u32 = 3;
    const FILE_FLAG_SEQUENTIAL_SCAN: u32 = 0x0800_0000;
    const FILE_BEGIN: u32 = 0;
    const FSCTL_GET_NTFS_VOLUME_DATA: u32 = 0x0009_0064;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x0400;

    #[repr(C)]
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

    struct ParsedRecord {
        record_num: u64,
        base_record: u64,
        is_dir: bool,
        is_reparse: bool,
        parent_num: u64,
        namespace: u8,
        name: Box<str>,
        data_size: u64,
        has_data: bool,
    }

    fn parse_mft_record(raw: &mut [u8], record_num: u64, sector_size: usize) -> Option<ParsedRecord> {
        if !apply_usa_fixup(raw, sector_size) {
            return None;
        }
        let flags = u16_le(raw, 22);
        if (flags & 0x0001) == 0 {
            return None;
        }
        let is_dir_flag = (flags & 0x0002) != 0;
        let first_attr = u16_le(raw, 20) as usize;
        if first_attr < 42 || first_attr >= raw.len() {
            return None;
        }
        let base_raw = u64_le(raw, 32);
        let base_record = base_raw & 0x0000_FFFF_FFFF_FFFF;

        let mut offset = first_attr;
        let mut best_ns: i32 = -1;
        let mut best_name: Box<str> = Box::from("");
        let mut best_parent: u64 = u64::MAX;
        let mut is_reparse = false;
        let mut is_dir = is_dir_flag;
        let mut data_size = 0u64;
        let mut has_data = false;
        let mut utf16_stack = [0u16; 260];

        while offset + 8 <= raw.len() {
            let attr_type = u32_le(raw, offset);
            if attr_type == 0xFFFF_FFFF {
                break;
            }
            let attr_len = u32_le(raw, offset + 4) as usize;
            if attr_len < 16 || offset + attr_len > raw.len() {
                break;
            }

            let form = raw[offset + 8];
            let name_len = raw[offset + 9];

            if attr_type == 0x30 && form == 0 && offset + 24 <= raw.len() {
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
                        let slice = &fn_data[66..66 + fn_chars * 2];
                        for (i, c) in slice.chunks_exact(2).enumerate() {
                            utf16_stack[i] = u16::from_le_bytes([c[0], c[1]]);
                        }
                        best_name = super::u16_to_boxed_str(&utf16_stack[..fn_chars]);
                        best_parent = parent_ref;
                        best_ns = rank;
                    }
                }
            } else if attr_type == 0x80 && name_len == 0 {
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

        if base_record == 0 && best_ns < 0 {
            return None;
        }

        Some(ParsedRecord {
            record_num,
            base_record,
            is_dir,
            is_reparse,
            parent_num: best_parent,
            namespace: best_ns.max(0) as u8,
            name: best_name,
            data_size,
            has_data,
        })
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

    struct TempEntry {
        parent_rec: u64,
        is_dir: bool,
        name: Box<str>,
        size: u64,
    }

    pub fn try_scan_ntfs(
        root: &Path,
        root_name: &str,
        counters: &ScanCounters,
    ) -> Option<(Vec<FsNode>, Vec<u32>, u64)> {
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
            || rec_size < 512
            || vd.mft_start_lcn <= 0
            || vd.mft_valid_data_length <= 0
        {
            return None;
        }

        // Read MFT Record 0 (cluster-aligned) to discover all MFT extents
        let rec0_read_len = cluster_size.max(rec_size);
        let mut rec0_buf = vec![0u8; rec0_read_len];
        let rec0_offset = (vd.mft_start_lcn as u64).checked_mul(cluster_size as u64)?;
        if !read_exact_at(handle_raw, rec0_offset, &mut rec0_buf) {
            return None;
        }
        let mut rec0 = rec0_buf[..rec_size].to_vec();
        if !apply_usa_fixup(&mut rec0, sector_size) {
            return None;
        }

        let mut offset = u16_le(&rec0, 20) as usize;
        let mut mft_runs: Option<Vec<(u64, u64)>> = None;
        while offset + 8 <= rec0.len() {
            let attr_type = u32_le(&rec0, offset);
            if attr_type == 0xFFFF_FFFF {
                break;
            }
            let attr_len = u32_le(&rec0, offset + 4) as usize;
            if attr_len < 16 || offset + attr_len > rec0.len() {
                break;
            }
            if attr_type == 0x20 {
                // Attribute list on MFT itself -> fall back to parallel Win32 traversal
                return None;
            }
            if attr_type == 0x80 && rec0[offset + 8] == 1 && rec0[offset + 9] == 0 && attr_len >= 34
            {
                let pairs_off = u16_le(&rec0, offset + 32) as usize;
                if pairs_off < attr_len {
                    mft_runs = decode_data_runs(&rec0[offset + pairs_off..offset + attr_len]);
                    break;
                }
            }
            offset += attr_len;
        }

        let runs = mft_runs?;
        let total_mft_bytes = vd.mft_valid_data_length as u64;
        let total_records_est = (total_mft_bytes / rec_size as u64) as usize;
        let mut base_entries: HashMap<u64, TempEntry> =
            HashMap::with_capacity(total_records_est.min(1_500_000));
        let mut ext_records: Vec<ParsedRecord> = Vec::new();
        let mut skipped = 0u64;

        let chunk_max = ((4 * 1024 * 1024) / cluster_size.max(1)).max(1) * cluster_size;
        let mut rec_index: u64 = 0;
        let mut carry: Vec<u8> = Vec::new();
        let mut read_buf = vec![0u8; chunk_max + sector_size];
        let mut combined = Vec::new();
        let mut bytes_processed: u64 = 0;

        for (lcn, clusters) in runs {
            if counters.is_cancelled() || bytes_processed >= total_mft_bytes {
                break;
            }
            let run_bytes = (clusters * cluster_size as u64).min(total_mft_bytes - bytes_processed);
            let mut run_pos = 0u64;
            let base_disk_off = lcn * cluster_size as u64;

            while run_pos < run_bytes {
                if counters.is_cancelled() {
                    return None;
                }
                let rem = (run_bytes - run_pos) as usize;
                let mut to_read = rem.min(chunk_max);
                // Keep sector alignment on raw volume read
                if to_read % sector_size != 0 {
                    to_read = ((to_read / sector_size) + 1) * sector_size;
                }
                if !read_exact_at(handle_raw, base_disk_off + run_pos, &mut read_buf[..to_read]) {
                    return None;
                }
                let valid_len = to_read.min(rem);
                super::disk_limiter().throttle(valid_len as u64);

                let records = if carry.is_empty() {
                    &mut read_buf[..valid_len]
                } else {
                    combined.clear();
                    combined.extend_from_slice(&carry);
                    combined.extend_from_slice(&read_buf[..valid_len]);
                    carry.clear();
                    combined.as_mut_slice()
                };

                let full_recs = records.len() / rec_size;
                let (complete, tail) = records.split_at_mut(full_recs * rec_size);
                carry.extend_from_slice(tail);

                let start_rec_idx = rec_index;
                let parsed: Vec<Option<ParsedRecord>> = complete
                    .par_chunks_exact_mut(rec_size)
                    .enumerate()
                    .map(|(i, rec)| parse_mft_record(rec, start_rec_idx + i as u64, sector_size))
                    .collect();

                rec_index += full_recs as u64;
                run_pos += valid_len as u64;
                bytes_processed += valid_len as u64;

                let mut batch_files = 0u64;
                let mut batch_dirs = 0u64;
                let mut batch_bytes = 0u64;

                for opt in parsed.into_iter().flatten() {
                    if opt.base_record != 0 {
                        ext_records.push(opt);
                        continue;
                    }
                    // Skip NTFS internal metadata entries 0..15 except root record 5
                    if opt.record_num < 16 && opt.record_num != 5 {
                        continue;
                    }
                    if opt.is_reparse && opt.record_num != 5 {
                        skipped += 1;
                        continue;
                    }
                    if opt.is_dir {
                        batch_dirs += 1;
                    } else {
                        batch_files += 1;
                        batch_bytes += opt.data_size;
                    }
                    let _ = opt.namespace;
                    base_entries.insert(
                        opt.record_num,
                        TempEntry {
                            parent_rec: opt.parent_num,
                            is_dir: opt.is_dir,
                            name: opt.name,
                            size: if opt.is_dir { 0 } else { opt.data_size },
                        },
                    );
                }

                if batch_files > 0 {
                    counters.files.fetch_add(batch_files, Ordering::Relaxed);
                    counters.bytes.fetch_add(batch_bytes, Ordering::Relaxed);
                }
                if batch_dirs > 0 {
                    counters.dirs.fetch_add(batch_dirs, Ordering::Relaxed);
                }
            }
        }

        if counters.is_cancelled() {
            return None;
        }

        // Merge any secondary attribute extension records
        for ext in ext_records {
            if let Some(entry) = base_entries.get_mut(&ext.base_record) {
                if !entry.is_dir && ext.has_data && ext.data_size > entry.size {
                    entry.size = ext.data_size;
                }
            }
        }

        // Build adjacency map from root record 5 so orphaned records don't skew sizes
        let root_mft_id: u64 = 5;
        if !base_entries.contains_key(&root_mft_id) {
            return None;
        }
        let mut children_map: HashMap<u64, Vec<u64>> = HashMap::with_capacity(base_entries.len() / 4);
        for (&rec_id, entry) in &base_entries {
            if rec_id == root_mft_id || entry.name.is_empty() {
                continue;
            }
            children_map.entry(entry.parent_rec).or_default().push(rec_id);
        }

        let mut nodes: Vec<FsNode> = Vec::with_capacity(base_entries.len().min(2_000_000));
        let mut file_ids: Vec<u32> = Vec::with_capacity(base_entries.len().min(1_800_000));

        fn build_arena(
            rec_id: u64,
            parent_arena: u32,
            override_name: Option<Box<str>>,
            depth: usize,
            entries: &mut HashMap<u64, TempEntry>,
            children_map: &HashMap<u64, Vec<u64>>,
            nodes: &mut Vec<FsNode>,
            file_ids: &mut Vec<u32>,
        ) -> Option<u32> {
            if depth > 256 {
                return None;
            }
            let entry = entries.remove(&rec_id)?;
            let id = nodes.len() as u32;
            let name = override_name.unwrap_or(entry.name);
            nodes.push(FsNode {
                parent: parent_arena,
                is_dir: entry.is_dir,
                name,
                size: entry.size,
                file_count: if entry.is_dir { 0 } else { 1 },
                dir_count: 0,
                children: Box::default(),
            });
            if !entry.is_dir {
                file_ids.push(id);
                return Some(id);
            }

            let mut child_ids = Vec::new();
            let mut total_size = 0u64;
            let mut total_files = 0u32;
            let mut total_dirs = 0u32;

            if let Some(kids) = children_map.get(&rec_id) {
                child_ids.reserve(kids.len());
                for &kid in kids {
                    if let Some(cid) =
                        build_arena(kid, id, None, depth + 1, entries, children_map, nodes, file_ids)
                    {
                        let c = &nodes[cid as usize];
                        total_size += c.size;
                        total_files = total_files.saturating_add(c.file_count);
                        if c.is_dir {
                            total_dirs = total_dirs.saturating_add(1 + c.dir_count);
                        }
                        child_ids.push(cid);
                    }
                }
            }

            child_ids.sort_unstable_by(|&a, &b| nodes[b as usize].size.cmp(&nodes[a as usize].size));
            let node = &mut nodes[id as usize];
            node.size = total_size;
            node.file_count = total_files;
            node.dir_count = total_dirs;
            node.children = child_ids.into_boxed_slice();
            Some(id)
        }

        build_arena(
            root_mft_id,
            NO_PARENT,
            Some(Box::from(root_name)),
            0,
            &mut base_entries,
            &children_map,
            &mut nodes,
            &mut file_ids,
        )?;

        Some((nodes, file_ids, skipped))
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
    ) -> Option<(Vec<FsNode>, Vec<u32>, u64)> {
        None
    }
}

#[cfg(not(windows))]
mod win_fast {
    use std::fs;
    use std::os::unix::ffi::OsStrExt;
    use std::path::Path;

    pub fn list_drives() -> Vec<super::DriveInfo> {
        vec![super::DriveInfo {
            root: "/".to_string(),
            total_bytes: 0,
            free_bytes: 0,
        }]
    }

    pub fn root_to_extended_wide(path: &Path) -> Vec<u16> {
        path.to_string_lossy().encode_utf16().collect()
    }

    pub fn read_dir_fast_wide(
        dir_wide_slash: &mut Vec<u16>,
    ) -> Result<super::RawDirectory, ()> {
        let s = String::from_utf16_lossy(dir_wide_slash);
        let path = Path::new(&s);
        let Ok(rd) = fs::read_dir(path) else {
            return Err(());
        };
        let mut entries = super::RawDirectory::default();
        for item in rd {
            let Ok(entry) = item else {
                entries.skipped += 1;
                continue;
            };
            let Ok(meta) = fs::symlink_metadata(entry.path()) else {
                entries.skipped += 1;
                continue;
            };
            if meta.file_type().is_symlink() {
                entries.skipped += 1;
                continue;
            }
            let name = entry.file_name().to_string_lossy().into_owned().into_boxed_str();
            if meta.is_dir() {
                let mut child_wide: Vec<u16> = entry.path().to_string_lossy().encode_utf16().collect();
                child_wide.push(b'/' as u16);
                let _ = OsStrExt::as_bytes;
                entries.dirs.push((name, child_wide));
            } else {
                entries.push_file(name, meta.len());
            }
        }
        Ok(entries)
    }
}

pub fn list_drives() -> Vec<DriveInfo> {
    win_fast::list_drives()
}

fn scan_dir_recursive_wide(
    mut dir_wide_slash: Vec<u16>,
    name: Box<str>,
    counters: &ScanCounters,
) -> RawDirTree {
    if counters.is_cancelled() {
        return RawDirTree {
            name,
            files: Vec::new(),
            subdirs: Vec::new(),
            skipped: 0,
            size: 0,
            sorted_children: Vec::new(),
        };
    }

    let Ok(RawDirectory { files, dirs: dir_entries, skipped, bytes: dir_bytes }) =
        win_fast::read_dir_fast_wide(&mut dir_wide_slash) else {
        return RawDirTree {
            name,
            files: Vec::new(),
            subdirs: Vec::new(),
            skipped: 1,
            size: 0,
            sorted_children: Vec::new(),
        };
    };
    drop(dir_wide_slash);

    counters.dirs.fetch_add(1, Ordering::Relaxed);
    if !files.is_empty() {
        counters.files.fetch_add(files.len() as u64, Ordering::Relaxed);
        counters.bytes.fetch_add(dir_bytes, Ordering::Relaxed);
    }

    let subdirs: Vec<RawDirTree> = if dir_entries.len() > 1 {
        dir_entries
            .into_par_iter()
            .map(|(sub_name, sub_wide)| scan_dir_recursive_wide(sub_wide, sub_name, counters))
            .collect()
    } else {
        dir_entries
            .into_iter()
            .map(|(sub_name, sub_wide)| scan_dir_recursive_wide(sub_wide, sub_name, counters))
            .collect()
    };

    let size = dir_bytes + subdirs.iter().map(|directory| directory.size).sum::<u64>();
    let count = subdirs.len() + files.len();
    // The walker already runs on worker threads. Sort wide directories here,
    // where their child sizes are local, before the serial arena pass.
    let sorted_children = if count >= 64 && count <= u32::MAX as usize {
        let mut children: Vec<u32> = (0..count as u32).collect();
        children.sort_unstable_by_key(|&index| {
            let index = index as usize;
            std::cmp::Reverse(if index < subdirs.len() {
                subdirs[index].size
            } else {
                files[index - subdirs.len()].size
            })
        });
        children
    } else {
        Vec::new()
    };

    RawDirTree {
        name,
        files,
        subdirs,
        skipped,
        size,
        sorted_children,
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

    let mut total_files = 0u32;
    let mut total_dirs = 0u32;
    let mut child_ids: Vec<u32> = Vec::with_capacity(raw.files.len() + raw.subdirs.len());

    for sub in raw.subdirs {
        let child_id = flatten_tree(sub, id, nodes, file_ids, skipped_total);
        let child = &nodes[child_id as usize];
        total_files = total_files.saturating_add(child.file_count);
        total_dirs = total_dirs.saturating_add(1 + child.dir_count);
        child_ids.push(child_id);
    }

    for f in raw.files {
        let fid = nodes.len() as u32;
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

    let child_ids = if raw.sorted_children.is_empty() {
        child_ids.sort_unstable_by(|&a, &b| nodes[b as usize].size.cmp(&nodes[a as usize].size));
        child_ids
    } else {
        let mut order = raw.sorted_children;
        for index in &mut order {
            *index = child_ids[*index as usize];
        }
        order
    };
    let node = &mut nodes[id as usize];
    node.size = raw.size;
    node.file_count = total_files;
    node.dir_count = total_dirs;
    node.children = child_ids.into_boxed_slice();
    id
}

pub fn compute_extension_stats(nodes: &[FsNode], file_ids: &[u32]) -> Vec<ExtensionStat> {
    let merged: HashMap<String, (u32, u64)> = if file_ids.len() >= 8192 {
        file_ids
            .par_chunks(16_384)
            .map(|chunk| {
                let mut local: HashMap<String, (u32, u64)> = HashMap::with_capacity(128);
                let mut lower_buf = [0u8; 32];
                for &fid in chunk {
                    let Some(node) = nodes.get(fid as usize) else {
                        continue;
                    };
                    if node.parent == NO_PARENT {
                        continue;
                    }
                    let raw_ext = node.ext();
                    if raw_ext.len() <= 32 && raw_ext.is_ascii() {
                        for (i, &b) in raw_ext.as_bytes().iter().enumerate() {
                            lower_buf[i] = b.to_ascii_lowercase();
                        }
                        let key = unsafe { std::str::from_utf8_unchecked(&lower_buf[..raw_ext.len()]) };
                        if let Some(entry) = local.get_mut(key) {
                            entry.0 = entry.0.saturating_add(1);
                            entry.1 += node.size;
                        } else {
                            local.insert(key.to_owned(), (1, node.size));
                        }
                    } else {
                        let key = raw_ext.to_ascii_lowercase();
                        let entry = local.entry(key).or_insert((0, 0));
                        entry.0 = entry.0.saturating_add(1);
                        entry.1 += node.size;
                    }
                }
                local
            })
            .reduce(
                || HashMap::with_capacity(128),
                |mut a, b| {
                    for (k, (cnt, sz)) in b {
                        let e = a.entry(k).or_insert((0, 0));
                        e.0 = e.0.saturating_add(cnt);
                        e.1 += sz;
                    }
                    a
                },
            )
    } else {
        let mut local: HashMap<String, (u32, u64)> = HashMap::with_capacity(128);
        let mut lower_buf = [0u8; 32];
        for &fid in file_ids {
            let Some(node) = nodes.get(fid as usize) else {
                continue;
            };
            if node.parent == NO_PARENT {
                continue;
            }
            let raw_ext = node.ext();
            if raw_ext.len() <= 32 && raw_ext.is_ascii() {
                for (i, &b) in raw_ext.as_bytes().iter().enumerate() {
                    lower_buf[i] = b.to_ascii_lowercase();
                }
                let key = unsafe { std::str::from_utf8_unchecked(&lower_buf[..raw_ext.len()]) };
                if let Some(entry) = local.get_mut(key) {
                    entry.0 = entry.0.saturating_add(1);
                    entry.1 += node.size;
                } else {
                    local.insert(key.to_owned(), (1, node.size));
                }
            } else {
                let key = raw_ext.to_ascii_lowercase();
                let entry = local.entry(key).or_insert((0, 0));
                entry.0 = entry.0.saturating_add(1);
                entry.1 += node.size;
            }
        }
        local
    };

    let mut stats: Vec<ExtensionStat> = merged
        .into_iter()
        .map(|(ext, (file_count, total_bytes))| {
            let category = category_name(&ext);
            ExtensionStat {
                ext: ext.into_boxed_str(),
                category,
                file_count,
                total_bytes,
            }
        })
        .collect();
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

    let mut scan_engine = "FindFirstFileExW";
    let (mut nodes, mut file_ids, skipped_entries) =
        if let Some(mft_res) = ntfs_mft::try_scan_ntfs(root, &root_name, counters) {
            scan_engine = "NTFS $MFT";
            mft_res
        } else if !counters.is_cancelled() {
            counters.files.store(0, Ordering::Relaxed);
            counters.dirs.store(0, Ordering::Relaxed);
            counters.bytes.store(0, Ordering::Relaxed);

            let threads = effective_worker_threads(true).min(16);

            let walk_started = Instant::now();
            let wide_root = win_fast::root_to_extended_wide(root);
            let raw = match rayon::ThreadPoolBuilder::new().num_threads(threads).build() {
                Ok(pool) => pool.install(|| scan_dir_recursive_wide(wide_root, root_name, counters)),
                Err(_) => scan_dir_recursive_wide(wide_root, root_name, counters),
            };

            counters.directory_walk_ms.store(walk_started.elapsed().as_millis() as u64, Ordering::Relaxed);
            let node_cap = if ram_limit_mb() < 2048 {
                (ram_limit_mb() as usize).saturating_mul(256).clamp(16_384, 500_000)
            } else {
                2_000_000
            };
            let estimated_nodes = (counters.files.load(Ordering::Relaxed)
                + counters.dirs.load(Ordering::Relaxed)
                + 16) as usize;
            let mut n = Vec::with_capacity(estimated_nodes.min(node_cap));
            let mut f = Vec::with_capacity(
                (counters.files.load(Ordering::Relaxed) as usize).min(node_cap),
            );
            let mut skipped = 0u64;
            flatten_tree(raw, NO_PARENT, &mut n, &mut f, &mut skipped);
            (n, f, skipped)
        } else {
            (Vec::new(), Vec::new(), 0)
        };

    let cancelled = counters.is_cancelled();
    if cancelled {
        return ScanReport {
            root: root.to_path_buf(),
            nodes: Vec::new(),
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

    counters.tree_ready_ms.store(started.elapsed().as_millis() as u64, Ordering::Relaxed);
    let (extensions, pairs) = run_in_cpu_pool(false, || {
        let extensions = || compute_extension_stats(&nodes, &file_ids);
        let sorted_pairs = || {
            let mut pairs: Vec<(u64, u32)> = file_ids.par_iter()
                .map(|&id| (nodes[id as usize].size, id)).collect();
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
        largest_files: file_ids,
        extensions,
        total_bytes,
        total_files,
        total_dirs,
        skipped_entries,
        duration_ms: started.elapsed().as_millis() as u64,
        scan_engine,
        cancelled: false,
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

    fn find_child(&self, dir_id: u32, name: &str) -> Option<u32> {
        let dir = self.nodes.get(dir_id as usize)?;
        for &cid in dir.children.iter() {
            if let Some(child) = self.nodes.get(cid as usize) {
                if child.name.eq_ignore_ascii_case(name) {
                    return Some(cid);
                }
            }
        }
        None
    }

    fn sort_dir_children(&mut self, dir_id: u32) {
        let mut kids = std::mem::take(&mut self.nodes[dir_id as usize].children).into_vec();
        kids.sort_unstable_by(|&a, &b| self.nodes[b as usize].size.cmp(&self.nodes[a as usize].size));
        self.nodes[dir_id as usize].children = kids.into_boxed_slice();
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
                for &cid in node.children.iter() {
                    stack.push(cid);
                }
                node.parent = NO_PARENT;
                node.size = 0;
                node.file_count = 0;
                node.dir_count = 0;
                node.children = Box::default();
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

        let mut kids = std::mem::take(&mut self.nodes[parent as usize].children).into_vec();
        let before = kids.len();
        kids.retain(|&c| c != target_id);
        self.nodes[parent as usize].children = kids.into_boxed_slice();
        if before == self.nodes[parent as usize].children.len() {
            return false;
        }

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
            self.extensions = compute_extension_stats(&self.nodes, &self.largest_files);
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
                    let new_dir_id = self.nodes.len() as u32;
                    self.nodes.push(FsNode {
                        parent: cur,
                        is_dir: true,
                        name: dir_name.clone().into_boxed_str(),
                        size: 0,
                        file_count: 0,
                        dir_count: 0,
                        children: Box::default(),
                    });
                    let mut kids = std::mem::take(&mut self.nodes[cur as usize].children).into_vec();
                    kids.push(new_dir_id);
                    self.nodes[cur as usize].children = kids.into_boxed_slice();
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
                            let new_dir_id = self.nodes.len() as u32;
                            self.nodes.push(FsNode {
                                parent: cur,
                                is_dir: true,
                                name: leaf_name.clone().into_boxed_str(),
                                size: 0,
                                file_count: 0,
                                dir_count: 0,
                                children: Box::default(),
                            });
                            let mut kids =
                                std::mem::take(&mut self.nodes[cur as usize].children).into_vec();
                            kids.push(new_dir_id);
                            self.nodes[cur as usize].children = kids.into_boxed_slice();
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
                            let new_id = self.nodes.len() as u32;
                            self.nodes.push(FsNode {
                                parent: cur,
                                is_dir: false,
                                name: leaf_name.clone().into_boxed_str(),
                                size: new_size,
                                file_count: 1,
                                dir_count: 0,
                                children: Box::default(),
                            });
                            let mut kids =
                                std::mem::take(&mut self.nodes[cur as usize].children).into_vec();
                            kids.push(new_id);
                            self.nodes[cur as usize].children = kids.into_boxed_slice();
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
            self.extensions = compute_extension_stats(&self.nodes, &self.largest_files);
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
            lp_overlapped: *mut Overlapped,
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
                            GetOverlappedResult(dir_handle, &mut ov, &mut transferred, 1);
                        }
                        break;
                    }

                    let mut transferred = 0u32;
                    if unsafe { GetOverlappedResult(dir_handle, &mut ov, &mut transferred, 0) } == 0 {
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

pub fn delete_targets(items: &[(PathBuf, u64, bool)], permanent: bool) -> DeleteResult {
    let mut deleted_count = 0usize;
    let mut freed_bytes = 0u64;
    let mut deleted_paths = Vec::new();
    let mut errors = Vec::new();

    if !permanent {
        for (path, size, _) in items {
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
            let res = if *is_dir {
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
            (cores * 2).clamp(8, 32)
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

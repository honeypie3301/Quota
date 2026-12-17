// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::treemap::category_name;
use rayon::prelude::*;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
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
}

impl ScanCounters {
    pub fn new() -> Self {
        Self {
            files: AtomicU64::new(0),
            dirs: AtomicU64::new(0),
            bytes: AtomicU64::new(0),
            cancel: AtomicBool::new(false),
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

    pub fn to_wide(s: &str) -> Vec<u16> {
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

    fn parse_mft_record(mut raw: Vec<u8>, record_num: u64, sector_size: usize) -> Option<ParsedRecord> {
        if !apply_usa_fixup(&mut raw, sector_size) {
            return None;
        }
        let flags = u16_le(&raw, 22);
        if (flags & 0x0001) == 0 {
            return None;
        }
        let is_dir_flag = (flags & 0x0002) != 0;
        let first_attr = u16_le(&raw, 20) as usize;
        if first_attr < 42 || first_attr >= raw.len() {
            return None;
        }
        let base_raw = u64_le(&raw, 32);
        let base_record = base_raw & 0x0000_FFFF_FFFF_FFFF;

        let mut offset = first_attr;
        let mut best_ns: i32 = -1;
        let mut best_name: Box<str> = Box::from("");
        let mut best_parent: u64 = u64::MAX;
        let mut is_reparse = false;
        let mut is_dir = is_dir_flag;
        let mut data_size = 0u64;
        let mut has_data = false;

        while offset + 8 <= raw.len() {
            let attr_type = u32_le(&raw, offset);
            if attr_type == 0xFFFF_FFFF {
                break;
            }
            let attr_len = u32_le(&raw, offset + 4) as usize;
            if attr_len < 16 || offset + attr_len > raw.len() {
                break;
            }

            let form = raw[offset + 8];
            let name_len = raw[offset + 9];

            if attr_type == 0x30 && form == 0 && offset + 24 <= raw.len() {
                let val_len = u32_le(&raw, offset + 16) as usize;
                let val_off = u16_le(&raw, offset + 20) as usize;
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
                    // Prefer Win32+DOS (3) or Win32 (1) or POSIX (0) over 8.3 DOS (2)
                    let rank = match ns {
                        3 => 4,
                        1 => 3,
                        0 => 2,
                        _ => 1,
                    };
                    if rank > best_ns && 66 + fn_chars * 2 <= val_len {
                        let utf16: Vec<u16> = fn_data[66..66 + fn_chars * 2]
                            .chunks_exact(2)
                            .map(|c| u16::from_le_bytes([c[0], c[1]]))
                            .collect();
                        best_name = String::from_utf16_lossy(&utf16).into_boxed_str();
                        best_parent = parent_ref;
                        best_ns = rank;
                    }
                }
            } else if attr_type == 0x80 && name_len == 0 {
                if form == 0 && offset + 22 <= raw.len() {
                    let vlen = u32_le(&raw, offset + 16) as u64;
                    if !has_data || vlen > data_size {
                        data_size = vlen;
                        has_data = true;
                    }
                } else if form == 1 && offset + 56 <= raw.len() {
                    let lowest_vcn = u64_le(&raw, offset + 16);
                    if lowest_vcn == 0 {
                        let fsize = u64_le(&raw, offset + 48);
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
                let mut buf = vec![0u8; to_read];
                if !read_exact_at(handle_raw, base_disk_off + run_pos, &mut buf) {
                    return None;
                }
                let valid_len = to_read.min(rem);
                buf.truncate(valid_len);

                let combined = if carry.is_empty() {
                    buf
                } else {
                    let mut c = Vec::with_capacity(carry.len() + buf.len());
                    c.extend_from_slice(&carry);
                    c.extend_from_slice(&buf);
                    carry.clear();
                    c
                };

                let full_recs = combined.len() / rec_size;
                let tail_start = full_recs * rec_size;
                if tail_start < combined.len() {
                    carry.extend_from_slice(&combined[tail_start..]);
                }

                let start_rec_idx = rec_index;
                let parsed: Vec<Option<ParsedRecord>> = (0..full_recs)
                    .into_par_iter()
                    .map(|i| {
                        let slice = combined[i * rec_size..(i + 1) * rec_size].to_vec();
                        parse_mft_record(slice, start_rec_idx + i as u64, sector_size)
                    })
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
            entries: &HashMap<u64, TempEntry>,
            children_map: &HashMap<u64, Vec<u64>>,
            nodes: &mut Vec<FsNode>,
            file_ids: &mut Vec<u32>,
        ) -> Option<u32> {
            if depth > 256 {
                return None;
            }
            let entry = entries.get(&rec_id)?;
            let id = nodes.len() as u32;
            let name = override_name.unwrap_or_else(|| entry.name.clone());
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
            &base_entries,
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
    if counters.is_cancelled() {
        return RawDirTree {
            name,
            files: Vec::new(),
            subdirs: Vec::new(),
            skipped: 0,
        };
    }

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
                if counters.is_cancelled() {
                    return RawDirTree {
                        name: sub_name,
                        files: Vec::new(),
                        subdirs: Vec::new(),
                        skipped: 0,
                    };
                }
                let sub_path = path.join(sub_name.as_ref());
                scan_dir_recursive(&sub_path, sub_name, counters)
            })
            .collect()
    } else {
        dir_names
            .into_iter()
            .map(|sub_name| {
                if counters.is_cancelled() {
                    return RawDirTree {
                        name: sub_name,
                        files: Vec::new(),
                        subdirs: Vec::new(),
                        skipped: 0,
                    };
                }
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

pub fn compute_extension_stats(nodes: &[FsNode], file_ids: &[u32]) -> Vec<ExtensionStat> {
    let mut map: HashMap<String, (u32, u64)> = HashMap::with_capacity(128);
    for &fid in file_ids {
        let Some(node) = nodes.get(fid as usize) else {
            continue;
        };
        let ext = node.ext().to_ascii_lowercase();
        let entry = map.entry(ext).or_insert((0, 0));
        entry.0 = entry.0.saturating_add(1);
        entry.1 += node.size;
    }

    let mut stats: Vec<ExtensionStat> = map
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
            let mut n = Vec::with_capacity(estimated_nodes.min(2_000_000));
            let mut f = Vec::with_capacity(
                (counters.files.load(Ordering::Relaxed) as usize).min(2_000_000),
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

    file_ids.par_sort_unstable_by(|&a, &b| nodes[b as usize].size.cmp(&nodes[a as usize].size));
    let extensions = compute_extension_stats(&nodes, &file_ids);
    nodes.shrink_to_fit();
    file_ids.shrink_to_fit();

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

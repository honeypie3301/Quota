// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::scanner::{disk_limiter, ScanReport};
use rayon::prelude::*;
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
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

#[derive(Default)]
pub struct DuplicateProgress {
    pub cancelled: AtomicBool,
    pub bytes_sampled: AtomicU64,
    pub total_sample_bytes: AtomicU64,
    pub bytes_hashed: AtomicU64,
    pub total_bytes: AtomicU64,
}

const SAMPLE_BYTES: usize = 4096;
const HASH_BUFFER_BYTES: usize = 256 * 1024;

fn partial_hash(path: &Path, size: u64, progress: &DuplicateProgress) -> Option<[u8; 32]> {
    if progress.cancelled.load(Ordering::Relaxed) {
        return None;
    }
    disk_limiter().throttle(16 * 1024);
    let mut file = File::open(path).ok()?;
    if file.metadata().ok()?.len() != size {
        return None;
    }
    let mut hasher = Sha256::new();
    let mut buf = [0u8; SAMPLE_BYTES];
    let sample = size.min(SAMPLE_BYTES as u64);
    file.read_exact(&mut buf[..sample as usize]).ok()?;
    hasher.update(&buf[..sample as usize]);
    progress.bytes_sampled.fetch_add(sample, Ordering::Relaxed);

    // A middle sample rejects same-sized files with matching headers and footers.
    if size >= 3 * sample {
        file.seek(SeekFrom::Start((size - sample) / 2)).ok()?;
        file.read_exact(&mut buf).ok()?;
        hasher.update(buf);
        progress.bytes_sampled.fetch_add(sample, Ordering::Relaxed);
    }
    if size > sample {
        file.seek(SeekFrom::Start(size - sample)).ok()?;
        file.read_exact(&mut buf).ok()?;
        hasher.update(buf);
        progress.bytes_sampled.fetch_add(sample, Ordering::Relaxed);
    }
    hasher.update(size.to_le_bytes());
    Some(hasher.finalize().into())
}

fn full_hash(
    path: &Path,
    size: u64,
    buf: &mut [u8],
    progress: &DuplicateProgress,
) -> Option<[u8; 32]> {
    let cancelled = &progress.cancelled;
    if cancelled.load(Ordering::Relaxed) {
        return None;
    }
    let mut file = File::open(path).ok()?;
    let before = file.metadata().ok()?;
    if before.len() != size {
        return None;
    }
    let mut hasher = Sha256::new();
    let limiter = disk_limiter();
    let mut remaining = size;
    while remaining > 0 {
        if cancelled.load(Ordering::Relaxed) {
            return None;
        }
        let len = remaining.min(buf.len() as u64) as usize;
        limiter.throttle(len as u64);
        if cancelled.load(Ordering::Relaxed) {
            return None;
        }
        file.read_exact(&mut buf[..len]).ok()?;
        hasher.update(&buf[..len]);
        remaining -= len as u64;
        progress
            .bytes_hashed
            .fetch_add(len as u64, Ordering::Relaxed);
    }
    let after = file.metadata().ok()?;
    if after.len() != size || after.modified().ok() != before.modified().ok() {
        return None;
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
    find_duplicates_cancellable(report, min_bytes, &[], &DuplicateProgress::default())
        .expect("CLI duplicate checks cannot be cancelled")
}

pub fn find_duplicates_cancellable(
    report: &ScanReport,
    min_bytes: u64,
    excluded_folders: &[PathBuf],
    progress: &DuplicateProgress,
) -> Option<DuplicateReport> {
    let started = Instant::now();
    let cancelled = &progress.cancelled;
    let mut stack: Vec<_> = excluded_folders
        .iter()
        .filter_map(|path| report.excluded_folder_id(path))
        .collect();
    let mut excluded = if stack.is_empty() {
        Vec::new()
    } else {
        vec![false; report.nodes.len()]
    };
    while let Some(id) = stack.pop() {
        if cancelled.load(Ordering::Relaxed) {
            return None;
        }
        if !std::mem::replace(&mut excluded[id as usize], true) {
            stack.extend_from_slice(&report.nodes[id as usize].children);
        }
    }
    let mut first_by_size = HashMap::new();
    let mut size_candidates = Vec::new();
    for &fid in &report.largest_files {
        if cancelled.load(Ordering::Relaxed) {
            return None;
        }
        let node = &report.nodes[fid as usize];
        if node.parent == crate::scanner::NO_PARENT
            || node.size < min_bytes
            || node.size == 0
            || excluded.get(fid as usize).copied().unwrap_or(false)
        {
            continue;
        }
        match first_by_size.entry(node.size) {
            std::collections::hash_map::Entry::Vacant(entry) => {
                entry.insert(Some(fid));
            }
            std::collections::hash_map::Entry::Occupied(mut entry) => {
                if let Some(first) = entry.get_mut().take() {
                    size_candidates.push((first, node.size));
                }
                size_candidates.push((fid, node.size));
            }
        }
    }
    drop(first_by_size);
    size_candidates.sort_unstable_by_key(|&(fid, _)| fid);

    let total_sample_bytes = size_candidates.iter().fold(0u64, |total, &(_, size)| {
        let sample = size.min(SAMPLE_BYTES as u64);
        let reads = 1 + u64::from(size > sample) + u64::from(size >= 3 * sample);
        total.saturating_add(sample * reads)
    });
    progress
        .total_sample_bytes
        .store(total_sample_bytes, Ordering::Relaxed);

    let partial_hashed: Vec<(u32, u64, [u8; 32])> = crate::scanner::run_in_cpu_pool(false, || {
        size_candidates
            .par_iter()
            .with_min_len(8)
            .map(|&(fid, sz)| {
                if cancelled.load(Ordering::Relaxed) {
                    return None;
                }
                let path = report.node_path(fid);
                Some(partial_hash(&path, sz, progress).map(|hash| (fid, sz, hash)))
            })
            .while_some()
            .flatten_iter()
            .collect()
    });

    if cancelled.load(Ordering::Relaxed) {
        return None;
    }
    let mut by_partial: HashMap<(u64, [u8; 32]), Vec<u32>> = HashMap::new();
    for (fid, sz, ph) in partial_hashed {
        by_partial.entry((sz, ph)).or_default().push(fid);
    }

    let mut full_candidates: Vec<(u32, u64)> = by_partial
        .into_iter()
        .filter(|(_, ids)| ids.len() >= 2)
        .flat_map(|((sz, _), ids)| ids.into_iter().map(move |id| (id, sz)))
        .collect();

    // Arena IDs keep siblings close together rather than jumping across folders
    // in hash-table order. Every surviving candidate still gets a full SHA-256.
    full_candidates.sort_unstable_by_key(|&(fid, _)| fid);
    let hashed_candidates = full_candidates.len();
    progress.total_bytes.store(
        full_candidates
            .iter()
            .fold(0u64, |total, &(_, size)| total.saturating_add(size)),
        Ordering::Relaxed,
    );
    let full_hashed: Vec<(u32, u64, [u8; 32])> = crate::scanner::run_in_cpu_pool(false, || {
        full_candidates
            .par_iter()
            .map_init(
                || vec![0; HASH_BUFFER_BYTES],
                |buf, &(fid, sz)| {
                    if cancelled.load(Ordering::Relaxed) {
                        return None;
                    }
                    let path = report.node_path(fid);
                    Some(full_hash(&path, sz, buf, progress).map(|hash| (fid, sz, hash)))
                },
            )
            .while_some()
            .flatten_iter()
            .collect()
    });
    if cancelled.load(Ordering::Relaxed) {
        return None;
    }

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

    if cancelled.load(Ordering::Relaxed) {
        return None;
    }
    Some(DuplicateReport {
        groups,
        total_wasted_bytes,
        hashed_candidates,
        duration_ms: started.elapsed().as_millis() as u64,
    })
}

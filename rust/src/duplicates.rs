// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::scanner::{disk_limiter, ScanReport};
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
    disk_limiter().throttle(16 * 1024);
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
    let limiter = disk_limiter();
    loop {
        let n = file.read(&mut buf).ok()?;
        if n == 0 {
            break;
        }
        limiter.throttle(n as u64);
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

    let partial_hashed: Vec<(u32, u64, [u8; 32])> = crate::scanner::run_in_cpu_pool(false, || {
        size_candidates
            .par_iter()
            .filter_map(|&(fid, sz)| {
                let p = report.node_path(fid);
                partial_hash(&p, sz).map(|h| (fid, sz, h))
            })
            .collect()
    });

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
    let full_hashed: Vec<(u32, u64, [u8; 32])> = crate::scanner::run_in_cpu_pool(false, || {
        full_candidates
            .par_iter()
            .filter_map(|&(fid, sz)| {
                let p = report.node_path(fid);
                full_hash(&p).map(|h| (fid, sz, h))
            })
            .collect()
    });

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

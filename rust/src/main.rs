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
    #[arg(long, hide = true)]
    gui_scan: Option<PathBuf>,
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

        let walk = counters.directory_walk_ms.load(std::sync::atomic::Ordering::Relaxed);
        let tree = counters.tree_ready_ms.load(std::sync::atomic::Ordering::Relaxed);
        println!("Engine: {} | Enumeration: {walk} ms | Tree: {} ms | Indexes: {} ms", report.scan_engine, tree.saturating_sub(walk), report.duration_ms.saturating_sub(tree));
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

    let initial_scan = cli.gui_scan;
    let _ = eframe::run_native(
        "Quota",
        options,
        Box::new(|cc| Ok(Box::new(gui::QuotaApp::new(cc, initial_scan)))),
    );
}

// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::scanner::{FsNode, ScanReport};
use eframe::egui::{Color32, Pos2, Rect};
use std::collections::BinaryHeap;

#[derive(Clone, Debug)]
pub struct TreemapTile {
    pub node_id: u32,
    pub rect: Rect,
    pub color: Color32,
    #[allow(dead_code)]
    pub depth: u16,
    #[allow(dead_code)]
    pub is_dir: bool,
    pub is_aggregate: bool,
    pub hidden_count: u32,
    pub hidden_bytes: u64,
}

pub const PROTECTED_COLOR: Color32 = Color32::from_rgb(190, 44, 49);
const VIDEO_COLOR: Color32 = Color32::from_rgb(169, 65, 141);
const OTHER_COLOR: Color32 = Color32::from_rgb(88, 90, 99);

pub const CATEGORY_LEGEND: [(&str, Color32); 9] = [
    ("Protected system", PROTECTED_COLOR),
    ("Video", VIDEO_COLOR),
    ("Archive / ISO", Color32::from_rgb(184, 123, 36)),
    ("Binary / App", Color32::from_rgb(47, 104, 189)),
    ("Code / Build", Color32::from_rgb(27, 140, 98)),
    ("Image", Color32::from_rgb(110, 73, 184)),
    ("Audio", Color32::from_rgb(22, 135, 156)),
    ("Data / Doc", Color32::from_rgb(75, 91, 112)),
    ("Other", OTHER_COLOR),
];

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
        return VIDEO_COLOR;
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
    OTHER_COLOR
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

#[allow(dead_code)]
pub fn compute_treemap(report: &ScanReport, root_id: u32, bounds: Rect) -> Vec<TreemapTile> {
    compute_treemap_viewport(report, root_id, bounds, bounds, 32)
}

#[allow(dead_code)]
pub fn compute_treemap_viewport(
    report: &ScanReport,
    root_id: u32,
    virtual_bounds: Rect,
    viewport_clip: Rect,
    max_depth: usize,
) -> Vec<TreemapTile> {
    compute_treemap_viewport_f64(
        report,
        root_id,
        virtual_bounds.min.x as f64,
        virtual_bounds.min.y as f64,
        virtual_bounds.width() as f64,
        virtual_bounds.height() as f64,
        viewport_clip,
        max_depth,
    )
}

pub fn compute_treemap_viewport_f64(
    report: &ScanReport,
    root_id: u32,
    v_min_x: f64,
    v_min_y: f64,
    v_w: f64,
    v_h: f64,
    viewport_clip: Rect,
    max_depth: usize,
) -> Vec<TreemapTile> {
    let mut out = Vec::with_capacity(512);
    let v_bounds = DRect::from_min_size(v_min_x, v_min_y, v_w, v_h);
    let clip = DRect::from_rect(viewport_clip);
    if v_bounds.width() < 4.0 || v_bounds.height() < 4.0 || !v_bounds.intersects(&clip) {
        return out;
    }
    let Some(root_node) = report.nodes.get(root_id as usize) else {
        return out;
    };
    if root_node.size == 0 {
        return out;
    }

    let max_tiles = crate::scanner::effective_treemap_tile_cap().max(128);
    let depth_cap = max_depth.max(24);
    let mut pq = BinaryHeap::with_capacity(256);
    pq.push(PendingFolder {
        vis_area: v_bounds.visible_area(&clip),
        node_id: root_id,
        rect: v_bounds,
        depth: 0,
    });

    let mut items_buf: Vec<(u32, u64)> = Vec::with_capacity(128);
    let mut placed_buf: Vec<PlacedRegion> = Vec::with_capacity(128);

    while let Some(folder) = pq.pop() {
        let planned = out.len() + pq.len();
        let remaining_budget = max_tiles.saturating_sub(planned);
        let node = &report.nodes[folder.node_id as usize];

        if remaining_budget < 2
            || !should_subdivide(node, folder.rect, &clip, folder.depth, depth_cap)
        {
            push_node_tile(&report.nodes, folder.node_id, folder.rect, &clip, folder.depth, &mut out);
            continue;
        }

        items_buf.clear();
        let mut prev_sz = u64::MAX;
        let mut sorted_desc = true;
        for &cid in node.children.iter() {
            let child = &report.nodes[cid as usize];
            if child.size > 0 {
                if child.size > prev_sz {
                    sorted_desc = false;
                }
                prev_sz = child.size;
                items_buf.push((cid, child.size));
            }
        }
        if items_buf.is_empty() {
            push_node_tile(&report.nodes, folder.node_id, folder.rect, &clip, folder.depth, &mut out);
            continue;
        }
        if !sorted_desc {
            items_buf.sort_unstable_by(|a, b| b.1.cmp(&a.1));
        }

        let per_node_cap = if pq.is_empty() {
            remaining_budget
        } else {
            ((remaining_budget * 2) / 3).max(48).min(remaining_budget)
        };

        placed_buf.clear();
        squarify_exact(&items_buf, folder.rect, &clip, per_node_cap, &mut placed_buf);

        if placed_buf.is_empty() {
            push_node_tile(&report.nodes, folder.node_id, folder.rect, &clip, folder.depth, &mut out);
            continue;
        }

        let child_depth = folder.depth + 1;
        for region in placed_buf.drain(..) {
            if !region.rect.intersects(&clip) {
                continue;
            }
            if region.agg_count > 0 {
                let color = dominant_dir_color(&report.nodes, folder.node_id);
                out.push(TreemapTile {
                    node_id: folder.node_id,
                    rect: region.rect.to_clamped_egui_rect(&clip),
                    color,
                    depth: child_depth.min(u16::MAX as usize) as u16,
                    is_dir: true,
                    is_aggregate: true,
                    hidden_count: region.agg_count,
                    hidden_bytes: region.agg_bytes,
                });
                continue;
            }

            let child_node = &report.nodes[region.node_id as usize];
            if (out.len() + pq.len()) < max_tiles
                && should_subdivide(child_node, region.rect, &clip, child_depth, depth_cap)
            {
                pq.push(PendingFolder {
                    vis_area: region.rect.visible_area(&clip),
                    node_id: region.node_id,
                    rect: region.rect,
                    depth: child_depth,
                });
            } else {
                push_node_tile(&report.nodes, region.node_id, region.rect, &clip, child_depth, &mut out);
            }
        }
    }

    out
}

#[inline]
fn should_subdivide(
    node: &FsNode,
    rect: DRect,
    clip: &DRect,
    depth: usize,
    depth_cap: usize,
) -> bool {
    if !node.is_dir || node.children.is_empty() || node.size == 0 || depth >= depth_cap {
        return false;
    }
    let w = rect.width();
    let h = rect.height();
    if w < 14.0 || h < 14.0 || (w * h) < 280.0 {
        return false;
    }
    let (vw, vh) = rect.visible_size(clip);
    vw >= 3.0 && vh >= 3.0
}

#[inline]
fn push_node_tile(
    nodes: &[FsNode],
    node_id: u32,
    rect: DRect,
    clip: &DRect,
    depth: usize,
    out: &mut Vec<TreemapTile>,
) {
    if !rect.intersects(clip) || rect.width() < 0.75 || rect.height() < 0.75 {
        return;
    }
    let node = &nodes[node_id as usize];
    let color = if node.is_dir {
        dominant_dir_color(nodes, node_id)
    } else {
        category_color(node.ext())
    };
    out.push(TreemapTile {
        node_id,
        rect: rect.to_clamped_egui_rect(clip),
        color,
        depth: depth.min(u16::MAX as usize) as u16,
        is_dir: node.is_dir,
        is_aggregate: false,
        hidden_count: 0,
        hidden_bytes: 0,
    });
}

#[derive(Clone, Copy)]
struct PendingFolder {
    vis_area: f64,
    node_id: u32,
    rect: DRect,
    depth: usize,
}

impl PartialEq for PendingFolder {
    fn eq(&self, other: &Self) -> bool {
        self.vis_area.to_bits() == other.vis_area.to_bits() && self.node_id == other.node_id
    }
}

impl Eq for PendingFolder {}

impl PartialOrd for PendingFolder {
    fn partial_cmp(&self, other: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for PendingFolder {
    fn cmp(&self, other: &Self) -> std::cmp::Ordering {
        self.vis_area
            .total_cmp(&other.vis_area)
            .then_with(|| other.node_id.cmp(&self.node_id))
    }
}

#[derive(Clone, Copy)]
struct PlacedRegion {
    node_id: u32,
    rect: DRect,
    agg_count: u32,
    agg_bytes: u64,
}

#[derive(Clone, Copy)]
struct DRect {
    min_x: f64,
    min_y: f64,
    max_x: f64,
    max_y: f64,
}

impl DRect {
    #[inline]
    fn from_min_size(x: f64, y: f64, w: f64, h: f64) -> Self {
        Self {
            min_x: x,
            min_y: y,
            max_x: x + w.max(0.0),
            max_y: y + h.max(0.0),
        }
    }

    #[inline]
    fn from_min_max(min_x: f64, min_y: f64, max_x: f64, max_y: f64) -> Self {
        Self {
            min_x,
            min_y,
            max_x: max_x.max(min_x),
            max_y: max_y.max(min_y),
        }
    }

    #[inline]
    fn from_rect(r: Rect) -> Self {
        Self {
            min_x: r.min.x as f64,
            min_y: r.min.y as f64,
            max_x: r.max.x as f64,
            max_y: r.max.y as f64,
        }
    }

    #[inline]
    fn width(&self) -> f64 {
        (self.max_x - self.min_x).max(0.0)
    }

    #[inline]
    fn height(&self) -> f64 {
        (self.max_y - self.min_y).max(0.0)
    }

    #[inline]
    fn intersects(&self, other: &Self) -> bool {
        self.max_x > other.min_x
            && self.min_x < other.max_x
            && self.max_y > other.min_y
            && self.min_y < other.max_y
    }

    #[inline]
    fn visible_size(&self, clip: &Self) -> (f64, f64) {
        let w = (self.max_x.min(clip.max_x) - self.min_x.max(clip.min_x)).max(0.0);
        let h = (self.max_y.min(clip.max_y) - self.min_y.max(clip.min_y)).max(0.0);
        (w, h)
    }

    #[inline]
    fn visible_area(&self, clip: &Self) -> f64 {
        let (w, h) = self.visible_size(clip);
        w * h
    }

    #[inline]
    fn to_clamped_egui_rect(&self, clip: &Self) -> Rect {
        let pad = 64.0_f64;
        let x1 = self.min_x.max(clip.min_x - pad).min(clip.max_x + pad);
        let y1 = self.min_y.max(clip.min_y - pad).min(clip.max_y + pad);
        let x2 = self.max_x.max(clip.min_x - pad).min(clip.max_x + pad);
        let y2 = self.max_y.max(clip.min_y - pad).min(clip.max_y + pad);
        Rect::from_min_max(
            Pos2::new(x1 as f32, y1 as f32),
            Pos2::new(x2.max(x1) as f32, y2.max(y1) as f32),
        )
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

fn squarify_exact(
    items: &[(u32, u64)],
    bounds: DRect,
    clip: &DRect,
    max_regions: usize,
    out: &mut Vec<PlacedRegion>,
) {
    let mut remaining_bytes: u64 = items.iter().map(|(_, v)| *v).sum();
    if remaining_bytes == 0 || !bounds.intersects(clip) || max_regions == 0 {
        return;
    }

    let mut cur_rect = bounds;
    let mut idx = 0usize;

    while idx < items.len() && cur_rect.intersects(clip) {
        let rw = cur_rect.width();
        let rh = cur_rect.height();
        if rw < 0.75 || rh < 0.75 {
            break;
        }

        let remaining_count = items.len() - idx;
        if out.len() + 1 >= max_regions
            || (remaining_count > 1 && (rw < 3.0 || rh < 3.0))
        {
            out.push(PlacedRegion {
                node_id: 0,
                rect: cur_rect,
                agg_count: remaining_count as u32,
                agg_bytes: remaining_bytes,
            });
            break;
        }

        let scale = (rw * rh) / (remaining_bytes as f64);
        if scale <= 0.0 || !scale.is_finite() {
            break;
        }

        let short_side = rw.min(rh);
        let width_squared = short_side * short_side;
        let row_start = idx;
        let mut row_area = 0.0;
        let mut row_bytes: u64 = 0;
        let mut min_area = f64::INFINITY;
        let mut max_area = 0.0_f64;
        let mut best_ratio = f64::INFINITY;

        while idx < items.len() {
            let w_bytes = items[idx].1;
            let area = (w_bytes as f64) * scale;
            let sum = row_area + area;
            let smallest = min_area.min(area);
            let largest = max_area.max(area);
            let sum_squared = sum * sum;
            let ratio = ((width_squared * largest) / sum_squared)
                .max(sum_squared / (width_squared * smallest.max(1e-18)));
            if idx > row_start && ratio > best_ratio {
                break;
            }
            row_area = sum;
            row_bytes = row_bytes.saturating_add(w_bytes);
            min_area = smallest;
            max_area = largest;
            best_ratio = ratio;
            idx += 1;
        }

        let horizontal_split = rw >= rh;
        let span = if horizontal_split { rh } else { rw };
        let thickness = if span > 0.0 {
            (row_area / span).min(if horizontal_split { rw } else { rh })
        } else {
            0.0
        };

        let (row_rect, next_rect) = if horizontal_split {
            let split_x = (cur_rect.min_x + thickness).min(cur_rect.max_x);
            (
                DRect::from_min_max(cur_rect.min_x, cur_rect.min_y, split_x, cur_rect.max_y),
                DRect::from_min_max(split_x, cur_rect.min_y, cur_rect.max_x, cur_rect.max_y),
            )
        } else {
            let split_y = (cur_rect.min_y + thickness).min(cur_rect.max_y);
            (
                DRect::from_min_max(cur_rect.min_x, cur_rect.min_y, cur_rect.max_x, split_y),
                DRect::from_min_max(cur_rect.min_x, split_y, cur_rect.max_x, cur_rect.max_y),
            )
        };

        if row_rect.intersects(clip) {
            let tail_count = items.len() - row_start;
            if tail_count > 1 && thickness < 3.0 {
                out.push(PlacedRegion {
                    node_id: 0,
                    rect: cur_rect,
                    agg_count: tail_count as u32,
                    agg_bytes: remaining_bytes,
                });
                break;
            }

            let row_end_edge = if horizontal_split {
                row_rect.max_y
            } else {
                row_rect.max_x
            };
            let mut cursor = if horizontal_split {
                row_rect.min_y
            } else {
                row_rect.min_x
            };
            let mut row_rem_bytes = row_bytes;

            for k in row_start..idx {
                let (cid, weight) = items[k];
                let items_left_in_row = idx - k;
                let len = if thickness > 0.0 {
                    ((weight as f64) * scale) / thickness
                } else {
                    0.0
                };

                if items_left_in_row > 1
                    && (len < 3.0 || out.len() + 1 >= max_regions)
                {
                    let tail_rect = if horizontal_split {
                        DRect::from_min_max(row_rect.min_x, cursor, row_rect.max_x, row_end_edge)
                    } else {
                        DRect::from_min_max(cursor, row_rect.min_y, row_end_edge, row_rect.max_y)
                    };
                    if tail_rect.intersects(clip)
                        && tail_rect.width() >= 0.75
                        && tail_rect.height() >= 0.75
                    {
                        out.push(PlacedRegion {
                            node_id: 0,
                            rect: tail_rect,
                            agg_count: items_left_in_row as u32,
                            agg_bytes: row_rem_bytes,
                        });
                    }
                    break;
                }

                let next_edge = if k + 1 == idx {
                    row_end_edge
                } else {
                    (cursor + len).min(row_end_edge)
                };
                let tile_rect = if horizontal_split {
                    DRect::from_min_max(row_rect.min_x, cursor, row_rect.max_x, next_edge)
                } else {
                    DRect::from_min_max(cursor, row_rect.min_y, next_edge, row_rect.max_y)
                };
                cursor = next_edge;
                row_rem_bytes = row_rem_bytes.saturating_sub(weight);

                if tile_rect.intersects(clip)
                    && tile_rect.width() >= 0.75
                    && tile_rect.height() >= 0.75
                {
                    out.push(PlacedRegion {
                        node_id: cid,
                        rect: tile_rect,
                        agg_count: 0,
                        agg_bytes: 0,
                    });
                }
            }
        }

        remaining_bytes = remaining_bytes.saturating_sub(row_bytes);
        if remaining_bytes == 0 {
            break;
        }
        cur_rect = next_rect;
    }
}

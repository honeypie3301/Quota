// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::scanner::{FsNode, ScanReport};
use eframe::egui::{Color32, Pos2, Rect};

#[derive(Clone, Debug)]
pub struct TreemapTile {
    pub node_id: u32,
    pub rect: Rect,
    pub color: Color32,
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
    compute_treemap_viewport(report, root_id, bounds, bounds, 5)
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
    let max_tiles = crate::scanner::effective_treemap_tile_cap();
    layout_node(
        &report.nodes,
        root_id,
        v_bounds,
        &clip,
        0,
        max_depth,
        max_tiles,
        &mut out,
    );
    out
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
        self.max_x >= other.min_x
            && self.min_x <= other.max_x
            && self.max_y >= other.min_y
            && self.min_y <= other.max_y
    }

    #[inline]
    fn shrink(&self, delta: f64) -> Self {
        let nx1 = self.min_x + delta;
        let ny1 = self.min_y + delta;
        let nx2 = (self.max_x - delta).max(nx1);
        let ny2 = (self.max_y - delta).max(ny1);
        Self {
            min_x: nx1,
            min_y: ny1,
            max_x: nx2,
            max_y: ny2,
        }
    }

    #[inline]
    fn to_clamped_egui_rect(&self, clip: &Self) -> Rect {
        let pad = 32.0_f64;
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

fn layout_node(
    nodes: &[FsNode],
    node_id: u32,
    rect: DRect,
    viewport_clip: &DRect,
    depth: usize,
    max_depth: usize,
    max_tiles: usize,
    out: &mut Vec<TreemapTile>,
) {
    if out.len() >= max_tiles
        || !rect.intersects(viewport_clip)
        || rect.width() < 2.0
        || rect.height() < 2.0
    {
        return;
    }
    let node = &nodes[node_id as usize];
    if node.size == 0 {
        return;
    }

    if !node.is_dir
        || node.children.is_empty()
        || depth >= max_depth
        || rect.width() < 10.0
        || rect.height() < 10.0
    {
        let color = if node.is_dir {
            dominant_dir_color(nodes, node_id)
        } else {
            category_color(node.ext())
        };
        out.push(TreemapTile {
            node_id,
            rect: rect.to_clamped_egui_rect(viewport_clip),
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

    let mut placed = Vec::new();
    squarify(&items, rect, viewport_clip, &mut placed);

    for (cid, child_rect) in placed {
        let inset = if nodes[cid as usize].is_dir
            && child_rect.width() > 14.0
            && child_rect.height() > 14.0
        {
            child_rect.shrink(1.0)
        } else {
            child_rect
        };
        layout_node(
            nodes,
            cid,
            inset,
            viewport_clip,
            depth + 1,
            max_depth,
            max_tiles,
            out,
        );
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

fn squarify(items: &[(u32, f64)], bounds: DRect, clip: &DRect, out: &mut Vec<(u32, DRect)>) {
    let total: f64 = items.iter().map(|(_, v)| *v).sum();
    if total <= 0.0 {
        return;
    }

    let area_rem = bounds.width() * bounds.height();
    let scale = area_rem / total;

    let mut cur_rect = bounds;
    let mut idx = 0usize;

    while idx < items.len() && cur_rect.intersects(clip) {
        let w = cur_rect.width().min(cur_rect.height());
        if w <= 0.5 || cur_rect.width() < 2.0 || cur_rect.height() < 2.0 {
            break;
        }

        let row_start = idx;
        let mut row_area = 0.0;
        let mut min_area = f64::INFINITY;
        let mut max_area = 0.0_f64;
        let mut best_ratio = f64::INFINITY;
        let width_squared = w * w;

        while idx < items.len() {
            let area = items[idx].1 * scale;
            let sum = row_area + area;
            let smallest = min_area.min(area);
            let largest = max_area.max(area);
            // The worst ratio comes from the smallest or largest item in the row.
            let sum_squared = sum * sum;
            let ratio = ((width_squared * largest) / sum_squared)
                .max(sum_squared / (width_squared * smallest));
            if idx > row_start && ratio > best_ratio {
                row_area = sum - area;
                break;
            }
            row_area = sum;
            min_area = smallest;
            max_area = largest;
            best_ratio = ratio;
            idx += 1;
        }

        let horizontal_split = cur_rect.width() >= cur_rect.height();
        let span = if horizontal_split {
            cur_rect.height()
        } else {
            cur_rect.width()
        };
        let thickness = if span > 0.0 { row_area / span } else { 0.0 };

        let mut cursor = if horizontal_split {
            cur_rect.min_y
        } else {
            cur_rect.min_x
        };

        for &(cid, weight) in &items[row_start..idx] {
            let len = if thickness > 0.0 {
                (weight * scale) / thickness
            } else {
                0.0
            };
            let tile_rect = if horizontal_split {
                DRect::from_min_max(
                    cur_rect.min_x,
                    cursor,
                    (cur_rect.min_x + thickness).min(cur_rect.max_x),
                    (cursor + len).min(cur_rect.max_y),
                )
            } else {
                DRect::from_min_max(
                    cursor,
                    cur_rect.min_y,
                    (cursor + len).min(cur_rect.max_x),
                    (cur_rect.min_y + thickness).min(cur_rect.max_y),
                )
            };
            cursor += len;
            if tile_rect.width() >= 2.0 && tile_rect.height() >= 2.0 && tile_rect.intersects(clip) {
                out.push((cid, tile_rect));
            }
        }

        cur_rect = if horizontal_split {
            DRect::from_min_max(
                (cur_rect.min_x + thickness).min(cur_rect.max_x),
                cur_rect.min_y,
                cur_rect.max_x,
                cur_rect.max_y,
            )
        } else {
            DRect::from_min_max(
                cur_rect.min_x,
                (cur_rect.min_y + thickness).min(cur_rect.max_y),
                cur_rect.max_x,
                cur_rect.max_y,
            )
        };
    }
}

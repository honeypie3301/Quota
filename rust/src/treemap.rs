// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::scanner::{FsNode, ScanReport};
use eframe::egui::{Color32, Pos2, Rect};

#[derive(Clone, Debug)]
pub struct TreemapTile {
    pub node_id: u32,
    pub rect: Rect,
    pub color: Color32,
}

pub const CATEGORY_LEGEND: [(&str, Color32); 7] = [
    ("Video", Color32::from_rgb(184, 61, 61)),
    ("Archive / ISO", Color32::from_rgb(184, 123, 36)),
    ("Binary / App", Color32::from_rgb(47, 104, 189)),
    ("Code / Build", Color32::from_rgb(27, 140, 98)),
    ("Image", Color32::from_rgb(110, 73, 184)),
    ("Audio", Color32::from_rgb(22, 135, 156)),
    ("Data / Doc", Color32::from_rgb(75, 91, 112)),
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

#[allow(dead_code)]
pub fn compute_treemap(report: &ScanReport, root_id: u32, bounds: Rect) -> Vec<TreemapTile> {
    compute_treemap_viewport(report, root_id, bounds, bounds, 5)
}

pub fn compute_treemap_viewport(
    report: &ScanReport,
    root_id: u32,
    virtual_bounds: Rect,
    viewport_clip: Rect,
    max_depth: usize,
) -> Vec<TreemapTile> {
    let mut out = Vec::with_capacity(512);
    if virtual_bounds.width() < 4.0
        || virtual_bounds.height() < 4.0
        || !virtual_bounds.intersects(viewport_clip)
    {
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
        virtual_bounds,
        viewport_clip,
        0,
        max_depth,
        max_tiles,
        &mut out,
    );
    out.shrink_to_fit();
    out
}

fn layout_node(
    nodes: &[FsNode],
    node_id: u32,
    rect: Rect,
    viewport_clip: Rect,
    depth: usize,
    max_depth: usize,
    max_tiles: usize,
    out: &mut Vec<TreemapTile>,
) {
    if out.len() >= max_tiles
        || !rect.intersects(viewport_clip)
        || rect.width() < 3.0
        || rect.height() < 3.0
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
        if !child_rect.intersects(viewport_clip) {
            continue;
        }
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

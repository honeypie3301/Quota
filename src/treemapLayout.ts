import type { FsNode } from './diskAnalyzer';

export interface TreemapTile {
  nodeId: number;
  x: number;
  y: number;
  w: number;
  h: number;
  color: string;
  isDir: boolean;
}

export const CATEGORY_LEGEND: ReadonlyArray<{ label: string; color: string }> = [
  { label: 'Video', color: '#B83D3D' },
  { label: 'Archive / ISO', color: '#B87B24' },
  { label: 'Binary / App', color: '#2F68BD' },
  { label: 'Code / Build', color: '#1B8C62' },
  { label: 'Image', color: '#6E49B8' },
  { label: 'Audio', color: '#16879C' },
  { label: 'Data / Doc', color: '#4B5B70' },
];

export function categoryColor(ext: string): string {
  switch (ext) {
    case 'mp4':
    case 'mkv':
    case 'avi':
    case 'mov':
    case 'webm':
    case 'wmv':
    case 'flv':
    case 'm4v':
      return '#B83D3D';
    case 'zip':
    case '7z':
    case 'rar':
    case 'tar':
    case 'gz':
    case 'xz':
    case 'zst':
    case 'iso':
    case 'img':
    case 'vhd':
    case 'vhdx':
    case 'vmdk':
      return '#B87B24';
    case 'exe':
    case 'dll':
    case 'msi':
    case 'sys':
    case 'bin':
    case 'so':
    case 'dylib':
    case 'appx':
    case 'msix':
      return '#2F68BD';
    case 'rs':
    case 'ts':
    case 'tsx':
    case 'js':
    case 'jsx':
    case 'py':
    case 'c':
    case 'cpp':
    case 'h':
    case 'hpp':
    case 'go':
    case 'java':
    case 'cs':
    case 'rlib':
    case 'pdb':
    case 'obj':
    case 'lib':
    case 'wasm':
      return '#1B8C62';
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'webp':
    case 'gif':
    case 'bmp':
    case 'psd':
    case 'svg':
    case 'raw':
    case 'tiff':
    case 'heic':
      return '#6E49B8';
    case 'mp3':
    case 'wav':
    case 'flac':
    case 'ogg':
    case 'aac':
    case 'm4a':
    case 'opus':
      return '#16879C';
    case 'pdf':
    case 'doc':
    case 'docx':
    case 'xls':
    case 'xlsx':
    case 'ppt':
    case 'pptx':
    case 'csv':
    case 'json':
    case 'xml':
    case 'db':
    case 'sqlite':
    case 'sqlite3':
    case 'log':
    case 'txt':
    case 'md':
    case 'pak':
      return '#4B5B70';
    default:
      return '#585A63';
  }
}

export function categoryLabel(ext: string): string {
  switch (ext) {
    case 'mp4':
    case 'mkv':
    case 'avi':
    case 'mov':
    case 'webm':
    case 'wmv':
    case 'flv':
    case 'm4v':
      return 'Video';
    case 'zip':
    case '7z':
    case 'rar':
    case 'tar':
    case 'gz':
    case 'xz':
    case 'zst':
    case 'iso':
    case 'img':
    case 'vhd':
    case 'vhdx':
    case 'vmdk':
      return 'Archive / ISO';
    case 'exe':
    case 'dll':
    case 'msi':
    case 'sys':
    case 'bin':
    case 'so':
    case 'dylib':
    case 'appx':
    case 'msix':
      return 'Binary / App';
    case 'rs':
    case 'ts':
    case 'tsx':
    case 'js':
    case 'jsx':
    case 'py':
    case 'c':
    case 'cpp':
    case 'h':
    case 'hpp':
    case 'go':
    case 'java':
    case 'cs':
    case 'rlib':
    case 'pdb':
    case 'obj':
    case 'lib':
    case 'wasm':
      return 'Code / Build';
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'webp':
    case 'gif':
    case 'bmp':
    case 'psd':
    case 'svg':
    case 'raw':
    case 'tiff':
    case 'heic':
      return 'Image';
    case 'mp3':
    case 'wav':
    case 'flac':
    case 'ogg':
    case 'aac':
    case 'm4a':
    case 'opus':
      return 'Audio';
    case 'pdf':
    case 'doc':
    case 'docx':
    case 'xls':
    case 'xlsx':
    case 'ppt':
    case 'pptx':
    case 'csv':
    case 'json':
    case 'xml':
    case 'db':
    case 'sqlite':
    case 'sqlite3':
    case 'log':
    case 'txt':
    case 'md':
    case 'pak':
      return 'Data / Doc';
    default:
      return 'Other';
  }
}

function dominantDirColor(nodes: FsNode[], dirId: number): string {
  let cur = dirId;
  for (let i = 0; i < 4; i++) {
    const first = nodes[cur]?.children[0];
    if (first === undefined) break;
    if (!nodes[first].isDir) return categoryColor(nodes[first].ext);
    cur = first;
  }
  return '#5E6676';
}

function worstAspect(row: Array<{ id: number; area: number }>, sum: number, width: number): number {
  if (row.length === 0 || sum <= 0 || width <= 0) return Infinity;
  const w2 = width * width;
  const s2 = sum * sum;
  let worst = 0;
  for (const item of row) {
    if (item.area <= 0) continue;
    const r1 = (w2 * item.area) / s2;
    const r2 = s2 / (w2 * item.area);
    if (r1 > worst) worst = r1;
    if (r2 > worst) worst = r2;
  }
  return worst;
}

function squarify(
  items: Array<{ id: number; val: number }>,
  x: number,
  y: number,
  w: number,
  h: number
): Array<{ id: number; x: number; y: number; w: number; h: number }> {
  const total = items.reduce((acc, it) => acc + it.val, 0);
  if (total <= 0 || w < 1 || h < 1) return [];

  const scale = (w * h) / total;
  const out: Array<{ id: number; x: number; y: number; w: number; h: number }> = [];

  let rx = x;
  let ry = y;
  let rw = w;
  let rh = h;
  let idx = 0;

  while (idx < items.length) {
    const shortSide = Math.min(rw, rh);
    if (shortSide <= 0.5 || rw < 1 || rh < 1) break;

    const row: Array<{ id: number; area: number }> = [];
    let rowArea = 0;
    let bestRatio = Infinity;

    while (idx < items.length) {
      const it = items[idx];
      const area = it.val * scale;
      row.push({ id: it.id, area });
      rowArea += area;
      const ratio = worstAspect(row, rowArea, shortSide);
      if (row.length === 1 || ratio <= bestRatio) {
        bestRatio = ratio;
        idx++;
      } else {
        row.pop();
        rowArea -= area;
        break;
      }
    }

    const horizontalSplit = rw >= rh;
    const span = horizontalSplit ? rh : rw;
    const thickness = span > 0 ? rowArea / span : 0;

    let cursor = horizontalSplit ? ry : rx;
    for (const item of row) {
      const len = thickness > 0 ? item.area / thickness : 0;
      const tx = horizontalSplit ? rx : cursor;
      const ty = horizontalSplit ? cursor : ry;
      const tw = horizontalSplit ? Math.min(thickness, rx + rw - tx) : Math.min(len, rx + rw - tx);
      const th = horizontalSplit ? Math.min(len, ry + rh - ty) : Math.min(thickness, ry + rh - ty);
      cursor += len;
      if (tw >= 1 && th >= 1) {
        out.push({ id: item.id, x: tx, y: ty, w: tw, h: th });
      }
    }

    if (horizontalSplit) {
      rx += thickness;
      rw = Math.max(0, rw - thickness);
    } else {
      ry += thickness;
      rh = Math.max(0, rh - thickness);
    }
  }

  return out;
}

export function computeTreemap(
  nodes: FsNode[],
  rootId: number,
  width: number,
  height: number,
  panX = 0,
  panY = 0,
  zoom = 1,
  maxDepth = 5,
  maxTiles = 4500
): TreemapTile[] {
  const out: TreemapTile[] = [];
  const root = nodes[rootId];
  const vw = width * zoom;
  const vh = height * zoom;
  if (!root || root.size <= 0 || vw < 4 || vh < 4) return out;

  const visit = (nodeId: number, x: number, y: number, w: number, h: number, depth: number) => {
    if (out.length >= maxTiles) return;
    if (x + w < 0 || x > width || y + h < 0 || y > height) return;
    const node = nodes[nodeId];
    if (!node || w < 2 || h < 2 || node.size <= 0) return;

    if (!node.isDir || node.children.length === 0 || depth >= maxDepth || w < 10 || h < 10) {
      const cx1 = Math.max(-32, Math.min(width + 32, x));
      const cy1 = Math.max(-32, Math.min(height + 32, y));
      const cx2 = Math.max(cx1, Math.min(width + 32, x + w));
      const cy2 = Math.max(cy1, Math.min(height + 32, y + h));
      out.push({
        nodeId,
        x: cx1,
        y: cy1,
        w: cx2 - cx1,
        h: cy2 - cy1,
        color: node.isDir ? dominantDirColor(nodes, nodeId) : categoryColor(node.ext),
        isDir: node.isDir,
      });
      return;
    }

    const items: Array<{ id: number; val: number }> = [];
    for (const cid of node.children) {
      const child = nodes[cid];
      if (child && child.size > 0) {
        items.push({ id: cid, val: child.size });
      }
    }
    if (items.length === 0) return;

    const placed = squarify(items, x, y, w, h);
    for (const p of placed) {
      if (p.x + p.w < 0 || p.x > width || p.y + p.h < 0 || p.y > height) continue;
      const child = nodes[p.id];
      const pad = child.isDir && p.w > 14 && p.h > 14 ? 1 : 0;
      visit(p.id, p.x + pad, p.y + pad, p.w - pad * 2, p.h - pad * 2, depth + 1);
    }
  };

  visit(rootId, panX, panY, vw, vh, 0);
  return out;
}

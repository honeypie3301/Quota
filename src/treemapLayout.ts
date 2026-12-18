import type { FsNode } from './diskAnalyzer';

export interface TreemapTile {
  nodeId: number;
  x: number;
  y: number;
  w: number;
  h: number;
  color: string;
  depth: number;
  isDir: boolean;
  isAggregate: boolean;
  hiddenCount: number;
  hiddenBytes: number;
}

export const PROTECTED_COLOR = '#BE2C31';
const VIDEO_COLOR = '#A9418D';
const OTHER_COLOR = '#585A63';

export const CATEGORY_LEGEND: ReadonlyArray<{ label: string; color: string }> = [
  { label: 'Protected system', color: PROTECTED_COLOR },
  { label: 'Video', color: VIDEO_COLOR },
  { label: 'Archive / ISO', color: '#B87B24' },
  { label: 'Binary / App', color: '#2F68BD' },
  { label: 'Code / Build', color: '#1B8C62' },
  { label: 'Image', color: '#6E49B8' },
  { label: 'Audio', color: '#16879C' },
  { label: 'Data / Doc', color: '#4B5B70' },
  { label: 'Other', color: OTHER_COLOR },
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
      return VIDEO_COLOR;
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
      return OTHER_COLOR;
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

export function lerpHex(hex: string, targetHex: string, t: number): string {
  if (
    !hex.startsWith('#') ||
    hex.length !== 7 ||
    !targetHex.startsWith('#') ||
    targetHex.length !== 7
  ) {
    return hex;
  }
  const k = Math.max(0, Math.min(1, t));
  const r1 = Number.parseInt(hex.slice(1, 3), 16);
  const g1 = Number.parseInt(hex.slice(3, 5), 16);
  const b1 = Number.parseInt(hex.slice(5, 7), 16);
  const r2 = Number.parseInt(targetHex.slice(1, 3), 16);
  const g2 = Number.parseInt(targetHex.slice(3, 5), 16);
  const b2 = Number.parseInt(targetHex.slice(5, 7), 16);
  const r = Math.round(r1 + (r2 - r1) * k);
  const g = Math.round(g1 + (g2 - g1) * k);
  const b = Math.round(b1 + (b2 - b1) * k);
  return `#${r.toString(16).padStart(2, '0')}${g.toString(16).padStart(2, '0')}${b.toString(16).padStart(2, '0')}`;
}

export function darkenHex(hex: string, factor = 0.74): string {
  return lerpHex(hex, '#000000', Math.max(0, Math.min(1, 1 - factor)));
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

interface DRect {
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
}

interface PendingFolder {
  visArea: number;
  nodeId: number;
  rect: DRect;
  depth: number;
}

interface PlacedRegion {
  nodeId: number;
  rect: DRect;
  aggCount: number;
  aggBytes: number;
}

function rectIntersects(a: DRect, b: DRect): boolean {
  return a.maxX > b.minX && a.minX < b.maxX && a.maxY > b.minY && a.minY < b.maxY;
}

function rectVisibleSize(r: DRect, clip: DRect): [number, number] {
  const w = Math.max(0, Math.min(r.maxX, clip.maxX) - Math.max(r.minX, clip.minX));
  const h = Math.max(0, Math.min(r.maxY, clip.maxY) - Math.max(r.minY, clip.minY));
  return [w, h];
}

function pushHeap(heap: PendingFolder[], item: PendingFolder) {
  heap.push(item);
  let i = heap.length - 1;
  while (i > 0) {
    const p = (i - 1) >> 1;
    if (heap[p].visArea >= heap[i].visArea) break;
    const tmp = heap[p];
    heap[p] = heap[i];
    heap[i] = tmp;
    i = p;
  }
}

function popHeap(heap: PendingFolder[]): PendingFolder | undefined {
  if (heap.length === 0) return undefined;
  const top = heap[0];
  const last = heap.pop()!;
  if (heap.length > 0) {
    heap[0] = last;
    let i = 0;
    const n = heap.length;
    while (true) {
      const l = i * 2 + 1;
      const r = l + 1;
      let best = i;
      if (l < n && heap[l].visArea > heap[best].visArea) best = l;
      if (r < n && heap[r].visArea > heap[best].visArea) best = r;
      if (best === i) break;
      const tmp = heap[i];
      heap[i] = heap[best];
      heap[best] = tmp;
      i = best;
    }
  }
  return top;
}

function clampTileRect(
  r: DRect,
  clipW: number,
  clipH: number
): { x: number; y: number; w: number; h: number } {
  const pad = 64;
  const x1 = Math.max(-pad, Math.min(clipW + pad, r.minX));
  const y1 = Math.max(-pad, Math.min(clipH + pad, r.minY));
  const x2 = Math.max(x1, Math.min(clipW + pad, r.maxX));
  const y2 = Math.max(y1, Math.min(clipH + pad, r.maxY));
  return { x: x1, y: y1, w: x2 - x1, h: y2 - y1 };
}

function shouldSubdivide(
  node: FsNode | undefined,
  rect: DRect,
  clip: DRect,
  depth: number,
  depthCap: number
): boolean {
  if (!node || !node.isDir || node.children.length === 0 || node.size <= 0 || depth >= depthCap) {
    return false;
  }
  const w = rect.maxX - rect.minX;
  const h = rect.maxY - rect.minY;
  if (w < 14 || h < 14 || w * h < 280) return false;
  const [vw, vh] = rectVisibleSize(rect, clip);
  return vw >= 3 && vh >= 3;
}

function pushNodeTile(
  nodes: FsNode[],
  nodeId: number,
  rect: DRect,
  clip: DRect,
  depth: number,
  out: TreemapTile[]
) {
  if (!rectIntersects(rect, clip)) return;
  const rw = rect.maxX - rect.minX;
  const rh = rect.maxY - rect.minY;
  if (rw < 0.75 || rh < 0.75) return;
  const node = nodes[nodeId];
  if (!node) return;
  const c = clampTileRect(rect, clip.maxX, clip.maxY);
  out.push({
    nodeId,
    x: c.x,
    y: c.y,
    w: c.w,
    h: c.h,
    color: node.isDir ? dominantDirColor(nodes, nodeId) : categoryColor(node.ext),
    depth,
    isDir: node.isDir,
    isAggregate: false,
    hiddenCount: 0,
    hiddenBytes: 0,
  });
}

function squarifyExact(
  items: Array<{ id: number; val: number }>,
  bounds: DRect,
  clip: DRect,
  maxRegions: number
): PlacedRegion[] {
  const out: PlacedRegion[] = [];
  let remainingBytes = 0;
  for (const it of items) remainingBytes += it.val;
  if (remainingBytes <= 0 || !rectIntersects(bounds, clip) || maxRegions <= 0) {
    return out;
  }

  let curRect = { ...bounds };
  let idx = 0;

  while (idx < items.length && rectIntersects(curRect, clip)) {
    const rw = Math.max(0, curRect.maxX - curRect.minX);
    const rh = Math.max(0, curRect.maxY - curRect.minY);
    if (rw < 0.75 || rh < 0.75) break;

    const remainingCount = items.length - idx;
    if (out.length + 1 >= maxRegions || (remainingCount > 1 && (rw < 3 || rh < 3))) {
      out.push({
        nodeId: 0,
        rect: curRect,
        aggCount: remainingCount,
        aggBytes: remainingBytes,
      });
      break;
    }

    const scale = (rw * rh) / remainingBytes;
    if (scale <= 0 || !Number.isFinite(scale)) break;

    const shortSide = Math.min(rw, rh);
    const w2 = shortSide * shortSide;
    const rowStart = idx;
    let rowArea = 0;
    let rowBytes = 0;
    let minArea = Infinity;
    let maxArea = 0;
    let bestRatio = Infinity;

    while (idx < items.length) {
      const wBytes = items[idx].val;
      const area = wBytes * scale;
      const sum = rowArea + area;
      const smallest = Math.min(minArea, area);
      const largest = Math.max(maxArea, area);
      const s2 = sum * sum;
      const ratio = Math.max((w2 * largest) / s2, s2 / (w2 * Math.max(smallest, 1e-18)));
      if (idx > rowStart && ratio > bestRatio) {
        break;
      }
      rowArea = sum;
      rowBytes += wBytes;
      minArea = smallest;
      maxArea = largest;
      bestRatio = ratio;
      idx += 1;
    }

    const horizontalSplit = rw >= rh;
    const span = horizontalSplit ? rh : rw;
    const thickness =
      span > 0 ? Math.min(rowArea / span, horizontalSplit ? rw : rh) : 0;

    let rowRect: DRect;
    let nextRect: DRect;
    if (horizontalSplit) {
      const splitX = Math.min(curRect.maxX, curRect.minX + thickness);
      rowRect = { minX: curRect.minX, minY: curRect.minY, maxX: splitX, maxY: curRect.maxY };
      nextRect = { minX: splitX, minY: curRect.minY, maxX: curRect.maxX, maxY: curRect.maxY };
    } else {
      const splitY = Math.min(curRect.maxY, curRect.minY + thickness);
      rowRect = { minX: curRect.minX, minY: curRect.minY, maxX: curRect.maxX, maxY: splitY };
      nextRect = { minX: curRect.minX, minY: splitY, maxX: curRect.maxX, maxY: curRect.maxY };
    }

    if (rectIntersects(rowRect, clip)) {
      const tailCount = items.length - rowStart;
      if (tailCount > 1 && thickness < 3) {
        out.push({
          nodeId: 0,
          rect: curRect,
          aggCount: tailCount,
          aggBytes: remainingBytes,
        });
        break;
      }

      const rowEndEdge = horizontalSplit ? rowRect.maxY : rowRect.maxX;
      let cursor = horizontalSplit ? rowRect.minY : rowRect.minX;
      let rowRemBytes = rowBytes;

      for (let k = rowStart; k < idx; k++) {
        const { id: cid, val: weight } = items[k];
        const itemsLeftInRow = idx - k;
        const len = thickness > 0 ? (weight * scale) / thickness : 0;

        if (itemsLeftInRow > 1 && (len < 3 || out.length + 1 >= maxRegions)) {
          const tailRect: DRect = horizontalSplit
            ? { minX: rowRect.minX, minY: cursor, maxX: rowRect.maxX, maxY: rowEndEdge }
            : { minX: cursor, minY: rowRect.minY, maxX: rowEndEdge, maxY: rowRect.maxY };
          if (
            rectIntersects(tailRect, clip) &&
            tailRect.maxX - tailRect.minX >= 0.75 &&
            tailRect.maxY - tailRect.minY >= 0.75
          ) {
            out.push({
              nodeId: 0,
              rect: tailRect,
              aggCount: itemsLeftInRow,
              aggBytes: rowRemBytes,
            });
          }
          break;
        }

        const nextEdge = k + 1 === idx ? rowEndEdge : Math.min(rowEndEdge, cursor + len);
        const tileRect: DRect = horizontalSplit
          ? { minX: rowRect.minX, minY: cursor, maxX: rowRect.maxX, maxY: nextEdge }
          : { minX: cursor, minY: rowRect.minY, maxX: nextEdge, maxY: rowRect.maxY };
        cursor = nextEdge;
        rowRemBytes = Math.max(0, rowRemBytes - weight);

        if (
          rectIntersects(tileRect, clip) &&
          tileRect.maxX - tileRect.minX >= 0.75 &&
          tileRect.maxY - tileRect.minY >= 0.75
        ) {
          out.push({
            nodeId: cid,
            rect: tileRect,
            aggCount: 0,
            aggBytes: 0,
          });
        }
      }
    }

    remainingBytes = Math.max(0, remainingBytes - rowBytes);
    if (remainingBytes <= 0) break;
    curRect = nextRect;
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
  maxDepth = 32,
  maxTiles = 4500
): TreemapTile[] {
  const out: TreemapTile[] = [];
  const root = nodes[rootId];
  const vw = width * zoom;
  const vh = height * zoom;
  const vBounds: DRect = { minX: panX, minY: panY, maxX: panX + vw, maxY: panY + vh };
  const clip: DRect = { minX: 0, minY: 0, maxX: width, maxY: height };

  if (!root || root.size <= 0 || vw < 4 || vh < 4 || !rectIntersects(vBounds, clip)) {
    return out;
  }

  const tileCap = Math.max(128, maxTiles);
  const depthCap = Math.max(24, maxDepth);
  const heap: PendingFolder[] = [];
  const [rvw, rvh] = rectVisibleSize(vBounds, clip);
  pushHeap(heap, {
    visArea: rvw * rvh,
    nodeId: rootId,
    rect: vBounds,
    depth: 0,
  });

  while (heap.length > 0) {
    const folder = popHeap(heap)!;
    const planned = out.length + heap.length;
    const remainingBudget = Math.max(0, tileCap - planned);
    const node = nodes[folder.nodeId];

    if (
      remainingBudget < 2 ||
      !shouldSubdivide(node, folder.rect, clip, folder.depth, depthCap)
    ) {
      pushNodeTile(nodes, folder.nodeId, folder.rect, clip, folder.depth, out);
      continue;
    }

    const items: Array<{ id: number; val: number }> = [];
    let prevSz = Infinity;
    let sortedDesc = true;
    for (const cid of node.children) {
      const child = nodes[cid];
      if (child && child.size > 0) {
        if (child.size > prevSz) sortedDesc = false;
        prevSz = child.size;
        items.push({ id: cid, val: child.size });
      }
    }
    if (items.length === 0) {
      pushNodeTile(nodes, folder.nodeId, folder.rect, clip, folder.depth, out);
      continue;
    }
    if (!sortedDesc) {
      items.sort((a, b) => b.val - a.val);
    }

    const perNodeCap =
      heap.length === 0
        ? remainingBudget
        : Math.min(remainingBudget, Math.max(48, Math.floor((remainingBudget * 2) / 3)));

    const placed = squarifyExact(items, folder.rect, clip, perNodeCap);
    if (placed.length === 0) {
      pushNodeTile(nodes, folder.nodeId, folder.rect, clip, folder.depth, out);
      continue;
    }

    const childDepth = folder.depth + 1;
    for (const region of placed) {
      if (!rectIntersects(region.rect, clip)) continue;
      if (region.aggCount > 0) {
        const c = clampTileRect(region.rect, width, height);
        out.push({
          nodeId: folder.nodeId,
          x: c.x,
          y: c.y,
          w: c.w,
          h: c.h,
          color: dominantDirColor(nodes, folder.nodeId),
          depth: childDepth,
          isDir: true,
          isAggregate: true,
          hiddenCount: region.aggCount,
          hiddenBytes: region.aggBytes,
        });
        continue;
      }

      const childNode = nodes[region.nodeId];
      if (
        out.length + heap.length < tileCap &&
        shouldSubdivide(childNode, region.rect, clip, childDepth, depthCap)
      ) {
        const [cvw, cvh] = rectVisibleSize(region.rect, clip);
        pushHeap(heap, {
          visArea: cvw * cvh,
          nodeId: region.nodeId,
          rect: region.rect,
          depth: childDepth,
        });
      } else {
        pushNodeTile(nodes, region.nodeId, region.rect, clip, childDepth, out);
      }
    }
  }

  return out;
}

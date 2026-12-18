// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import buildBatRaw from '../build_quota.bat?raw';
import {
  buildScanReport,
  deletePathsFromDirectoryHandle,
  formatBytes,
  generatePreviewVolume,
  getNodeRelPath,
  isProtectedSystemPath,
  pruneNodesFromReport,
  readDirectoryHandle,
  readDroppedItems,
  readFileList,
  type FsNode,
  type ScanReport,
} from './diskAnalyzer';
import {
  CATEGORY_LEGEND,
  PROTECTED_COLOR,
  categoryColor,
  categoryLabel,
  computeTreemap,
  darkenHex,
  lerpHex,
  type TreemapTile,
} from './treemapLayout';

type ViewMode = 'landing' | 'app';
type WorkspaceTab = 'treemap' | 'extensions' | 'large' | 'duplicates';
type DeleteMode = 'recycle' | 'permanent';

const SPLIT_STORAGE_KEY = 'quota_split_ratio';
const LOG_STORAGE_KEY = 'quota_show_log';
const DISK_LIMIT_STORAGE_KEY = 'quota_disk_limit';
const CPU_LIMIT_STORAGE_KEY = 'quota_cpu_limit';
const RAM_LIMIT_STORAGE_KEY = 'quota_ram_limit';

function readSavedDiskLimit(): number {
  try {
    const raw = localStorage.getItem(DISK_LIMIT_STORAGE_KEY);
    if (raw) {
      const parsed = Number.parseInt(raw, 10);
      if (Number.isFinite(parsed)) {
        return Math.min(1020, Math.max(20, parsed));
      }
    }
  } catch {
    // ignore storage errors
  }
  return 1020;
}

function readSavedCpuLimit(): number {
  try {
    const raw = localStorage.getItem(CPU_LIMIT_STORAGE_KEY);
    if (raw) {
      const parsed = Number.parseInt(raw, 10);
      if (Number.isFinite(parsed)) {
        return Math.min(100, Math.max(10, parsed));
      }
    }
  } catch {
    // ignore storage errors
  }
  return 100;
}

function readSavedRamLimit(): number {
  try {
    const raw = localStorage.getItem(RAM_LIMIT_STORAGE_KEY);
    if (raw) {
      const parsed = Number.parseInt(raw, 10);
      if (Number.isFinite(parsed)) {
        return Math.min(2048, Math.max(128, parsed));
      }
    }
  } catch {
    // ignore storage errors
  }
  return 2048;
}

function readSavedShowLog(): boolean {
  try {
    const raw = localStorage.getItem(LOG_STORAGE_KEY);
    if (raw === 'false') return false;
  } catch {
    // ignore storage errors
  }
  return true;
}

function readSavedSplitRatio(): number {
  try {
    const raw = localStorage.getItem(SPLIT_STORAGE_KEY);
    if (!raw) return 0.36;
    const parsed = Number.parseFloat(raw);
    if (Number.isFinite(parsed)) {
      return Math.min(0.76, Math.max(0.18, parsed));
    }
  } catch {
    // ignore storage errors
  }
  return 0.36;
}

function csvEscape(val: string | number): string {
  const s = String(val);
  if (/[",\n\r]/.test(s)) {
    return `"${s.replace(/"/g, '""')}"`;
  }
  return s;
}

function triggerDownload(blob: Blob, filename: string) {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
}

function fitCanvasText(
  ctx: CanvasRenderingContext2D,
  text: string,
  maxWidth: number
): string | null {
  if (maxWidth < 20) return null;
  if (ctx.measureText(text).width <= maxWidth) return text;
  if (text.length <= 3) return null;

  let lo = 1;
  let hi = text.length - 1;
  let best: string | null = null;
  while (lo <= hi) {
    const mid = (lo + hi) >> 1;
    const candidate = `${text.slice(0, mid)}...`;
    if (ctx.measureText(candidate).width <= maxWidth) {
      best = candidate;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return best;
}

function nodeMatchesExt(nodes: FsNode[], nodeId: number, extLower: string): boolean {
  const node = nodes[nodeId];
  if (!node) return false;
  if (!node.isDir) return node.ext === extLower;
  const stack = [nodeId];
  let visited = 0;
  while (stack.length > 0 && visited < 64) {
    visited += 1;
    const cur = nodes[stack.pop()!];
    if (!cur) continue;
    for (const cid of cur.children) {
      const child = nodes[cid];
      if (!child) continue;
      if (!child.isDir) {
        if (child.ext === extLower) return true;
      } else {
        stack.push(cid);
      }
    }
  }
  return false;
}

function clampCamPan(
  panX: number,
  panY: number,
  width: number,
  height: number,
  zoom: number
): { panX: number; panY: number } {
  if (zoom <= 1) return { panX: 0, panY: 0 };
  const minX = -(width * (zoom - 1));
  const minY = -(height * (zoom - 1));
  return {
    panX: Math.min(0, Math.max(minX, panX)),
    panY: Math.min(0, Math.max(minY, panY)),
  };
}

function nodeMatchesSearch(
  nodes: FsNode[],
  nodeId: number,
  zoomId: number,
  matchIds: Set<number>,
  ancestorIds: Set<number>
): boolean {
  if (matchIds.has(nodeId) || ancestorIds.has(nodeId)) return true;
  let cur: number | null = nodes[nodeId]?.parent ?? null;
  let guard = 0;
  while (cur !== null && cur !== zoomId && guard < 128) {
    guard += 1;
    if (matchIds.has(cur)) return true;
    cur = nodes[cur]?.parent ?? null;
  }
  return false;
}

export default function App() {
  const [view, setView] = useState<ViewMode>('landing');
  const [report, setReport] = useState<ScanReport | null>(null);
  const [isPreview, setIsPreview] = useState(true);
  const [tab, setTab] = useState<WorkspaceTab>('treemap');
  const [deleteMode, setDeleteMode] = useState<DeleteMode>('recycle');
  const [zoomNodeId, setZoomNodeId] = useState(0);
  const [activeNodeId, setActiveNodeId] = useState<number | null>(null);
  const [scrollTargetId, setScrollTargetId] = useState<number | null>(null);
  const [splitRatio, setSplitRatio] = useState<number>(readSavedSplitRatio);
  const [isResizingSplit, setIsResizingSplit] = useState(false);
  const [expandedDirs, setExpandedDirs] = useState<Set<number>>(() => new Set([0]));
  const [selectedIds, setSelectedIds] = useState<Set<number>>(() => new Set());
  const [searchFilter, setSearchFilter] = useState('');
  const [extFilter, setExtFilter] = useState<string | null>(null);
  const [contextMenu, setContextMenu] = useState<{ x: number; y: number; nodeId: number } | null>(
    null
  );
  const [pendingDeleteIds, setPendingDeleteIds] = useState<number[] | null>(null);
  const [isDragging, setIsDragging] = useState(false);
  const [isBusy, setIsBusy] = useState(false);
  const [hoveredTile, setHoveredTile] = useState<TreemapTile | null>(null);
  const [cam, setCam] = useState<{ zoom: number; panX: number; panY: number }>({
    zoom: 1,
    panX: 0,
    panY: 0,
  });
  const [isPanning, setIsPanning] = useState(false);
  const [diskLimitMbps, setDiskLimitMbps] = useState<number>(readSavedDiskLimit);
  const [cpuLimitPct, setCpuLimitPct] = useState<number>(readSavedCpuLimit);
  const [ramLimitMb, setRamLimitMb] = useState<number>(readSavedRamLimit);
  const [resourcesMenuOpen, setResourcesMenuOpen] = useState(false);
  const [exportMenuOpen, setExportMenuOpen] = useState(false);
  const [showLog, setShowLog] = useState<boolean>(readSavedShowLog);
  const [logs, setLogs] = useState<string[]>(['Initializing preview volume...']);

  const folderInputRef = useRef<HTMLInputElement>(null);
  const splitContainerRef = useRef<HTMLDivElement>(null);
  const canvasWrapRef = useRef<HTMLDivElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const treeRowRefs = useRef<Map<number, HTMLDivElement>>(new Map());
  const scanAbortRef = useRef<AbortController | null>(null);
  const diskLimitBpsRef = useRef<number>(0);
  const cpuLimitPctRef = useRef<number>(100);
  const panStateRef = useRef<{
    active: boolean;
    pointerId: number;
    startX: number;
    startY: number;
    originPanX: number;
    originPanY: number;
    moved: boolean;
  }>({
    active: false,
    pointerId: -1,
    startX: 0,
    startY: 0,
    originPanX: 0,
    originPanY: 0,
    moved: false,
  });
  const [canvasSize, setCanvasSize] = useState({ width: 640, height: 420 });

  const applyNewReport = useCallback(
    (next: ScanReport, sourceLabel: string, preview = false) => {
      setReport(next);
      setIsPreview(preview);
      setZoomNodeId(0);
      setCam({ zoom: 1, panX: 0, panY: 0 });
      setActiveNodeId(null);
      setScrollTargetId(null);
      setExpandedDirs(new Set([0]));
      setSelectedIds(new Set());
      setExtFilter(null);
      setContextMenu(null);
      setPendingDeleteIds(null);
      setHoveredTile(null);
      setLogs((prev) => [
        ...prev.slice(-80),
        `${sourceLabel} "${next.rootName}"`,
        `Scanned ${next.totalFiles} files across ${next.totalDirs} folders (${formatBytes(next.totalBytes)}) in ${next.durationMs} ms`,
        next.duplicates.length > 0
          ? `Detected ${next.duplicates.length} duplicate group${next.duplicates.length === 1 ? '' : 's'} (${formatBytes(next.totalWastedBytes)} reclaimable)`
          : 'No duplicate files detected in current scan',
      ]);
    },
    []
  );

  useEffect(() => {
    let active = true;
    const vol = generatePreviewVolume(0);
    buildScanReport(vol.rootName, vol.files).then((res) => {
      if (!active) return;
      setReport(res);
      setIsPreview(true);
      setLogs([
        `Preview loaded "${res.rootName}" — drop a local folder or click Browse Folder to analyze real files`,
        `Scanned ${res.totalFiles} files across ${res.totalDirs} folders (${formatBytes(res.totalBytes)}) in ${res.durationMs} ms`,
        `Detected ${res.duplicates.length} duplicate groups (${formatBytes(res.totalWastedBytes)} reclaimable)`,
      ]);
    });
    return () => {
      active = false;
    };
  }, []);

  useEffect(() => {
    if (view !== 'app' || tab !== 'treemap') return;
    const canvas = canvasRef.current;
    if (!canvas) return;
    const syncSize = () => {
      const w = Math.max(1, Math.floor(canvas.clientWidth));
      const h = Math.max(1, Math.floor(canvas.clientHeight));
      setCanvasSize((prev) => (prev.width === w && prev.height === h ? prev : { width: w, height: h }));
    };
    syncSize();
    if (typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(syncSize);
    observer.observe(canvas);
    return () => observer.disconnect();
  }, [view, tab, splitRatio, showLog]);

  useEffect(() => {
    if (!isResizingSplit) return;
    const handleMove = (e: PointerEvent) => {
      const container = splitContainerRef.current;
      if (!container) return;
      const rect = container.getBoundingClientRect();
      if (rect.width <= 0) return;
      const next = Math.min(0.76, Math.max(0.18, (e.clientX - rect.left) / rect.width));
      setSplitRatio(next);
    };
    const handleUp = () => {
      setIsResizingSplit(false);
    };
    window.addEventListener('pointermove', handleMove);
    window.addEventListener('pointerup', handleUp);
    return () => {
      window.removeEventListener('pointermove', handleMove);
      window.removeEventListener('pointerup', handleUp);
    };
  }, [isResizingSplit]);

  useEffect(() => {
    try {
      localStorage.setItem(SPLIT_STORAGE_KEY, splitRatio.toFixed(4));
    } catch {
      // ignore storage errors
    }
  }, [splitRatio]);

  useEffect(() => {
    try {
      localStorage.setItem(LOG_STORAGE_KEY, showLog ? 'true' : 'false');
    } catch {
      // ignore storage errors
    }
  }, [showLog]);

  useEffect(() => {
    diskLimitBpsRef.current =
      diskLimitMbps >= 1010 ? 0 : diskLimitMbps * 1024 * 1024;
    try {
      localStorage.setItem(DISK_LIMIT_STORAGE_KEY, String(diskLimitMbps));
    } catch {
      // ignore storage errors
    }
  }, [diskLimitMbps]);

  useEffect(() => {
    cpuLimitPctRef.current = cpuLimitPct;
    try {
      localStorage.setItem(CPU_LIMIT_STORAGE_KEY, String(cpuLimitPct));
    } catch {
      // ignore storage errors
    }
  }, [cpuLimitPct]);

  useEffect(() => {
    try {
      localStorage.setItem(RAM_LIMIT_STORAGE_KEY, String(ramLimitMb));
    } catch {
      // ignore storage errors
    }
  }, [ramLimitMb]);

  useEffect(() => {
    if (!contextMenu && !exportMenuOpen && !resourcesMenuOpen) return;
    const close = () => {
      setContextMenu(null);
      setExportMenuOpen(false);
      setResourcesMenuOpen(false);
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') close();
    };
    window.addEventListener('click', close);
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('click', close);
      window.removeEventListener('keydown', onKey);
    };
  }, [contextMenu, exportMenuOpen, resourcesMenuOpen]);

  useEffect(() => {
    if (scrollTargetId === null) return;
    const rowEl = treeRowRefs.current.get(scrollTargetId);
    if (rowEl) {
      rowEl.scrollIntoView({ block: 'nearest' });
      setScrollTargetId(null);
    }
  }, [scrollTargetId, expandedDirs, zoomNodeId, tab]);

  useEffect(() => {
    setCam({ zoom: 1, panX: 0, panY: 0 });
  }, [zoomNodeId]);

  const searchResult = useMemo(() => {
    const query = searchFilter.trim().toLowerCase();
    const matchIds = new Set<number>();
    const ancestorIds = new Set<number>();
    const rows: Array<{ id: number; depth: number }> = [];
    if (!query || !report || !report.nodes[zoomNodeId]) {
      return { query: '', matchIds, ancestorIds, rows };
    }
    const nodes = report.nodes;
    const hasSep = query.includes('/') || query.includes('\\');
    const normQuery = hasSep ? query.replace(/\\/g, '/') : query;

    const stack = [zoomNodeId];
    while (stack.length > 0) {
      const nid = stack.pop()!;
      const node = nodes[nid];
      if (!node) continue;
      if (nid !== zoomNodeId) {
        const hay = hasSep
          ? getNodeRelPath(nodes, nid).replace(/\\/g, '/').toLowerCase()
          : node.name.toLowerCase();
        if (hay.includes(normQuery)) {
          matchIds.add(nid);
          let p = node.parent;
          let guard = 0;
          while (p !== null && guard < 128) {
            guard += 1;
            if (ancestorIds.has(p)) break;
            ancestorIds.add(p);
            if (p === zoomNodeId) break;
            p = nodes[p]?.parent ?? null;
          }
        }
      }
      if (node.isDir) {
        for (let i = node.children.length - 1; i >= 0; i--) {
          stack.push(node.children[i]);
        }
      }
    }

    if (matchIds.size > 0) {
      const rowStack: Array<{ id: number; depth: number }> = [{ id: zoomNodeId, depth: 0 }];
      while (rowStack.length > 0) {
        const cur = rowStack.pop()!;
        rows.push(cur);
        if (rows.length >= 400) break;
        const n = nodes[cur.id];
        if (n?.isDir && (cur.id === zoomNodeId || ancestorIds.has(cur.id))) {
          for (let i = n.children.length - 1; i >= 0; i--) {
            const cid = n.children[i];
            if (matchIds.has(cid) || ancestorIds.has(cid)) {
              rowStack.push({ id: cid, depth: cur.depth + 1 });
            }
          }
        }
      }
    }

    return { query, matchIds, ancestorIds, rows };
  }, [report, searchFilter, zoomNodeId]);

  const protectedNodeMap = useMemo(() => {
    const map = new Map<number, string | null>();
    if (!report) return map;
    for (let i = 1; i < report.nodes.length; i++) {
      const rel = getNodeRelPath(report.nodes, i);
      const reason = isProtectedSystemPath(rel);
      if (reason) map.set(i, reason);
    }
    return map;
  }, [report]);

  const tiles = useMemo(() => {
    if (!report || view !== 'app' || tab !== 'treemap') return [];
    const clamped = clampCamPan(cam.panX, cam.panY, canvasSize.width, canvasSize.height, cam.zoom);
    const maxTiles =
      ramLimitMb >= 2048 ? 4000 : Math.max(600, Math.round((ramLimitMb / 2048) * 4000));
    return computeTreemap(
      report.nodes,
      zoomNodeId,
      canvasSize.width,
      canvasSize.height,
      clamped.panX,
      clamped.panY,
      cam.zoom,
      32,
      maxTiles
    );
  }, [report, view, tab, zoomNodeId, canvasSize, cam, ramLimitMb]);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas || !report || view !== 'app' || tab !== 'treemap') return;
    const dpr = window.devicePixelRatio || 1;
    canvas.width = Math.floor(canvasSize.width * dpr);
    canvas.height = Math.floor(canvasSize.height * dpr);
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.fillStyle = '#000000';
    ctx.fillRect(0, 0, canvasSize.width, canvasSize.height);
    ctx.font = '11px ui-monospace, Consolas, monospace';

    const searchActive = searchResult.query !== '';
    const hasFilter = extFilter !== null || searchActive;

    for (const tile of tiles) {
      const isSelected = !tile.isAggregate && selectedIds.has(tile.nodeId);
      const isActive = !tile.isAggregate && activeNodeId === tile.nodeId;
      const isHovered =
        hoveredTile !== null &&
        hoveredTile.nodeId === tile.nodeId &&
        hoveredTile.isAggregate === tile.isAggregate &&
        Math.abs(hoveredTile.x - tile.x) < 0.5 &&
        Math.abs(hoveredTile.y - tile.y) < 0.5;
      const extMatch =
        extFilter !== null ? nodeMatchesExt(report.nodes, tile.nodeId, extFilter) : true;
      const searchMatch = searchActive
        ? nodeMatchesSearch(
            report.nodes,
            tile.nodeId,
            zoomNodeId,
            searchResult.matchIds,
            searchResult.ancestorIds
          )
        : true;
      const isMatch = extMatch && searchMatch;

      const minDim = Math.min(tile.w, tile.h);
      const seam = Math.max(0, Math.min(0.5, (minDim - 6) * 0.125));
      const bx = tile.x + seam;
      const by = tile.y + seam;
      const bw = Math.max(0, tile.w - seam * 2);
      const bh = Math.max(0, tile.h - seam * 2);
      if (bw < 0.5 || bh < 0.5) continue;

      const isProtected = tile.nodeId !== 0 && protectedNodeMap.has(tile.nodeId);
      const baseColor = isProtected ? PROTECTED_COLOR : tile.color;
      const fillColor = tile.isAggregate ? darkenHex(baseColor, 0.74) : baseColor;

      ctx.save();
      ctx.globalAlpha = isMatch ? 1 : 0.24;

      if (bw >= 10 && bh >= 10 && isMatch) {
        const grad = ctx.createLinearGradient(bx, by, bx, by + bh);
        if (!tile.isAggregate) {
          grad.addColorStop(0, lerpHex(fillColor, '#FFFFFF', 0.11));
          grad.addColorStop(0.5, lerpHex(fillColor, '#FFFFFF', 0.02));
          grad.addColorStop(1, lerpHex(fillColor, '#000000', 0.16));
        } else {
          grad.addColorStop(0, lerpHex(fillColor, '#FFFFFF', 0.05));
          grad.addColorStop(0.5, fillColor);
          grad.addColorStop(1, lerpHex(fillColor, '#000000', 0.1));
        }
        ctx.fillStyle = grad;
        ctx.fillRect(bx, by, bw, bh);

        ctx.strokeStyle = lerpHex(fillColor, '#FFFFFF', 0.11);
        ctx.lineWidth = 1;
        ctx.strokeRect(bx + 0.5, by + 0.5, Math.max(0, bw - 1), Math.max(0, bh - 1));
      } else {
        ctx.fillStyle = fillColor;
        ctx.fillRect(bx, by, bw, bh);
      }

      if (isSelected || isActive || isHovered || (hasFilter && isMatch && bw >= 6 && bh >= 6)) {
        const sw = isSelected || isActive ? 2 : 1.5;
        const ins = sw * 0.5;
        ctx.strokeStyle = '#ffffff';
        ctx.lineWidth = sw;
        ctx.strokeRect(
          bx + ins,
          by + ins,
          Math.max(0, bw - sw),
          Math.max(0, bh - sw)
        );
      }

      const vx1 = Math.max(0, bx);
      const vy1 = Math.max(0, by);
      const vx2 = Math.min(canvasSize.width, bx + bw);
      const vy2 = Math.min(canvasSize.height, by + bh);
      const innerW = vx2 - vx1 - 12;
      const innerH = vy2 - vy1 - 8;
      if (innerW >= 28 && innerH >= 16) {
        const node = report.nodes[tile.nodeId];
        if (node) {
          const nameLine = tile.isAggregate
            ? `${node.name} (+${tile.hiddenCount} items)`
            : node.name;
          const sizeVal = tile.isAggregate ? tile.hiddenBytes : node.size;
          const sizeStr = formatBytes(sizeVal);
          if (innerH >= 30) {
            const fittedName = fitCanvasText(ctx, nameLine, innerW);
            if (fittedName) {
              ctx.fillStyle = '#ffffff';
              ctx.fillText(fittedName, vx1 + 6, vy1 + 15);

              const fittedSize = fitCanvasText(ctx, sizeStr, innerW);
              if (fittedSize) {
                ctx.fillStyle = 'rgba(255,255,255,0.78)';
                ctx.fillText(fittedSize, vx1 + 6, vy1 + 29);
              }
            }
          } else {
            const fitted =
              fitCanvasText(ctx, `${nameLine} (${sizeStr})`, innerW) ||
              fitCanvasText(ctx, nameLine, innerW);
            if (fitted) {
              ctx.fillStyle = '#ffffff';
              ctx.fillText(fitted, vx1 + 6, vy1 + 14);
            }
          }
        }
      }
      ctx.restore();
    }
  }, [tiles, report, protectedNodeMap, view, tab, canvasSize, selectedIds, activeNodeId, hoveredTile, extFilter, searchResult, zoomNodeId]);

  const findTileAt = useCallback(
    (clientX: number, clientY: number): TreemapTile | null => {
      const canvas = canvasRef.current;
      if (!canvas) return null;
      const rect = canvas.getBoundingClientRect();
      const x = clientX - rect.left;
      const y = clientY - rect.top;
      for (let i = tiles.length - 1; i >= 0; i--) {
        const t = tiles[i];
        if (x >= t.x && x <= t.x + t.w && y >= t.y && y <= t.y + t.h) {
          return t;
        }
      }
      return null;
    },
    [tiles]
  );

  const revealInTree = useCallback(
    (nodeId: number) => {
      if (!report) return;
      setExpandedDirs((prev) => {
        const next = new Set(prev);
        next.add(zoomNodeId);
        let cur = report.nodes[nodeId]?.parent ?? null;
        while (cur !== null) {
          next.add(cur);
          if (cur === zoomNodeId) break;
          cur = report.nodes[cur]?.parent ?? null;
        }
        return next;
      });
      setActiveNodeId(nodeId);
      setScrollTargetId(nodeId);
    },
    [report, zoomNodeId]
  );

  useEffect(() => {
    if (view !== 'app' || tab !== 'treemap' || !report) return;
    const canvas = canvasRef.current;
    if (!canvas) return;

    const onWheel = (e: WheelEvent) => {
      if (Math.abs(e.deltaY) < 0.5) return;
      e.preventDefault();
      const rect = canvas.getBoundingClientRect();
      const lx = e.clientX - rect.left;
      const ly = e.clientY - rect.top;
      const w = Math.max(1, rect.width);
      const h = Math.max(1, rect.height);
      const factor = Math.min(1.45, Math.max(0.68, 1 - e.deltaY * 0.0024));

      setCam((prev) => {
        const nextZoom = Math.min(50000, Math.max(1, prev.zoom * factor));
        if (nextZoom <= 1.02) {
          return prev.zoom === 1 && prev.panX === 0 && prev.panY === 0
            ? prev
            : { zoom: 1, panX: 0, panY: 0 };
        }
        const ratio = nextZoom / prev.zoom;
        const rawPanX = lx - (lx - prev.panX) * ratio;
        const rawPanY = ly - (ly - prev.panY) * ratio;
        const clamped = clampCamPan(rawPanX, rawPanY, w, h, nextZoom);
        return { zoom: nextZoom, panX: clamped.panX, panY: clamped.panY };
      });
    };

    canvas.addEventListener('wheel', onWheel, { passive: false });
    return () => canvas.removeEventListener('wheel', onWheel);
  }, [report, tab, view]);

  const handleCancelScan = useCallback(() => {
    scanAbortRef.current?.abort();
    scanAbortRef.current = null;
    setIsBusy(false);
    setLogs((prev) => [...prev.slice(-80), 'Scan cancelled by user.']);
  }, []);

  const handleBrowseFolder = useCallback(async () => {
    const picker = (window as Window & {
      showDirectoryPicker?: (opts?: { mode?: 'read' | 'readwrite' }) => Promise<FileSystemDirectoryHandle>;
    }).showDirectoryPicker;
    if (picker) {
      const controller = new AbortController();
      scanAbortRef.current = controller;
      try {
        const handle = await picker({ mode: 'readwrite' });
        setIsBusy(true);
        const { rootName, files } = await readDirectoryHandle(handle, controller.signal);
        const res = await buildScanReport(
          rootName,
          files,
          handle,
          controller.signal,
          () => diskLimitBpsRef.current,
          () => cpuLimitPctRef.current
        );
        setIsBusy(false);
        scanAbortRef.current = null;
        applyNewReport(res, 'Scanned writable directory');
        return;
      } catch (err) {
        setIsBusy(false);
        scanAbortRef.current = null;
        if (err instanceof DOMException && err.name === 'AbortError') return;
      }
    }
    folderInputRef.current?.click();
  }, [applyNewReport]);

  const handleFolderInputChange = useCallback(
    async (e: React.ChangeEvent<HTMLInputElement>) => {
      const files = e.target.files;
      if (!files || files.length === 0) return;
      const controller = new AbortController();
      scanAbortRef.current = controller;
      setIsBusy(true);
      try {
        const { rootName, files: virtualFiles } = await readFileList(files);
        const res = await buildScanReport(
          rootName,
          virtualFiles,
          undefined,
          controller.signal,
          () => diskLimitBpsRef.current,
          () => cpuLimitPctRef.current
        );
        setIsBusy(false);
        scanAbortRef.current = null;
        applyNewReport(res, 'Scanned directory');
      } catch (err) {
        setIsBusy(false);
        scanAbortRef.current = null;
        if (!(err instanceof DOMException && err.name === 'AbortError')) {
          setLogs((prev) => [...prev.slice(-80), `Scan error: ${String(err)}`]);
        }
      }
      e.target.value = '';
    },
    [applyNewReport]
  );

  const handleDrop = useCallback(
    async (e: React.DragEvent<HTMLDivElement>) => {
      e.preventDefault();
      e.stopPropagation();
      setIsDragging(false);
      if (!e.dataTransfer?.items?.length) return;
      const controller = new AbortController();
      scanAbortRef.current = controller;
      setIsBusy(true);
      try {
        const { rootName, files } = await readDroppedItems(e.dataTransfer.items);
        if (files.length === 0 || controller.signal.aborted) {
          setIsBusy(false);
          scanAbortRef.current = null;
          return;
        }
        const res = await buildScanReport(
          rootName,
          files,
          undefined,
          controller.signal,
          () => diskLimitBpsRef.current,
          () => cpuLimitPctRef.current
        );
        setIsBusy(false);
        scanAbortRef.current = null;
        applyNewReport(res, 'Scanned dropped folder');
      } catch (err) {
        setIsBusy(false);
        scanAbortRef.current = null;
        if (!(err instanceof DOMException && err.name === 'AbortError')) {
          setLogs((prev) => [...prev.slice(-80), `Scan error: ${String(err)}`]);
        }
      }
    },
    [applyNewReport]
  );

  const toggleSelectId = useCallback((id: number) => {
    setSelectedIds((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });
  }, []);

  const toggleExpandDir = useCallback((id: number) => {
    setExpandedDirs((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });
  }, []);

  const handleSelectDuplicateCopies = useCallback(() => {
    if (!report) return;
    const next = new Set<number>();
    for (const g of report.duplicates) {
      for (let i = 1; i < g.nodeIds.length; i++) {
        next.add(g.nodeIds[i]);
      }
    }
    setSelectedIds(next);
  }, [report]);

  const selectedBytes = useMemo(() => {
    if (!report) return 0;
    let sum = 0;
    for (const id of selectedIds) {
      sum += report.nodes[id]?.size ?? 0;
    }
    return sum;
  }, [report, selectedIds]);

  const executeDeleteIds = useCallback(
    async (ids: number[]) => {
      if (!report || ids.length === 0 || isBusy) return;
      let freedBytes = 0;
      for (const id of ids) {
        freedBytes += report.nodes[id]?.size ?? 0;
      }

      if (report.dirHandle) {
        setIsBusy(true);
        const pathToId = new Map<string, number>();
        for (const id of ids) {
          const rel = getNodeRelPath(report.nodes, id);
          if (rel) pathToId.set(rel, id);
        }
        const relPaths = Array.from(pathToId.keys());
        const { deleted, deletedRelPaths, errors } = await deletePathsFromDirectoryHandle(
          report.dirHandle,
          relPaths
        );
        const deletedIds = new Set<number>();
        for (const rel of deletedRelPaths) {
          const id = pathToId.get(rel);
          if (id !== undefined) deletedIds.add(id);
        }
        const updated = deletedIds.size > 0 ? pruneNodesFromReport(report, deletedIds) : report;
        setIsBusy(false);
        setReport(updated);
        setSelectedIds(new Set());
        setActiveNodeId(null);
        if (!updated.nodes[zoomNodeId]) {
          setZoomNodeId(0);
        }
        setHoveredTile(null);
        setLogs((prev) => [
          ...prev.slice(-80),
          `Deleted ${deleted} item${deleted === 1 ? '' : 's'} from disk (${formatBytes(freedBytes)} freed)`,
          ...errors.map((err) => `Error: ${err}`),
        ]);
        return;
      }

      const idSet = new Set(ids);
      const updated = pruneNodesFromReport(report, idSet);
      setReport(updated);
      setSelectedIds(new Set());
      setActiveNodeId(null);
      if (!updated.nodes[zoomNodeId]) {
        setZoomNodeId(0);
      }
      setHoveredTile(null);
      const modeLabel =
        deleteMode === 'recycle' ? 'Recycle Bin mode in .exe' : 'Permanent mode in .exe';
      setLogs((prev) => [
        ...prev.slice(-80),
        `Freed ${formatBytes(freedBytes)} across ${ids.length} item${ids.length === 1 ? '' : 's'} (${modeLabel})`,
      ]);
    },
    [deleteMode, isBusy, report, zoomNodeId]
  );

  const handleDeleteSelected = useCallback(() => {
    if (!report || selectedIds.size === 0 || isBusy) return;
    setPendingDeleteIds(Array.from(selectedIds));
  }, [isBusy, report, selectedIds]);

  const handleDownloadBat = useCallback(() => {
    const blob = new Blob([buildBatRaw], { type: 'application/x-bat;charset=utf-8' });
    triggerDownload(blob, 'build_quota.bat');
    setLogs((prev) => [
      ...prev.slice(-80),
      'Downloaded build_quota.bat — regenerates all Rust sources, installs dependencies, and builds quota.exe into Downloads',
    ]);
  }, []);

  const handleExport = useCallback(
    (kind: 'treemap-csv' | 'treemap-json' | 'dups-csv' | 'dups-json') => {
      if (!report) return;
      setExportMenuOpen(false);
      const nodes = report.nodes;
      const zoomNode = nodes[zoomNodeId] ?? nodes[0];
      const zoomTotal = Math.max(1, zoomNode?.size ?? 1);

      if (kind === 'treemap-csv' || kind === 'treemap-json') {
        const searchActive = searchResult.query !== '';
        const ids: number[] = [];
        const stack = [zoomNodeId];
        while (stack.length > 0) {
          const nid = stack.pop()!;
          const n = nodes[nid];
          if (!n) continue;
          const extOk = extFilter !== null ? nodeMatchesExt(nodes, nid, extFilter) : true;
          const searchOk = searchActive
            ? nid === zoomNodeId ||
              nodeMatchesSearch(nodes, nid, zoomNodeId, searchResult.matchIds, searchResult.ancestorIds)
            : true;
          if (extOk && searchOk) ids.push(nid);
          if (n.isDir) {
            for (let i = n.children.length - 1; i >= 0; i--) {
              stack.push(n.children[i]);
            }
          }
        }
        ids.sort((a, b) => nodes[b].size - nodes[a].size);

        if (kind === 'treemap-csv') {
          const lines = ['path,name,type,extension,size_bytes,size_human,percent_of_view,files,dirs'];
          for (const nid of ids) {
            const n = nodes[nid];
            const rel = getNodeRelPath(nodes, nid) || report.rootName;
            const pct = ((n.size / zoomTotal) * 100).toFixed(2);
            lines.push(
              [
                csvEscape(rel),
                csvEscape(n.name),
                n.isDir ? 'dir' : 'file',
                csvEscape(n.ext),
                n.size,
                csvEscape(formatBytes(n.size)),
                pct,
                n.fileCount,
                n.dirCount,
              ].join(',')
            );
          }
          triggerDownload(
            new Blob([`${lines.join('\n')}\n`], { type: 'text/csv;charset=utf-8' }),
            'quota_treemap.csv'
          );
          setLogs((prev) => [...prev.slice(-80), `Exported ${ids.length} treemap entries to quota_treemap.csv`]);
        } else {
          const payload = {
            root: report.rootName,
            view_path: getNodeRelPath(nodes, zoomNodeId) || report.rootName,
            view_total_bytes: zoomNode?.size ?? 0,
            exported_count: ids.length,
            items: ids.map((nid) => {
              const n = nodes[nid];
              return {
                path: getNodeRelPath(nodes, nid) || report.rootName,
                name: n.name,
                type: n.isDir ? 'dir' : 'file',
                ext: n.ext,
                size_bytes: n.size,
                size_human: formatBytes(n.size),
                percent: Number(((n.size / zoomTotal) * 100).toFixed(2)),
                files: n.fileCount,
                dirs: n.dirCount,
              };
            }),
          };
          triggerDownload(
            new Blob([`${JSON.stringify(payload, null, 2)}\n`], { type: 'application/json;charset=utf-8' }),
            'quota_treemap.json'
          );
          setLogs((prev) => [...prev.slice(-80), `Exported ${ids.length} treemap entries to quota_treemap.json`]);
        }
        return;
      }

      if (report.duplicates.length === 0) return;
      if (kind === 'dups-csv') {
        const lines = [
          'group_id,sha256_prefix,copies,size_bytes,size_human,wasted_bytes,wasted_human,role,path',
        ];
        let rowCount = 0;
        report.duplicates.forEach((g, gidx) => {
          const szH = formatBytes(g.size);
          const wastedH = formatBytes(g.wastedBytes);
          g.nodeIds.forEach((nid, pidx) => {
            const rel = getNodeRelPath(nodes, nid) || nodes[nid]?.name || '';
            lines.push(
              [
                gidx + 1,
                csvEscape(g.hashHex),
                g.nodeIds.length,
                g.size,
                csvEscape(szH),
                g.wastedBytes,
                csvEscape(wastedH),
                pidx === 0 ? 'Original' : 'Duplicate',
                csvEscape(rel),
              ].join(',')
            );
            rowCount += 1;
          });
        });
        triggerDownload(
          new Blob([`${lines.join('\n')}\n`], { type: 'text/csv;charset=utf-8' }),
          'quota_duplicates.csv'
        );
        setLogs((prev) => [...prev.slice(-80), `Exported ${rowCount} duplicate rows to quota_duplicates.csv`]);
      } else {
        const payload = {
          root: report.rootName,
          total_wasted_bytes: report.totalWastedBytes,
          group_count: report.duplicates.length,
          groups: report.duplicates.map((g, gidx) => ({
            group_id: gidx + 1,
            sha256: g.hashHex,
            size_bytes: g.size,
            wasted_bytes: g.wastedBytes,
            paths: g.nodeIds.map((nid) => getNodeRelPath(nodes, nid) || nodes[nid]?.name || ''),
          })),
        };
        triggerDownload(
          new Blob([`${JSON.stringify(payload, null, 2)}\n`], { type: 'application/json;charset=utf-8' }),
          'quota_duplicates.json'
        );
        setLogs((prev) => [
          ...prev.slice(-80),
          `Exported ${report.duplicates.length} duplicate groups to quota_duplicates.json`,
        ]);
      }
    },
    [extFilter, report, searchResult, zoomNodeId]
  );

  const visibleTreeRows = useMemo(() => {
    if (!report || tab !== 'treemap') return [];
    if (searchResult.query) return searchResult.rows;
    const rows: Array<{ id: number; depth: number }> = [];
    const visit = (id: number, depth: number) => {
      if (rows.length > 400) return;
      rows.push({ id, depth });
      const node = report.nodes[id];
      if (node?.isDir && expandedDirs.has(id)) {
        for (const cid of node.children) {
          visit(cid, depth + 1);
          if (rows.length > 400) break;
        }
      }
    };
    if (report.nodes[zoomNodeId]) {
      visit(zoomNodeId, 0);
    }
    return rows;
  }, [expandedDirs, report, searchResult, tab, zoomNodeId]);

  const filteredLargeFiles = useMemo(() => {
    if (!report || tab !== 'large') return [];
    const q = searchFilter.trim().toLowerCase();
    const out: number[] = [];
    for (const fid of report.largestFiles) {
      if (q) {
        const rel = getNodeRelPath(report.nodes, fid).toLowerCase();
        if (!rel.includes(q)) continue;
      }
      out.push(fid);
      if (out.length >= 250) break;
    }
    return out;
  }, [report, searchFilter, tab]);

  if (view === 'landing') {
    return (
      <main className="relative min-h-dvh w-full bg-black text-white flex flex-col items-center justify-center px-6 overflow-hidden select-none">
        <div aria-hidden="true" className="pointer-events-none absolute inset-0 bg-quota-pattern" />
        <div className="relative z-10 flex flex-col items-center text-center">
          <h1 className="animate-title-in font-editorial text-[clamp(3.75rem,11vw,8.5rem)] leading-none tracking-[-0.03em] font-normal text-white">
            Quota
          </h1>
          <button
            type="button"
            onClick={() => setView('app')}
            className="animate-cta-in mt-10 px-9 py-3 min-h-[44px] border border-neutral-700 bg-black text-white text-sm tracking-[0.14em] uppercase transition-colors duration-150 hover:bg-white hover:text-black hover:border-white focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-white cursor-pointer whitespace-nowrap shrink-0"
          >
            Download
          </button>
        </div>
      </main>
    );
  }

  const zoomNode = report?.nodes[zoomNodeId];
  const zoomSize = Math.max(1, zoomNode?.size ?? 1);
  const hoveredNode = hoveredTile && report ? report.nodes[hoveredTile.nodeId] : null;
  const activeNode = activeNodeId !== null && report ? report.nodes[activeNodeId] : null;

  return (
    <div
      className="relative min-h-dvh md:h-dvh w-full bg-black text-neutral-100 flex flex-col md:overflow-hidden"
      onDragOver={(e) => {
        e.preventDefault();
        setIsDragging(true);
      }}
      onDragLeave={(e) => {
        if (e.currentTarget === e.target) setIsDragging(false);
      }}
      onDrop={handleDrop}
    >
      <input
        ref={folderInputRef}
        type="file"
        className="hidden"
        onChange={handleFolderInputChange}
        {...({ webkitdirectory: '', directory: '', multiple: true } as Record<string, unknown>)}
      />

      <section
        aria-label="Quota Utility"
        className={`relative z-10 w-full min-h-dvh md:min-h-0 md:h-full flex flex-col border bg-black transition-colors duration-150 ${
          isDragging ? 'border-white' : 'border-neutral-800'
        }`}
      >
        <header className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 px-3 sm:px-5 py-2.5 sm:py-3 border-b border-neutral-800 shrink-0">
          <span className="font-editorial text-2xl tracking-[-0.02em] text-white whitespace-nowrap shrink-0">
            Quota
          </span>

          <div className="flex flex-wrap items-center gap-2 sm:gap-3">
            <button
              type="button"
              onClick={handleBrowseFolder}
              className="text-xs text-neutral-300 hover:text-white transition-colors duration-150 min-h-[34px] px-2 cursor-pointer whitespace-nowrap shrink-0 focus-visible:outline-2 focus-visible:outline-white"
            >
              Browse Folder
            </button>
            <button
              type="button"
              onClick={handleDownloadBat}
              className="text-xs text-white border border-neutral-700 hover:border-white hover:bg-white hover:text-black transition-colors duration-150 min-h-[34px] px-3 sm:px-4 cursor-pointer whitespace-nowrap shrink-0 focus-visible:outline-2 focus-visible:outline-white"
            >
              Download .bat
            </button>
            <button
              type="button"
              onClick={() => setView('landing')}
              className="text-xs text-neutral-400 hover:text-white transition-colors duration-150 min-h-[34px] px-2 cursor-pointer whitespace-nowrap shrink-0 focus-visible:outline-2 focus-visible:outline-white"
            >
              Website
            </button>
          </div>
        </header>

        <div className="px-3 sm:px-5 py-2.5 sm:py-3 border-b border-neutral-900 flex flex-col lg:flex-row lg:items-center lg:justify-between gap-2.5 sm:gap-3 shrink-0">
          <div className="flex flex-wrap items-center gap-x-2.5 gap-y-1 min-w-0">
            <div className="flex items-baseline gap-2 min-w-0 max-w-full">
              <span className="text-xs text-neutral-400 shrink-0">Target</span>
              <span className="font-code text-xs text-white truncate">
                {report ? report.rootName : 'No folder selected'}
              </span>
            </div>
            <span className="text-xs text-neutral-500 whitespace-nowrap shrink-0">
              Web Preview
            </span>
            <span className="font-code text-xs text-neutral-400 truncate hidden lg:inline">
              {isDragging
                ? 'Release folder to analyze disk usage'
                : report
                  ? `quota.exe "${report.rootName}" --top 25${tab === 'duplicates' ? ' --duplicates' : ''}`
                  : 'Drop any drive or folder here'}
            </span>
          </div>

          <div className="flex flex-wrap items-center gap-2 min-w-0 max-w-full">
            <div
              className="grid grid-cols-4 sm:inline-flex items-center border border-neutral-800 w-full sm:w-auto max-w-full"
              role="tablist"
              aria-label="Analysis view"
            >
              {(
                [
                  { id: 'treemap', label: 'Treemap' },
                  {
                    id: 'extensions',
                    label: `Exts (${report ? report.extensions.length : 0})`,
                    desktopLabel: `Extensions (${report ? report.extensions.length : 0})`,
                  },
                  {
                    id: 'large',
                    label: `Large (${report ? report.largestFiles.length : 0})`,
                    desktopLabel: `Large Files (${report ? report.largestFiles.length : 0})`,
                  },
                  {
                    id: 'duplicates',
                    label: `Dupes (${report ? report.duplicates.length : 0})`,
                    desktopLabel: `Duplicates (${report ? report.duplicates.length : 0})`,
                  },
                ] as const
              ).map((item) => (
                <button
                  key={item.id}
                  type="button"
                  role="tab"
                  aria-selected={tab === item.id}
                  onClick={() => setTab(item.id)}
                  className={`min-h-[34px] px-1.5 sm:px-3.5 text-[11px] sm:text-xs tabular-nums transition-colors duration-150 cursor-pointer whitespace-nowrap truncate ${
                    tab === item.id
                      ? 'bg-white text-black font-medium'
                      : 'bg-black text-neutral-400 hover:text-white'
                  }`}
                >
                  <span className="sm:hidden">{item.label}</span>
                  <span className="hidden sm:inline">
                    {'desktopLabel' in item ? item.desktopLabel : item.label}
                  </span>
                </button>
              ))}
            </div>

            <button
              type="button"
              onClick={() =>
                setDeleteMode((prev) => (prev === 'recycle' ? 'permanent' : 'recycle'))
              }
              className={`min-h-[34px] px-2.5 sm:px-3 text-xs border transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0 ${
                deleteMode === 'permanent'
                  ? 'border-white text-white bg-black'
                  : 'border-neutral-800 text-neutral-400 hover:text-white'
              }`}
            >
              Delete: {deleteMode === 'recycle' ? 'Recycle Bin' : 'Permanent'}
            </button>

            <div className="relative shrink-0" onClick={(e) => e.stopPropagation()}>
              <button
                type="button"
                onClick={() => {
                  setExportMenuOpen(false);
                  setResourcesMenuOpen((prev) => !prev);
                }}
                aria-expanded={resourcesMenuOpen}
                className={`min-h-[34px] px-2.5 sm:px-3 text-xs border transition-colors duration-150 cursor-pointer whitespace-nowrap leading-none inline-flex items-center justify-center ${
                  diskLimitMbps < 1010 || cpuLimitPct < 100 || ramLimitMb < 2048
                    ? 'border-white text-white bg-black'
                    : 'border-neutral-800 text-neutral-300 hover:border-white hover:text-white'
                }`}
              >
                Resources
              </button>
              {resourcesMenuOpen && (
                <div
                  role="dialog"
                  aria-label="Resource Limits"
                  className="absolute right-0 sm:left-0 sm:right-auto top-full mt-1 z-50 w-60 bg-black border border-neutral-700 p-3 space-y-2.5"
                >
                  <div className="flex items-center justify-between">
                    <span className="text-xs font-medium text-white leading-none">
                      Resource Limits
                    </span>
                    {(diskLimitMbps < 1010 || cpuLimitPct < 100 || ramLimitMb < 2048) && (
                      <button
                        type="button"
                        onClick={() => {
                          setDiskLimitMbps(1020);
                          setCpuLimitPct(100);
                          setRamLimitMb(2048);
                        }}
                        className="text-[11px] text-neutral-400 hover:text-white cursor-pointer leading-none"
                      >
                        Reset Max
                      </button>
                    )}
                  </div>

                  <label
                    title="Limit disk read throughput (20–1000 MB/s or Max)"
                    className="relative flex items-center justify-center h-7 w-full border border-neutral-800 hover:border-white bg-black px-2 cursor-ew-resize select-none transition-colors duration-150"
                  >
                    <span
                      aria-hidden="true"
                      className="pointer-events-none absolute inset-y-0 left-0 bg-neutral-800/80"
                      style={{ width: `${((diskLimitMbps - 20) / 1000) * 100}%` }}
                    />
                    <span className="relative z-10 pointer-events-none font-code text-[11px] leading-none text-neutral-200 tabular-nums whitespace-nowrap">
                      {diskLimitMbps >= 1010 ? 'Disk: Max' : `Disk: ${diskLimitMbps} MB/s`}
                    </span>
                    <input
                      type="range"
                      min={20}
                      max={1020}
                      step={10}
                      value={diskLimitMbps}
                      onChange={(e) => {
                        const val = Number.parseInt(e.target.value, 10);
                        setDiskLimitMbps(val >= 1010 ? 1020 : val);
                      }}
                      aria-label="Disk read speed limit"
                      className="absolute inset-0 w-full h-full opacity-0 cursor-ew-resize"
                    />
                  </label>

                  <label
                    title="Cap worker threads / cooperative CPU pacing (10–100%)"
                    className="relative flex items-center justify-center h-7 w-full border border-neutral-800 hover:border-white bg-black px-2 cursor-ew-resize select-none transition-colors duration-150"
                  >
                    <span
                      aria-hidden="true"
                      className="pointer-events-none absolute inset-y-0 left-0 bg-neutral-800/80"
                      style={{ width: `${((cpuLimitPct - 10) / 90) * 100}%` }}
                    />
                    <span className="relative z-10 pointer-events-none font-code text-[11px] leading-none text-neutral-200 tabular-nums whitespace-nowrap">
                      {cpuLimitPct >= 100 ? 'CPU: Max' : `CPU: ${cpuLimitPct}%`}
                    </span>
                    <input
                      type="range"
                      min={10}
                      max={100}
                      step={5}
                      value={cpuLimitPct}
                      onChange={(e) => setCpuLimitPct(Number.parseInt(e.target.value, 10))}
                      aria-label="CPU usage limit"
                      className="absolute inset-0 w-full h-full opacity-0 cursor-ew-resize"
                    />
                  </label>

                  <label
                    title="Cap treemap & tree cache memory budget (128–2048 MB)"
                    className="relative flex items-center justify-center h-7 w-full border border-neutral-800 hover:border-white bg-black px-2 cursor-ew-resize select-none transition-colors duration-150"
                  >
                    <span
                      aria-hidden="true"
                      className="pointer-events-none absolute inset-y-0 left-0 bg-neutral-800/80"
                      style={{ width: `${((ramLimitMb - 128) / (2048 - 128)) * 100}%` }}
                    />
                    <span className="relative z-10 pointer-events-none font-code text-[11px] leading-none text-neutral-200 tabular-nums whitespace-nowrap">
                      {ramLimitMb >= 2048 ? 'RAM: Max' : `RAM: ${ramLimitMb} MB`}
                    </span>
                    <input
                      type="range"
                      min={128}
                      max={2048}
                      step={128}
                      value={ramLimitMb}
                      onChange={(e) => setRamLimitMb(Number.parseInt(e.target.value, 10))}
                      aria-label="RAM cache limit"
                      className="absolute inset-0 w-full h-full opacity-0 cursor-ew-resize"
                    />
                  </label>

                  <p className="text-[10px] text-neutral-500 leading-snug">
                    Saved automatically for scans & hashing.
                  </p>
                </div>
              )}
            </div>

            <div className="relative shrink-0" onClick={(e) => e.stopPropagation()}>
              <button
                type="button"
                disabled={!report || isBusy}
                onClick={() => {
                  setResourcesMenuOpen(false);
                  setExportMenuOpen((prev) => !prev);
                }}
                aria-expanded={exportMenuOpen}
                className="min-h-[34px] px-2.5 sm:px-3 text-xs border border-neutral-800 text-neutral-300 hover:border-white hover:text-white disabled:text-neutral-600 disabled:border-neutral-900 transition-colors duration-150 cursor-pointer disabled:cursor-default whitespace-nowrap leading-none inline-flex items-center justify-center"
              >
                Export
              </button>
              {exportMenuOpen && report && (
                <div
                  role="menu"
                  className="absolute right-0 sm:left-0 sm:right-auto top-full mt-1 z-50 w-44 bg-black border border-neutral-700 py-1 text-xs font-code"
                >
                  <button
                    type="button"
                    onClick={() => handleExport('treemap-csv')}
                    className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white cursor-pointer"
                  >
                    Treemap as CSV
                  </button>
                  <button
                    type="button"
                    onClick={() => handleExport('treemap-json')}
                    className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white cursor-pointer"
                  >
                    Treemap as JSON
                  </button>
                  <div className="my-1 border-t border-neutral-800" />
                  <button
                    type="button"
                    disabled={report.duplicates.length === 0}
                    onClick={() => handleExport('dups-csv')}
                    className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white disabled:text-neutral-600 disabled:hover:bg-transparent cursor-pointer disabled:cursor-default"
                  >
                    Duplicates as CSV
                  </button>
                  <button
                    type="button"
                    disabled={report.duplicates.length === 0}
                    onClick={() => handleExport('dups-json')}
                    className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white disabled:text-neutral-600 disabled:hover:bg-transparent cursor-pointer disabled:cursor-default"
                  >
                    Duplicates as JSON
                  </button>
                </div>
              )}
            </div>

            {tab === 'duplicates' && report && report.duplicates.length > 0 && (
              <button
                type="button"
                onClick={handleSelectDuplicateCopies}
                disabled={isBusy}
                className="min-h-[34px] px-2.5 sm:px-3 text-xs border border-neutral-800 text-neutral-300 hover:border-white hover:text-white transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0"
              >
                Select Copies (Keep 1st)
              </button>
            )}

            <button
              type="button"
              onClick={() => setSelectedIds(new Set())}
              disabled={selectedIds.size === 0 || isBusy}
              className="min-h-[34px] px-2 text-xs text-neutral-400 hover:text-white disabled:text-neutral-700 transition-colors duration-150 cursor-pointer disabled:cursor-default whitespace-nowrap shrink-0"
            >
              Clear
            </button>
            <button
              type="button"
              onClick={handleDeleteSelected}
              disabled={selectedIds.size === 0 || isBusy}
              className="min-h-[34px] px-3 sm:px-4 py-1.5 bg-white text-black text-xs font-medium tabular-nums transition-opacity duration-150 hover:opacity-90 disabled:bg-neutral-900 disabled:text-neutral-600 cursor-pointer disabled:cursor-default whitespace-nowrap shrink-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
            >
              {selectedIds.size > 0
                ? `Delete Selected (${selectedIds.size} · ${formatBytes(selectedBytes)})`
                : 'Delete Selected (0)'}
            </button>
          </div>
        </div>

        <div className="px-3 sm:px-5 py-2 border-b border-neutral-900 flex flex-col lg:flex-row lg:items-center lg:justify-between gap-x-4 gap-y-1 text-[11px] sm:text-xs text-neutral-400 font-code tabular-nums shrink-0">
          <div className="flex flex-wrap lg:flex-nowrap items-center gap-x-3 gap-y-1 min-w-0 lg:flex-1">
            <span className="shrink-0">Files: {report ? report.totalFiles : 0}</span>
            <span className="shrink-0">Folders: {report ? report.totalDirs : 0}</span>
            <span className="shrink-0">Total: {report ? formatBytes(report.totalBytes) : '0 B'}</span>
            <span className="shrink-0">Wasted: {report ? formatBytes(report.totalWastedBytes) : '0 B'}</span>
            {activeNode && report && (
              <span className="text-white truncate min-w-0 max-w-full lg:max-w-[32vw]">
                Selected: {getNodeRelPath(report.nodes, activeNode.id) || activeNode.name} (
                {formatBytes(activeNode.size)})
              </span>
            )}
          </div>
          <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
            {isBusy && (
              <button
                type="button"
                onClick={handleCancelScan}
                className="text-white hover:underline cursor-pointer"
              >
                Cancel
              </button>
            )}
            {extFilter !== null && (
              <button
                type="button"
                onClick={() => setExtFilter(null)}
                className="text-white hover:underline cursor-pointer"
              >
                Clear {extFilter ? `.${extFilter}` : '(no ext)'}
              </button>
            )}
            {cam.zoom > 1.01 && (
              <button
                type="button"
                onClick={() => setCam({ zoom: 1, panX: 0, panY: 0 })}
                className="text-white hover:underline cursor-pointer"
              >
                Reset {cam.zoom >= 100 ? cam.zoom.toFixed(0) : cam.zoom.toFixed(1)}x
              </button>
            )}
            {zoomNodeId !== 0 && report && (
              <>
                <button
                  type="button"
                  onClick={() => setZoomNodeId(report.nodes[zoomNodeId]?.parent ?? 0)}
                  className="text-white hover:underline cursor-pointer"
                >
                  Zoom Out
                </button>
                <button
                  type="button"
                  onClick={() => setZoomNodeId(0)}
                  className="text-neutral-300 hover:text-white cursor-pointer"
                >
                  Root
                </button>
              </>
            )}
            <span>
              {isBusy
                ? 'Scanning...'
                : report
                  ? isPreview
                    ? 'Web Preview · Sample drive (browser sandbox)'
                    : 'Web Preview · Local folder (browser sandbox)'
                  : 'Web Preview · Idle'}
            </span>
          </div>
        </div>

        <div className="flex-1 min-h-[480px] md:min-h-0 md:overflow-hidden flex flex-col">
          {!report ? (
            <div className="flex-1 min-h-[360px] md:min-h-0 px-6 flex flex-col items-center justify-center text-center">
              <p className="text-sm text-neutral-300">
                Drop any folder or drive directory here to analyze disk usage.
              </p>
              <p className="text-xs text-neutral-500 mt-2">
                Click Browse Folder to inspect local storage, or Download .bat to build quota.exe.
              </p>
            </div>
          ) : tab === 'treemap' ? (
            <div
              ref={splitContainerRef}
              className={`flex-1 min-h-0 w-full flex flex-col md:flex-row ${
                isResizingSplit ? 'select-none' : ''
              }`}
            >
              <div
                className="w-full md:w-[var(--tree-pane-w)] h-56 sm:h-64 md:h-full overflow-y-auto flex flex-col shrink-0"
                style={{ '--tree-pane-w': `${splitRatio * 100}%` } as React.CSSProperties}
              >
                <div className="sticky top-0 z-10 bg-black px-3 py-1.5 border-b border-neutral-900 flex items-center gap-2 shrink-0">
                  <input
                    type="text"
                    value={searchFilter}
                    onChange={(e) => setSearchFilter(e.target.value)}
                    placeholder="Search tree & map..."
                    aria-label="Search tree and treemap"
                    className="flex-1 min-w-0 h-7 px-2 bg-black border border-neutral-800 focus:border-white font-code text-xs text-white placeholder:text-neutral-600 focus:outline-none"
                  />
                  {searchFilter && (
                    <button
                      type="button"
                      onClick={() => setSearchFilter('')}
                      aria-label="Clear search"
                      className="h-7 px-2 text-xs text-neutral-400 hover:text-white cursor-pointer"
                    >
                      ×
                    </button>
                  )}
                </div>

                <div className="flex-1 min-h-0 overflow-y-auto divide-y divide-neutral-900/60">
                  {searchResult.query && visibleTreeRows.length === 0 ? (
                    <div className="px-4 py-6 text-xs text-neutral-500 font-code">
                      No matching files or folders.
                    </div>
                  ) : (
                    visibleTreeRows.map(({ id, depth }) => {
                      const node = report.nodes[id];
                      if (!node) return null;
                      const pct = ((node.size / zoomSize) * 100).toFixed(1);
                      const isExpanded = searchResult.query
                        ? id === zoomNodeId || searchResult.ancestorIds.has(id)
                        : expandedDirs.has(id);
                      const isSelected = selectedIds.has(id);
                      const isActive = activeNodeId === id;
                      const isHit = Boolean(searchResult.query && searchResult.matchIds.has(id));
                      return (
                        <div
                          key={id}
                          ref={(el) => {
                            if (el) treeRowRefs.current.set(id, el);
                            else treeRowRefs.current.delete(id);
                          }}
                          onContextMenu={(e) => {
                            e.preventDefault();
                            setActiveNodeId(id);
                            setContextMenu({ x: e.clientX, y: e.clientY, nodeId: id });
                          }}
                          className={`flex items-center justify-between gap-2 px-3 sm:px-4 py-1.5 transition-colors duration-100 ${
                            isActive
                              ? 'bg-neutral-900 border-l-2 border-l-white'
                              : 'hover:bg-neutral-950'
                          }`}
                        >
                          <div
                            className="flex items-center gap-2 min-w-0"
                            style={{ paddingLeft: `${Math.min(depth * 12, 72)}px` }}
                          >
                            {node.parent !== null ? (
                              <span className="relative inline-flex items-center justify-center h-3.5 w-3.5 shrink-0">
                                <input
                                  type="checkbox"
                                  checked={isSelected}
                                  onChange={() => {
                                    toggleSelectId(id);
                                    setActiveNodeId(id);
                                  }}
                                  aria-label={`Select ${node.name}`}
                                  className="peer appearance-none h-3.5 w-3.5 border border-neutral-600 bg-black checked:border-white hover:border-neutral-300 cursor-pointer"
                                />
                                <svg
                                  viewBox="0 0 12 12"
                                  fill="none"
                                  aria-hidden="true"
                                  className="pointer-events-none absolute h-2.5 w-2.5 text-white opacity-0 peer-checked:opacity-100"
                                >
                                  <path
                                    d="M2 6.2L4.7 8.9L10 3.2"
                                    stroke="currentColor"
                                    strokeWidth="1.6"
                                    strokeLinecap="square"
                                  />
                                </svg>
                              </span>
                            ) : (
                              <span className="w-3.5 shrink-0" />
                            )}

                            {node.isDir ? (
                              <button
                                type="button"
                                onClick={() => toggleExpandDir(id)}
                                className="font-code text-[11px] text-neutral-400 hover:text-white cursor-pointer shrink-0"
                              >
                                {isExpanded ? '[-]' : '[+]'}
                              </button>
                            ) : (
                              <span className="w-4 shrink-0" />
                            )}

                            <button
                              type="button"
                              onDoubleClick={() => {
                                if (node.isDir) {
                                  setZoomNodeId(id);
                                  setExpandedDirs((prev) => new Set(prev).add(id));
                                  setActiveNodeId(id);
                                }
                              }}
                              onClick={() => {
                                setActiveNodeId(id);
                                if (node.parent !== null) toggleSelectId(id);
                              }}
                              title={
                                node.isDir
                                  ? `${node.name} — double-click to zoom in`
                                  : node.name
                              }
                              className={`text-left text-xs truncate cursor-pointer ${
                                isHit || isActive
                                  ? 'text-white font-medium'
                                  : searchResult.query
                                    ? 'text-neutral-500'
                                    : node.isDir
                                      ? 'text-white font-medium'
                                      : 'text-neutral-300'
                              }`}
                            >
                              {node.name}
                            </button>
                          </div>

                          <span className="font-code text-[11px] text-neutral-400 tabular-nums whitespace-nowrap shrink-0">
                            {formatBytes(node.size)} ({pct}%)
                          </span>
                        </div>
                      );
                    })
                  )}
                </div>
              </div>

              <div
                role="separator"
                aria-orientation="vertical"
                aria-label="Resize directory tree and treemap"
                onPointerDown={(e) => {
                  e.preventDefault();
                  setIsResizingSplit(true);
                }}
                className={`hidden md:flex items-center justify-center w-1.5 shrink-0 cursor-col-resize group transition-colors duration-100 ${
                  isResizingSplit ? 'bg-white' : 'bg-neutral-900 hover:bg-neutral-700'
                }`}
              >
                <div
                  className={`w-px h-full ${
                    isResizingSplit ? 'bg-white' : 'bg-neutral-800 group-hover:bg-white'
                  }`}
                />
              </div>

              <div className="flex-1 min-w-0 min-h-0 md:h-full flex flex-col bg-black border-t md:border-t-0 border-neutral-900">
                <div ref={canvasWrapRef} className="relative flex-none md:flex-1 h-[320px] sm:h-[380px] md:h-auto min-h-[280px] md:min-h-0 p-1.5">
                  <canvas
                    ref={canvasRef}
                    className={`w-full h-full block touch-none ${
                      cam.zoom > 1 ? (isPanning ? 'cursor-grabbing' : 'cursor-grab') : 'cursor-pointer'
                    }`}
                    onPointerDown={(e) => {
                      if (e.button !== 0 || cam.zoom <= 1) {
                        panStateRef.current.active = false;
                        panStateRef.current.moved = false;
                        return;
                      }
                      panStateRef.current = {
                        active: true,
                        pointerId: e.pointerId,
                        startX: e.clientX,
                        startY: e.clientY,
                        originPanX: cam.panX,
                        originPanY: cam.panY,
                        moved: false,
                      };
                      setIsPanning(true);
                      e.currentTarget.setPointerCapture(e.pointerId);
                    }}
                    onPointerMove={(e) => {
                      if (panStateRef.current.active && e.pointerId === panStateRef.current.pointerId) {
                        const dx = e.clientX - panStateRef.current.startX;
                        const dy = e.clientY - panStateRef.current.startY;
                        if (Math.abs(dx) > 4 || Math.abs(dy) > 4) {
                          panStateRef.current.moved = true;
                        }
                        const clamped = clampCamPan(
                          panStateRef.current.originPanX + dx,
                          panStateRef.current.originPanY + dy,
                          canvasSize.width,
                          canvasSize.height,
                          cam.zoom
                        );
                        setCam((prev) => ({
                          ...prev,
                          panX: clamped.panX,
                          panY: clamped.panY,
                        }));
                        return;
                      }
                      const tile = findTileAt(e.clientX, e.clientY);
                      setHoveredTile((prev) =>
                        prev?.nodeId === tile?.nodeId &&
                        prev?.isAggregate === tile?.isAggregate &&
                        prev?.x === tile?.x &&
                        prev?.y === tile?.y
                          ? prev
                          : tile
                      );
                    }}
                    onPointerUp={(e) => {
                      if (panStateRef.current.active && e.pointerId === panStateRef.current.pointerId) {
                        panStateRef.current.active = false;
                        setIsPanning(false);
                        if (e.currentTarget.hasPointerCapture(e.pointerId)) {
                          e.currentTarget.releasePointerCapture(e.pointerId);
                        }
                      }
                    }}
                    onPointerCancel={() => {
                      panStateRef.current.active = false;
                      setIsPanning(false);
                    }}
                    onMouseLeave={() => {
                      if (!panStateRef.current.active) setHoveredTile(null);
                    }}
                    onClick={(e) => {
                      if (panStateRef.current.moved) {
                        panStateRef.current.moved = false;
                        return;
                      }
                      const tile = findTileAt(e.clientX, e.clientY);
                      if (!tile) return;
                      const node = report.nodes[tile.nodeId];
                      if (node && node.parent !== null && !tile.isAggregate) {
                        toggleSelectId(tile.nodeId);
                      }
                      revealInTree(tile.nodeId);
                    }}
                    onDoubleClick={(e) => {
                      const tile = findTileAt(e.clientX, e.clientY);
                      if (!tile) return;
                      const node = report.nodes[tile.nodeId];
                      if (!node) return;
                      if (node.isDir) {
                        setZoomNodeId(node.id);
                        setExpandedDirs((prev) => new Set(prev).add(node.id));
                        setActiveNodeId(node.id);
                      } else if (node.parent !== null) {
                        setZoomNodeId(node.parent);
                        setExpandedDirs((prev) => new Set(prev).add(node.parent!));
                      }
                    }}
                    onContextMenu={(e) => {
                      e.preventDefault();
                      const tile = findTileAt(e.clientX, e.clientY);
                      if (!tile) return;
                      revealInTree(tile.nodeId);
                      setContextMenu({ x: e.clientX, y: e.clientY, nodeId: tile.nodeId });
                    }}
                  />
                </div>

                <div className="px-3 py-1.5 border-t border-neutral-900 flex flex-col gap-1 text-[11px] font-code text-neutral-400 shrink-0">
                  <span className="block truncate whitespace-nowrap text-neutral-200 min-w-0 h-4 leading-4">
                    {hoveredNode && hoveredTile
                      ? (() => {
                          const rel = getNodeRelPath(report.nodes, hoveredNode.id) || hoveredNode.name;
                          const cat =
                            (hoveredNode.id !== 0 ? protectedNodeMap.get(hoveredNode.id) : null) ||
                            (hoveredNode.isDir ? 'Folder' : categoryLabel(hoveredNode.ext));
                          return hoveredTile.isAggregate
                            ? `${rel} · +${hoveredTile.hiddenCount} smaller items (${formatBytes(hoveredTile.hiddenBytes)}) · ${cat}`
                            : `${rel} · ${formatBytes(hoveredNode.size)} · ${cat}`;
                        })()
                      : 'Click tile to select · Scroll to zoom · Drag to pan · Double-click folder'}
                  </span>
                  <div className="flex flex-wrap items-center gap-x-3 gap-y-0.5 shrink-0">
                    {CATEGORY_LEGEND.map((c) => (
                      <span key={c.label} className="inline-flex items-center gap-1.5 whitespace-nowrap">
                        <span
                          aria-hidden="true"
                          className="inline-block w-2 h-2 shrink-0"
                          style={{ backgroundColor: c.color }}
                        />
                        <span>{c.label}</span>
                      </span>
                    ))}
                  </div>
                </div>
              </div>
            </div>
          ) : tab === 'extensions' ? (
            <div className="flex-1 min-h-[380px] md:min-h-0 overflow-y-auto divide-y divide-neutral-900">
              {report.extensions.length === 0 ? (
                <div className="h-full min-h-[240px] px-6 flex items-center justify-center text-sm text-neutral-400">
                  No file extensions detected.
                </div>
              ) : (
                report.extensions.map((st) => {
                  const pct = ((st.totalBytes / Math.max(1, report.totalBytes)) * 100).toFixed(1);
                  const isHl = extFilter === st.ext;
                  return (
                    <div
                      key={st.ext || '__none__'}
                      className="flex flex-wrap items-center justify-between gap-3 px-3 sm:px-5 py-2.5 hover:bg-neutral-950 transition-colors duration-100"
                    >
                      <div className="flex items-center gap-3 min-w-0">
                        <span
                          aria-hidden="true"
                          className="w-2.5 h-2.5 shrink-0"
                          style={{ backgroundColor: categoryColor(st.ext) }}
                        />
                        <span className="font-code text-xs text-white w-20 shrink-0 truncate">
                          {st.ext ? `.${st.ext}` : '(no ext)'}
                        </span>
                        <span className="text-xs text-neutral-400 w-28 hidden sm:inline shrink-0">
                          {categoryLabel(st.ext)}
                        </span>
                        <span className="font-code text-xs text-neutral-300 tabular-nums whitespace-nowrap">
                          {st.fileCount} files · {formatBytes(st.totalBytes)} ({pct}%)
                        </span>
                      </div>

                      <div className="flex items-center gap-3 shrink-0">
                        <button
                          type="button"
                          onClick={() => {
                            setExtFilter(isHl ? null : st.ext);
                            setTab('treemap');
                          }}
                          className={`min-h-[28px] px-2 text-xs transition-colors duration-150 cursor-pointer ${
                            isHl
                              ? 'border border-white bg-white text-black font-medium'
                              : 'text-neutral-400 hover:text-white'
                          }`}
                        >
                          {isHl ? 'Highlighted' : 'Highlight'}
                        </button>
                        <button
                          type="button"
                          onClick={() => {
                            const next = new Set(selectedIds);
                            for (const fid of report.largestFiles) {
                              if (report.nodes[fid]?.ext === st.ext) next.add(fid);
                            }
                            setSelectedIds(next);
                          }}
                          className="min-h-[28px] px-2 text-xs text-neutral-400 hover:text-white transition-colors duration-150 cursor-pointer"
                        >
                          Select
                        </button>
                      </div>
                    </div>
                  );
                })
              )}
            </div>
          ) : tab === 'large' ? (
            <div className="flex-1 min-h-[380px] md:min-h-0 flex flex-col">
              <div className="px-3 sm:px-5 py-2 border-b border-neutral-900 flex items-center gap-2 sm:gap-3 shrink-0">
                <span className="text-xs text-neutral-400 whitespace-nowrap shrink-0">
                  Filter Path
                </span>
                <input
                  type="text"
                  value={searchFilter}
                  onChange={(e) => setSearchFilter(e.target.value)}
                  placeholder="Filter by folder, filename, or .ext..."
                  className="flex-1 min-w-0 h-8 px-3 bg-black border border-neutral-800 focus:border-white font-code text-xs text-white placeholder:text-neutral-600 focus:outline-none"
                />
              </div>
              <div className="flex-1 overflow-y-auto divide-y divide-neutral-900">
                {filteredLargeFiles.length === 0 ? (
                  <div className="h-full min-h-[240px] px-6 flex items-center justify-center text-sm text-neutral-400">
                    No files match the current filter.
                  </div>
                ) : (
                  filteredLargeFiles.map((fid) => {
                    const node = report.nodes[fid];
                    if (!node) return null;
                    const rel = getNodeRelPath(report.nodes, fid);
                    const checked = selectedIds.has(fid);
                    return (
                      <label
                        key={fid}
                        className="flex items-center justify-between gap-3 sm:gap-4 px-3 sm:px-5 py-2 hover:bg-neutral-950 transition-colors duration-100 cursor-pointer"
                      >
                        <div className="flex items-center gap-3 sm:gap-4 min-w-0">
                          <span className="relative inline-flex items-center justify-center h-4 w-4 shrink-0">
                            <input
                              type="checkbox"
                              checked={checked}
                              onChange={() => toggleSelectId(fid)}
                              className="peer appearance-none h-4 w-4 border border-neutral-600 bg-black checked:border-white hover:border-neutral-300 cursor-pointer"
                            />
                            <svg
                              viewBox="0 0 12 12"
                              fill="none"
                              aria-hidden="true"
                              className="pointer-events-none absolute h-2.5 w-2.5 text-white opacity-0 peer-checked:opacity-100"
                            >
                              <path
                                d="M2 6.2L4.7 8.9L10 3.2"
                                stroke="currentColor"
                                strokeWidth="1.6"
                                strokeLinecap="square"
                              />
                            </svg>
                          </span>
                          <span className="font-code text-xs text-white w-16 sm:w-20 shrink-0 tabular-nums">
                            {formatBytes(node.size)}
                          </span>
                          <span className="font-code text-xs text-neutral-200 truncate">
                            {rel}
                          </span>
                        </div>
                        <span className="text-xs text-neutral-400 whitespace-nowrap shrink-0 hidden sm:inline">
                          {categoryLabel(node.ext)}
                        </span>
                      </label>
                    );
                  })
                )}
              </div>
            </div>
          ) : (
            <div className="flex-1 min-h-[380px] md:min-h-0 overflow-y-auto divide-y divide-neutral-900">
              {report.duplicates.length === 0 ? (
                <div className="h-full min-h-[240px] px-6 flex items-center justify-center text-sm text-neutral-400">
                  No duplicate files found in this directory.
                </div>
              ) : (
                report.duplicates.map((group) => (
                  <div key={group.id} className="px-3 sm:px-5 py-3 space-y-2">
                    <div className="flex flex-wrap items-center justify-between gap-2 text-xs font-code tabular-nums">
                      <span className="text-white">
                        {group.nodeIds.length} copies · {formatBytes(group.size)} each ·{' '}
                        {formatBytes(group.wastedBytes)} wasted
                      </span>
                      <span className="text-neutral-500 break-all">sha256:{group.hashHex}</span>
                    </div>
                    <div className="space-y-1 pl-2">
                      {group.nodeIds.map((nid, idx) => {
                        const rel = getNodeRelPath(report.nodes, nid);
                        const checked = selectedIds.has(nid);
                        return (
                          <label
                            key={nid}
                            className="flex items-center justify-between gap-3 py-1 hover:bg-neutral-950 cursor-pointer"
                          >
                            <div className="flex items-center gap-3 min-w-0">
                              <span className="relative inline-flex items-center justify-center h-3.5 w-3.5 shrink-0">
                                <input
                                  type="checkbox"
                                  checked={checked}
                                  onChange={() => toggleSelectId(nid)}
                                  className="peer appearance-none h-3.5 w-3.5 border border-neutral-600 bg-black checked:border-white hover:border-neutral-300 cursor-pointer"
                                />
                                <svg
                                  viewBox="0 0 12 12"
                                  fill="none"
                                  aria-hidden="true"
                                  className="pointer-events-none absolute h-2.5 w-2.5 text-white opacity-0 peer-checked:opacity-100"
                                >
                                  <path
                                    d="M2 6.2L4.7 8.9L10 3.2"
                                    stroke="currentColor"
                                    strokeWidth="1.6"
                                    strokeLinecap="square"
                                  />
                                </svg>
                              </span>
                              <span className="font-code text-xs text-neutral-300 truncate">
                                {rel}
                              </span>
                            </div>
                            <span className="text-[11px] text-neutral-500 shrink-0">
                              {idx === 0 ? 'Original' : 'Duplicate'}
                            </span>
                          </label>
                        );
                      })}
                    </div>
                  </div>
                ))
              )}
            </div>
          )}
        </div>

        <footer className="border-t border-neutral-800 px-3 sm:px-5 py-2 bg-black shrink-0">
          <div className="flex items-center justify-between gap-4">
            <span className="text-xs text-neutral-400">Summary Log</span>
            <button
              type="button"
              onClick={() => setShowLog((prev) => !prev)}
              className="text-xs text-neutral-400 hover:text-white transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0 focus-visible:outline-2 focus-visible:outline-white"
            >
              {showLog ? 'Hide' : 'Show'}
            </button>
          </div>
          {showLog && (
            <div className="font-code text-xs text-neutral-300 space-y-0.5 max-h-16 overflow-y-auto tabular-nums mt-1.5">
              {logs.map((entry, idx) => (
                <div key={`${idx}-${entry}`} className="truncate">
                  {entry}
                </div>
              ))}
            </div>
          )}
        </footer>
      </section>

      {contextMenu && report && report.nodes[contextMenu.nodeId] && (() => {
        const node = report.nodes[contextMenu.nodeId];
        const relPath = getNodeRelPath(report.nodes, node.id) || report.rootName;
        const left = Math.min(contextMenu.x, Math.max(8, window.innerWidth - 210));
        const top = Math.min(contextMenu.y, Math.max(8, window.innerHeight - 190));
        return (
          <div
            role="menu"
            style={{ left: `${left}px`, top: `${top}px` }}
            onClick={(e) => e.stopPropagation()}
            className="fixed z-50 w-52 bg-black border border-neutral-700 py-1 text-xs font-code shadow-none"
          >
            <button
              type="button"
              onClick={() => {
                navigator.clipboard?.writeText(relPath).catch(() => {});
                setLogs((prev) => [...prev.slice(-80), `Copied path: ${relPath}`]);
                setContextMenu(null);
              }}
              className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white cursor-pointer"
            >
              Copy Path
            </button>
            <button
              type="button"
              onClick={() => {
                if (node.isDir) {
                  setZoomNodeId(node.id);
                  setExpandedDirs((prev) => new Set(prev).add(node.id));
                } else if (node.parent !== null) {
                  setZoomNodeId(node.parent);
                }
                setTab('treemap');
                setContextMenu(null);
              }}
              className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white cursor-pointer"
            >
              {node.isDir ? 'Zoom Into Folder' : 'Zoom To Parent Folder'}
            </button>
            {!node.isDir && node.ext && (
              <button
                type="button"
                onClick={() => {
                  setExtFilter(node.ext);
                  setTab('treemap');
                  setContextMenu(null);
                }}
                className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white cursor-pointer"
              >
                Highlight .{node.ext} Files
              </button>
            )}
            {node.parent !== null && (
              <button
                type="button"
                onClick={() => {
                  toggleSelectId(node.id);
                  setContextMenu(null);
                }}
                className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white cursor-pointer"
              >
                {selectedIds.has(node.id) ? 'Deselect Item' : 'Select Item'}
              </button>
            )}
          </div>
        );
      })()}

      {pendingDeleteIds && report && (() => {
        const warnings: Array<{ id: number; rel: string; reason: string }> = [];
        let total = 0;
        for (const id of pendingDeleteIds) {
          const n = report.nodes[id];
          if (!n) continue;
          total += n.size;
          const rel = getNodeRelPath(report.nodes, id) || n.name;
          const reason = isProtectedSystemPath(rel);
          if (reason) warnings.push({ id, rel, reason });
        }
        const safeIds = pendingDeleteIds.filter((id) => !warnings.some((w) => w.id === id));
        return (
          <div className="fixed inset-0 z-50 bg-black/80 flex items-center justify-center p-4">
            <div className="w-full max-w-md bg-black border border-white p-5 space-y-4">
              <div className="space-y-1">
                <h2 className="text-sm font-medium text-white uppercase tracking-[0.08em]">
                  {warnings.length > 0 ? 'System File Warning' : 'Confirm Deletion'}
                </h2>
                <p className="font-code text-xs text-neutral-300 tabular-nums">
                  {pendingDeleteIds.length} item{pendingDeleteIds.length === 1 ? '' : 's'} (
                  {formatBytes(total)}) · {deleteMode === 'recycle' ? 'Recycle Bin' : 'Permanent'}
                </p>
              </div>

              {warnings.length > 0 && (
                <div className="border border-neutral-800 p-3 space-y-1.5">
                  <p className="text-xs text-white">
                    Protected OS directories/files detected:
                  </p>
                  <div className="max-h-28 overflow-y-auto space-y-1 font-code text-[11px] text-neutral-400">
                    {warnings.map((w) => (
                      <div key={w.id} className="truncate">
                        {w.rel} [{w.reason}]
                      </div>
                    ))}
                  </div>
                </div>
              )}

              <div className="flex flex-wrap items-center justify-end gap-2">
                <button
                  type="button"
                  onClick={() => setPendingDeleteIds(null)}
                  className="min-h-[34px] px-3 text-xs border border-neutral-800 text-neutral-300 hover:border-white hover:text-white cursor-pointer"
                >
                  Cancel
                </button>
                {warnings.length > 0 && safeIds.length > 0 && (
                  <button
                    type="button"
                    onClick={() => {
                      setPendingDeleteIds(safeIds);
                    }}
                    className="min-h-[34px] px-3 text-xs border border-neutral-700 text-white hover:border-white cursor-pointer"
                  >
                    Exclude System Paths
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => {
                    const ids = pendingDeleteIds;
                    setPendingDeleteIds(null);
                    void executeDeleteIds(ids);
                  }}
                  className="min-h-[34px] px-4 text-xs bg-white text-black font-medium hover:opacity-90 cursor-pointer"
                >
                  Confirm Delete
                </button>
              </div>
            </div>
          </div>
        );
      })()}
    </div>
  );
}

// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { ChevronDown, ChevronUp, FolderOpen, Search, X } from 'lucide-react';
import buildBatRaw from '../build_quota.bat?raw';
import { ContextMenu, type ContextMenuEntry } from './components/ContextMenu';
import { SharpCheckbox, SharpSelect } from './components/Controls';
import {
  CLEANUP_KINDS,
  PREVIEW_DRIVES,
  buildScanReport,
  deletePathsFromDirectoryHandle,
  filterDuplicatesByExclusions,
  findCleanupCandidates,
  formatBytes,
  generatePreviewVolume,
  getNodeRelPath,
  getProtectedNodeReason,
  pruneNodesFromReport,
  readDirectoryHandle,
  readDroppedItems,
  readFileList,
  type CleanupKind,
  type CleanupResult,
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
type WorkspaceTab = 'treemap' | 'extensions' | 'large' | 'duplicates' | 'cleanup';
type DeleteMode = 'recycle' | 'permanent';

type ContextMenuState =
  | { kind: 'landing'; x: number; y: number }
  | { kind: 'workspace'; x: number; y: number }
  | { kind: 'node'; x: number; y: number; nodeId: number }
  | { kind: 'input'; x: number; y: number; input: HTMLInputElement };

function isTextInputElement(target: EventTarget | null): target is HTMLInputElement {
  if (!(target instanceof HTMLInputElement)) return false;
  const type = (target.type || 'text').toLowerCase();
  return type === 'text' || type === 'search' || type === 'url' || type === 'email' || type === 'tel' || type === 'number';
}

function setReactInputValue(input: HTMLInputElement, nextValue: string, selStart?: number, selEnd?: number) {
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set;
  if (setter) setter.call(input, nextValue);
  else input.value = nextValue;
  input.dispatchEvent(new Event('input', { bubbles: true }));
  input.focus();
  if (typeof selStart === 'number') {
    const end = typeof selEnd === 'number' ? selEnd : selStart;
    try {
      input.setSelectionRange(selStart, end);
    } catch {
      // number inputs do not support setSelectionRange
    }
  }
}

const SPLIT_STORAGE_KEY = 'quota_split_ratio';
const LOG_STORAGE_KEY = 'quota_show_log';
const DISK_LIMIT_STORAGE_KEY = 'quota_disk_limit';
const CPU_LIMIT_STORAGE_KEY = 'quota_cpu_limit';
const RAM_LIMIT_STORAGE_KEY = 'quota_ram_limit';
const LIVE_SCAN_STORAGE_KEY = 'quota_live_scan';
const DUP_EXCLUSIONS_STORAGE_KEY = 'quota_duplicate_exclusions';

function readSavedLiveScan(): boolean {
  try {
    return localStorage.getItem(LIVE_SCAN_STORAGE_KEY) === 'true';
  } catch {
    return false;
  }
}

function readSavedDupExclusions(): string[] {
  try {
    const raw = localStorage.getItem(DUP_EXCLUSIONS_STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) {
      return parsed.filter((v): v is string => typeof v === 'string' && v.trim().length > 0);
    }
  } catch {
    // ignore storage errors
  }
  return [];
}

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

function cleanupCsvCell(value: string | number | boolean): string {
  const text = String(value);
  return csvEscape(/^[=+@\-\t\r\n]/.test(text) ? "'" + text : text);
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
  const [contextMenu, setContextMenu] = useState<ContextMenuState | null>(null);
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
  const [exclusionsMenuOpen, setExclusionsMenuOpen] = useState(false);
  const [newExclusionPath, setNewExclusionPath] = useState('');
  const [liveScan, setLiveScan] = useState<boolean>(readSavedLiveScan);
  const [duplicateExclusions, setDuplicateExclusions] = useState<string[]>(readSavedDupExclusions);
  const [duplicatesChecked, setDuplicatesChecked] = useState(true);
  const [activeDriveVariant, setActiveDriveVariant] = useState<number>(0);
  const [cleanupKind, setCleanupKind] = useState<CleanupKind>('suggestions');
  const [cleanupMinMb, setCleanupMinMb] = useState<number>(50);
  const [cleanupMinDays, setCleanupMinDays] = useState<number>(90);
  const [cleanupResult, setCleanupResult] = useState<CleanupResult | null>(null);
  const [cleanupGen, setCleanupGen] = useState<number>(0);
  const [reportGen, setReportGen] = useState<number>(1);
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
      setCleanupResult(null);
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
      setReportGen((g) => g + 1);
      setDuplicatesChecked(true);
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
    try {
      localStorage.setItem(LIVE_SCAN_STORAGE_KEY, liveScan ? 'true' : 'false');
    } catch {
      // ignore storage errors
    }
  }, [liveScan]);

  useEffect(() => {
    try {
      localStorage.setItem(DUP_EXCLUSIONS_STORAGE_KEY, JSON.stringify(duplicateExclusions));
    } catch {
      // ignore storage errors
    }
  }, [duplicateExclusions]);

  useEffect(() => {
    const onContextMenu = (e: MouseEvent) => {
      if (e.defaultPrevented) return;
      e.preventDefault();
      if (isTextInputElement(e.target)) {
        setContextMenu({ kind: 'input', x: e.clientX, y: e.clientY, input: e.target });
        return;
      }
      if (view === 'landing') {
        setContextMenu({ kind: 'landing', x: e.clientX, y: e.clientY });
        return;
      }
      setContextMenu({ kind: 'workspace', x: e.clientX, y: e.clientY });
    };
    document.addEventListener('contextmenu', onContextMenu);
    return () => document.removeEventListener('contextmenu', onContextMenu);
  }, [view]);

  useEffect(() => {
    if (!exportMenuOpen && !resourcesMenuOpen && !exclusionsMenuOpen) return;
    const close = () => {
      setExportMenuOpen(false);
      setResourcesMenuOpen(false);
      setExclusionsMenuOpen(false);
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
  }, [exportMenuOpen, resourcesMenuOpen, exclusionsMenuOpen]);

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
    for (let i = 0; i < report.nodes.length; i++) {
      const reason = getProtectedNodeReason(report, i);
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
    ctx.font = '11px "Geist Mono", ui-monospace, Consolas, monospace';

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

      const isProtected = protectedNodeMap.has(tile.nodeId);
      const baseColor = isProtected ? darkenHex(PROTECTED_COLOR, 0.45) : tile.color;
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
          if (isProtected) ctx.globalAlpha = 1;
          const nameLine = tile.isAggregate
            ? `${node.name} (+${tile.hiddenCount} items)`
            : node.name;
          const sizeVal = tile.isAggregate ? tile.hiddenBytes : node.size;
          const sizeStr = formatBytes(sizeVal);
          if (innerH >= 30) {
            const fittedName = fitCanvasText(ctx, nameLine, innerW);
            if (fittedName) {
              ctx.fillStyle = isProtected ? '#ff7373' : '#ffffff';
              ctx.fillText(fittedName, vx1 + 6, vy1 + 15);

              const fittedSize = fitCanvasText(ctx, sizeStr, innerW);
              if (fittedSize) {
                ctx.fillStyle = isProtected ? '#ff7373' : 'rgba(255,255,255,0.78)';
                ctx.fillText(fittedSize, vx1 + 6, vy1 + 29);
              }
            }
          } else {
            const fitted =
              fitCanvasText(ctx, `${nameLine} (${sizeStr})`, innerW) ||
              fitCanvasText(ctx, nameLine, innerW);
            if (fitted) {
              ctx.fillStyle = isProtected ? '#ff7373' : '#ffffff';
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

  const activeDuplicates = useMemo(() => {
    if (!report || !duplicatesChecked) {
      return { duplicates: [], totalWastedBytes: 0 };
    }
    return filterDuplicatesByExclusions(report, duplicateExclusions);
  }, [duplicateExclusions, duplicatesChecked, report]);

  const handleLoadPreviewDrive = useCallback(
    async (variant: number) => {
      setActiveDriveVariant(variant);
      setIsBusy(true);
      const vol = generatePreviewVolume(variant);
      const res = await buildScanReport(vol.rootName, vol.files);
      setIsBusy(false);
      applyNewReport(res, 'Loaded preview drive', true);
    },
    [applyNewReport]
  );

  const handleRescan = useCallback(async () => {
    if (!report || isBusy) return;
    if (report.dirHandle) {
      const controller = new AbortController();
      scanAbortRef.current = controller;
      setIsBusy(true);
      try {
        const { rootName, files } = await readDirectoryHandle(report.dirHandle, controller.signal);
        const res = await buildScanReport(
          rootName,
          files,
          report.dirHandle,
          controller.signal,
          () => diskLimitBpsRef.current,
          () => cpuLimitPctRef.current
        );
        setIsBusy(false);
        scanAbortRef.current = null;
        applyNewReport(res, 'Rescanned directory');
      } catch (err) {
        setIsBusy(false);
        scanAbortRef.current = null;
        if (!(err instanceof DOMException && err.name === 'AbortError')) {
          setLogs((prev) => [...prev.slice(-80), `Rescan error: ${String(err)}`]);
        }
      }
      return;
    }
    await handleLoadPreviewDrive(activeDriveVariant);
  }, [activeDriveVariant, applyNewReport, handleLoadPreviewDrive, isBusy, report]);

  const handleFindDuplicates = useCallback(() => {
    if (!report) return;
    setDuplicatesChecked(true);
    const filtered = filterDuplicatesByExclusions(report, duplicateExclusions);
    setLogs((prev) => [
      ...prev.slice(-80),
      filtered.duplicates.length > 0
        ? `Duplicate check complete: ${filtered.duplicates.length} group${filtered.duplicates.length === 1 ? '' : 's'} (${formatBytes(filtered.totalWastedBytes)} reclaimable${duplicateExclusions.length > 0 ? `, ${duplicateExclusions.length} excluded folder${duplicateExclusions.length === 1 ? '' : 's'}` : ''})`
        : 'Duplicate check complete: no matching duplicate files',
    ]);
  }, [duplicateExclusions, report]);

  const handleFindCleanup = useCallback(() => {
    if (!report) return;
    const res = findCleanupCandidates(report, cleanupKind, cleanupMinMb, cleanupMinDays);
    setCleanupResult(res);
    setCleanupGen(reportGen);
    setLogs((prev) => [
      ...prev.slice(-80),
      `Cleanup review (${CLEANUP_KINDS.find((k) => k.id === cleanupKind)?.label ?? cleanupKind}): ${res.rows.length} candidates (${formatBytes(res.bytes)} potential space)`,
    ]);
  }, [cleanupKind, cleanupMinDays, cleanupMinMb, report, reportGen]);

  const handleSelectDuplicateCopies = useCallback(() => {
    const next = new Set<number>();
    for (const g of activeDuplicates.duplicates) {
      for (let i = 1; i < g.nodeIds.length; i++) {
        next.add(g.nodeIds[i]);
      }
    }
    setSelectedIds(next);
  }, [activeDuplicates.duplicates]);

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
        setCleanupResult(null);
        setSelectedIds(new Set());
        setActiveNodeId(null);
        if (!updated.nodes[zoomNodeId]) {
          setZoomNodeId(0);
        }
        setHoveredTile(null);
        setReportGen((g) => g + 1);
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
      setCleanupResult(null);
      setSelectedIds(new Set());
      setActiveNodeId(null);
      if (!updated.nodes[zoomNodeId]) {
        setZoomNodeId(0);
      }
      setHoveredTile(null);
      setReportGen((g) => g + 1);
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
    (kind: 'treemap-csv' | 'treemap-json' | 'dups-csv' | 'dups-json' | 'cleanup-csv' | 'cleanup-json') => {
      if (!report) return;
      setExportMenuOpen(false);
      const nodes = report.nodes;

      if (kind === 'cleanup-csv' || kind === 'cleanup-json') {
        if (!cleanupResult || cleanupGen !== reportGen) return;
        const category = CLEANUP_KINDS.find((entry) => entry.id === cleanupKind)?.label ?? cleanupKind;
        const items = cleanupResult.rows.flatMap((row) => {
          const node = nodes[row.id];
          if (!node || node.parent === null) return [];
          return [{
            path: getNodeRelPath(nodes, row.id),
            type: node.isDir ? 'dir' : 'file',
            size_bytes: node.size,
            size_human: formatBytes(node.size),
            reason: row.reason,
            selected: selectedIds.has(row.id),
          }];
        });
        const root = report.rootName;
        const filename = kind === 'cleanup-json' ? 'quota_cleanup.json' : 'quota_cleanup.csv';
        if (kind === 'cleanup-json') {
          const payload = {
            root, category, candidate_count: items.length,
            potential_bytes: items.reduce((sum, item) => sum + item.size_bytes, 0),
            unreadable: cleanupResult.unreadable, stale: false, items,
          };
          triggerDownload(new Blob([JSON.stringify(payload, null, 2) + '\n'], { type: 'application/json;charset=utf-8' }), filename);
        } else {
          const lines = ['root,category,path,type,size_bytes,size_human,reason,selected,stale'];
          for (const item of items) {
            lines.push([root, category, item.path, item.type, item.size_bytes, item.size_human,
              item.reason, item.selected, false].map(cleanupCsvCell).join(','));
          }
          triggerDownload(new Blob([lines.join('\n') + '\n'], { type: 'text/csv;charset=utf-8' }), filename);
        }
        setLogs((prev) => [...prev.slice(-80), 'Exported ' + items.length + ' cleanup candidates to ' + filename]);
        return;
      }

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

      if (activeDuplicates.duplicates.length === 0) return;
      if (kind === 'dups-csv') {
        const lines = [
          'group_id,sha256_prefix,copies,size_bytes,size_human,wasted_bytes,wasted_human,role,path',
        ];
        let rowCount = 0;
        activeDuplicates.duplicates.forEach((g, gidx) => {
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
          total_wasted_bytes: activeDuplicates.totalWastedBytes,
          group_count: activeDuplicates.duplicates.length,
          groups: activeDuplicates.duplicates.map((g, gidx) => ({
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
          `Exported ${activeDuplicates.duplicates.length} duplicate groups to quota_duplicates.json`,
        ]);
      }
    },
    [activeDuplicates.duplicates, activeDuplicates.totalWastedBytes, cleanupGen, cleanupKind, cleanupResult, extFilter, report, reportGen, searchResult, selectedIds, zoomNodeId]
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

  const contextMenuEntries = useMemo<ContextMenuEntry[]>(() => {
    if (!contextMenu) return [];

    if (contextMenu.kind === 'landing') {
      return [
        {
          type: 'item',
          id: 'open-web-app',
          label: 'Open Web App',
          onSelect: () => setView('app'),
        },
        {
          type: 'item',
          id: 'download-windows-app',
          label: 'Download Windows App',
          onSelect: handleDownloadBat,
        },
      ];
    }

    if (contextMenu.kind === 'input') {
      const input = contextMenu.input;
      const val = input.value;
      let start = 0;
      let end = 0;
      let hasSelection = false;
      try {
        start = input.selectionStart ?? 0;
        end = input.selectionEnd ?? 0;
        hasSelection = end > start;
      } catch {
        hasSelection = val.length > 0;
      }
      const isEditable = !input.disabled && !input.readOnly;
      return [
        {
          type: 'item',
          id: 'input-cut',
          label: 'Cut',
          hint: 'Ctrl+X',
          disabled: !isEditable || !hasSelection,
          onSelect: () => {
            const selectedText = val.slice(start, end);
            navigator.clipboard?.writeText(selectedText).catch(() => {});
            setReactInputValue(input, val.slice(0, start) + val.slice(end), start, start);
          },
        },
        {
          type: 'item',
          id: 'input-copy',
          label: 'Copy',
          hint: 'Ctrl+C',
          disabled: !hasSelection,
          onSelect: () => {
            const selectedText = val.slice(start, end);
            navigator.clipboard?.writeText(selectedText).catch(() => {});
          },
        },
        {
          type: 'item',
          id: 'input-paste',
          label: 'Paste',
          hint: 'Ctrl+V',
          disabled: !isEditable,
          onSelect: () => {
            navigator.clipboard?.readText().then((clip) => {
              const s = input.selectionStart ?? val.length;
              const e = input.selectionEnd ?? val.length;
              const next = val.slice(0, s) + clip + val.slice(e);
              const caret = s + clip.length;
              setReactInputValue(input, next, caret, caret);
            }).catch(() => {});
          },
        },
        { type: 'separator', id: 'input-sep-1' },
        {
          type: 'item',
          id: 'input-select-all',
          label: 'Select All',
          hint: 'Ctrl+A',
          disabled: val.length === 0,
          onSelect: () => {
            input.focus();
            try {
              input.setSelectionRange(0, input.value.length);
            } catch {
              input.select();
            }
          },
        },
        {
          type: 'item',
          id: 'input-clear',
          label: 'Clear',
          disabled: !isEditable || val.length === 0,
          onSelect: () => {
            setReactInputValue(input, '', 0, 0);
          },
        },
      ];
    }

    if (contextMenu.kind === 'node') {
      const node = report?.nodes[contextMenu.nodeId];
      if (!report || !node) return [];
      const relPath = getNodeRelPath(report.nodes, node.id) || report.rootName;
      const entries: ContextMenuEntry[] = [
        {
          type: 'item',
          id: 'open-explorer',
          label: 'Open in Explorer',
          onSelect: () => {
            setLogs((prev) => [
              ...prev.slice(-80),
              `Open in Explorer (available in desktop quota.exe): ${relPath}`,
            ]);
          },
        },
        {
          type: 'item',
          id: 'copy-full-path',
          label: 'Copy Full Path',
          hint: 'Ctrl+C',
          onSelect: () => {
            navigator.clipboard?.writeText(relPath).catch(() => {});
            setLogs((prev) => [...prev.slice(-80), `Copied path: ${relPath}`]);
          },
        },
        { type: 'separator', id: 'node-sep-1' },
        {
          type: 'item',
          id: 'zoom-folder',
          label: node.isDir ? 'Zoom Into Folder' : 'Zoom To Parent Folder',
          disabled: !node.isDir && node.parent === null,
          onSelect: () => {
            if (node.isDir) {
              setZoomNodeId(node.id);
              setExpandedDirs((prev) => new Set(prev).add(node.id));
            } else if (node.parent !== null) {
              setZoomNodeId(node.parent);
            }
            setTab('treemap');
          },
        },
      ];

      if (!node.isDir && node.ext) {
        entries.push({
          type: 'item',
          id: 'highlight-ext',
          label: `Highlight .${node.ext} Files`,
          checked: extFilter === node.ext,
          onSelect: () => {
            setExtFilter(node.ext);
            setTab('treemap');
          },
        });
      }
      if (extFilter !== null) {
        entries.push({
          type: 'item',
          id: 'clear-ext',
          label: 'Clear Extension Highlight',
          checked: true,
          onSelect: () => setExtFilter(null),
        });
      }
      if (node.parent !== null) {
        entries.push({ type: 'separator', id: 'node-sep-2' });
        entries.push({
          type: 'item',
          id: 'toggle-select',
          label: selectedIds.has(node.id) ? 'Deselect Item' : 'Select Item',
          checked: selectedIds.has(node.id),
          onSelect: () => toggleSelectId(node.id),
        });
      }
      return entries;
    }

    const selectedText = window.getSelection()?.toString() ?? '';
    const entries: ContextMenuEntry[] = [];
    if (selectedText.length > 0) {
      entries.push({
        type: 'item',
        id: 'ws-copy',
        label: 'Copy',
        hint: 'Ctrl+C',
        onSelect: () => {
          navigator.clipboard?.writeText(selectedText).catch(() => {});
        },
      });
      entries.push({ type: 'separator', id: 'ws-sep-copy' });
    }
    entries.push(
      {
        type: 'item',
        id: 'ws-rescan',
        label: 'Rescan',
        disabled: !report || isBusy,
        onSelect: () => {
          void handleRescan();
        },
      },
      {
        type: 'item',
        id: 'ws-browse',
        label: 'Browse Folder...',
        disabled: isBusy,
        onSelect: () => {
          void handleBrowseFolder();
        },
      },
      { type: 'separator', id: 'ws-sep-1' },
      {
        type: 'item',
        id: 'ws-toggle-log',
        label: 'Show Summary Log',
        checked: showLog,
        onSelect: () => setShowLog((prev) => !prev),
      },
      {
        type: 'item',
        id: 'ws-toggle-live',
        label: 'Live Scanning',
        checked: liveScan,
        onSelect: () => setLiveScan((prev) => !prev),
      }
    );
    if (extFilter !== null) {
      entries.push({
        type: 'item',
        id: 'ws-clear-ext',
        label: 'Clear Extension Highlight',
        checked: true,
        onSelect: () => setExtFilter(null),
      });
    }
    entries.push(
      { type: 'separator', id: 'ws-sep-2' },
      {
        type: 'item',
        id: 'ws-download-bat',
        label: 'Download build_quota.bat',
        onSelect: handleDownloadBat,
      }
    );
    return entries;
  }, [
    contextMenu,
    extFilter,
    handleBrowseFolder,
    handleDownloadBat,
    handleRescan,
    isBusy,
    liveScan,
    report,
    selectedIds,
    showLog,
    toggleSelectId,
  ]);

  const closeContextMenu = useCallback(() => setContextMenu(null), []);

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
        {contextMenu && contextMenuEntries.length > 0 && (
          <ContextMenu
            x={contextMenu.x}
            y={contextMenu.y}
            entries={contextMenuEntries}
            onClose={closeContextMenu}
          />
        )}
      </main>
    );
  }

  const zoomNode = report?.nodes[zoomNodeId];
  const zoomSize = Math.max(1, zoomNode?.size ?? 1);
  const hoveredNode = hoveredTile && report ? report.nodes[hoveredTile.nodeId] : null;
  const activeNode = activeNodeId !== null && report ? report.nodes[activeNodeId] : null;

  return (
    <div
      className="relative min-h-dvh md:h-dvh w-full bg-black text-white p-0 md:p-2 flex flex-col overflow-x-hidden md:overflow-hidden"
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
        {isDragging && (
          <div
            aria-hidden="true"
            className="pointer-events-none absolute inset-0 z-50 bg-black/85 border border-white flex flex-col items-center justify-center gap-2 text-white"
          >
            <FolderOpen className="w-6 h-6" strokeWidth={1.5} />
            <span className="font-mono text-xs tracking-wide uppercase">Drop folder to scan</span>
          </div>
        )}
        <header className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 px-3 sm:px-5 py-2 border-b border-neutral-800 shrink-0">
          <div className="flex items-center gap-3 shrink-0">
            <span className="font-editorial text-2xl leading-none tracking-[-0.02em] text-white whitespace-nowrap shrink-0">
              Quota
            </span>
            <div className="flex items-center gap-3 border-l border-neutral-800 pl-3">
              <button
                type="button"
                onClick={handleDownloadBat}
                className="h-8 inline-flex items-center leading-none text-[11px] text-neutral-400 hover:text-white transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0"
              >
                Download .bat
              </button>
              <button
                type="button"
                onClick={() => setView('landing')}
                className="h-8 inline-flex items-center leading-none text-[11px] text-neutral-400 hover:text-white transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0"
              >
                Website
              </button>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {PREVIEW_DRIVES.map((drive) => {
              const active = isPreview && activeDriveVariant === drive.variant;
              return (
                <button
                  key={drive.root}
                  type="button"
                  disabled={isBusy}
                  onClick={() => void handleLoadPreviewDrive(drive.variant)}
                  className={`h-8 inline-flex items-center justify-center leading-none px-2.5 sm:px-3 text-xs border transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0 tabular-nums disabled:opacity-50 ${
                    active
                      ? 'border-white text-white bg-black'
                      : 'border-neutral-800 text-neutral-300 hover:border-white hover:text-white'
                  }`}
                >
                  {drive.root} ({formatBytes(drive.freeBytes)} free)
                </button>
              );
            })}
            <button
              type="button"
              disabled={isBusy || !report}
              onClick={() => void handleRescan()}
              className="h-8 inline-flex items-center justify-center leading-none px-2.5 text-xs text-neutral-300 hover:text-white disabled:text-neutral-600 transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0"
            >
              Rescan
            </button>
            <button
              type="button"
              disabled={isBusy}
              onClick={() => {
                setLogs((prev) => [
                  ...prev.slice(-80),
                  'Admin (MFT): native NTFS $MFT elevation is available in the desktop quota.exe build',
                ]);
              }}
              title="Relaunch Quota as Administrator for fast NTFS $MFT drive scans"
              className="h-8 inline-flex items-center justify-center leading-none px-2.5 sm:px-3 text-xs border border-neutral-800 text-neutral-300 hover:border-white hover:text-white disabled:opacity-50 transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0"
            >
              Admin (MFT)
            </button>
            <button
              type="button"
              disabled={isBusy}
              onClick={handleBrowseFolder}
              className="h-8 inline-flex items-center justify-center leading-none px-3 sm:px-3.5 text-xs border border-neutral-700 text-white hover:border-white hover:bg-white hover:text-black disabled:opacity-50 transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0 focus-visible:outline-2 focus-visible:outline-white"
            >
              Browse Folder
            </button>
          </div>
        </header>

        <div className="px-3 sm:px-5 py-2 border-b border-neutral-900 flex flex-wrap items-center gap-2 shrink-0">
          <div className="flex flex-wrap items-center gap-2 min-w-0 max-w-full flex-1">
            <div
              className="grid grid-cols-5 sm:inline-flex items-stretch h-8 border border-neutral-800 w-full sm:w-auto max-w-full"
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
                    label: `Dupes (${activeDuplicates.duplicates.length})`,
                    desktopLabel: `Duplicates (${activeDuplicates.duplicates.length})`,
                  },
                  { id: 'cleanup', label: 'Cleanup' },
                ] as const
              ).map((item) => (
                <button
                  key={item.id}
                  type="button"
                  role="tab"
                  aria-selected={tab === item.id}
                  onClick={() => setTab(item.id)}
                  className={`h-full inline-flex items-center justify-center leading-none px-1.5 sm:px-3 text-[11px] sm:text-xs tabular-nums transition-colors duration-150 cursor-pointer whitespace-nowrap overflow-hidden ${
                    tab === item.id
                      ? 'bg-white text-black font-medium'
                      : 'bg-black text-neutral-400 hover:text-white'
                  }`}
                >
                  <span className="sm:hidden truncate">{item.label}</span>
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
              className={`h-8 inline-flex items-center justify-center leading-none px-2.5 sm:px-3 text-xs border transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0 ${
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
                className={`h-8 inline-flex items-center justify-center leading-none px-2.5 sm:px-3 text-xs border transition-colors duration-150 cursor-pointer whitespace-nowrap ${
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

                  <div className="pt-0.5">
                    <SharpCheckbox
                      checked={liveScan}
                      label="Live scanning"
                      title="Watch for new file changes after a scan. Use Rescan to pick up changes made while live scanning was off."
                      onChange={(next) => {
                        setLiveScan(next);
                        setLogs((prev) => [
                          ...prev.slice(-80),
                          `Live scanning ${next ? 'enabled' : 'disabled'} (native watcher runs in quota.exe)`,
                        ]);
                      }}
                    />
                  </div>
                </div>
              )}
            </div>

            <div className="relative shrink-0" onClick={(e) => e.stopPropagation()}>
              <button
                type="button"
                disabled={!report || isBusy}
                onClick={() => {
                  setResourcesMenuOpen(false);
                  setExclusionsMenuOpen(false);
                  setExportMenuOpen((prev) => !prev);
                }}
                aria-expanded={exportMenuOpen}
                className="h-8 inline-flex items-center justify-center leading-none px-2.5 sm:px-3 text-xs border border-neutral-800 text-neutral-300 hover:border-white hover:text-white disabled:text-neutral-600 disabled:border-neutral-900 transition-colors duration-150 cursor-pointer disabled:cursor-default whitespace-nowrap"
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
                    disabled={activeDuplicates.duplicates.length === 0}
                    onClick={() => handleExport('dups-csv')}
                    className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white disabled:text-neutral-600 disabled:hover:bg-transparent cursor-pointer disabled:cursor-default"
                  >
                    Duplicates as CSV
                  </button>
                  <button
                    type="button"
                    disabled={activeDuplicates.duplicates.length === 0}
                    onClick={() => handleExport('dups-json')}
                    className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white disabled:text-neutral-600 disabled:hover:bg-transparent cursor-pointer disabled:cursor-default"
                  >
                    Duplicates as JSON
                  </button>
                  <div className="my-1 border-t border-neutral-800" />
                  <button
                    type="button"
                    disabled={!cleanupResult || cleanupGen !== reportGen || isBusy}
                    onClick={() => handleExport('cleanup-csv')}
                    className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white disabled:text-neutral-600 disabled:hover:bg-transparent cursor-pointer disabled:cursor-default"
                  >
                    Cleanup as CSV
                  </button>
                  <button
                    type="button"
                    disabled={!cleanupResult || cleanupGen !== reportGen || isBusy}
                    onClick={() => handleExport('cleanup-json')}
                    className="w-full text-left px-3 py-1.5 text-neutral-200 hover:bg-neutral-900 hover:text-white disabled:text-neutral-600 disabled:hover:bg-transparent cursor-pointer disabled:cursor-default"
                  >
                    Cleanup as JSON
                  </button>
                </div>
              )}
            </div>

            {tab === 'duplicates' && (
              <>
                <button
                  type="button"
                  onClick={handleFindDuplicates}
                  disabled={!report || isBusy}
                  className="h-8 inline-flex items-center justify-center leading-none px-2.5 sm:px-3 text-xs border border-neutral-800 text-neutral-300 hover:border-white hover:text-white disabled:text-neutral-600 disabled:border-neutral-900 transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0"
                >
                  Find Duplicates
                </button>
                <div className="relative shrink-0" onClick={(e) => e.stopPropagation()}>
                  <button
                    type="button"
                    disabled={isBusy}
                    onClick={() => {
                      setResourcesMenuOpen(false);
                      setExportMenuOpen(false);
                      setExclusionsMenuOpen((prev) => !prev);
                    }}
                    aria-expanded={exclusionsMenuOpen}
                    title="Skip these folders and their contents in future duplicate checks"
                    className={`h-8 inline-flex items-center justify-center leading-none px-2.5 sm:px-3 text-xs border transition-colors duration-150 cursor-pointer whitespace-nowrap ${
                      duplicateExclusions.length > 0
                        ? 'border-white text-white bg-black'
                        : 'border-neutral-800 text-neutral-300 hover:border-white hover:text-white'
                    }`}
                  >
                    {duplicateExclusions.length > 0
                      ? `Excluded (${duplicateExclusions.length})`
                      : 'Exclude Folders'}
                  </button>
                  {exclusionsMenuOpen && (
                    <div
                      role="dialog"
                      aria-label="Exclude Folders"
                      className="absolute right-0 sm:left-0 sm:right-auto top-full mt-1 z-50 w-72 bg-black border border-neutral-700 p-2.5 space-y-2"
                    >
                      <form
                        onSubmit={(e) => {
                          e.preventDefault();
                          const trimmed = newExclusionPath.trim();
                          if (!trimmed) return;
                          if (!duplicateExclusions.includes(trimmed)) {
                            setDuplicateExclusions((prev) => [...prev, trimmed]);
                          }
                          setNewExclusionPath('');
                        }}
                        className="flex items-center gap-1.5"
                      >
                        <input
                          type="text"
                          value={newExclusionPath}
                          onChange={(e) => setNewExclusionPath(e.target.value)}
                          placeholder="e.g. Users\Dev\Videos\Backups"
                          className="flex-1 min-w-0 h-[30px] px-2.5 bg-black hover:bg-[#0A0A0A] border border-neutral-800 hover:border-neutral-600 focus:border-white font-code text-[11px] text-white placeholder:text-neutral-600 focus:outline-none transition-colors duration-150"
                        />
                        <button
                          type="submit"
                          className="h-[30px] inline-flex items-center justify-center leading-none px-2.5 text-[11px] border border-neutral-700 text-white hover:border-white cursor-pointer whitespace-nowrap shrink-0 transition-colors duration-150"
                        >
                          Add Folder…
                        </button>
                      </form>
                      {duplicateExclusions.length === 0 ? (
                        <p className="text-[11px] text-neutral-500 font-code px-0.5">
                          No excluded folders.
                        </p>
                      ) : (
                        <div className="max-h-40 overflow-y-auto divide-y divide-neutral-900">
                          {duplicateExclusions.map((p, idx) => (
                            <div
                              key={`${p}-${idx}`}
                              className="flex items-center justify-between gap-2 py-1 text-[11px] font-code"
                            >
                              <span className="text-neutral-300 truncate">{p}</span>
                              <button
                                type="button"
                                onClick={() =>
                                  setDuplicateExclusions((prev) => prev.filter((_, i) => i !== idx))
                                }
                                className="text-neutral-500 hover:text-white cursor-pointer shrink-0 leading-none"
                              >
                                Remove
                              </button>
                            </div>
                          ))}
                        </div>
                      )}
                    </div>
                  )}
                </div>
                {activeDuplicates.duplicates.length > 0 && (
                  <button
                    type="button"
                    onClick={handleSelectDuplicateCopies}
                    disabled={isBusy}
                    className="h-8 inline-flex items-center justify-center leading-none px-2 text-xs text-neutral-400 hover:text-white transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0"
                  >
                    Select Copies (Keep 1st)
                  </button>
                )}
              </>
            )}

            {selectedIds.size > 0 && (
              <button
                type="button"
                onClick={() => setSelectedIds(new Set())}
                disabled={isBusy}
                className="h-8 inline-flex items-center justify-center leading-none px-2 text-xs text-neutral-400 hover:text-white transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0"
              >
                Clear
              </button>
            )}
            <button
              type="button"
              onClick={handleDeleteSelected}
              disabled={selectedIds.size === 0 || isBusy}
              className="h-8 inline-flex items-center justify-center leading-none px-3 sm:px-3.5 bg-white text-black text-xs font-medium tabular-nums transition-opacity duration-150 hover:opacity-90 disabled:bg-neutral-900 disabled:text-neutral-600 cursor-pointer disabled:cursor-default whitespace-nowrap shrink-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
            >
              {selectedIds.size > 0
                ? `Delete Selected (${selectedIds.size} · ${formatBytes(selectedBytes)})`
                : 'Delete Selected (0)'}
            </button>
          </div>
        </div>

        <div className="min-h-[30px] px-3 sm:px-5 py-1.5 border-b border-neutral-900 flex flex-col justify-center lg:flex-row lg:items-center lg:justify-between gap-x-4 gap-y-1.5 text-[11px] leading-4 text-neutral-400 font-code tabular-nums shrink-0">
          <div className="flex flex-wrap lg:flex-nowrap items-center gap-x-2.5 gap-y-1 min-w-0 lg:flex-1">
            {isBusy ? (
              <span className="text-white leading-4">Scanning...</span>
            ) : report ? (
              <>
                <span className="shrink-0 leading-4">Files: {report.totalFiles}</span>
                <span aria-hidden="true" className="text-neutral-600 leading-4">·</span>
                <span className="shrink-0 leading-4">Folders: {report.totalDirs}</span>
                <span aria-hidden="true" className="text-neutral-600 leading-4">·</span>
                <span className="shrink-0 leading-4">Total: {formatBytes(report.totalBytes)}</span>
                <span aria-hidden="true" className="text-neutral-600 leading-4">·</span>
                <span className="shrink-0 leading-4">Wasted: {formatBytes(activeDuplicates.totalWastedBytes)}</span>
                <span aria-hidden="true" className="text-neutral-600 leading-4">·</span>
                <span className="shrink-0 leading-4">Scan: {report.durationMs} ms</span>
                <span aria-hidden="true" className="text-neutral-600 leading-4">·</span>
                {activeNode ? (
                  <span className={`leading-4 truncate min-w-0 max-w-full lg:max-w-[30vw] ${protectedNodeMap.has(activeNode.id) ? "text-red-400" : "text-white"}`}>
                    Selected: {getNodeRelPath(report.nodes, activeNode.id) || activeNode.name} (
                    {formatBytes(activeNode.size)})
                  </span>
                ) : (
                  <span className={`leading-4 truncate min-w-0 max-w-full lg:max-w-[30vw] ${protectedNodeMap.has(zoomNodeId) ? "text-red-400" : "text-neutral-300"}`}>
                    View: {getNodeRelPath(report.nodes, zoomNodeId) || report.rootName}
                  </span>
                )}
              </>
            ) : (
              <span className="text-neutral-500 leading-4">
                Idle — choose a drive or folder to start scanning.
              </span>
            )}
          </div>
          {(isBusy || extFilter !== null || cam.zoom > 1.01 || (zoomNodeId !== 0 && report)) && (
            <div className="flex flex-wrap items-center gap-x-3 gap-y-1 shrink-0">
              {isBusy && (
                <button
                  type="button"
                  onClick={handleCancelScan}
                  className="inline-flex items-center leading-4 text-white hover:underline cursor-pointer"
                >
                  Cancel
                </button>
              )}
              {extFilter !== null && (
                <button
                  type="button"
                  onClick={() => setExtFilter(null)}
                  className="inline-flex items-center leading-4 text-white hover:underline cursor-pointer"
                >
                  {extFilter ? `Clear .${extFilter}` : 'Clear Highlight (no ext)'}
                </button>
              )}
              {cam.zoom > 1.01 && (
                <button
                  type="button"
                  onClick={() => setCam({ zoom: 1, panX: 0, panY: 0 })}
                  className="inline-flex items-center leading-4 text-white hover:underline cursor-pointer"
                >
                  Reset {cam.zoom >= 100 ? cam.zoom.toFixed(0) : cam.zoom.toFixed(1)}x
                </button>
              )}
              {zoomNodeId !== 0 && report && (
                <>
                  <button
                    type="button"
                    onClick={() => setZoomNodeId(report.nodes[zoomNodeId]?.parent ?? 0)}
                    className="inline-flex items-center leading-4 text-white hover:underline cursor-pointer"
                  >
                    Zoom Out
                  </button>
                  <button
                    type="button"
                    onClick={() => setZoomNodeId(0)}
                    className="inline-flex items-center leading-4 text-neutral-300 hover:text-white cursor-pointer"
                  >
                    Root
                  </button>
                </>
              )}
            </div>
          )}
        </div>

        <div className="flex-1 min-h-[480px] md:min-h-0 md:overflow-hidden flex flex-col">
          {!report ? (
            <div className="relative flex-1 min-h-[360px] md:min-h-0 px-6 flex flex-col items-center justify-center text-center overflow-hidden">
              <div
                aria-hidden="true"
                className="pointer-events-none absolute inset-0 bg-quota-pattern opacity-60"
              />
              <div className="relative z-10 flex flex-col items-center">
                <p className="font-editorial text-2xl sm:text-3xl tracking-[-0.02em] text-white">
                  Drop a folder to analyze
                </p>
                <p className="text-xs text-neutral-400 mt-2 max-w-md">
                  Inspect local disk usage with an interactive treemap, duplicate finder, and cleanup review.
                </p>
                <div className="mt-6 flex flex-wrap items-center justify-center gap-2">
                  <button
                    type="button"
                    disabled={isBusy}
                    onClick={handleBrowseFolder}
                    className="h-8 inline-flex items-center justify-center leading-none px-3.5 bg-white text-black text-xs font-medium hover:opacity-90 disabled:opacity-50 transition-opacity cursor-pointer whitespace-nowrap"
                  >
                    Browse Folder
                  </button>
                  {PREVIEW_DRIVES[0] && (
                    <button
                      type="button"
                      disabled={isBusy}
                      onClick={() => void handleLoadPreviewDrive(PREVIEW_DRIVES[0].variant)}
                      className="h-8 inline-flex items-center justify-center leading-none px-3 text-xs border border-neutral-800 text-neutral-300 hover:border-white hover:text-white disabled:opacity-50 transition-colors cursor-pointer whitespace-nowrap tabular-nums"
                    >
                      Load {PREVIEW_DRIVES[0].root} Preview
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={handleDownloadBat}
                    className="h-8 inline-flex items-center justify-center leading-none px-2.5 text-xs text-neutral-400 hover:text-white transition-colors cursor-pointer whitespace-nowrap"
                  >
                    Download .bat
                  </button>
                </div>
              </div>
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
                <div className="sticky top-0 z-10 bg-black px-3 py-1.5 border-b border-neutral-900 shrink-0">
                  <div className="group relative flex items-center h-[30px] w-full bg-black hover:bg-[#0A0A0A] border border-neutral-800 hover:border-neutral-600 focus-within:border-white focus-within:bg-black transition-colors duration-150">
                    <Search
                      aria-hidden="true"
                      strokeWidth={1.6}
                      className={`pointer-events-none ml-2.5 h-3.5 w-3.5 shrink-0 transition-colors duration-150 ${
                        searchFilter
                          ? 'text-neutral-200'
                          : 'text-neutral-500 group-hover:text-neutral-400 group-focus-within:text-white'
                      }`}
                    />
                    <input
                      type="text"
                      value={searchFilter}
                      onChange={(e) => setSearchFilter(e.target.value)}
                      placeholder="Search tree & map..."
                      aria-label="Search tree and treemap"
                      className="flex-1 min-w-0 h-full px-2 bg-transparent font-code text-xs text-white placeholder:text-neutral-600 focus:outline-none"
                    />
                    {searchFilter && (
                      <button
                        type="button"
                        onClick={() => setSearchFilter('')}
                        aria-label="Clear search"
                        className="h-full w-7 inline-flex items-center justify-center text-neutral-500 hover:text-white hover:bg-neutral-900 transition-colors duration-150 cursor-pointer shrink-0"
                      >
                        <X className="h-3 w-3" strokeWidth={1.6} aria-hidden="true" />
                      </button>
                    )}
                  </div>
                </div>

                {searchResult.query && searchResult.matchIds.size > 0 && (
                  <div className="px-3 py-1 border-b border-neutral-900 shrink-0">
                    <button
                      type="button"
                      disabled={isBusy}
                      onClick={() => {
                        const next = new Set(selectedIds);
                        for (const id of searchResult.matchIds) {
                          let p = report.nodes[id]?.parent ?? null;
                          let covered = false;
                          while (p !== null) {
                            if (searchResult.matchIds.has(p)) {
                              covered = true;
                              break;
                            }
                            p = report.nodes[p]?.parent ?? null;
                          }
                          if (!covered) next.add(id);
                        }
                        setSelectedIds(next);
                      }}
                      title="Select matching files and folders, including folder contents"
                      className="h-6 inline-flex items-center leading-none text-[11px] text-neutral-300 hover:text-white cursor-pointer"
                    >
                      Select All Matches
                    </button>
                  </div>
                )}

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
                            e.stopPropagation();
                            setActiveNodeId(id);
                            setContextMenu({ kind: 'node', x: e.clientX, y: e.clientY, nodeId: id });
                          }}
                          className={`cv-row flex items-center justify-between gap-2 px-3 sm:px-4 py-1.5 transition-colors duration-100 ${
                            isActive
                              ? 'bg-neutral-900 text-white'
                              : 'hover:bg-neutral-950'
                          }`}
                        >
                          <div
                            className="flex items-center gap-2 min-w-0"
                            style={{ paddingLeft: `${Math.min(depth * 12, 72)}px` }}
                          >
                            {node.parent !== null ? (
                              <SharpCheckbox
                                checked={isSelected}
                                ariaLabel={`Select ${node.name}`}
                                onChange={() => {
                                  toggleSelectId(id);
                                  setActiveNodeId(id);
                                }}
                              />
                            ) : (
                              <span className="w-3.5 shrink-0" />
                            )}

                            {node.isDir ? (
                              <button
                                type="button"
                                onClick={() => toggleExpandDir(id)}
                                className="w-5 inline-flex items-center justify-center leading-none font-code text-[11px] text-neutral-400 hover:text-white cursor-pointer shrink-0"
                              >
                                {isExpanded ? '[-]' : '[+]'}
                              </button>
                            ) : (
                              <span className="w-5 shrink-0" />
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
                                protectedNodeMap.has(id)
                                  ? "text-red-400 font-medium"
                                  : isHit || isActive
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
                tabIndex={0}
                aria-orientation="vertical"
                aria-label="Resize directory tree and treemap"
                onPointerDown={(e) => {
                  e.preventDefault();
                  setIsResizingSplit(true);
                }}
                onKeyDown={(e) => {
                  if (e.key === 'ArrowLeft') {
                    e.preventDefault();
                    setSplitRatio((prev) => Math.max(0.18, Number((prev - 0.02).toFixed(4))));
                  } else if (e.key === 'ArrowRight') {
                    e.preventDefault();
                    setSplitRatio((prev) => Math.min(0.75, Number((prev + 0.02).toFixed(4))));
                  }
                }}
                className="hidden md:flex w-[5px] shrink-0 -mx-[2px] z-10 cursor-col-resize items-center justify-center group hover:bg-neutral-800/70 transition-colors"
              >
                <div
                  className={`w-px h-full transition-colors ${
                    isResizingSplit ? 'bg-white' : 'bg-neutral-800 group-hover:bg-neutral-500'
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
                      e.stopPropagation();
                      const tile = findTileAt(e.clientX, e.clientY);
                      if (!tile) {
                        setContextMenu({ kind: 'workspace', x: e.clientX, y: e.clientY });
                        return;
                      }
                      revealInTree(tile.nodeId);
                      setContextMenu({ kind: 'node', x: e.clientX, y: e.clientY, nodeId: tile.nodeId });
                    }}
                  />
                </div>

                <div className="px-3 py-1.5 border-t border-neutral-900 flex flex-col gap-1 text-[11px] font-code text-neutral-400 shrink-0">
                  <span className={`block truncate whitespace-nowrap min-w-0 h-4 leading-4 ${hoveredNode && protectedNodeMap.has(hoveredNode.id) ? "text-red-400" : "text-neutral-200"}`}>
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

                      <div className="flex items-center gap-2 shrink-0">
                        <button
                          type="button"
                          onClick={() => {
                            setExtFilter(isHl ? null : st.ext);
                            setTab('treemap');
                          }}
                          className={`h-7 inline-flex items-center justify-center leading-none px-2.5 text-xs transition-colors duration-150 cursor-pointer ${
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
                          className="h-7 inline-flex items-center justify-center leading-none px-2.5 text-xs text-neutral-400 hover:text-white transition-colors duration-150 cursor-pointer"
                        >
                          Select All
                        </button>
                      </div>
                    </div>
                  );
                })
              )}
            </div>
          ) : tab === 'large' ? (
            <div className="flex-1 min-h-[380px] md:min-h-0 flex flex-col">
              <div className="px-3 sm:px-5 py-1.5 border-b border-neutral-900 flex items-center gap-2.5 shrink-0">
                <span className="text-xs leading-none text-neutral-400 whitespace-nowrap shrink-0">
                  Filter path:
                </span>
                <div className="group relative flex items-center flex-1 min-w-0 max-w-xs h-[30px] bg-black hover:bg-[#0A0A0A] border border-neutral-800 hover:border-neutral-600 focus-within:border-white focus-within:bg-black transition-colors duration-150">
                  <Search
                    aria-hidden="true"
                    strokeWidth={1.6}
                    className={`pointer-events-none ml-2.5 h-3.5 w-3.5 shrink-0 transition-colors duration-150 ${
                      searchFilter
                        ? 'text-neutral-200'
                        : 'text-neutral-500 group-hover:text-neutral-400 group-focus-within:text-white'
                    }`}
                  />
                  <input
                    type="text"
                    value={searchFilter}
                    onChange={(e) => setSearchFilter(e.target.value)}
                    placeholder="Filter by folder, filename, or .ext..."
                    aria-label="Filter large files by path"
                    className="flex-1 min-w-0 h-full px-2 bg-transparent font-code text-xs text-white placeholder:text-neutral-600 focus:outline-none"
                  />
                  {searchFilter && (
                    <button
                      type="button"
                      onClick={() => setSearchFilter('')}
                      aria-label="Clear filter"
                      className="h-full w-7 inline-flex items-center justify-center text-neutral-500 hover:text-white hover:bg-neutral-900 transition-colors duration-150 cursor-pointer shrink-0"
                    >
                      <X className="h-3 w-3" strokeWidth={1.6} aria-hidden="true" />
                    </button>
                  )}
                </div>
                <button
                  type="button"
                  disabled={isBusy || filteredLargeFiles.length === 0}
                  onClick={() => {
                    const next = new Set(selectedIds);
                    for (const fid of filteredLargeFiles) next.add(fid);
                    setSelectedIds(next);
                  }}
                  title="Select all files in this filtered list (up to 500)"
                  className="h-[30px] inline-flex items-center justify-center leading-none px-1.5 text-xs text-neutral-400 hover:text-white disabled:text-neutral-700 cursor-pointer whitespace-nowrap shrink-0"
                >
                  Select All (listed)
                </button>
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
                      <div
                        key={fid}
                        onClick={() => toggleSelectId(fid)}
                        onContextMenu={(e) => {
                          e.preventDefault();
                          e.stopPropagation();
                          setActiveNodeId(fid);
                          setContextMenu({ kind: 'node', x: e.clientX, y: e.clientY, nodeId: fid });
                        }}
                        className="cv-row flex items-center justify-between gap-3 sm:gap-4 px-3 sm:px-5 py-2 hover:bg-neutral-950 transition-colors duration-100 cursor-pointer"
                      >
                        <div className="flex items-center gap-3 sm:gap-4 min-w-0">
                          <SharpCheckbox
                            size="md"
                            checked={checked}
                            ariaLabel={`Select ${rel}`}
                            onChange={() => toggleSelectId(fid)}
                          />
                          <span className="font-code text-xs text-white w-16 sm:w-20 shrink-0 text-right tabular-nums">
                            {formatBytes(node.size)}
                          </span>
                          <span className={`font-code text-xs truncate ${protectedNodeMap.has(fid) ? "text-red-400" : "text-neutral-200"}`}>
                            {rel}
                          </span>
                        </div>
                        <span className="text-xs text-neutral-400 whitespace-nowrap shrink-0 hidden sm:inline">
                          {categoryLabel(node.ext)}
                        </span>
                      </div>
                    );
                  })
                )}
              </div>
            </div>
          ) : tab === 'cleanup' ? (
            <div className="flex-1 min-h-[380px] md:min-h-0 flex flex-col">
              <div className="px-3 sm:px-5 py-1.5 border-b border-neutral-900 flex flex-wrap items-center gap-2.5 shrink-0">
                <SharpSelect<CleanupKind>
                  size="sm"
                  value={cleanupKind}
                  disabled={isBusy}
                  ariaLabel="Cleanup category"
                  options={CLEANUP_KINDS.map((k) => ({ value: k.id, label: k.label }))}
                  onChange={(next) => {
                    setCleanupKind(next);
                    setCleanupResult(null);
                  }}
                />

                {cleanupKind !== 'empty' && (
                  <label className="inline-flex items-center gap-1.5 text-xs leading-none text-neutral-400">
                    <span>Min MB</span>
                    <input
                      type="number"
                      min={0}
                      max={1048576}
                      value={cleanupMinMb}
                      disabled={isBusy}
                      onChange={(e) => {
                        setCleanupMinMb(Math.max(0, Number.parseInt(e.target.value || '0', 10)));
                        setCleanupResult(null);
                      }}
                      className="w-20 h-[30px] px-2 bg-black hover:bg-[#0A0A0A] border border-neutral-800 hover:border-neutral-600 focus:border-white font-code text-xs text-white tabular-nums focus:outline-none transition-colors duration-150"
                    />
                  </label>
                )}

                {cleanupKind === 'old' && (
                  <label className="inline-flex items-center gap-1.5 text-xs leading-none text-neutral-400">
                    <span>Min days</span>
                    <input
                      type="number"
                      min={1}
                      max={36500}
                      value={cleanupMinDays}
                      disabled={isBusy}
                      onChange={(e) => {
                        setCleanupMinDays(Math.max(1, Number.parseInt(e.target.value || '1', 10)));
                        setCleanupResult(null);
                      }}
                      className="w-20 h-[30px] px-2 bg-black hover:bg-[#0A0A0A] border border-neutral-800 hover:border-neutral-600 focus:border-white font-code text-xs text-white tabular-nums focus:outline-none transition-colors duration-150"
                    />
                  </label>
                )}

                <button
                  type="button"
                  disabled={isBusy}
                  onClick={handleFindCleanup}
                  className="h-[30px] inline-flex items-center justify-center leading-none px-3 text-xs border border-neutral-800 text-neutral-200 hover:border-white hover:text-white disabled:opacity-50 transition-colors duration-150 cursor-pointer whitespace-nowrap shrink-0"
                >
                  Find Candidates
                </button>
              </div>

              {cleanupResult ? (
                <>
                  <div className="px-3 sm:px-5 py-1.5 border-b border-neutral-900 flex flex-wrap items-center justify-between gap-2 text-xs font-code text-neutral-400 tabular-nums shrink-0">
                    <span>
                      {cleanupResult.rows.length} candidates · {formatBytes(cleanupResult.bytes)}{' '}
                      potential space · {cleanupResult.unreadable} unreadable
                    </span>
                    <div className="flex items-center gap-3">
                      {cleanupGen !== reportGen && (
                        <span className="text-neutral-500">Scan changed · refresh candidates</span>
                      )}
                      <button
                        type="button"
                        disabled={isBusy || cleanupResult.rows.length === 0}
                        onClick={() => {
                          const next = new Set(selectedIds);
                          for (const row of cleanupResult.rows) next.add(row.id);
                          setSelectedIds(next);
                        }}
                        className="h-6 inline-flex items-center justify-center leading-none font-sans text-xs px-2 text-neutral-300 hover:text-white disabled:text-neutral-700 cursor-pointer"
                      >
                        Select All
                      </button>
                    </div>
                  </div>
                  <div className="flex-1 overflow-y-auto divide-y divide-neutral-900">
                    {cleanupResult.rows.length === 0 ? (
                      <div className="h-full min-h-[240px] px-6 flex items-center justify-center text-sm text-neutral-400">
                        No candidates match these filters.
                      </div>
                    ) : (
                      cleanupResult.rows.map((row) => {
                        const node = report.nodes[row.id];
                        if (!node) return null;
                        const rel = getNodeRelPath(report.nodes, row.id);
                        const checked = selectedIds.has(row.id);
                        return (
                          <div
                            key={row.id}
                            onClick={() => toggleSelectId(row.id)}
                            onContextMenu={(e) => {
                              e.preventDefault();
                              e.stopPropagation();
                              setActiveNodeId(row.id);
                              setContextMenu({ kind: 'node', x: e.clientX, y: e.clientY, nodeId: row.id });
                            }}
                            className="cv-row flex items-center justify-between gap-3 sm:gap-4 px-3 sm:px-5 py-2 hover:bg-neutral-950 transition-colors duration-100 cursor-pointer"
                          >
                            <div className="flex items-center gap-3 sm:gap-4 min-w-0">
                              <SharpCheckbox
                                size="md"
                                checked={checked}
                                ariaLabel={`Select ${rel}`}
                                onChange={() => toggleSelectId(row.id)}
                              />
                              <span className="font-code text-xs text-white w-16 sm:w-20 shrink-0 text-right tabular-nums">
                                {formatBytes(node.size)}
                              </span>
                              <span className={`font-code text-xs truncate ${protectedNodeMap.has(row.id) ? "text-red-400" : "text-neutral-200"}`}>
                                {rel}
                              </span>
                            </div>
                            <span className="text-xs text-neutral-400 whitespace-nowrap shrink-0 hidden sm:inline">
                              {row.reason}
                            </span>
                          </div>
                        );
                      })
                    )}
                  </div>
                </>
              ) : (
                <div className="flex-1 min-h-[240px] px-6 flex items-center justify-center text-sm text-neutral-400 text-center">
                  Choose a category and Find Candidates to review possible cleanup items.
                </div>
              )}
            </div>
          ) : (
            <div className="flex-1 min-h-[380px] md:min-h-0 overflow-y-auto divide-y divide-neutral-900">
              {!duplicatesChecked ? (
                <div className="h-full min-h-[240px] px-6 flex items-center justify-center text-sm text-neutral-400">
                  Click &quot;Find Duplicates&quot; above to check this scan.
                </div>
              ) : activeDuplicates.duplicates.length === 0 ? (
                <div className="h-full min-h-[240px] px-6 flex items-center justify-center text-sm text-neutral-400">
                  No duplicate files matched the current threshold.
                </div>
              ) : (
                activeDuplicates.duplicates.map((group) => (
                  <div key={group.id} className="px-3 sm:px-5 py-3 space-y-2">
                    <div className="flex flex-wrap items-center justify-between gap-2 text-xs font-code tabular-nums">
                      <span className="text-white">
                        {group.nodeIds.length} copies x {formatBytes(group.size)} ={' '}
                        {formatBytes(group.wastedBytes)} wasted
                      </span>
                      <span className="text-neutral-500 break-all">[sha256:{group.hashHex}]</span>
                    </div>
                    <div className="space-y-1 pl-2">
                      {group.nodeIds.map((nid, idx) => {
                        const rel = getNodeRelPath(report.nodes, nid);
                        const checked = selectedIds.has(nid);
                        return (
                          <div
                            key={nid}
                            onClick={() => toggleSelectId(nid)}
                            onContextMenu={(e) => {
                              e.preventDefault();
                              e.stopPropagation();
                              setActiveNodeId(nid);
                              setContextMenu({ kind: 'node', x: e.clientX, y: e.clientY, nodeId: nid });
                            }}
                            className="cv-row flex items-center justify-between gap-3 py-1 hover:bg-neutral-950 cursor-pointer"
                          >
                            <div className="flex items-center gap-3 min-w-0">
                              <SharpCheckbox
                                checked={checked}
                                ariaLabel={`Select ${rel}`}
                                onChange={() => toggleSelectId(nid)}
                              />
                              <span className={`font-code text-xs truncate ${protectedNodeMap.has(nid) ? "text-red-400" : "text-neutral-300"}`}>
                                {rel}
                              </span>
                            </div>
                            <span className="text-[11px] text-neutral-500 shrink-0">
                              {idx === 0 ? 'Original' : 'Duplicate'}
                            </span>
                          </div>
                        );
                      })}
                    </div>
                  </div>
                ))
              )}
            </div>
          )}
        </div>

        <footer className="border-t border-neutral-800 bg-black px-3 sm:px-4 py-1.5 font-mono text-[11px] text-neutral-500 shrink-0">
          <button
            type="button"
            onClick={() => setShowLog((prev) => !prev)}
            aria-expanded={showLog}
            className="w-full flex items-center justify-between gap-4 text-left hover:text-neutral-300 transition-colors cursor-pointer"
          >
            <span className="truncate tabular-nums">
              {logs[logs.length - 1] ?? 'Summary Log'}
            </span>
            <span className="inline-flex items-center gap-1.5 shrink-0 text-neutral-500">
              <span>{showLog ? 'Hide Log' : 'Summary Log'}</span>
              {showLog ? (
                <ChevronDown className="w-3.5 h-3.5" strokeWidth={1.6} />
              ) : (
                <ChevronUp className="w-3.5 h-3.5" strokeWidth={1.6} />
              )}
            </span>
          </button>
          {showLog && (
            <div className="mt-1.5 pt-1.5 border-t border-neutral-900 font-code text-[11px] text-neutral-300 space-y-0.5 max-h-20 overflow-y-auto tabular-nums">
              {logs.map((entry, idx) => (
                <div key={`${idx}-${entry}`} className="truncate">
                  {entry}
                </div>
              ))}
            </div>
          )}
        </footer>
      </section>

      {contextMenu && contextMenuEntries.length > 0 && (
        <ContextMenu
          x={contextMenu.x}
          y={contextMenu.y}
          entries={contextMenuEntries}
          onClose={closeContextMenu}
        />
      )}

      {pendingDeleteIds && report && (() => {
        const warnings: Array<{ id: number; rel: string; reason: string }> = [];
        let total = 0;
        for (const id of pendingDeleteIds) {
          const n = report.nodes[id];
          if (!n) continue;
          total += n.size;
          const rel = getNodeRelPath(report.nodes, id) || n.name;
          const reason = getProtectedNodeReason(report, id);
          if (reason) warnings.push({ id, rel, reason });
        }
        const safeIds = pendingDeleteIds.filter((id) => !warnings.some((w) => w.id === id));
        return (
          <div className="fixed inset-0 z-50 bg-black/80 flex items-center justify-center p-4">
            <div className="w-full max-w-md bg-black border border-white p-5 space-y-4">
              <div className="space-y-1">
                <h2 className={`text-sm font-medium uppercase tracking-[0.08em] ${warnings.length > 0 ? "text-red-400" : "text-white"}`}>
                  {warnings.length > 0 ? 'SYSTEM FILE WARNING' : 'Confirm Deletion'}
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
                  <div className="max-h-28 overflow-y-auto space-y-1 font-code text-[11px] text-red-400">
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
                  className="h-8 inline-flex items-center justify-center leading-none px-3 text-xs border border-neutral-800 text-neutral-300 hover:border-white hover:text-white cursor-pointer"
                >
                  Cancel
                </button>
                {warnings.length > 0 && safeIds.length > 0 && (
                  <button
                    type="button"
                    onClick={() => {
                      setPendingDeleteIds(safeIds);
                    }}
                    className="h-8 inline-flex items-center justify-center leading-none px-3 text-xs border border-neutral-700 text-white hover:border-white cursor-pointer"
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
                  className="h-8 inline-flex items-center justify-center leading-none px-4 text-xs bg-white text-black font-medium hover:opacity-90 cursor-pointer"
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

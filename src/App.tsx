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
  categoryColor,
  categoryLabel,
  computeTreemap,
  type TreemapTile,
} from './treemapLayout';

type ViewMode = 'landing' | 'app';
type WorkspaceTab = 'treemap' | 'extensions' | 'large' | 'duplicates';
type DeleteMode = 'recycle' | 'permanent';

const SPLIT_STORAGE_KEY = 'quota_split_ratio';
const LOG_STORAGE_KEY = 'quota_show_log';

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
  const [showLog, setShowLog] = useState<boolean>(readSavedShowLog);
  const [logs, setLogs] = useState<string[]>(['Initializing preview volume...']);

  const folderInputRef = useRef<HTMLInputElement>(null);
  const splitContainerRef = useRef<HTMLDivElement>(null);
  const canvasWrapRef = useRef<HTMLDivElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const treeRowRefs = useRef<Map<number, HTMLDivElement>>(new Map());
  const scanAbortRef = useRef<AbortController | null>(null);
  const [canvasSize, setCanvasSize] = useState({ width: 640, height: 420 });

  const applyNewReport = useCallback(
    (next: ScanReport, sourceLabel: string, preview = false) => {
      setReport(next);
      setIsPreview(preview);
      setZoomNodeId(0);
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
    if (!contextMenu) return;
    const close = () => setContextMenu(null);
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') close();
    };
    window.addEventListener('click', close);
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('click', close);
      window.removeEventListener('keydown', onKey);
    };
  }, [contextMenu]);

  useEffect(() => {
    if (scrollTargetId === null) return;
    const rowEl = treeRowRefs.current.get(scrollTargetId);
    if (rowEl) {
      rowEl.scrollIntoView({ block: 'nearest' });
      setScrollTargetId(null);
    }
  }, [scrollTargetId, expandedDirs, zoomNodeId, tab]);

  const tiles = useMemo(() => {
    if (!report || view !== 'app' || tab !== 'treemap') return [];
    return computeTreemap(report.nodes, zoomNodeId, canvasSize.width, canvasSize.height);
  }, [report, view, tab, zoomNodeId, canvasSize]);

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

    for (const tile of tiles) {
      const isSelected = selectedIds.has(tile.nodeId);
      const isActive = activeNodeId === tile.nodeId;
      const isHovered = hoveredTile?.nodeId === tile.nodeId;
      const extMatch =
        extFilter !== null ? nodeMatchesExt(report.nodes, tile.nodeId, extFilter) : true;

      const pad = tile.w > 6 && tile.h > 6 ? 1 : 0;
      const bx = tile.x + pad;
      const by = tile.y + pad;
      const bw = Math.max(0, tile.w - pad * 2);
      const bh = Math.max(0, tile.h - pad * 2);
      if (bw < 1 || bh < 1) continue;

      ctx.save();
      ctx.globalAlpha = extMatch ? 1 : 0.24;
      ctx.fillStyle = tile.color;
      ctx.fillRect(bx, by, bw, bh);

      if (bw > 6 && bh > 6 && extMatch) {
        const grad = ctx.createLinearGradient(bx, by, bx, by + bh);
        grad.addColorStop(0, 'rgba(255,255,255,0.11)');
        grad.addColorStop(0.5, 'rgba(255,255,255,0.02)');
        grad.addColorStop(1, 'rgba(0,0,0,0.16)');
        ctx.fillStyle = grad;
        ctx.fillRect(bx, by, bw, bh);

        ctx.strokeStyle = 'rgba(255,255,255,0.12)';
        ctx.lineWidth = 1;
        ctx.strokeRect(bx + 0.5, by + 0.5, Math.max(0, bw - 1), Math.max(0, bh - 1));
      }

      if (isSelected || isActive || isHovered || (extFilter !== null && extMatch)) {
        ctx.strokeStyle = '#ffffff';
        ctx.lineWidth = isSelected || isActive ? 2 : 1.5;
        ctx.strokeRect(
          bx + 1,
          by + 1,
          Math.max(0, bw - 2),
          Math.max(0, bh - 2)
        );
      }

      const innerW = bw - 12;
      const innerH = bh - 8;
      if (innerW >= 28 && innerH >= 16) {
        const node = report.nodes[tile.nodeId];
        if (node) {
          const sizeStr = formatBytes(node.size);
          if (innerH >= 30) {
            const fittedName = fitCanvasText(ctx, node.name, innerW);
            if (fittedName) {
              ctx.fillStyle = '#ffffff';
              ctx.fillText(fittedName, bx + 6, by + 15);

              const fittedSize = fitCanvasText(ctx, sizeStr, innerW);
              if (fittedSize) {
                ctx.fillStyle = 'rgba(255,255,255,0.78)';
                ctx.fillText(fittedSize, bx + 6, by + 29);
              }
            }
          } else {
            const fitted =
              fitCanvasText(ctx, `${node.name} (${sizeStr})`, innerW) ||
              fitCanvasText(ctx, node.name, innerW);
            if (fitted) {
              ctx.fillStyle = '#ffffff';
              ctx.fillText(fitted, bx + 6, by + 14);
            }
          }
        }
      }
      ctx.restore();
    }
  }, [tiles, report, view, tab, canvasSize, selectedIds, activeNodeId, hoveredTile, extFilter]);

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
        const res = await buildScanReport(rootName, files, handle, controller.signal);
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
        const res = await buildScanReport(rootName, virtualFiles, undefined, controller.signal);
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
        const res = await buildScanReport(rootName, files, undefined, controller.signal);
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
        const relPaths = ids.map((id) => getNodeRelPath(report.nodes, id)).filter(Boolean);
        const { deleted, errors } = await deletePathsFromDirectoryHandle(report.dirHandle, relPaths);
        const { rootName, files } = await readDirectoryHandle(report.dirHandle);
        const rescanned = await buildScanReport(rootName, files, report.dirHandle);
        setIsBusy(false);
        setReport(rescanned);
        setSelectedIds(new Set());
        setActiveNodeId(null);
        setZoomNodeId(0);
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

  const visibleTreeRows = useMemo(() => {
    if (!report || tab !== 'treemap') return [];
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
  }, [expandedDirs, report, tab, zoomNodeId]);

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

        <div className="px-3 sm:px-5 py-2 border-b border-neutral-900 flex flex-col sm:flex-row sm:flex-wrap sm:items-center sm:justify-between gap-x-4 gap-y-1 text-[11px] sm:text-xs text-neutral-400 font-code tabular-nums shrink-0">
          <div className="flex flex-wrap items-center gap-x-3 gap-y-1 min-w-0">
            <span>Files: {report ? report.totalFiles : 0}</span>
            <span>Folders: {report ? report.totalDirs : 0}</span>
            <span>Total: {report ? formatBytes(report.totalBytes) : '0 B'}</span>
            <span>Wasted: {report ? formatBytes(report.totalWastedBytes) : '0 B'}</span>
            {activeNode && report && (
              <span className="text-white truncate max-w-full sm:max-w-[40vw]">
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
                className="w-full md:w-[var(--tree-pane-w)] h-56 sm:h-64 md:h-full overflow-y-auto divide-y divide-neutral-900/60 shrink-0"
                style={{ '--tree-pane-w': `${splitRatio * 100}%` } as React.CSSProperties}
              >
                {visibleTreeRows.map(({ id, depth }) => {
                  const node = report.nodes[id];
                  if (!node) return null;
                  const pct = ((node.size / zoomSize) * 100).toFixed(1);
                  const isExpanded = expandedDirs.has(id);
                  const isSelected = selectedIds.has(id);
                  const isActive = activeNodeId === id;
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
                            isActive || node.isDir ? 'text-white font-medium' : 'text-neutral-300'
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
                })}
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
                    className="w-full h-full block cursor-pointer"
                    onMouseMove={(e) => {
                      const tile = findTileAt(e.clientX, e.clientY);
                      setHoveredTile((prev) => (prev?.nodeId === tile?.nodeId ? prev : tile));
                    }}
                    onMouseLeave={() => setHoveredTile(null)}
                    onClick={(e) => {
                      const tile = findTileAt(e.clientX, e.clientY);
                      if (!tile) return;
                      const node = report.nodes[tile.nodeId];
                      if (node && node.parent !== null) {
                        toggleSelectId(tile.nodeId);
                        revealInTree(tile.nodeId);
                      }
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

                <div className="px-3 py-1.5 border-t border-neutral-900 flex flex-col sm:flex-row sm:flex-wrap sm:items-center sm:justify-between gap-1.5 sm:gap-2 text-[11px] font-code text-neutral-400 shrink-0">
                  <span className="truncate text-neutral-200 max-w-full sm:max-w-[60%]">
                    {hoveredNode && hoveredTile
                      ? `${getNodeRelPath(report.nodes, hoveredNode.id) || hoveredNode.name} · ${formatBytes(hoveredNode.size)} · ${
                          hoveredNode.isDir ? 'Folder' : categoryLabel(hoveredNode.ext)
                        }`
                      : 'Click tile to select · Right-click for menu · Double-click folder to zoom'}
                  </span>
                  <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
                    {CATEGORY_LEGEND.map((c) => (
                      <span key={c.label} className="inline-flex items-center gap-1.5">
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

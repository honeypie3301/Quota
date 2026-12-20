export interface FsNode {
  id: number;
  parent: number | null;
  name: string;
  isDir: boolean;
  size: number;
  fileCount: number;
  dirCount: number;
  ext: string;
  children: number[];
  hashHint?: string;
  lastModifiedMs?: number;
}

export interface DuplicateGroup {
  id: string;
  size: number;
  wastedBytes: number;
  hashHex: string;
  nodeIds: number[];
}

export interface ExtensionStat {
  ext: string;
  fileCount: number;
  totalBytes: number;
}

export type CleanupKind = 'suggestions' | 'developer' | 'old' | 'similar' | 'empty' | 'downloads' | 'backups' | 'caches' | 'logs';

export const CLEANUP_KINDS: ReadonlyArray<{ id: CleanupKind; label: string }> = [
  { id: 'suggestions', label: 'Cleanup suggestions' },
  { id: 'developer', label: 'Developer cleanup' },
  { id: 'downloads', label: 'Downloads & installers' },
  { id: 'backups', label: 'Backups & archives' },
  { id: 'caches', label: 'App & game caches' },
  { id: 'logs', label: 'Logs & reports' },
  { id: 'old', label: 'Old files' },
  { id: 'similar', label: 'Similar filenames' },
  { id: 'empty', label: 'Empty folders' },
];

export interface CleanupRow {
  id: number;
  reason: string;
}

export interface CleanupResult {
  rows: CleanupRow[];
  bytes: number;
  unreadable: number;
}

export interface PreviewDrive {
  variant: number;
  root: string;
  rootName: string;
  freeBytes: number;
  totalBytes: number;
}

export const PREVIEW_DRIVES: ReadonlyArray<PreviewDrive> = [
  {
    variant: 0,
    root: 'C:\\',
    rootName: 'C:\\ (Local Disk)',
    freeBytes: Math.round(186 * 1024 * 1024 * 1024),
    totalBytes: Math.round(512 * 1024 * 1024 * 1024),
  },
  {
    variant: 1,
    root: 'D:\\',
    rootName: 'D:\\ (Media & Builds)',
    freeBytes: Math.round(412 * 1024 * 1024 * 1024),
    totalBytes: Math.round(1024 * 1024 * 1024 * 1024),
  },
];

export interface ScanReport {
  rootName: string;
  nodes: FsNode[];
  largestFiles: number[];
  extensions: ExtensionStat[];
  duplicates: DuplicateGroup[];
  totalBytes: number;
  totalWastedBytes: number;
  totalFiles: number;
  totalDirs: number;
  durationMs: number;
  dirHandle?: FileSystemDirectoryHandle;
}

export interface VirtualFileEntry {
  relPath: string;
  size: number;
  file?: File;
  hashHint?: string;
  lastModifiedMs?: number;
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  const kb = bytes / 1024;
  if (kb < 1024) return `${kb.toFixed(1)} KB`;
  const mb = kb / 1024;
  if (mb < 1024) return `${mb.toFixed(1)} MB`;
  const gb = mb / 1024;
  if (gb < 1024) return `${gb.toFixed(2)} GB`;
  return `${(gb / 1024).toFixed(2)} TB`;
}

export function getNodeRelPath(nodes: FsNode[], id: number): string {
  const parts: string[] = [];
  let cur: number | null = id;
  while (cur !== null) {
    const node: FsNode | undefined = nodes[cur];
    if (!node || node.parent === null) break;
    parts.push(node.name);
    cur = node.parent;
  }
  return parts.reverse().join('\\');
}

function getExtension(name: string): string {
  const idx = name.lastIndexOf('.');
  if (idx <= 0 || idx === name.length - 1) return '';
  return name.slice(idx + 1).toLowerCase();
}

async function computeFileHash(file: File): Promise<string> {
  const buf = await file.arrayBuffer();
  const digest = await crypto.subtle.digest('SHA-256', buf);
  const bytes = new Uint8Array(digest);
  let hex = '';
  for (let i = 0; i < 8; i++) {
    hex += bytes[i].toString(16).padStart(2, '0');
  }
  return hex;
}

export function isProtectedSystemPath(relPath: string): string | null {
  const norm = relPath.replace(/\//g, '\\').toLowerCase().replace(/\\+$/, '');
  const withSlash = norm.startsWith('\\') ? norm : `\\${norm}`;
  const protectedSegs: Array<[string, string]> = [
    ['\\windows\\system32', 'Windows System32 directory'],
    ['\\windows\\syswow64', 'Windows SysWOW64 directory'],
    ['\\windows\\winsxs', 'Windows WinSxS component store'],
    ['\\windows\\boot', 'Windows Boot files'],
    ['\\windows\\servicing', 'Windows Servicing store'],
    ['\\windows\\softwaredistribution', 'Windows Update files'],
    ['\\program files\\windowsapps', 'WindowsApps system directory'],
    ['\\system volume information', 'System Volume Information'],
    ['\\$recycle.bin', 'System Recycle Bin folder'],
    ['\\boot\\bcd', 'Boot Configuration Data'],
  ];
  const top = norm.replace(/^[a-z]:\\/, '').replace(/^\\+/, '').split('\\')[0];
  if (['windows', 'boot', 'efi', 'recovery', 'system volume information', '$recycle.bin', '$extend', '$winreagent', 'config.msi'].includes(top)) {
    return 'Protected Windows system directory';
  }
  for (const [seg, reason] of protectedSegs) {
    if (withSlash === seg || withSlash.endsWith(seg) || withSlash.includes(seg + '\\')) return reason;
  }
  const base = norm.split('\\').pop() || '';
  if (
    base === 'pagefile.sys' ||
    base === 'hiberfil.sys' ||
    base === 'swapfile.sys' ||
    base === 'bootmgr' ||
    base === 'bootnxt' ||
    base === 'ntldr' ||
    ['$mft', '$mftmirr', '$logfile', '$bitmap', '$boot', '$badclus', '$secure', '$upcase', '$volume', '$attrdef', '$extend', 'dumpstack.log.tmp', 'dumpstack.log'].includes(base)
  ) {
    return 'Critical Windows system file';
  }
  if (['windows', 'program files', 'program files (x86)', 'programdata'].includes(norm.replace(/^[a-z]:\\/, ''))) {
    return 'Windows system directory';
  }
  return null;
}

export function getProtectedNodeReason(report: ScanReport, id: number): string | null {
  const rel = getNodeRelPath(report.nodes, id);
  return isProtectedSystemPath(rel) || isProtectedSystemPath(report.rootName + '/' + rel);
}

export function computeExtensionStats(nodes: FsNode[], fileIds: number[]): ExtensionStat[] {
  const map = new Map<string, { fileCount: number; totalBytes: number }>();
  for (const fid of fileIds) {
    const n = nodes[fid];
    if (!n) continue;
    const prev = map.get(n.ext);
    if (prev) {
      prev.fileCount += 1;
      prev.totalBytes += n.size;
    } else {
      map.set(n.ext, { fileCount: 1, totalBytes: n.size });
    }
  }
  const out: ExtensionStat[] = [];
  for (const [ext, v] of map.entries()) {
    out.push({ ext, fileCount: v.fileCount, totalBytes: v.totalBytes });
  }
  out.sort((a, b) => b.totalBytes - a.totalBytes);
  return out;
}

export async function buildScanReport(
  rootName: string,
  entries: VirtualFileEntry[],
  dirHandle?: FileSystemDirectoryHandle,
  signal?: AbortSignal,
  getDiskLimitBps?: () => number,
  getCpuLimitPct?: () => number
): Promise<ScanReport> {
  const started = performance.now();

  interface DirBuild {
    name: string;
    files: VirtualFileEntry[];
    subdirs: Map<string, DirBuild>;
  }

  const rootDir: DirBuild = { name: rootName, files: [], subdirs: new Map() };

  for (const entry of entries) {
    const parts = entry.relPath.split(/[\\/]+/).filter(Boolean);
    if (parts.length === 0) continue;
    let cur = rootDir;
    for (let i = 0; i < parts.length - 1; i++) {
      const seg = parts[i];
      let sub = cur.subdirs.get(seg);
      if (!sub) {
        sub = { name: seg, files: [], subdirs: new Map() };
        cur.subdirs.set(seg, sub);
      }
      cur = sub;
    }
    cur.files.push({
      ...entry,
      relPath: parts[parts.length - 1],
    });
  }

  const nodes: FsNode[] = [];
  const fileIds: number[] = [];
  const fileRefs = new Map<number, File>();

  const flatten = (dir: DirBuild, parent: number | null): number => {
    const id = nodes.length;
    nodes.push({
      id,
      parent,
      name: dir.name,
      isDir: true,
      size: 0,
      fileCount: 0,
      dirCount: 0,
      ext: '',
      children: [],
    });

    let totalSize = 0;
    let totalFiles = 0;
    let totalDirs = 0;
    const childIds: number[] = [];

    for (const sub of dir.subdirs.values()) {
      const cid = flatten(sub, id);
      const child = nodes[cid];
      totalSize += child.size;
      totalFiles += child.fileCount;
      totalDirs += 1 + child.dirCount;
      childIds.push(cid);
    }

    for (const f of dir.files) {
      const fid = nodes.length;
      nodes.push({
        id: fid,
        parent: id,
        name: f.relPath,
        isDir: false,
        size: f.size,
        fileCount: 1,
        dirCount: 0,
        ext: getExtension(f.relPath),
        children: [],
        hashHint: f.hashHint,
        lastModifiedMs: f.lastModifiedMs ?? f.file?.lastModified,
      });
      if (f.file) {
        fileRefs.set(fid, f.file);
      }
      totalSize += f.size;
      totalFiles += 1;
      fileIds.push(fid);
      childIds.push(fid);
    }

    childIds.sort((a, b) => nodes[b].size - nodes[a].size);
    nodes[id].size = totalSize;
    nodes[id].fileCount = totalFiles;
    nodes[id].dirCount = totalDirs;
    nodes[id].children = childIds;
    return id;
  };

  flatten(rootDir, null);
  fileIds.sort((a, b) => nodes[b].size - nodes[a].size);

  // Duplicate detection: group by size first, then verify hash
  const bySize = new Map<number, number[]>();
  for (const fid of fileIds) {
    const sz = nodes[fid].size;
    if (sz <= 0) continue;
    const arr = bySize.get(sz) || [];
    arr.push(fid);
    bySize.set(sz, arr);
  }

  let nextSlotMs = performance.now();
  const throttleBytes = async (bytes: number) => {
    const limitBps = getDiskLimitBps ? getDiskLimitBps() : 0;
    if (limitBps <= 0 || bytes <= 0) return;
    const now = performance.now();
    const costMs = (bytes / limitBps) * 1000;
    const earliest = now - 150;
    const scheduled = Math.max(nextSlotMs, earliest);
    nextSlotMs = scheduled + costMs;
    const waitMs = Math.min(2000, scheduled - now);
    if (waitMs > 1) {
      await new Promise((r) => setTimeout(r, waitMs));
    }
  };

  let hashOps = 0;
  const maybeYieldCpu = async () => {
    const pct = getCpuLimitPct ? getCpuLimitPct() : 100;
    if (pct >= 100) return;
    hashOps += 1;
    const stride = pct <= 35 ? 1 : pct <= 70 ? 2 : 4;
    if (hashOps % stride === 0) {
      const pauseMs = Math.max(2, Math.round(((100 - pct) / 100) * 24));
      await new Promise((r) => setTimeout(r, pauseMs));
    }
  };

  const byHash = new Map<string, { size: number; hashHex: string; ids: number[] }>();
  for (const [sz, ids] of bySize.entries()) {
    if (signal?.aborted) {
      throw new DOMException('Scan cancelled', 'AbortError');
    }
    if (ids.length < 2) continue;
    for (const fid of ids) {
      if (signal?.aborted) {
        throw new DOMException('Scan cancelled', 'AbortError');
      }
      const node = nodes[fid];
      let hex = node.hashHint;
      if (!hex) {
        const f = fileRefs.get(fid);
        if (f && f.size <= 32 * 1024 * 1024) {
          await throttleBytes(f.size);
          await maybeYieldCpu();
          if (signal?.aborted) {
            throw new DOMException('Scan cancelled', 'AbortError');
          }
          hex = await computeFileHash(f);
        } else {
          hex = `sz-${sz.toString(16)}`;
        }
      }
      const key = `${sz}:${hex}`;
      const bucket = byHash.get(key) || { size: sz, hashHex: hex, ids: [] };
      bucket.ids.push(fid);
      byHash.set(key, bucket);
    }
  }

  const duplicates: DuplicateGroup[] = [];
  let totalWastedBytes = 0;
  for (const [key, bucket] of byHash.entries()) {
    if (bucket.ids.length < 2) continue;
    const wasted = bucket.size * (bucket.ids.length - 1);
    totalWastedBytes += wasted;
    duplicates.push({
      id: key,
      size: bucket.size,
      wastedBytes: wasted,
      hashHex: bucket.hashHex,
      nodeIds: bucket.ids,
    });
  }
  duplicates.sort((a, b) => b.wastedBytes - a.wastedBytes);

  const extensions = computeExtensionStats(nodes, fileIds);
  const root = nodes[0];
  return {
    rootName,
    nodes,
    largestFiles: fileIds,
    extensions,
    duplicates,
    totalBytes: root?.size ?? 0,
    totalWastedBytes,
    totalFiles: root?.fileCount ?? 0,
    totalDirs: root?.dirCount ?? 0,
    durationMs: Math.max(1, Math.round(performance.now() - started)),
    dirHandle,
  };
}

export function pruneNodesFromReport(report: ScanReport, deletedIds: Set<number>): ScanReport {
  const skipped = new Set<number>();

  const isDeletedOrUnderDeleted = (id: number): boolean => {
    let cur: number | null = id;
    while (cur !== null) {
      if (deletedIds.has(cur)) return true;
      cur = report.nodes[cur]?.parent ?? null;
    }
    return false;
  };

  for (let i = 1; i < report.nodes.length; i++) {
    if (isDeletedOrUnderDeleted(i)) skipped.add(i);
  }

  const newEntries: VirtualFileEntry[] = [];
  for (const fid of report.largestFiles) {
    if (skipped.has(fid)) continue;
    newEntries.push({
      relPath: getNodeRelPath(report.nodes, fid),
      size: report.nodes[fid].size,
      hashHint: report.nodes[fid].hashHint,
      lastModifiedMs: report.nodes[fid].lastModifiedMs,
    });
  }

  // Reconstruct synchronously without re-hashing
  const nodes: FsNode[] = [];
  const fileIds: number[] = [];

  interface DirBuild {
    name: string;
    files: Array<{ name: string; size: number; ext: string; hashHint?: string; lastModifiedMs?: number }>;
    subdirs: Map<string, DirBuild>;
  }

  const rootDir: DirBuild = { name: report.rootName, files: [], subdirs: new Map() };
  for (const entry of newEntries) {
    const parts = entry.relPath.split(/[\\/]+/).filter(Boolean);
    if (parts.length === 0) continue;
    let cur = rootDir;
    for (let i = 0; i < parts.length - 1; i++) {
      let sub = cur.subdirs.get(parts[i]);
      if (!sub) {
        sub = { name: parts[i], files: [], subdirs: new Map() };
        cur.subdirs.set(parts[i], sub);
      }
      cur = sub;
    }
    const name = parts[parts.length - 1];
    cur.files.push({
      name,
      size: entry.size,
      ext: getExtension(name),
      hashHint: entry.hashHint,
      lastModifiedMs: entry.lastModifiedMs,
    });
  }

  const flatten = (dir: DirBuild, parent: number | null): number => {
    const id = nodes.length;
    nodes.push({
      id,
      parent,
      name: dir.name,
      isDir: true,
      size: 0,
      fileCount: 0,
      dirCount: 0,
      ext: '',
      children: [],
    });
    let totalSize = 0;
    let totalFiles = 0;
    let totalDirs = 0;
    const childIds: number[] = [];

    for (const sub of dir.subdirs.values()) {
      const cid = flatten(sub, id);
      const child = nodes[cid];
      totalSize += child.size;
      totalFiles += child.fileCount;
      totalDirs += 1 + child.dirCount;
      childIds.push(cid);
    }
    for (const f of dir.files) {
      const fid = nodes.length;
      nodes.push({
        id: fid,
        parent: id,
        name: f.name,
        isDir: false,
        size: f.size,
        fileCount: 1,
        dirCount: 0,
        ext: f.ext,
        children: [],
        hashHint: f.hashHint,
        lastModifiedMs: f.lastModifiedMs,
      });
      totalSize += f.size;
      totalFiles += 1;
      fileIds.push(fid);
      childIds.push(fid);
    }
    childIds.sort((a, b) => nodes[b].size - nodes[a].size);
    nodes[id].size = totalSize;
    nodes[id].fileCount = totalFiles;
    nodes[id].dirCount = totalDirs;
    nodes[id].children = childIds;
    return id;
  };

  flatten(rootDir, null);
  fileIds.sort((a, b) => nodes[b].size - nodes[a].size);

  const byKey = new Map<string, { size: number; hashHex: string; ids: number[] }>();
  for (const fid of fileIds) {
    const n = nodes[fid];
    if (n.size <= 0 || !n.hashHint) continue;
    const key = `${n.size}:${n.hashHint}`;
    const bucket = byKey.get(key) || { size: n.size, hashHex: n.hashHint, ids: [] };
    bucket.ids.push(fid);
    byKey.set(key, bucket);
  }
  const duplicates: DuplicateGroup[] = [];
  let totalWastedBytes = 0;
  for (const [key, b] of byKey.entries()) {
    if (b.ids.length < 2) continue;
    const wasted = b.size * (b.ids.length - 1);
    totalWastedBytes += wasted;
    duplicates.push({
      id: key,
      size: b.size,
      wastedBytes: wasted,
      hashHex: b.hashHex,
      nodeIds: b.ids,
    });
  }
  duplicates.sort((a, b) => b.wastedBytes - a.wastedBytes);

  const extensions = computeExtensionStats(nodes, fileIds);
  return {
    rootName: report.rootName,
    nodes,
    largestFiles: fileIds,
    extensions,
    duplicates,
    totalBytes: nodes[0]?.size ?? 0,
    totalWastedBytes,
    totalFiles: nodes[0]?.fileCount ?? 0,
    totalDirs: nodes[0]?.dirCount ?? 0,
    durationMs: report.durationMs,
    dirHandle: report.dirHandle,
  };
}

export async function readDirectoryHandle(
  handle: FileSystemDirectoryHandle,
  signal?: AbortSignal
): Promise<{ rootName: string; files: VirtualFileEntry[] }> {
  const files: VirtualFileEntry[] = [];
  const walk = async (dir: FileSystemDirectoryHandle, prefix: string) => {
    if (signal?.aborted) {
      throw new DOMException('Scan cancelled', 'AbortError');
    }
    const iter = (dir as unknown as {
      entries(): AsyncIterableIterator<[string, FileSystemHandle]>;
    }).entries();
    for await (const [name, child] of iter) {
      if (signal?.aborted) {
        throw new DOMException('Scan cancelled', 'AbortError');
      }
      const rel = prefix ? `${prefix}/${name}` : name;
      if (child.kind === 'file') {
        const file = await (child as FileSystemFileHandle).getFile();
        files.push({ relPath: rel, size: file.size, file, lastModifiedMs: file.lastModified });
      } else if (child.kind === 'directory') {
        if (name === '.git') continue;
        await walk(child as FileSystemDirectoryHandle, rel);
      }
    }
  };
  await walk(handle, '');
  return { rootName: handle.name, files };
}

export async function readFileList(
  fileList: FileList
): Promise<{ rootName: string; files: VirtualFileEntry[] }> {
  const files: VirtualFileEntry[] = [];
  let rootName = 'Selected Folder';
  for (let i = 0; i < fileList.length; i++) {
    const file = fileList[i];
    const rel = (file as File & { webkitRelativePath?: string }).webkitRelativePath || file.name;
    const parts = rel.split('/');
    if (i === 0 && parts.length > 1) rootName = parts[0];
    const trimmed = parts.length > 1 ? parts.slice(1).join('/') : rel;
    files.push({ relPath: trimmed, size: file.size, file, lastModifiedMs: file.lastModified });
  }
  return { rootName, files };
}

export async function readDroppedItems(
  items: DataTransferItemList
): Promise<{ rootName: string; files: VirtualFileEntry[] }> {
  const files: VirtualFileEntry[] = [];
  let rootName = 'Dropped Folder';

  const readEntry = (entry: FileSystemEntry, prefix: string): Promise<void> =>
    new Promise((resolve) => {
      if (entry.isFile) {
        (entry as FileSystemFileEntry).file(
          (file) => {
            files.push({
              relPath: prefix ? `${prefix}/${entry.name}` : entry.name,
              size: file.size,
              file,
              lastModifiedMs: file.lastModified,
            });
            resolve();
          },
          () => resolve()
        );
      } else if (entry.isDirectory) {
        const reader = (entry as FileSystemDirectoryEntry).createReader();
        const allEntries: FileSystemEntry[] = [];
        const readBatch = () => {
          reader.readEntries(
            async (batch) => {
              if (batch.length === 0) {
                const nextPrefix = prefix ? `${prefix}/${entry.name}` : entry.name;
                for (const child of allEntries) {
                  await readEntry(child, nextPrefix);
                }
                resolve();
              } else {
                allEntries.push(...batch);
                readBatch();
              }
            },
            () => resolve()
          );
        };
        readBatch();
      } else {
        resolve();
      }
    });

  const roots: FileSystemEntry[] = [];
  for (let i = 0; i < items.length; i++) {
    const entry = items[i].webkitGetAsEntry?.();
    if (entry) roots.push(entry);
  }
  if (roots.length === 1 && roots[0].isDirectory) {
    rootName = roots[0].name;
    const reader = (roots[0] as FileSystemDirectoryEntry).createReader();
    await new Promise<void>((resolve) => {
      const all: FileSystemEntry[] = [];
      const readBatch = () => {
        reader.readEntries(
          async (batch) => {
            if (batch.length === 0) {
              for (const child of all) {
                await readEntry(child, '');
              }
              resolve();
            } else {
              all.push(...batch);
              readBatch();
            }
          },
          () => resolve()
        );
      };
      readBatch();
    });
  } else {
    for (const r of roots) {
      await readEntry(r, '');
    }
  }

  return { rootName, files };
}

export async function deletePathsFromDirectoryHandle(
  rootHandle: FileSystemDirectoryHandle,
  relPaths: string[]
): Promise<{ deleted: number; deletedRelPaths: string[]; errors: string[] }> {
  let deleted = 0;
  const deletedRelPaths: string[] = [];
  const errors: string[] = [];
  for (const rel of relPaths) {
    const parts = rel.split(/[\\/]+/).filter(Boolean);
    if (parts.length === 0) continue;
    try {
      let cur = rootHandle;
      for (let i = 0; i < parts.length - 1; i++) {
        cur = await cur.getDirectoryHandle(parts[i]);
      }
      await cur.removeEntry(parts[parts.length - 1], { recursive: true });
      deleted++;
      deletedRelPaths.push(rel);
    } catch (err) {
      errors.push(`${rel}: ${err instanceof Error ? err.message : String(err)}`);
    }
  }
  return { deleted, deletedRelPaths, errors };
}

const KB = 1024;
const MB = 1024 * KB;
const GB = 1024 * MB;

function makeDenseCluster(
  prefix: string,
  ext: string,
  count: number,
  baseSize: number,
  hashSeed: string
): VirtualFileEntry[] {
  const entries: VirtualFileEntry[] = [];
  for (let i = 0; i < count; i++) {
    const pad = String(i + 1).padStart(3, '0');
    const size = Math.max(4 * KB, Math.round(baseSize * (1 - ((i * 11) % 61) / 100)));
    entries.push({
      relPath: `${prefix}/part_${pad}.${ext}`,
      size,
      hashHint: `${hashSeed}${pad}`,
    });
  }
  return entries;
}

export function generatePreviewVolume(variant = 0): {
  rootName: string;
  files: VirtualFileEntry[];
} {
  const volumes: Array<{ rootName: string; files: VirtualFileEntry[] }> = [
    {
      rootName: 'C:\\ (Local Disk)',
      files: [
        // Root OS & system files
        { relPath: 'pagefile.sys', size: Math.round(13.0 * GB), hashHint: '00aa1100bb220001' },
        { relPath: 'hiberfil.sys', size: Math.round(8.4 * GB), hashHint: '00aa1100bb220002' },
        { relPath: 'swapfile.sys', size: Math.round(1.2 * GB), hashHint: '00aa1100bb220003' },
        { relPath: 'DumpStack.log.tmp', size: Math.round(148 * MB), hashHint: '00aa1100bb220004' },

        // Protected Windows OS tree (System32, WinSxS, SysWOW64, Servicing, SoftwareDistribution)
        { relPath: 'Windows/System32/MRT.exe', size: Math.round(285 * MB), hashHint: 'sys32_0002' },
        { relPath: 'Windows/System32/ntoskrnl.exe', size: Math.round(24 * MB), hashHint: 'sys32_0001' },
        { relPath: 'Windows/System32/DriverStore/FileRepository/nvaci.inf_amd64/nvlddmkm.sys', size: Math.round(1.4 * GB), hashHint: 'sys32_0003' },
        { relPath: 'Windows/System32/DriverStore/FileRepository/nvaci.inf_amd64/nvwgf2umx.dll', size: Math.round(920 * MB), hashHint: 'sys32_0004' },
        { relPath: 'Windows/System32/DriverStore/FileRepository/nvaci.inf_amd64/nvopencl64.dll', size: Math.round(580 * MB), hashHint: 'sys32_0005' },
        ...makeDenseCluster('Windows/System32/config/RegBack', 'dat', 24, 95 * MB, 'regb_'),
        ...makeDenseCluster('Windows/WinSxS/amd64_microsoft-windows-core', 'dll', 70, 82 * MB, 'wsxs_'),
        ...makeDenseCluster('Windows/WinSxS/Backup', 'manifest', 55, 65 * MB, 'wsxb_'),
        ...makeDenseCluster('Windows/WinSxS/Temp', 'cab', 40, 58 * MB, 'wsxt_'),
        { relPath: 'Windows/SoftwareDistribution/Download/Win11_24H2_Delta.cab', size: Math.round(3.8 * GB), hashHint: 'bb22cc33dd44ee55' },
        { relPath: 'Windows/SoftwareDistribution/Download/Cumulative_LCU.msu', size: Math.round(1.9 * GB), hashHint: 'bb22cc33dd44ee56' },
        ...makeDenseCluster('Windows/SysWOW64/en-US', 'mui', 34, 48 * MB, 'wowmui_'),
        { relPath: 'Windows/Boot/EFI/bootmgfw.efi', size: Math.round(18 * MB), hashHint: 'boot_0001' },

        // Games & large modular asset directories
        { relPath: 'Games/CyberCity/Data/basegame_5_video.archive', size: Math.round(12.5 * GB), hashHint: 'd90184bb1200451a' },
        { relPath: 'Games/CyberCity/Data/basegame_3_nightcity.archive', size: Math.round(11.1 * GB), hashHint: 'd90184bb1200451b' },
        { relPath: 'Games/CyberCity/Data/ep1_2_gameplay.archive', size: Math.round(5.48 * GB), hashHint: 'd90184bb1200451c' },
        { relPath: 'Games/CyberCity/Data/audio_2_soundbanks.archive', size: Math.round(8.29 * GB), hashHint: 'f4019922cc11aa09' },
        { relPath: 'Games/CyberCity/Data/basegame_4_assets.archive', size: Math.round(6.57 * GB), hashHint: 'cc_004' },
        { relPath: 'Games/CyberCity/Movies/cutscenes_4k.mkv', size: Math.round(6.8 * GB), hashHint: 'd90184bb1200451d' },
        ...makeDenseCluster('Games/CyberCity/Data/localization', 'pak', 28, 190 * MB, 'cc_loc_'),
        { relPath: 'Games/CyberCity/Binaries/Win64/CyberCity.exe', size: Math.round(460 * MB), hashHint: 'e1240019aa8812bc' },
        { relPath: 'Games/HorizonSim/Assets/pack-e06470575.pak', size: Math.round(10.4 * GB), hashHint: 'hs_0001' },
        { relPath: 'Games/HorizonSim/Assets/data014.cpk', size: Math.round(6.99 * GB), hashHint: 'hs_0002' },
        { relPath: 'Games/HorizonSim/Assets/data016.cpk', size: Math.round(2.83 * GB), hashHint: 'hs_0004' },
        ...makeDenseCluster('Games/HorizonSim/Mods/Terrain', 'cpk', 32, 165 * MB, 'hs_mod_'),

        // Users/Dev: Videos, VMs, Downloads, Projects, Gradle, Pictures, Music, Documents, AppData
        { relPath: 'Users/Dev/VirtualMachines/Win11_Dev_Snapshot.vhdx', size: Math.round(14.2 * GB), hashHint: 'b822c4a10f9d2210' },
        { relPath: 'Users/Dev/VirtualMachines/Ubuntu_Server_Lab.vmdk', size: Math.round(7.6 * GB), hashHint: 'b822c4a10f9d2211' },
        { relPath: 'Users/Dev/Videos/Captures/4K_Capture_Raw.mkv', size: Math.round(8.8 * GB), hashHint: 'a19f08c2e14b9011' },
        { relPath: 'Users/Dev/Videos/Backups/4K_Capture_Raw_Copy.mkv', size: Math.round(8.8 * GB), hashHint: 'a19f08c2e14b9011' },
        { relPath: 'Users/Dev/Videos/Renders/Promo_Cut_ProRes.mov', size: Math.round(4.4 * GB), hashHint: 'vid_0003' },
        { relPath: 'Users/Dev/Videos/Clips/Benchmark_Run_01.mp4', size: Math.round(2.1 * GB), hashHint: 'vid_0004' },
        { relPath: 'Users/Dev/Downloads/ubuntu-24.04-desktop-amd64.iso', size: Math.round(5.7 * GB), hashHint: 'c41190fa12349811' },
        { relPath: 'Users/Dev/Downloads/Archive/ubuntu-24.04-desktop-amd64.iso', size: Math.round(5.7 * GB), hashHint: 'c41190fa12349811' },
        { relPath: 'Users/Dev/Downloads/Installers/VisualStudioSetup.exe', size: Math.round(620 * MB), hashHint: 'dl_vs_001' },
        { relPath: 'Users/Dev/Downloads/Installers/Duplicate/VisualStudioSetup.exe', size: Math.round(620 * MB), hashHint: 'dl_vs_001' },
        { relPath: 'Users/Dev/Downloads/Datasets/telemetry_2025_full.sqlite', size: Math.round(4.3 * GB), hashHint: 'dl_db_001' },

        // Code / Build / Gradle / Node projects
        { relPath: 'Users/Dev/.gradle/caches/modules-2/files-2.1/neoformruntime.jar', size: Math.round(2.8 * GB), hashHint: 'gr_001' },
        { relPath: 'Users/Dev/.gradle/caches/modules-2/files-2.1/build_cache.bin', size: Math.round(2.09 * GB), hashHint: 'gr_002' },
        ...makeDenseCluster('Users/Dev/.gradle/caches/transforms-4', 'bin', 40, 95 * MB, 'gr_tr_'),
        { relPath: 'Users/Dev/Projects/quota/target/release/quota.exe', size: Math.round(12.8 * MB), hashHint: 'prj_q_01' },
        { relPath: 'Users/Dev/Projects/quota/target/release/deps/libegui.rlib', size: Math.round(1.4 * GB), hashHint: '1122aabbccddeeff' },
        { relPath: 'Users/Dev/Projects/quota/target/debug/quota.pdb', size: Math.round(3.1 * GB), hashHint: '2233445566778899' },
        { relPath: 'Users/Dev/Projects/quota/Cargo.toml', size: 1024, hashHint: 'prj_q_manifest' },
        { relPath: 'Users/Dev/Projects/quota/src/gui.rs', size: Math.round(160 * KB), hashHint: 'prj_q_src1' },
        { relPath: 'Users/Dev/Projects/quota/src/treemap.rs', size: Math.round(28 * KB), hashHint: 'prj_q_src2' },
        { relPath: 'Users/Dev/Projects/quota/src/scanner.rs', size: Math.round(85 * KB), hashHint: 'prj_q_src3' },
        ...makeDenseCluster('Users/Dev/Projects/quota/node_modules/.vite/deps', 'js', 55, 65 * MB, 'nm_js_'),
        { relPath: 'Users/Dev/Projects/render-engine/assets/hdr_sky_8k.psd', size: Math.round(2.8 * GB), hashHint: '3344556677889900' },
        { relPath: 'Users/Dev/Projects/render-engine/assets/renders_pack.zip', size: Math.round(4.6 * GB), hashHint: '445566778899aabb' },
        { relPath: 'Users/Dev/Projects/render-engine/build/shader_cache.wasm', size: Math.round(640 * MB), hashHint: 'prj_re_01' },
        { relPath: 'Users/Dev/Projects/render-engine/CMakeLists.txt', size: 1024, hashHint: 'prj_re_manifest' },
        { relPath: 'Users/Dev/Projects/render-engine/src/pipeline.cpp', size: Math.round(420 * KB), hashHint: 'prj_re_02' },

        // Pictures / Audio / Docs
        { relPath: 'Users/Dev/Pictures/RAW/Camera_Roll_2025.zip', size: Math.round(4.3 * GB), hashHint: '5566778899aabbcc' },
        { relPath: 'Users/Dev/Pictures/RAW/Studio_Shot_01.raw', size: Math.round(1.4 * GB), hashHint: '66778899aabbccdd' },
        { relPath: 'Users/Dev/Pictures/RAW/Studio_Shot_01_dup.raw', size: Math.round(1.4 * GB), hashHint: '66778899aabbccdd' },
        { relPath: 'Users/Dev/Pictures/Exports/Editorial_Spread_4K.png', size: Math.round(780 * MB), hashHint: 'img_0001' },
        { relPath: 'Users/Dev/Pictures/Exports/Album_Cover_Art.jpg', size: Math.round(410 * MB), hashHint: 'img_0002' },
        { relPath: 'Users/Dev/Music/Masters/Session_04.wav', size: Math.round(1.2 * GB), hashHint: 'cc33dd44ee55ff66' },
        { relPath: 'Users/Dev/Music/Masters/Archive/Session_04_Copy.wav', size: Math.round(1.2 * GB), hashHint: 'cc33dd44ee55ff66' },
        { relPath: 'Users/Dev/Music/Library/Ambient_Mix.flac', size: Math.round(740 * MB), hashHint: 'aud_0002' },
        { relPath: 'Users/Dev/Documents/Exports/Telemetry_2025.csv', size: Math.round(640 * MB), hashHint: 'dd44ee55ff667788' },
        { relPath: 'Users/Dev/Documents/Specs/Architecture_Spec_v4.pdf', size: Math.round(320 * MB), hashHint: 'doc_0002' },
        { relPath: 'Users/Dev/Documents/Specs/Financial_Model_2025.xlsx', size: Math.round(180 * MB), hashHint: 'doc_0003' },

        // AppData caches
        { relPath: 'Users/Dev/AppData/Local/Temp/installer_bundle.msi', size: Math.round(1.7 * GB), hashHint: '778899aabbccddee' },
        { relPath: 'Users/Dev/AppData/Local/CrashDumps/memory.dmp', size: Math.round(2.9 * GB), hashHint: '8899aabbccddeeff' },
        { relPath: 'Users/Dev/AppData/Local/Discord/Cache/media_cache.db', size: Math.round(920 * MB), hashHint: 'appd_01' },
        { relPath: 'Users/Dev/AppData/Roaming/Code/User/workspaceStorage/state.vscdb', size: Math.round(540 * MB), hashHint: 'appd_02' },
        ...makeDenseCluster('Users/Dev/AppData/Local/Microsoft/Edge/UserData', 'pak', 30, 80 * MB, 'edge_u_'),

        // Program Files & Protected WindowsApps + Recycle Bin
        { relPath: 'Program Files/Adobe/Cache/media_cache_01.db', size: Math.round(5.4 * GB), hashHint: '99aabbccddeeff00' },
        { relPath: 'Program Files/Adobe/Premiere/AdobePremiere.exe', size: Math.round(1.2 * GB), hashHint: 'pf_001' },
        { relPath: 'Program Files/NVIDIA/Installer2/driver_pkg.exe', size: Math.round(1.8 * GB), hashHint: 'aa11bb22cc33dd44' },
        { relPath: 'Program Files/Microsoft/EdgeCore/134.0/msedge.dll', size: Math.round(2.85 * GB), hashHint: 'pf_002' },
        { relPath: 'Program Files/Microsoft/EdgeWebView/Application/msedgewebview2.exe', size: Math.round(2.28 * GB), hashHint: 'pf_003' },
        { relPath: 'Program Files/WindowsApps/Microsoft.DesktopAppInstaller/AppInstaller.msix', size: Math.round(2.6 * GB), hashHint: 'wa_001' },
        { relPath: 'Program Files/WindowsApps/Microsoft.GamingApp/XboxApp.exe', size: Math.round(1.95 * GB), hashHint: 'wa_002' },
        { relPath: '$Recycle.Bin/S-1-5-21-1001/Deleted_Archive_Old.7z', size: Math.round(3.6 * GB), hashHint: 'rb_001' },
      ],
    },
    {
      rootName: 'D:\\ (Media & Builds)',
      files: [
        { relPath: 'Footage/Documentary/A_Roll_ProRes.mov', size: Math.round(24.5 * GB), hashHint: 'ff00112233445566' },
        { relPath: 'Footage/Documentary/Backup/A_Roll_ProRes.mov', size: Math.round(24.5 * GB), hashHint: 'ff00112233445566' },
        { relPath: 'Footage/Documentary/Drone_4K_02.mp4', size: Math.round(9.2 * GB), hashHint: 'ee11223344556677' },
        { relPath: 'Audio/Stems/Master_Mix_24bit.wav', size: Math.round(3.4 * GB), hashHint: 'dd22334455667788' },
        { relPath: 'Audio/Stems/Master_Mix_24bit_copy.wav', size: Math.round(3.4 * GB), hashHint: 'dd22334455667788' },
        { relPath: 'Archives/Client_Delivery_Q4.7z', size: Math.round(12.1 * GB), hashHint: 'cc33445566778899' },
        { relPath: 'Builds/Windows/quota_symbols.pdb', size: Math.round(4.1 * GB), hashHint: 'bb44556677889900' },
        { relPath: 'Builds/Windows/quota_release.exe', size: Math.round(8.4 * MB), hashHint: 'aa55667788990011' },
        { relPath: 'Photos/Lightroom/Catalog_Previews.lrdata', size: Math.round(7.8 * GB), hashHint: '9966778899001122' },
        { relPath: 'Photos/Exports/Cover_Editorial.png', size: Math.round(520 * MB), hashHint: '8877889900112233' },
        { relPath: 'Datasets/Training/corpus_shards.sqlite', size: Math.round(6.4 * GB), hashHint: '7788990011223344' },
      ],
    },
  ];
  const volume = volumes[variant % volumes.length];
  const now = Date.now();
  return { ...volume, files: volume.files.map((file, index) => ({
    ...file, lastModifiedMs: now - (index % 7 + 1) * 90 * 86_400_000,
  })) };
}

function hasNamedChild(nodes: FsNode[], dirId: number, names: string[]): boolean {
  const dir = nodes[dirId];
  if (!dir) return false;
  return dir.children.some((cid) => {
    const child = nodes[cid];
    if (!child) return false;
    const lower = child.name.toLowerCase();
    return names.some((n) => lower === n);
  });
}

function isCleanupAllowed(relPath: string, allowInstallCache = false): boolean {
  if (isProtectedSystemPath(relPath)) return false;
  const parts = relPath.split(/[\\/]+/).filter(Boolean);
  const blocked = new Set([
    'windows',
    'program files',
    'program files (x86)',
    'programdata',
    '$recycle.bin',
    'system volume information',
    '.git',
    '.svn',
    '.hg',
  ]);
  return !parts.some((p) => {
    const name = p.toLowerCase();
    return blocked.has(name) && !(allowInstallCache && ["program files", "program files (x86)"].includes(name));
  });
}

function ancestorNamed(nodes: FsNode[], id: number, name: string): boolean {
  let current: number | null = id;
  while (current !== null) {
    const node: FsNode | undefined = nodes[current];
    if (!node) break;
    if (node.name.toLowerCase() === name.toLowerCase()) return true;
    current = node.parent;
  }
  return false;
}

function numberedCopyBase(name: string): string | null {
  const dot = name.lastIndexOf('.');
  const stem = dot > 0 ? name.slice(0, dot) : name;
  const ext = dot > 0 ? name.slice(dot + 1) : '';
  if (!stem.endsWith(')')) return null;
  const inner = stem.slice(0, -1);
  const open = inner.lastIndexOf(' (');
  if (open <= 0) return null;
  const base = inner.slice(0, open);
  const count = inner.slice(open + 2);
  if (!base || !count || !/^\d+$/.test(count)) return null;
  return (ext ? `${base}.${ext}` : base).toLowerCase();
}

export function findCleanupCandidates(
  report: ScanReport,
  kind: CleanupKind,
  minMb: number,
  minDays: number
): CleanupResult {
  const nodes = report.nodes;
  const minBytes = Math.max(0, minMb) * 1024 * 1024;
  const cutoffMs = Date.now() - Math.max(1, minDays) * 86_400_000;
  const rows: CleanupRow[] = [];
  let bytes = 0;
  let unreadable = 0;

  if (kind === 'empty') {
    for (let id = 1; id < nodes.length; id++) {
      const n = nodes[id];
      if (!n || !n.isDir || n.children.length > 0) continue;
      const rel = getNodeRelPath(nodes, id);
      if (!isCleanupAllowed(report.rootName + "/" + rel) || isProtectedSystemPath(rel)) continue;
      rows.push({ id, reason: 'Empty folder' });
    }
    return { rows, bytes: 0, unreadable: 0 };
  }

  if (kind === 'similar') {
    const byDir = new Map<string, number[]>();
    for (const fid of report.largestFiles) {
      const n = nodes[fid];
      if (!n || n.parent === null || n.size < minBytes) continue;
      const rel = getNodeRelPath(nodes, fid);
      if (!isCleanupAllowed(report.rootName + "/" + rel) || isProtectedSystemPath(rel)) continue;
      const lowerName = n.name.toLowerCase();
      const base = numberedCopyBase(n.name) ?? lowerName;
      const key = `${n.parent}:${base}`;
      const arr = byDir.get(key) || [];
      arr.push(fid);
      byDir.set(key, arr);
    }
    for (const ids of byDir.values()) {
      if (ids.length < 2) continue;
      ids.sort((a, b) => nodes[a].name.length - nodes[b].name.length);
      for (let i = 1; i < ids.length; i++) {
        const fid = ids[i];
        rows.push({ id: fid, reason: 'Numbered copy / similar name' });
        bytes += nodes[fid].size;
      }
    }
    rows.sort((a, b) => nodes[b.id].size - nodes[a.id].size);
    return { rows, bytes, unreadable: 0 };
  }

  if (kind === 'old') {
    for (const fid of report.largestFiles) {
      const n = nodes[fid];
      if (!n || n.parent === null || n.size < minBytes) continue;
      const rel = getNodeRelPath(nodes, fid);
      if (!isCleanupAllowed(report.rootName + "/" + rel) || isProtectedSystemPath(rel)) continue;
      const mtime = n.lastModifiedMs;
      if (mtime !== undefined) {
        if (mtime > cutoffMs) continue;
        const ageDays = Math.floor((Date.now() - mtime) / 86_400_000);
        rows.push({ id: fid, reason: `Last modified ${ageDays}d ago` });
        bytes += n.size;
      } else {
        unreadable++;
      }
    }
    return { rows, bytes, unreadable };
  }

  const covered = new Set<number>();
  const isCovered = (id: number): boolean => {
    let p = nodes[id]?.parent ?? null;
    while (p !== null) {
      if (covered.has(p)) return true;
      p = nodes[p]?.parent ?? null;
    }
    return false;
  };

  for (let id = 1; id < nodes.length; id++) {
    const n = nodes[id];
    if (!n || n.parent === null || isCovered(id)) continue;
    const rel = getNodeRelPath(nodes, id);
    const steamCache = kind === "caches" && n.isDir && nodes[n.parent]?.name.toLowerCase() === "steamapps"
      && ancestorNamed(nodes, n.parent, "Steam") && ["shadercache", "downloading"].includes(n.name.toLowerCase());
    if (!isCleanupAllowed(report.rootName + "/" + rel, steamCache) || isProtectedSystemPath(rel)) continue;
    if (n.size < minBytes) continue;
    const name = n.name.toLowerCase();
    const parentName = nodes[n.parent]?.name.toLowerCase() ?? '';
    let reason: string | null = null;

    if (kind === 'developer') {
      if (!n.isDir) continue;
      if (name === 'node_modules') reason = 'Installed Node dependencies';
      else if (
        name === '.gradle' &&
        hasNamedChild(nodes, n.parent, ['gradlew', 'build.gradle', 'build.gradle.kts', 'settings.gradle', 'settings.gradle.kts'])
      ) {
        reason = 'Gradle project cache';
      } else if (name === 'caches' && parentName === '.gradle') reason = 'Gradle dependency cache';
      else if (name === 'target' && hasNamedChild(nodes, n.parent, ['cargo.toml'])) reason = 'Rust build artifacts';
      else if (name === 'target' && hasNamedChild(nodes, n.parent, ['pom.xml'])) reason = 'Maven build output';
      else if (['dist', '.turbo', '.nuxt', '.svelte-kit'].includes(name) && hasNamedChild(nodes, n.parent, ['package.json'])) reason = 'JavaScript build output';
      else if (name === '_cacache' && ['.npm', 'npm-cache'].includes(parentName)) reason = 'npm package cache';
      else if (name === 'cache' && parentName === 'registry' && ancestorNamed(nodes, n.parent, '.cargo')) reason = 'Cargo package cache';
      else if (['build', 'cmake-build-debug', 'cmake-build-release'].includes(name) && hasNamedChild(nodes, n.parent, ['cmakelists.txt'])) reason = 'CMake build output';
      else if (name === 'build' && hasNamedChild(nodes, n.parent, ['build.gradle', 'build.gradle.kts'])) reason = 'Gradle build artifacts';
      else if (name === '.next' && hasNamedChild(nodes, n.parent, ['package.json'])) reason = 'Next.js build output';
      else if (name === '__pycache__' || name === '.pytest_cache' || name === '.mypy_cache' || name === '.ruff_cache') reason = 'Python cache';
    } else if (kind === 'downloads') {
      if (!n.isDir && ancestorNamed(nodes, n.parent, 'Downloads')) reason = 'Downloaded file; review before deleting';
    } else if (kind === 'backups') {
      if (!n.isDir && ['bak', 'backup', 'old', 'orig', 'bkp'].includes(n.ext)) reason = 'Backup or older copy; review';
      else if (!n.isDir && ['zip', '7z', 'rar', 'tar', 'gz', 'iso', 'img'].includes(n.ext)) reason = 'Archive or disk image; review';
    } else if (kind === 'caches') {
      if (n.isDir && ['cache', 'code cache', 'gpucache', 'shadercache', 'dawncache', 'grshadercache', 'd3dscache'].includes(name)
          && (ancestorNamed(nodes, n.parent, 'AppData') || ancestorNamed(nodes, n.parent, 'steamapps'))) reason = 'Application or game cache';
      else if (n.isDir && name === 'downloading' && parentName === 'steamapps') reason = 'Steam download staging; review';
      else if (n.isDir && name === 'webcache' && ancestorNamed(nodes, n.parent, 'AppData')) reason = 'Application web cache';
    } else if (kind === 'logs') {
      if (!n.isDir && (['log', 'dmp', 'mdmp', 'etl'].includes(n.ext) ||
          (['logs', 'crashreports', 'crash-reports'].includes(parentName) && ['txt', 'json', 'gz'].includes(n.ext)))) reason = 'Log or diagnostic report; review';
    } else {
      if (n.isDir) {
        if ((name === 'cache' || name === 'code cache' || name === 'gpucache') && (parentName === 'default' || parentName === 'profile 1' || parentName === 'electron' || parentName === 'discord')) {
          reason = 'Application cache';
        } else if (name === 'crashdumps' && parentName === 'local') {
          reason = 'Crash dumps';
        } else if (name === 'temp' && parentName === 'local') {
          reason = 'Temporary files';
        }
      } else {
        if (n.ext === 'dmp' || n.ext === 'mdmp') reason = 'Crash dump';
        else if (n.ext === 'tmp' || n.ext === 'temp') reason = 'Temporary file';
        else if (
          ancestorNamed(nodes, n.parent, 'Downloads') &&
          (n.ext === 'msi' || n.ext === 'msix' || (n.ext === 'exe' && (name.includes('setup') || name.includes('install'))))
        ) {
          reason = 'Downloaded installer';
        }
      }
    }

    if (reason) {
      rows.push({ id, reason });
      bytes += n.size;
      if (n.isDir) covered.add(id);
    }
  }

  rows.sort((a, b) => nodes[b.id].size - nodes[a.id].size);
  return { rows, bytes, unreadable: 0 };
}

export function filterDuplicatesByExclusions(
  report: ScanReport,
  excludedFolders: string[]
): { duplicates: DuplicateGroup[]; totalWastedBytes: number } {
  const normEx = excludedFolders
    .map((p) => p.replace(/\//g, '\\').toLowerCase().replace(/\\+$/, ''))
    .filter(Boolean);
  if (normEx.length === 0) {
    return { duplicates: report.duplicates, totalWastedBytes: report.totalWastedBytes };
  }
  const isExcluded = (rel: string): boolean => {
    const r = rel.replace(/\//g, '\\').toLowerCase();
    const rootNorm = report.rootName.replace(/\//g, '\\').toLowerCase().replace(/\\+$/, '');
    const withRoot = `${rootNorm}\\${r}`;
    return normEx.some((ex) => r === ex || r.startsWith(`${ex}\\`) || withRoot === ex || withRoot.startsWith(`${ex}\\`));
  };
  const duplicates: DuplicateGroup[] = [];
  let totalWastedBytes = 0;
  for (const g of report.duplicates) {
    const kept = g.nodeIds.filter((nid) => !isExcluded(getNodeRelPath(report.nodes, nid)));
    if (kept.length < 2) continue;
    const wasted = g.size * (kept.length - 1);
    totalWastedBytes += wasted;
    duplicates.push({ ...g, nodeIds: kept, wastedBytes: wasted });
  }
  duplicates.sort((a, b) => b.wastedBytes - a.wastedBytes);
  return { duplicates, totalWastedBytes };
}

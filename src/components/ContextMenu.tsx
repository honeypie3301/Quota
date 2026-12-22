import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { Check } from 'lucide-react';
import { clampMenuPosition } from '../contextMenuLayout';

export type ContextMenuEntry =
  | {
      type: 'separator';
      id: string;
    }
  | {
      type: 'item';
      id: string;
      label: string;
      hint?: string;
      checked?: boolean;
      disabled?: boolean;
      onSelect: () => void;
    };

interface ContextMenuProps {
  x: number;
  y: number;
  entries: ContextMenuEntry[];
  onClose: () => void;
}

export function ContextMenu({ x, y, entries, onClose }: ContextMenuProps) {
  const menuRef = useRef<HTMLDivElement>(null);
  const [activeIndex, setActiveIndex] = useState<number>(-1);

  useLayoutEffect(() => {
    const el = menuRef.current;
    if (!el) return;
    const rect = el.getBoundingClientRect();
    const { left, top } = clampMenuPosition(
      x,
      y,
      rect.width,
      rect.height,
      window.innerWidth,
      window.innerHeight,
      8
    );
    el.style.setProperty('--menu-x', `${left}px`);
    el.style.setProperty('--menu-y', `${top}px`);
  }, [x, y, entries]);

  useEffect(() => {
    setActiveIndex(-1);
    menuRef.current?.focus({ preventScroll: true });
  }, [x, y, entries]);

  useEffect(() => {
    const handlePointerDown = (e: PointerEvent) => {
      if (menuRef.current && !menuRef.current.contains(e.target as Node)) {
        onClose();
      }
    };
    const handleDismiss = () => onClose();
    window.addEventListener('pointerdown', handlePointerDown);
    window.addEventListener('blur', handleDismiss);
    window.addEventListener('resize', handleDismiss);
    window.addEventListener('scroll', handleDismiss, true);
    return () => {
      window.removeEventListener('pointerdown', handlePointerDown);
      window.removeEventListener('blur', handleDismiss);
      window.removeEventListener('resize', handleDismiss);
      window.removeEventListener('scroll', handleDismiss, true);
    };
  }, [onClose]);

  const enabledIndices = entries.reduce<number[]>((acc, entry, idx) => {
    if (entry.type === 'item' && !entry.disabled) acc.push(idx);
    return acc;
  }, []);

  const handleKeyDown = (e: React.KeyboardEvent<HTMLDivElement>) => {
    if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      onClose();
      return;
    }
    if (enabledIndices.length === 0) return;

    if (e.key === 'ArrowDown') {
      e.preventDefault();
      const pos = enabledIndices.indexOf(activeIndex);
      const nextPos = pos === -1 ? 0 : (pos + 1) % enabledIndices.length;
      setActiveIndex(enabledIndices[nextPos]);
      return;
    }
    if (e.key === 'ArrowUp') {
      e.preventDefault();
      const pos = enabledIndices.indexOf(activeIndex);
      const nextPos =
        pos === -1 ? enabledIndices.length - 1 : (pos - 1 + enabledIndices.length) % enabledIndices.length;
      setActiveIndex(enabledIndices[nextPos]);
      return;
    }
    if (e.key === 'Home') {
      e.preventDefault();
      setActiveIndex(enabledIndices[0]);
      return;
    }
    if (e.key === 'End') {
      e.preventDefault();
      setActiveIndex(enabledIndices[enabledIndices.length - 1]);
      return;
    }
    if (e.key === 'Enter' || e.key === ' ') {
      if (activeIndex >= 0) {
        const entry = entries[activeIndex];
        if (entry && entry.type === 'item' && !entry.disabled) {
          e.preventDefault();
          entry.onSelect();
          onClose();
        }
      }
    }
  };

  return (
    <div
      ref={menuRef}
      role="menu"
      tabIndex={-1}
      onKeyDown={handleKeyDown}
      onClick={(e) => e.stopPropagation()}
      onContextMenu={(e) => e.preventDefault()}
      onMouseLeave={() => setActiveIndex(-1)}
      className="no-print fixed left-[var(--menu-x)] top-[var(--menu-y)] z-50 min-w-[220px] max-w-[280px] border border-neutral-700 bg-black py-1 shadow-[0_12px_32px_rgba(0,0,0,0.85)] focus:outline-none select-none"
    >
      {entries.map((entry, idx) => {
        if (entry.type === 'separator') {
          return <div key={entry.id} role="separator" className="my-1 h-px bg-neutral-800" />;
        }
        const disabled = Boolean(entry.disabled);
        const isActive = !disabled && activeIndex === idx;
        return (
          <button
            key={entry.id}
            type="button"
            role="menuitem"
            aria-checked={entry.checked}
            disabled={disabled}
            onMouseEnter={() => {
              if (!disabled) setActiveIndex(idx);
            }}
            onClick={() => {
              if (disabled) return;
              entry.onSelect();
              onClose();
            }}
            className={`w-full px-3 py-1.5 text-left text-xs flex items-center justify-between gap-4 transition-colors ${
              disabled
                ? 'text-neutral-600 cursor-not-allowed'
                : isActive
                  ? 'bg-white text-black cursor-pointer'
                  : 'bg-black text-neutral-200 hover:bg-white hover:text-black cursor-pointer'
            }`}
          >
            <span className="flex items-center gap-2 min-w-0 truncate">
              <span className="w-3 shrink-0 flex items-center justify-center">
                {entry.checked ? <Check className="w-3 h-3" strokeWidth={2.5} /> : null}
              </span>
              <span className="truncate">{entry.label}</span>
            </span>
            {entry.hint && (
              <span
                className={`font-mono text-[10px] shrink-0 ${
                  disabled || isActive ? 'text-neutral-700' : 'text-neutral-500'
                }`}
              >
                {entry.hint}
              </span>
            )}
          </button>
        );
      })}
    </div>
  );
}

import { useEffect, useId, useRef, useState } from 'react';
import { Check, ChevronDown } from 'lucide-react';

interface SharpCheckboxProps {
  checked: boolean;
  onChange: (checked: boolean) => void;
  label?: string;
  title?: string;
  ariaLabel?: string;
  disabled?: boolean;
  variant?: 'inline' | 'bordered';
  size?: 'sm' | 'md';
  className?: string;
}

export function SharpCheckbox({
  checked,
  onChange,
  label,
  title,
  ariaLabel,
  disabled = false,
  variant = 'inline',
  size = 'sm',
  className = '',
}: SharpCheckboxProps) {
  const boxSize = size === 'md' ? 'w-4 h-4' : 'w-3.5 h-3.5';
  const tickSize = size === 'md' ? 'w-3 h-3' : 'w-2.5 h-2.5';

  const box = (
    <span
      className={`${boxSize} shrink-0 border flex items-center justify-center transition-colors ${
        checked
          ? 'border-white bg-white text-black'
          : 'border-neutral-600 bg-black group-hover:border-neutral-300'
      }`}
    >
      {checked && <Check className={tickSize} strokeWidth={3} />}
    </span>
  );

  if (variant === 'bordered') {
    return (
      <button
        type="button"
        role="checkbox"
        aria-checked={checked}
        aria-label={ariaLabel ?? label}
        title={title}
        disabled={disabled}
        onClick={() => onChange(!checked)}
        className={`group flex items-center gap-2 border px-2.5 py-1 text-xs cursor-pointer transition-colors disabled:opacity-40 disabled:cursor-not-allowed ${
          checked
            ? 'border-white bg-black text-white'
            : 'border-neutral-800 bg-black text-neutral-300 hover:border-neutral-500 hover:text-white'
        } ${className}`}
      >
        {box}
        {label && <span>{label}</span>}
      </button>
    );
  }

  return (
    <button
      type="button"
      role="checkbox"
      aria-checked={checked}
      aria-label={ariaLabel ?? label}
      title={title}
      disabled={disabled}
      onClick={(e) => {
        e.stopPropagation();
        onChange(!checked);
      }}
      className={`group inline-flex items-center gap-2 text-xs text-neutral-300 hover:text-white cursor-pointer select-none disabled:opacity-40 disabled:cursor-not-allowed ${className}`}
    >
      {box}
      {label && <span>{label}</span>}
    </button>
  );
}

export interface SharpSelectOption<T extends string = string> {
  value: T;
  label: string;
}

interface SharpSelectProps<T extends string = string> {
  value: T;
  options: SharpSelectOption<T>[];
  onChange: (value: T) => void;
  ariaLabel?: string;
  size?: 'sm' | 'md';
  placement?: 'down' | 'up';
  disabled?: boolean;
  className?: string;
}

export function SharpSelect<T extends string = string>({
  value,
  options,
  onChange,
  ariaLabel,
  size = 'sm',
  placement = 'down',
  disabled = false,
  className = '',
}: SharpSelectProps<T>) {
  const [open, setOpen] = useState(false);
  const [activeIndex, setActiveIndex] = useState(() =>
    Math.max(0, options.findIndex((opt) => opt.value === value)),
  );
  const rootRef = useRef<HTMLDivElement>(null);
  const listId = useId();

  useEffect(() => {
    const idx = options.findIndex((opt) => opt.value === value);
    if (idx >= 0) setActiveIndex(idx);
  }, [value, options]);

  useEffect(() => {
    if (!open) return;
    const onPointerDown = (e: PointerEvent) => {
      if (rootRef.current && !rootRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    };
    document.addEventListener('pointerdown', onPointerDown);
    return () => document.removeEventListener('pointerdown', onPointerDown);
  }, [open]);

  const current = options.find((opt) => opt.value === value) ?? options[0];

  const selectIndex = (index: number) => {
    const target = options[index];
    if (!target) return;
    onChange(target.value);
    setOpen(false);
  };

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (disabled) return;
    if (e.key === 'Escape') {
      setOpen(false);
      return;
    }
    if (e.key === 'ArrowDown') {
      e.preventDefault();
      if (!open) {
        setOpen(true);
      } else {
        setActiveIndex((prev) => (prev + 1) % options.length);
      }
      return;
    }
    if (e.key === 'ArrowUp') {
      e.preventDefault();
      if (!open) {
        setOpen(true);
      } else {
        setActiveIndex((prev) => (prev - 1 + options.length) % options.length);
      }
      return;
    }
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      if (!open) {
        setOpen(true);
      } else {
        selectIndex(activeIndex);
      }
    }
  };

  const heightCls = size === 'sm' ? 'h-[30px] px-2.5 text-xs' : 'h-8 px-3 text-xs';
  const menuPos = placement === 'up' ? 'bottom-full mb-1' : 'top-full mt-1';

  return (
    <div ref={rootRef} className={`relative inline-block ${className}`}>
      <button
        type="button"
        role="combobox"
        aria-expanded={open}
        aria-haspopup="listbox"
        aria-controls={listId}
        aria-label={ariaLabel}
        disabled={disabled}
        onClick={() => !disabled && setOpen((prev) => !prev)}
        onKeyDown={handleKeyDown}
        className={`w-full inline-flex items-center justify-between gap-2 bg-black text-white border transition-colors cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed whitespace-nowrap ${heightCls} ${
          open ? 'border-white' : 'border-neutral-800 hover:border-neutral-500'
        }`}
      >
        <span className="truncate">{current?.label ?? ''}</span>
        <ChevronDown
          className={`w-3.5 h-3.5 shrink-0 text-neutral-400 transition-transform duration-150 ${
            open ? 'rotate-180 text-white' : ''
          }`}
          strokeWidth={1.6}
        />
      </button>

      {open && (
        <ul
          id={listId}
          role="listbox"
          className={`absolute left-0 min-w-full w-max max-w-64 z-50 bg-black border border-neutral-700 py-1 ${menuPos}`}
        >
          {options.map((opt, idx) => {
            const selected = opt.value === value;
            const active = idx === activeIndex;
            return (
              <li
                key={opt.value}
                role="option"
                aria-selected={selected}
                onMouseEnter={() => setActiveIndex(idx)}
                onClick={() => selectIndex(idx)}
                className={`flex items-center justify-between gap-3 px-2.5 py-1.5 text-xs cursor-pointer transition-colors ${
                  selected
                    ? 'bg-neutral-900 text-white'
                    : active
                      ? 'bg-neutral-950 text-white'
                      : 'text-neutral-300'
                }`}
              >
                <span className="truncate">{opt.label}</span>
                {selected && <Check className="w-3 h-3 shrink-0 text-white" strokeWidth={2.5} />}
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}

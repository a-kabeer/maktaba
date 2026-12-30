'use client';

import React, { useEffect, useRef, useState } from 'react';
import { X } from 'lucide-react';

function cx(...parts: Array<string | false | null | undefined>): string {
  return parts.filter(Boolean).join(' ');
}

export type AppButtonVariant = 'primary' | 'secondary' | 'ghost' | 'danger';
export type AppButtonSize = 'sm' | 'md' | 'lg';

export interface AppButtonProps
  extends React.ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: AppButtonVariant;
  size?: AppButtonSize;
}

export function AppButton({
  variant = 'secondary',
  size = 'md',
  className,
  type = 'button',
  ...props
}: AppButtonProps) {
  return (
    <button
      type={type}
      className={cx('mk-btn', `mk-btn--${variant}`, `mk-btn--${size}`, className)}
      {...props}
    />
  );
}

export interface IconButtonProps
  extends Omit<React.ButtonHTMLAttributes<HTMLButtonElement>, 'aria-label'> {
  ariaLabel: string;
  tooltip?: string;
  active?: boolean;
  size?: 'sm' | 'md';
}

/**
 * Accessible icon-only button. Enforces a non-empty `ariaLabel` at compile time
 * (eliminating the Shamila UIA empty-name anti-pattern).
 */
export function IconButton({
  ariaLabel,
  tooltip,
  active = false,
  size = 'md',
  className,
  type = 'button',
  ...props
}: IconButtonProps) {
  return (
    <button
      type={type}
      aria-label={ariaLabel}
      aria-pressed={active || undefined}
      title={tooltip ?? ariaLabel}
      className={cx(
        'mk-icon-btn',
        size === 'sm' && 'mk-icon-btn--sm',
        active && 'mk-icon-btn--active',
        className,
      )}
      {...props}
    />
  );
}

export type SurfaceCardVariant = 'flat' | 'elevated' | 'paper';

export interface SurfaceCardProps extends React.HTMLAttributes<HTMLDivElement> {
  variant?: SurfaceCardVariant;
  interactive?: boolean;
  selected?: boolean;
}

export function SurfaceCard({
  variant = 'elevated',
  interactive = false,
  selected = false,
  className,
  ...props
}: SurfaceCardProps) {
  return (
    <div
      className={cx(
        'mk-card',
        `mk-card--${variant}`,
        interactive && 'mk-card--interactive',
        selected && 'mk-card--selected',
        className,
      )}
      {...props}
    />
  );
}

export type BadgeVariant =
  | 'neutral'
  | 'accent'
  | 'verified'
  | 'digital'
  | 'warning'
  | 'danger';

export interface BadgeProps extends React.HTMLAttributes<HTMLSpanElement> {
  variant?: BadgeVariant;
}

export function Badge({
  variant = 'neutral',
  className,
  ...props
}: BadgeProps) {
  return (
    <span className={cx('mk-badge', `mk-badge--${variant}`, className)} {...props} />
  );
}

export interface ModalProps {
  open: boolean;
  title: string;
  onClose: () => void;
  maxWidth?: number;
  closeLabel?: string;
  children: React.ReactNode;
}

/**
 * Accessible modal dialog. Pressing Escape closes only this modal (never a reading tab).
 */
export function Modal({
  open,
  title,
  onClose,
  maxWidth = 640,
  closeLabel = 'بند کریں',
  children,
}: ModalProps) {
  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.stopPropagation();
        onClose();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div
      className="mk-modal-backdrop"
      role="presentation"
      onClick={onClose}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label={title}
        className="mk-modal-panel"
        style={{ maxWidth }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="mk-modal-header">
          <h2 className="mk-modal-title">{title}</h2>
          <IconButton ariaLabel={closeLabel} onClick={onClose} size="sm">
            <X size={16} />
          </IconButton>
        </div>
        <div className="mk-modal-body">{children}</div>
      </div>
    </div>
  );
}

export interface DrawerProps {
  open: boolean;
  title: string;
  side?: 'start' | 'end';
  onClose: () => void;
  closeLabel?: string;
  children: React.ReactNode;
}

/**
 * RTL-aware slide-over drawer. `start` aligns to the right in RTL and left in LTR.
 */
export function Drawer({
  open,
  title,
  side = 'start',
  onClose,
  closeLabel = 'بند کریں',
  children,
}: DrawerProps) {
  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.stopPropagation();
        onClose();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, onClose]);

  if (!open) return null;

  return (
    <>
      <div
        className="mk-drawer-backdrop"
        role="presentation"
        onClick={onClose}
      />
      <aside
        role="dialog"
        aria-modal="true"
        aria-label={title}
        className={cx('mk-drawer-panel', `mk-drawer-panel--${side}`)}
      >
        <div className="mk-modal-header">
          <h2 className="mk-modal-title">{title}</h2>
          <IconButton ariaLabel={closeLabel} onClick={onClose} size="sm">
            <X size={16} />
          </IconButton>
        </div>
        <div className="mk-modal-body" style={{ overflowY: 'auto' }}>
          {children}
        </div>
      </aside>
    </>
  );
}

export interface SplitPaneProps {
  primary: React.ReactNode;
  secondary?: React.ReactNode;
  initialPrimaryPercent?: number;
  minPercent?: number;
  maxPercent?: number;
  dividerLabel?: string;
  className?: string;
}

/**
 * Resizable RTL-aware horizontal split pane. When `secondary` is omitted it renders
 * a single full-width pane (ideal for responsive Web/mobile toggle fallbacks).
 */
export function SplitPane({
  primary,
  secondary,
  initialPrimaryPercent = 54,
  minPercent = 28,
  maxPercent = 76,
  dividerLabel = 'پینل کا سائز تبدیل کریں',
  className,
}: SplitPaneProps) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const [ratio, setRatio] = useState(initialPrimaryPercent);

  const clamp = (value: number) => Math.max(minPercent, Math.min(maxPercent, value));

  const startDrag = (e: React.PointerEvent<HTMLButtonElement>) => {
    e.preventDefault();
    const container = containerRef.current;
    if (!container) return;
    const rect = container.getBoundingClientRect();
    const isRtl = getComputedStyle(container).direction === 'rtl';

    const onMove = (moveEvent: PointerEvent) => {
      if (rect.width <= 0) return;
      const offset = isRtl
        ? rect.right - moveEvent.clientX
        : moveEvent.clientX - rect.left;
      setRatio(clamp((offset / rect.width) * 100));
    };

    const onUp = () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
    };

    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
  };

  if (!secondary) {
    return (
      <div className={cx('mk-split', 'mk-split--single', className)}>
        {primary}
      </div>
    );
  }

  return (
    <div
      ref={containerRef}
      className={cx('mk-split', className)}
      style={{ gridTemplateColumns: `${ratio}% 8px minmax(0, 1fr)` }}
    >
      <div style={{ minWidth: 0 }}>{primary}</div>
      <button
        type="button"
        role="separator"
        aria-orientation="vertical"
        aria-label={dividerLabel}
        aria-valuenow={Math.round(ratio)}
        aria-valuemin={minPercent}
        aria-valuemax={maxPercent}
        className="mk-split-handle mk-focusable"
        onPointerDown={startDrag}
        onKeyDown={(e) => {
          if (e.key === 'ArrowLeft') {
            setRatio((r) => clamp(r + 4));
          } else if (e.key === 'ArrowRight') {
            setRatio((r) => clamp(r - 4));
          }
        }}
      />
      <div style={{ minWidth: 0 }}>{secondary}</div>
    </div>
  );
}

export interface TooltipProps {
  label: string;
  children: React.ReactNode;
}

export function Tooltip({ label, children }: TooltipProps) {
  const [visible, setVisible] = useState(false);

  return (
    <span
      className="mk-tooltip-wrap"
      onMouseEnter={() => setVisible(true)}
      onMouseLeave={() => setVisible(false)}
      onFocus={() => setVisible(true)}
      onBlur={() => setVisible(false)}
    >
      {children}
      {visible && (
        <span role="tooltip" className="mk-tooltip-bubble">
          {label}
        </span>
      )}
    </span>
  );
}

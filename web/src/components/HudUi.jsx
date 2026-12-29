import React, { useState } from 'react';
import { useI18n } from '../i18n';
import { qrSvgPath } from '../qr';

export function QrCode({ value, className = '' }) {
  const qr = qrSvgPath(String(value || ''));
  if (!qr) return <div className="muted">QR: enlace demasiado largo</div>;
  return (
    <svg className={className} viewBox={qr.viewBox} role="img" aria-label="QR">
      <rect width="100%" height="100%" fill="#ffffff" />
      <path d={qr.path} fill="#06121b" shapeRendering="crispEdges" />
    </svg>
  );
}

export function Badge({ state, children }) {
  const cls = (() => {
    const s = String(state || '').toLowerCase();
    if (s === 'online' || s === 'active' || s === 'ok' || s === 'enabled' || s === 'succeeded') return 'badge-on';
    if (s === 'pending' || s === 'not_installed' || s === 'requested' || s === 'accepted') return 'badge-warn';
    return 'badge-off';
  })();
  return <span className={'badge ' + cls}>{children}</span>;
}

export function Meter({ label, used, total, format }) {
  const u = Number(used) || 0;
  const t = Number(total) || 0;
  const pct = t > 0 ? Math.min(100, Math.round((u / t) * 100)) : 0;
  const level = pct >= 90 ? 'bad' : pct >= 70 ? 'warn' : '';
  const fmt = format || ((v) => String(Math.round(v)));
  return (
    <div className="meter">
      <div className="meter-head">
        <span>{label}</span>
        <span>{t > 0 ? `${fmt(u)} / ${fmt(t)} · ${pct}%` : fmt(u)}</span>
      </div>
      <div className="meter-track">
        <div className={'meter-fill ' + level} style={{ width: `${Math.max(2, pct)}%` }} />
      </div>
    </div>
  );
}

export function CopyButton({ value, label }) {
  const { t } = useI18n();
  const [copied, setCopied] = useState(false);
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(String(value ?? ''));
      setCopied(true);
      setTimeout(() => setCopied(false), 1600);
    } catch { /* clipboard blocked */ }
  };
  return <button type="button" className="button button-secondary button-small" onClick={copy}>{copied ? t('copied') : (label || t('copy'))}</button>;
}

export function Modal({ title, onClose, children }) {
  const { t } = useI18n();
  return (
    <dialog open onCancel={(e) => { e.preventDefault(); onClose(); }}>
      <div className="section-heading">
        <h3>{title}</h3>
        <button type="button" className="button button-quiet button-small" onClick={onClose}>{t('close')}</button>
      </div>
      <div className="hud-line" />
      {children}
    </dialog>
  );
}

export function formatBytes(value) {
  const bytes = Number(value);
  if (!Number.isFinite(bytes) || bytes < 0) return '—';
  if (bytes === 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  const exponent = Math.min(Math.floor(Math.log(bytes) / Math.log(1024)), units.length - 1);
  return (bytes / Math.pow(1024, exponent)).toFixed(exponent >= 2 ? 1 : 0) + ' ' + units[exponent];
}

export function formatDate(value, lang = 'es') {
  if (!value) return '—';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '—';
  return new Intl.DateTimeFormat(lang, { dateStyle: 'medium', timeStyle: 'short' }).format(date);
}

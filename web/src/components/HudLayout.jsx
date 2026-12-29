import React, { useEffect, useState } from 'react';
import { Link, NavLink, useNavigate } from 'react-router-dom';
import { useI18n } from '../i18n';

function Clock() {
  const [now, setNow] = useState(() => new Date().toLocaleTimeString());
  useEffect(() => {
    const id = setInterval(() => setNow(new Date().toLocaleTimeString()), 1000);
    return () => clearInterval(id);
  }, []);
  return <span className="hud-clock">{now}</span>;
}

export default function HudLayout({ children }) {
  const { t, lang, setLang, theme, toggleTheme } = useI18n();
  const navigate = useNavigate();
  const logout = async () => {
    try { await window.SocksDeckAuth?.logout?.(); } catch { /* ignore */ }
    navigate('/');
    window.location.reload();
  };

  return (
    <>
      <nav className="navbar">
        <Link to="/dashboard" className="navbar-brand">
          <span className="brand-mark">SD</span>
          <span>
            <span className="brand-title">{t('brand')}</span>
            <span className="brand-sub">{t('tagline')}</span>
          </span>
        </Link>
        <ul>
          <li><NavLink to="/dashboard" className={({ isActive }) => isActive ? 'active' : ''}>{t('nav_dashboard')}</NavLink></li>
          <li><NavLink to="/users" className={({ isActive }) => isActive ? 'active' : ''}>{t('nav_users')}</NavLink></li>
          <li><NavLink to="/quota" className={({ isActive }) => isActive ? 'active' : ''}>{t('nav_quota')}</NavLink></li>
          <li><NavLink to="/access" className={({ isActive }) => isActive ? 'active' : ''}>{t('nav_access')}</NavLink></li>
        </ul>
        <div className="nav-controls">
          <span className="hud-live">HUD</span>
          <Clock />
          <select aria-label={t('language')} className="hud-select" value={lang} onChange={(e) => setLang(e.target.value)}>
            <option value="es">ES</option>
            <option value="en">EN</option>
            <option value="pt">PT</option>
          </select>
          <button type="button" className="button button-quiet button-small" onClick={toggleTheme}>
            {theme === 'dark' ? t('theme_light') : t('theme_dark')}
          </button>
          <button type="button" className="button button-danger button-small" onClick={logout}>{t('logout')}</button>
        </div>
      </nav>
      <main className="main">{children}</main>
      <div className="footer-hud">
        <span>SocksDeck ADM · Joel DLC / KodexDev</span>
        <span>{t('tagline')} · {lang.toUpperCase()}</span>
      </div>
    </>
  );
}

# SocksDeck ADM: automatic menu for interactive root SSH login.
# This file is sourced by login shells; it must never affect non-interactive
# commands, file-transfer sessions, local consoles, or non-root accounts.
case $- in *i*) ;; *) return 0 2>/dev/null || exit 0 ;; esac
[ -n "${SSH_CONNECTION:-}" ] || return 0 2>/dev/null || exit 0
[ "${EUID:-$(id -u)}" -eq 0 ] || return 0 2>/dev/null || exit 0
[ "${SOCKSDECK_NO_AUTO_MENU:-0}" != 1 ] || return 0 2>/dev/null || exit 0
[ "${SOCKSDECK_ADM_AUTO_MENU_SHOWN:-0}" != 1 ] || return 0 2>/dev/null || exit 0
[ -f /etc/socksdeck/ssh-menu.enabled ] || return 0 2>/dev/null || exit 0
[ -x /usr/local/sbin/socksdeck-adm ] || return 0 2>/dev/null || exit 0

export SOCKSDECK_ADM_AUTO_MENU_SHOWN=1
/usr/local/sbin/socksdeck-adm

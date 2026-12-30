# SocksDeck ADM — Perfil para /etc/profile.d/socksdeck.sh
# Carga el autocompletado del CLI. El menú automático en SSH lo instala
# /etc/profile.d/socksdeck-adm.sh (install-ssh-menu.sh) para evitar dobles disparos.

if [ -n "${BASH_VERSION:-}" ] && [[ $- == *i* ]] && [ -f /opt/socksdeck/scripts/socksdeck-completion.bash ]; then
  . /opt/socksdeck/scripts/socksdeck-completion.bash
fi
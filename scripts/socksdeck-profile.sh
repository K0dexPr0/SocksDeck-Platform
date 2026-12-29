# SocksDeck ADM — Perfil para /etc/profile.d/socksdeck.sh
# Carga el autocompletado del CLI y activa el menú automático en SSH.

# ── Autocompletado ──
if [ -n "${BASH_VERSION:-}" ] && [[ $- == *i* ]] && [ -f /opt/socksdeck/scripts/socksdeck-completion.bash ]; then
  . /opt/socksdeck/scripts/socksdeck-completion.bash
fi

# ── Menú automático en SSH (si está habilitado) ──
if [ -n "${BASH_VERSION:-}" ] && [[ $- == *i* ]]; then
  # Solo en sesiones SSH interactivas
  if [ -n "${SSH_CONNECTION:-}" ] || [ -n "${SSH_CLIENT:-}" ]; then
    # No activar para SCP, SFTP, RSYNC
    case "${SSH_ORIGINAL_COMMAND:-}" in
      scp|sftp|rsync|git*) ;;
      *)
        if [ -z "${SOCKSDECK_SKIP_ADM:-}" ] && [ -x /usr/bin/socksdeck ]; then
          # Mostrar el menú solo si está habilitado
          if [ -f /etc/socksdeck/ssh-adm-auto ]; then
            local enabled
            enabled="$(head -n 1 /etc/socksdeck/ssh-adm-auto 2>/dev/null || echo '1')"
            if [ "$enabled" = "1" ]; then
              /usr/bin/socksdeck
            fi
          fi
        fi
        ;;
    esac
  fi
fi
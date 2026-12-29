# SocksDeck ADM — Autocompletado para bash.
_socksdeck_completions() {
  local cur prev opts
  COMPREPLY=()
  cur="${COMP_WORDS[COMP_CWORD]}"
  prev="${COMP_WORDS[COMP_CWORD-1]}"
  opts="install apply upgrade start stop restart status uninstall admin reset-password menu help"

  # Si hay un comando previo, ofrecer --flags
  case "$prev" in
    install|upgrade)
      COMPREPLY=( $(compgen -W "--domain --profile --force --non-interactive --help" -- "$cur") )
      return 0
      ;;
    apply)
      COMPREPLY=( $(compgen -W "--non-interactive --help" -- "$cur") )
      return 0
      ;;
    start|stop|restart)
      COMPREPLY=( $(compgen -W "socksdeck-api caddy postgresql socksdeck-3proxy socksdeck-xray socksdeck-sing-box" -- "$cur") )
      return 0
      ;;
  esac

  # Primer nivel: comandos
  if [[ "$COMP_CWORD" -eq 1 ]]; then
    COMPREPLY=( $(compgen -W "$opts" -- "$cur") )
    return 0
  fi
}

complete -F _socksdeck_completions socksdeck
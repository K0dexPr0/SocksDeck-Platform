#!/usr/bin/env bash
# socksdeck-i18n.sh — Diccionarios ES/EN/PT y helpers HUD de SocksDeck.
# Fuente: instalador (SCRIPT_DIR/lib/) y menú instalado
# (/usr/local/share/socksdeck-menu/socksdeck-i18n.sh).
# Solo se conservan en su forma original siglas y nombres propios:
# SSH, VMESS, VLESS, TROJAN, NGINX, XRAY, STUNNEL, DROPBEAR, SSH-WS,
# API, CLOUDFLARE, NS, RAM, SWAP, IP VPS, OVPN, CPU, SocksDeck,
# Joel DLC/KodexDev, VIP-Autoscript y Métodos (nombre del módulo).

declare -A SD_I18N_ES=(
  [access_terminal]="TERMINAL DE ACCESO"
  [system_word]="SISTEMA"
  [installer_title]="SocksDeck ADM · instalador standalone"
  [preview_word]="vista previa"
  [no_available]="no disponible"
  [query_failed]="Fallo al consultar"
  [os_label]="Sistema operativo"
  [domain_label]="Dominio"
  [disk_label]="Disco"
  [reboot_label]="Reinicio"
  [uptime_label]="Tiempo activo"
  [load_label]="Carga promedio"
  [developer_label]="Desarrollador"
  [main_menu_title]="MENÚ PRINCIPAL (01-14, con cero inicial)"
  [direct_title]="ACCESOS DIRECTOS (1-9, sin cero inicial)"
  [help_line]="01-14 menú · 1-9 directos · 05=Configuración · 5=Métodos · 0 Salir"
  [menu_word]="Menú"
  [exit_label]="Salir"
  [version_label]="Versión"
  [user_label]="Usuario"
  [expires_label]="Expira en"
  [last_update]="última actualización"
  [not_registered]="Sin registrar"
  [no_expiry]="Sin caducidad"
  [expires_days]="%s días"
  [expired_days]="Venció hace %s días"
  [active]="Activo"
  [inactive]="Inactivo"
  [settings_label]="Configuración"
  [test_label]="Prueba"
  [backup_label]="Respaldo"
  [add_domain_label]="Agregar dominio"
  [domain_agents_label]="Dominio / CLOUDFLARE / NS"
  [running_label]="En ejecución"
  [ws_port_label]="Puerto WS (OVPN)"
  [install_bot_label]="Instalar bot"
  [bandwidth_label]="Ancho de banda"
  [theme_label]="Tema del menú"
  [update_script_label]="Actualizar script"
  [language_label]="Idioma"
  [theme_neon]="verde neón"
  [theme_blue]="azul"
  [theme_green]="verde"
  [theme_amber]="ámbar"
  [theme_red]="rojo"
  [theme_mono]="monocromo"
  [domain_prompt]="Dominio DNS público del panel (vacío = detectar IP pública y servir por IP:puerto): "
  [adm_key_prompt]="Clave de licencia ADM opcional (vacío = modo gratuito): "
  [key_required]="Se requiere una clave de licencia ADM válida."
  [key_invalid]="Formato de clave inválido. Usa ADM-XXXX-XXXX-XXXX (A-Z, 0-9)."
  [profile_prompt]="Perfil de protocolos [1=full 3proxy+Xray+sing-box, 2=lite solo 3proxy] (full): "
  [socks_port_prompt]="Puerto SOCKS5 [%s]: "
  [http_port_prompt]="Puerto HTTP CONNECT [%s]: "
  [panel_port_prompt]="Puerto del panel web [%s]: "
  [xray_port_prompt]="Puerto Xray VLESS/REALITY [%s]: "
  [ss_port_prompt]="Puerto Shadowsocks 2022 [%s]: "
  [port_invalid]="Puerto inválido. Usa un entero entre 1024 y 65535, distinto de 80/443/5080/5432."
  [port_duplicate]="Los puertos elegidos deben ser distintos entre sí."
  [step_platform]="Detectando plataforma y arquitectura"
  [step_resources]="Verificando recursos del host"
  [step_ports]="Verificando disponibilidad de puertos"
  [step_apt_update]="Actualizando repositorios APT"
  [step_dependencies]="Instalando dependencias base (PostgreSQL, curl, openssl)"
  [step_deps_core]="Instalando herramientas del sistema (curl, jq, qrencode, DNS, red)"
  [step_deps_build]="Instalando toolchain de compilación y Python"
  [step_deps_db]="Instalando PostgreSQL y cliente TLS"
  [post_install_checks]="Verificando estado final de los servicios"
  [service_on]="EN LÍNEA"
  [service_off]="DETENIDO"
  [backup_ready]="Respaldo automático diario instalado (retención 7 días)"
  [step_license]="Validando licencia ADM contra la oficina de licencias"
  [step_caddy]="Instalando Caddy (HTTPS)"
  [step_3proxy]="Instalando 3proxy (BLAKE2b-crypt)"
  [step_postgresql]="Configurando PostgreSQL local con TLS"
  [step_migrations]="Aplicando migraciones 001-016"
  [step_deploy_api]="Desplegando API/panel (despliegue atómico)"
  [step_panel]="Instalando panel ADM y módulo de métodos"
  [ok_platform]="Plataforma validada: %s"
  [ok_resources]="Recursos del host verificados"
  [ok_ports]="Puertos disponibles"
  [resource_warning]="Advertencia: los recursos del host no cumplen las recomendaciones mínimas. ¿Continuar de todas formas?"
  [resource_continue_prompt]="continuar"
  [port_conflict_detected]="Conflicto de puertos: algunos puertos ya están en uso. Elija una opción abajo."
  [port_conflict_continue]="¿Continuar a pesar de los puertos ocupados?"
  [port_will_continue]="Continuando con los puertos indicados."
  [ok_dependencies]="Dependencias base instaladas"
  [ok_license]="Licencia ADM activada para %s"
  [ok_caddy]="Caddy instalado"
  [ok_3proxy]="3proxy instalado"
  [ok_migrations]="Migraciones aplicadas"
  [ok_api]="API/panel desplegado"
  [ok_panel]="Panel ADM y módulo de métodos instalados"
  [uninstall_title]="Desinstalar SocksDeck"
  [uninstall_summary]="Se eliminará únicamente lo creado por SocksDeck:"
  [uninstall_services]="Servicios:"
  [uninstall_files]="Ficheros y configuración:"
  [uninstall_none]="(ninguno presente)"
  [uninstall_preview_note]="Modo prueba: no se ha borrado nada."
  [uninstall_confirm_word]="BORRAR"
  [uninstall_confirm_prompt]="Escribe la palabra de confirmación para continuar"
  [uninstall_cancelled]="Operación cancelada."
  [uninstall_done]="VPS limpia: SocksDeck desinstalado."
  [uninstall_failed]="Elementos con fallo (revisa el informe):"
  [uninstall_removed]="Eliminado:"
  [uninstall_db]="Base de datos socksdeck y rol socksdeck_api"
  [task_failed]="falló"
  [done_word]="completado"
  [preview_mode]="MODO PRUEBA (sin cambios)"
  [preview_note]="solo exploración: las acciones que modifican el sistema están bloqueadas"
  [preview_menu_hint]="Vista previa: explora el menú con «socksdeck-adm --preview»; no se modifica nada."
  [back_label]="Volver"
)

declare -A SD_I18N_EN=(
  [access_terminal]="ACCESS TERMINAL"
  [system_word]="SYSTEM"
  [installer_title]="SocksDeck ADM · standalone installer"
  [preview_word]="preview"
  [no_available]="not available"
  [query_failed]="Query failed"
  [os_label]="Operating system"
  [domain_label]="Domain"
  [disk_label]="Disk"
  [reboot_label]="Reboot"
  [uptime_label]="Uptime"
  [load_label]="Average load"
  [developer_label]="Developer"
  [main_menu_title]="MAIN MENU (01-14, with leading zero)"
  [direct_title]="DIRECT SHORTCUTS (1-9, no leading zero)"
  [help_line]="01-14 menu · 1-9 shortcuts · 05=Settings · 5=Métodos · 0 Exit"
  [menu_word]="Menu"
  [exit_label]="Exit"
  [version_label]="Version"
  [user_label]="User"
  [expires_label]="Expires in"
  [last_update]="last update"
  [not_registered]="Not registered"
  [no_expiry]="No expiry"
  [expires_days]="%s days"
  [expired_days]="Expired %s days ago"
  [active]="Active"
  [inactive]="Inactive"
  [settings_label]="Settings"
  [test_label]="Test"
  [backup_label]="Backup"
  [add_domain_label]="Add domain"
  [domain_agents_label]="Domain / CLOUDFLARE / NS"
  [running_label]="Running"
  [ws_port_label]="WS Port (OVPN)"
  [install_bot_label]="Install bot"
  [bandwidth_label]="Bandwidth"
  [theme_label]="Menu theme"
  [update_script_label]="Update script"
  [language_label]="Language"
  [theme_neon]="neon green"
  [theme_blue]="blue"
  [theme_green]="green"
  [theme_amber]="amber"
  [theme_red]="red"
  [theme_mono]="monochrome"
  [domain_prompt]="Public DNS domain for the panel (empty = auto-detect public IP and serve on IP:port): "
  [adm_key_prompt]="Optional ADM license key (empty = free mode): "
  [key_required]="A valid ADM license key is required."
  [key_invalid]="Invalid key format. Use ADM-XXXX-XXXX-XXXX (A-Z, 0-9)."
  [profile_prompt]="Protocol profile [1=full 3proxy+Xray+sing-box, 2=lite 3proxy only] (full): "
  [socks_port_prompt]="SOCKS5 port [%s]: "
  [http_port_prompt]="HTTP CONNECT port [%s]: "
  [panel_port_prompt]="Web panel port [%s]: "
  [xray_port_prompt]="Xray VLESS/REALITY port [%s]: "
  [ss_port_prompt]="Shadowsocks 2022 port [%s]: "
  [port_invalid]="Invalid port. Use an integer between 1024 and 65535, not 80/443/5080/5432."
  [port_duplicate]="Chosen ports must be distinct."
  [step_platform]="Detecting platform and architecture"
  [step_resources]="Checking host resources"
  [step_ports]="Checking port availability"
  [step_apt_update]="Updating APT repositories"
  [step_dependencies]="Installing base dependencies (PostgreSQL, curl, openssl)"
  [step_deps_core]="Installing system tools (curl, jq, qrencode, DNS, network)"
  [step_deps_build]="Installing build toolchain and Python"
  [step_deps_db]="Installing PostgreSQL and TLS client"
  [post_install_checks]="Checking final service status"
  [service_on]="ONLINE"
  [service_off]="STOPPED"
  [backup_ready]="Daily automatic backup installed (7-day retention)"
  [step_license]="Validating ADM license against the license office"
  [step_caddy]="Installing Caddy (HTTPS)"
  [step_3proxy]="Installing 3proxy (BLAKE2b-crypt)"
  [step_postgresql]="Configuring local PostgreSQL with TLS"
  [step_migrations]="Applying migrations 001-016"
  [step_deploy_api]="Deploying API/panel (atomic deployment)"
  [step_panel]="Installing ADM panel and methods module"
  [ok_platform]="Platform validated: %s"
  [ok_resources]="Host resources verified"
  [ok_ports]="Ports available"
  [resource_warning]="Warning: host resources do not meet the minimum recommendations. Continue anyway?"
  [resource_continue_prompt]="continue"
  [port_conflict_detected]="Port conflict: some ports are already in use. Choose an option below."
  [port_conflict_continue]="Continue despite occupied ports?"
  [port_will_continue]="Continuing with the requested ports."
  [ok_dependencies]="Base dependencies installed"
  [ok_license]="ADM license activated for %s"
  [ok_caddy]="Caddy installed"
  [ok_3proxy]="3proxy installed"
  [ok_migrations]="Migrations applied"
  [ok_api]="API/panel deployed"
  [ok_panel]="ADM panel and methods module installed"
  [uninstall_title]="Uninstall SocksDeck"
  [uninstall_summary]="Only what SocksDeck created will be removed:"
  [uninstall_services]="Services:"
  [uninstall_files]="Files and configuration:"
  [uninstall_none]="(none present)"
  [uninstall_preview_note]="Preview mode: nothing was deleted."
  [uninstall_confirm_word]="DELETE"
  [uninstall_confirm_prompt]="Type the confirmation word to continue"
  [uninstall_cancelled]="Operation cancelled."
  [uninstall_done]="Clean VPS: SocksDeck uninstalled."
  [uninstall_failed]="Items that failed (see the report):"
  [uninstall_removed]="Removed:"
  [uninstall_db]="Database socksdeck and role socksdeck_api"
  [task_failed]="failed"
  [done_word]="done"
  [preview_mode]="PREVIEW MODE (no changes)"
  [preview_note]="exploration only: system-changing actions are blocked"
  [preview_menu_hint]="Preview: explore the menu with \"socksdeck-adm --preview\"; nothing is changed."
  [back_label]="Back"
)

declare -A SD_I18N_PT=(
  [access_terminal]="TERMINAL DE ACESSO"
  [system_word]="SISTEMA"
  [installer_title]="SocksDeck ADM · instalador autónomo"
  [preview_word]="pré-visualização"
  [no_available]="não disponível"
  [query_failed]="Falha na consulta"
  [os_label]="Sistema operacional"
  [domain_label]="Domínio"
  [disk_label]="Disco"
  [reboot_label]="Reinicialização"
  [uptime_label]="Tempo ativo"
  [load_label]="Carga média"
  [developer_label]="Desenvolvedor"
  [main_menu_title]="MENU PRINCIPAL (01-14, com zero inicial)"
  [direct_title]="ACESSOS DIRETOS (1-9, sem zero inicial)"
  [help_line]="01-14 menu · 1-9 diretos · 05=Configuração · 5=Métodos · 0 Sair"
  [menu_word]="Menu"
  [exit_label]="Sair"
  [version_label]="Versão"
  [user_label]="Usuário"
  [expires_label]="Expira em"
  [last_update]="última atualização"
  [not_registered]="Não registrado"
  [no_expiry]="Sem validade"
  [expires_days]="%s dias"
  [expired_days]="Expirou há %s dias"
  [active]="Ativo"
  [inactive]="Inativo"
  [settings_label]="Configuração"
  [test_label]="Teste"
  [backup_label]="Cópia de segurança"
  [add_domain_label]="Adicionar domínio"
  [domain_agents_label]="Domínio / CLOUDFLARE / NS"
  [running_label]="Em execução"
  [ws_port_label]="Porta WS (OVPN)"
  [install_bot_label]="Instalar bot"
  [bandwidth_label]="Largura de banda"
  [theme_label]="Tema do menu"
  [update_script_label]="Atualizar script"
  [language_label]="Idioma"
  [theme_neon]="verde néon"
  [theme_blue]="azul"
  [theme_green]="verde"
  [theme_amber]="âmbar"
  [theme_red]="vermelho"
  [theme_mono]="monocromático"
  [domain_prompt]="Domínio DNS público do painel (vazio = detectar IP público e servir em IP:porta): "
  [adm_key_prompt]="Chave de licença ADM opcional (vazio = modo gratuito): "
  [key_required]="É necessária uma chave de licença ADM válida."
  [key_invalid]="Formato de chave inválido. Use ADM-XXXX-XXXX-XXXX (A-Z, 0-9)."
  [profile_prompt]="Perfil de protocolos [1=full 3proxy+Xray+sing-box, 2=lite apenas 3proxy] (full): "
  [socks_port_prompt]="Porta SOCKS5 [%s]: "
  [http_port_prompt]="Porta HTTP CONNECT [%s]: "
  [panel_port_prompt]="Porta do painel web [%s]: "
  [xray_port_prompt]="Porta Xray VLESS/REALITY [%s]: "
  [ss_port_prompt]="Porta Shadowsocks 2022 [%s]: "
  [port_invalid]="Porta inválida. Use um inteiro entre 1024 e 65535, diferente de 80/443/5080/5432."
  [port_duplicate]="As portas escolhidas devem ser diferentes entre si."
  [step_platform]="Detectando plataforma e arquitetura"
  [step_resources]="Verificando recursos do host"
  [step_ports]="Verificando disponibilidade de portas"
  [step_apt_update]="Atualizando repositórios APT"
  [step_dependencies]="Instalando dependências base (PostgreSQL, curl, openssl)"
  [step_deps_core]="Instalando ferramentas do sistema (curl, jq, qrencode, DNS, rede)"
  [step_deps_build]="Instalando toolchain de compilação e Python"
  [step_deps_db]="Instalando PostgreSQL e cliente TLS"
  [post_install_checks]="Verificando estado final dos serviços"
  [service_on]="ONLINE"
  [service_off]="PARADO"
  [backup_ready]="Backup automático diário instalado (retenção de 7 dias)"
  [step_license]="Validando licença ADM na autoridade de licenças"
  [step_caddy]="Instalando Caddy (HTTPS)"
  [step_3proxy]="Instalando 3proxy (BLAKE2b-crypt)"
  [step_postgresql]="Configurando PostgreSQL local com TLS"
  [step_migrations]="Aplicando migrações 001-016"
  [step_deploy_api]="Implantando API/painel (implantação atômica)"
  [step_panel]="Instalando painel ADM e módulo de métodos"
  [ok_platform]="Plataforma validada: %s"
  [ok_resources]="Recursos do host verificados"
  [ok_ports]="Portas disponíveis"
  [resource_warning]="Aviso: os recursos do host não cumprem as recomendações mínimas. Continuar mesmo assim?"
  [resource_continue_prompt]="continuar"
  [port_conflict_detected]="Conflito de portas: algumas portas já estão em uso. Escolha uma opção abaixo."
  [port_conflict_continue]="Continuar mesmo com portas ocupadas?"
  [port_will_continue]="Continuando com as portas indicadas."
  [ok_dependencies]="Dependências base instaladas"
  [ok_license]="Licença ADM ativada para %s"
  [ok_caddy]="Caddy instalado"
  [ok_3proxy]="3proxy instalado"
  [ok_migrations]="Migrações aplicadas"
  [ok_api]="API/painel implantado"
  [ok_panel]="Painel ADM e módulo de métodos instalados"
  [uninstall_title]="Desinstalar SocksDeck"
  [uninstall_summary]="Será removido apenas o que o SocksDeck criou:"
  [uninstall_services]="Serviços:"
  [uninstall_files]="Ficheiros e configuração:"
  [uninstall_none]="(nenhum presente)"
  [uninstall_preview_note]="Modo de pré-visualização: nada foi apagado."
  [uninstall_confirm_word]="APAGAR"
  [uninstall_confirm_prompt]="Digite a palavra de confirmação para continuar"
  [uninstall_cancelled]="Operação cancelada."
  [uninstall_done]="VPS limpa: SocksDeck desinstalado."
  [uninstall_failed]="Itens com falha (ver o relatório):"
  [uninstall_removed]="Removido:"
  [uninstall_db]="Banco de dados socksdeck e função socksdeck_api"
  [task_failed]="falhou"
  [done_word]="concluído"
  [preview_mode]="MODO DE PRÉ-VISUALIZAÇÃO (sem alterações)"
  [preview_note]="apenas exploração: ações que alteram o sistema estão bloqueadas"
  [preview_menu_hint]="Pré-visualização: explore o menu com \"socksdeck-adm --preview\"; nada é alterado."
  [back_label]="Voltar"
)

SD_LANG="es"
SD_LANG_SOURCE="default"

sd_set_lang() { # acepta es|en|pt (también es_ES.UTF-8, english, português…)
  local raw="${1:-}" low=""
  if [[ -z "$raw" ]]; then return 1; fi
  low="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')"
  case "$low" in
    es*|español*|espanhol*) SD_LANG="es" ;;
    en*|english*) SD_LANG="en" ;;
    pt*|po*|português*|portugues*) SD_LANG="pt" ;;
    *) return 1 ;;
  esac
  SOCKSDECK_LANG="$SD_LANG"
  export SOCKSDECK_LANG
  return 0
}

sd_t() { # clave -> cadena en SD_LANG (respaldo: español, luego la clave)
  local k="${1:-}" v=""
  case "${SD_LANG:-es}" in
    en) v="${SD_I18N_EN[$k]:-}" ;;
    pt) v="${SD_I18N_PT[$k]:-}" ;;
    *) v="${SD_I18N_ES[$k]:-}" ;;
  esac
  if [[ -z "$v" ]]; then v="${SD_I18N_ES[$k]:-$k}"; fi
  printf '%s' "$v"
}

sd_lang_init() { # $1=idioma explícito (opcional). Prioridad: arg > entorno > /etc/socksdeck/lang > LANG > es
  local explicit="${1:-}" from_file=""
  if [[ -n "$explicit" ]]; then
    sd_set_lang "$explicit" || return 1
    SD_LANG_SOURCE="arg"
    return 0
  fi
  if [[ -n "${SOCKSDECK_LANG:-}" ]] && sd_set_lang "$SOCKSDECK_LANG"; then
    SD_LANG_SOURCE="env"
    return 0
  fi
  from_file="$(head -n 1 /etc/socksdeck/lang 2>/dev/null | tr -d '\r')" || from_file=""
  if [[ -n "$from_file" ]] && sd_set_lang "$from_file"; then
    SD_LANG_SOURCE="file"
    return 0
  fi
  if sd_set_lang "${LC_ALL:-${LANG:-es}}"; then
    SD_LANG_SOURCE="default"
    return 0
  fi
  SD_LANG="es"
  SD_LANG_SOURCE="default"
}

sd_prompt_lang() { # selector obligatorio en el primer paso si hay terminal y no hubo elección
  local choice="" def=1
  if [[ "${SD_LANG_SOURCE:-default}" != "default" ]]; then return 0; fi
  if [[ ! -t 0 || ! -t 1 ]]; then return 0; fi
  case "${SD_LANG:-es}" in en) def=2 ;; pt) def=3 ;; *) def=1 ;; esac
  printf '\n>> %s\n' "$(sd_t access_terminal)"
  printf '  1) Español\n  2) English\n  3) Português\n'
  read -r -p "$(sd_t language_label) [1-3] (Enter=${def}): " choice || choice=""
  case "$choice" in
    2) sd_set_lang en || true ;;
    3) sd_set_lang pt || true ;;
    1) sd_set_lang es || true ;;
    "") : ;;
    *) : ;;
  esac
}

sd_progress_bar() { # $1=actual $2=total $3=ancho (def. 20) -> bloques █/▒
  local cur="${1:-0}" total="${2:-1}" width="${3:-20}" filled=0 i=0 bar=""
  if ! [[ "$cur" =~ ^[0-9]+$ ]]; then cur=0; fi
  if ! [[ "$total" =~ ^[0-9]+$ ]] || (( total < 1 )); then total=1; fi
  if ! [[ "$width" =~ ^[0-9]+$ ]] || (( width < 1 )); then width=20; fi
  if (( cur > total )); then cur=$total; fi
  filled=$((width * cur / total))
  for ((i = 0; i < width; i++)); do
    if (( i < filled )); then bar+="█"; else bar+="▒"; fi
  done
  printf '%s' "$bar"
}

sd_run_timed() { # $1=etiqueta $2..=comando; salida del comando al log, spinner solo en tty
  local label="${1:-}" rc=0 pid=0 log="${SD_LOG_FILE:-/tmp/socksdeck-install.log}"
  local -a frames=("-" '\' "|" "/")
  local idx=0
  shift || true
  if [[ -t 2 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != "dumb" ]]; then
    "$@" >>"$log" 2>&1 &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
      printf '\r%s %s' "${frames[idx]}" "$label" >&2
      idx=$(((idx + 1) % 4))
      sleep 0.1 2>/dev/null || sleep 1
    done
    wait "$pid" || rc=$?
    printf '\r\033[K' >&2
    if (( rc == 0 )); then printf '%s %s\n' "$label" "$(sd_t done_word)" >&2; fi
  else
    "$@" >>"$log" 2>&1 || rc=$?
  fi
  if (( rc != 0 )); then
    printf '%s %s (log: %s)\n' "$label" "$(sd_t task_failed)" "$log" >&2
    return "$rc"
  fi
  return 0
}

sd_step_translate() { # traduce los mensajes conocidos de ui_step/ui_ok del instalador
  local msg="${1:-}"
  case "$msg" in
    "Detectando plataforma y arquitectura") sd_t step_platform ;;
    "Verificando recursos del host") sd_t step_resources ;;
    "Verificando disponibilidad de puertos") sd_t step_ports ;;
    "Actualizando repositorios APT") sd_t step_apt_update ;;
    "Instalando dependencias base (PostgreSQL, curl, openssl)") sd_t step_dependencies ;;
    "Validando licencia ADM contra la oficina de licencias") sd_t step_license ;;
    "Instalando Caddy (HTTPS)") sd_t step_caddy ;;
    "Instalando 3proxy (BLAKE2b-crypt)") sd_t step_3proxy ;;
    "Configurando PostgreSQL local con TLS") sd_t step_postgresql ;;
    "Aplicando migraciones 001-016") sd_t step_migrations ;;
    "Desplegando API/panel (despliegue atómico)") sd_t step_deploy_api ;;
    "Instalando panel ADM y módulo de métodos") sd_t step_panel ;;
    "Recursos del host verificados") sd_t ok_resources ;;
    "Puertos disponibles") sd_t ok_ports ;;
    "Dependencias base instaladas") sd_t ok_dependencies ;;
    "Caddy instalado") sd_t ok_caddy ;;
    "3proxy instalado") sd_t ok_3proxy ;;
    "Migraciones aplicadas") sd_t ok_migrations ;;
    "API/panel desplegado") sd_t ok_api ;;
    "Panel ADM y módulo de métodos instalados") sd_t ok_panel ;;
    "Plataforma validada: "*) printf "$(sd_t ok_platform)" "${msg#Plataforma validada: }" ;;
    "Licencia ADM activada para "*) printf "$(sd_t ok_license)" "${msg##*para }" ;;
    *) printf '%s' "$msg" ;;
  esac
}

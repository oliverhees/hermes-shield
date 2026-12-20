#!/usr/bin/env bash
#
#   hermes-shield · macht aus einem frischen VPS einen abgeschotteten
#   Server fuer Hermes Agent (Nous Research) – mit WireGuard, Firewall,
#   eigenem Benutzer und automatischen Updates.
#
#   Anfaenger-Weg:  bash start.sh auf dem Laptop (startet hier --setup)
#   Von Hand:       sudo ./install.sh  (Trockenlauf), dann --apply
#
#   Riskante Schritte laufen nur mit Rueckfall-Timer. Es laeuft als root.
#
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="$SCRIPT_DIR/lib"

for modul in 00-common 00-preflight 05-guard 10-system 15-adminuser 20-hermesuser 30-wireguard 40-ssh 50-firewall 60-hermes 65-hermes-apt 70-app 99-report; do
  # shellcheck source=/dev/null
  . "$LIB_DIR/$modul.sh" || { echo "Modul fehlt: $modul.sh" >&2; exit 1; }
done

usage() {
  cat <<'HILFE'

  hermes-shield

  Der Anfaenger-Weg (vom Laptop-Script gestartet, macht alles der Reihe nach):
    sudo ./install.sh --setup

  Von Hand, in dieser Reihenfolge:
    sudo ./install.sh                 1. nur zeigen, was passieren wuerde
    sudo ./install.sh --apply         2. alles einrichten (Tunnel, SSH, Firewall, Hermes)
    sudo ./install.sh --hermes-setup  3. Hermes einrichten (Modell, Telegram & Co.)
    sudo ./install.sh --app           4. Zugang fuer die Hermes-App (Schluesseldatei + Login)
    sudo ./install.sh --lockdown      5. SSH nur noch durch den Tunnel (empfohlen)

  Immer:
    sudo ./install.sh --status        Zustand, Hermes-Version, Timer
    sudo ./install.sh --update        Hermes jetzt sofort aktualisieren
    sudo ./install.sh --app-info      App-Daten und Schluessel-QR nochmal anzeigen
    sudo ./install.sh --desktop       Zugang fuer Desktop- + Handy-App (SSH, Terminal) nachruesten
    sudo ./install.sh --app-new-password  neues Passwort fuer die App-Anmeldung (testet es auch)
    sudo ./install.sh --handy-qr      WireGuard-QR fuers Handy nochmal anzeigen
    sudo ./install.sh --hermes-apt    Hermes Pakete installieren lassen (sudo hermes-apt, ohne root)
    sudo ./install.sh --confirm       Rueckfall-Timer entschaerfen ("ich komme noch rein")
    sudo ./install.sh --undo          SSH/Firewall/Lockdown zurueckrollen

  Zusaetzlich:
    --no-browser   Hermes ohne Browser-Tools (spart Platz und RAM)
    --yes          keine Rueckfragen (Timer musst du dann mit --confirm entschaerfen)
    --force        Preflight-Warnungen uebergehen

  Ausgesperrt? NOTFALL.md

HILFE
}

MODUS="dryrun"
while [ $# -gt 0 ]; do
  case "$1" in
    --setup)        MODUS="setup"; DRY_RUN=0 ;;
    --apply)        MODUS="apply"; DRY_RUN=0 ;;
    --app)          MODUS="app"; DRY_RUN=0 ;;
    --hermes-apt)   MODUS="hermes-apt"; DRY_RUN=0 ;;
    --app-info)     MODUS="app-info"; DRY_RUN=0 ;;
    --desktop)      MODUS="desktop"; DRY_RUN=0 ;;
    --app-new-password) MODUS="app"; DRY_RUN=0; APP_NEW_PW=1 ;;
    --handy-qr)     MODUS="handy-qr"; DRY_RUN=0 ;;
    --hermes-setup) MODUS="hermes-setup"; DRY_RUN=0 ;;
    --lockdown)     MODUS="lockdown"; DRY_RUN=0 ;;
    --update)       MODUS="update"; DRY_RUN=0 ;;
    --confirm)      MODUS="confirm"; DRY_RUN=0 ;;
    --undo)         MODUS="undo"; DRY_RUN=0 ;;
    --status)       MODUS="status"; DRY_RUN=0 ;;
    --no-browser)   HERMES_NO_BROWSER=1 ;;
    --yes|-y)       ASSUME_YES=1 ;;
    --force)        FORCE=1 ;;
    -h|--help)      usage; exit 0 ;;
    *)              echo "Unbekannte Option: $1"; usage; exit 1 ;;
  esac
  shift
done
# Laeuft das Laptop-Script? Dann testet es riskante Schritte von aussen.
LAPTOP_DRIVER=""
[ "$MODUS" = "setup" ] && grep -q '^driver=laptop' "$LAPTOP_ENV" 2>/dev/null && LAPTOP_DRIVER=1
export DRY_RUN FORCE ASSUME_YES MODUS HERMES_NO_BROWSER LAPTOP_DRIVER APP_NEW_PW

if [ "$(id -u)" = "0" ]; then
  mkdir -p "$STATE_DIR" "$BACKUP_DIR" 2>/dev/null || true
  touch "$LOG_FILE" 2>/dev/null || true
fi
log "=== Start :: Modus=$MODUS Version=$SHIELD_VERSION ==="

banner() {
  printf '\n%s  hermes-shield%s %s%s%s\n' "$C_BOLD" "$C_RESET" "$C_DIM" "$SHIELD_VERSION" "$C_RESET"
  if [ "$DRY_RUN" = "1" ]; then
    printf '  %sTrockenlauf – es wird nichts geaendert.%s\n' "$C_DIM" "$C_RESET"
    printf '  %sWenn alles passt: sudo ./install.sh --apply%s\n' "$C_DIM" "$C_RESET"
  fi
  printf '\n'
}

case "$MODUS" in

  status)
    need_root; detect_system; banner
    say "System : $OS_NAME ($ARCH)"
    say "Log    : $LOG_FILE"
    printf '\nAbgeschlossene Phasen:\n'
    for p in system adminuser hermesuser wireguard ssh firewall hermes hermes_apt app lockdown; do
      state_has "phase.$p" && ok "$p ($(state_get "phase.$p"))" || skip "$p"
    done
    printf '\nHermes:\n'
    if [ -x "$(hermes_bin)" ]; then
      ok "$(as_hermes "hermes --version" 2>/dev/null | head -n1)"
      as_hermes "systemctl --user is-active hermes-gateway" >/dev/null 2>&1 \
        && ok "Gateway-Dienst laeuft" || skip "Gateway-Dienst laeuft nicht (--hermes-setup)"
      [ -f "$DESKTOP_KEY" ] && [ -f "$HANDY_KEY" ] && ok "Zugang Desktop- + Handy-App eingerichtet (Benutzer $HERMES_USER)" \
        || skip "Zugang Desktop-/Handy-App fehlt (--desktop)"
      systemctl is-enabled "$UPDATE_UNIT.timer" >/dev/null 2>&1 \
        && ok "Auto-Update aktiv, naechster Lauf: $(systemctl show "$UPDATE_UNIT.timer" -p NextElapseUSecRealtime --value 2>/dev/null)" \
        || warn "Auto-Update nicht aktiv"
    else
      skip "nicht installiert"
    fi
    laufende="$(watchdog_list)"
    [ -n "$laufende" ] && { printf '\n'; warn "Aktive Rueckfall-Timer: $laufende"; say "  Wenn alles laeuft: sudo ./install.sh --confirm"; }
    ;;

  confirm)
    need_root; banner
    laufende="$(watchdog_list)"
    if [ -z "$laufende" ]; then
      say "Kein aktiver Rueckfall-Timer. Nichts zu bestaetigen."
    else
      for w in $laufende; do watchdog_disarm "$w"; done
      ok "Alle Aenderungen bestaetigt."
    fi
    ;;

  undo)
    need_root; detect_system; banner
    step "Zuruecknehmen"
    for w in $(watchdog_list); do watchdog_disarm "$w"; done
    if [ -f "$SSHD_DROPIN" ]; then
      rm -f "$SSHD_DROPIN"; sshd -t && ssh_reload
      state_clear "phase.ssh"; ok "SSH: Passwort-Login wieder erlaubt (wie vorher)"
    fi
    if have ufw && ufw status 2>/dev/null | grep -i '^Status: active' >/dev/null; then
      ufw --force disable >/dev/null
      state_clear "phase.firewall"; state_clear "phase.lockdown"; ok "Firewall aus (auch Lockdown)"
    fi
    if [ -f /etc/wireguard/wg0.conf ] && ask_yn "VPN-Tunnel auch entfernen? (Handy/Laptop-Zugang wird ungueltig)" "n"; then
      systemctl disable --now wg-quick@wg0 >/dev/null 2>&1
      rm -f /etc/wireguard/wg0.conf; rm -rf "$WG_DIR"
      state_clear "phase.wireguard"; ok "WireGuard entfernt"
    fi
    say "  Nicht angefasst: Hermes, sein Benutzer, Auto-Update, fail2ban."
    say "  Hermes komplett weg:  sudo -iu $HERMES_USER hermes uninstall"
    ;;

  update)
    need_root; banner
    [ -x "$UPDATE_SCRIPT" ] || die "Auto-Update ist nicht eingerichtet." "Erst: sudo ./install.sh --apply"
    "$UPDATE_SCRIPT"
    ;;

  hermes-setup)
    banner; hermes_setup_interactive
    ;;

  app)
    banner; need_root; detect_system; phase_app
    ;;

  hermes-apt)
    banner; need_root; detect_system; phase_hermes_apt
    ;;

  app-info)
    app_show
    ;;

  desktop)
    banner; need_root; detect_system; app_desktop_upgrade
    ;;

  handy-qr)
    need_root
    [ -f "$WG_DIR/handy.conf" ] || die "Es gibt noch keinen Handy-Tunnel." "Erst --apply oder --setup."
    printf '\n  WireGuard-App -> Plus -> "Aus QR-Code erstellen":\n\n'
    qrencode -t ansiutf8 < "$WG_DIR/handy.conf"
    ;;

  setup)
    banner
    printf '  %sDer gefuehrte Weg.%s Ich sage dir nach jedem Schritt, was als Naechstes kommt.\n' "$C_BOLD" "$C_RESET"
    printf '  Wenn ich dich brauche, steht da "Du musst jetzt". Sonst: einfach zuschauen.\n'
    phase_preflight
    if ! state_has "phase.system"; then
      phase_system
      if [ -f /var/run/reboot-required ] && [ -n "$LAPTOP_DRIVER" ]; then
        laptop_env_set "reboot" "pending"
        next_up "Updates drin" "Der Server startet einmal neu. Dein Laptop-Script wartet." "Nichts. Etwa eine Minute warten."
        exit "$EXIT_REBOOT"
      fi
    fi
    phase_adminuser
    phase_hermesuser
    phase_wireguard
    phase_ssh
    state_has "watchdog.ssh" && guard_confirm "ssh" "ssh root@$(state_get server.public_ip)" \
      "rm -f $SSHD_DROPIN; sshd -t && (systemctl reload ssh || systemctl reload sshd)"
    phase_firewall
    # Ab hier braucht es den Tunnel auf dem Laptop (fuer Lockdown und Test).
    if ! state_has "tunnel.ok"; then
      if [ -n "$LAPTOP_DRIVER" ]; then
        laptop_env_set "phase" "tunnel"
        next_up "Server abgesichert" "Dein Laptop-Script richtet jetzt WireGuard auf dem Laptop ein und testet den Tunnel." "Nichts. Zuschauen."
        exit 0
      fi
      step "Tunnel auf deinem Laptop"
      say "  Laptop-Config: $WG_DIR/laptop.conf (per scp holen, in WireGuard importieren, aktivieren)."
      pause_enter
      state_set "tunnel.ok" "manuell"
    fi
    phase_hermes
    phase_hermes_apt
    if ! as_hermes "systemctl --user is-active hermes-gateway" >/dev/null 2>&1; then
      hermes_setup_interactive
    else
      skip "Hermes ist schon eingerichtet und laeuft"
    fi
    if ! state_has "phase.app"; then
      phase_app
    elif [ ! -f "$DESKTOP_KEY" ] || [ ! -f "$HANDY_KEY" ] || [ ! -f "$APP_MD" ] || [ ! -f "$APP_SSHD_DROPIN" ]; then
      app_desktop_upgrade   # aeltere Installation: Desktop-Zugang nachruesten
    fi
    phase_lockdown
    phase_report
    laptop_env_set "phase" "done"
    next_up "Alles eingerichtet. Dein Hermes-Server ist bereit." "Dein Laptop-Script zeigt dir, wie du ab jetzt reinkommst."
    ;;

  lockdown)
    banner; need_root; detect_system; phase_lockdown
    ;;

  dryrun|apply)
    banner
    phase_preflight
    phase_system
    phase_adminuser
    phase_hermesuser
    phase_wireguard   # VPN vor der Firewall, sonst sperrt die Firewall den Weg zu
    phase_ssh
    [ "$DRY_RUN" != "1" ] && state_has "watchdog.ssh" \
      && guard_confirm "ssh" "ssh root@$(state_get server.public_ip)" \
           "rm -f $SSHD_DROPIN; sshd -t && (systemctl reload ssh || systemctl reload sshd)"
    phase_firewall
    phase_hermes
    phase_hermes_apt
    phase_report
    if [ "$DRY_RUN" = "1" ]; then
      printf '\n  %sDas war der Trockenlauf.%s Nichts wurde geaendert.\n' "$C_BOLD" "$C_RESET"
      printf '  Wenn es passt: %ssudo ./install.sh --apply%s\n\n' "$C_BOLD" "$C_RESET"
    fi
    ;;
esac

log "=== Ende :: Modus=$MODUS ==="

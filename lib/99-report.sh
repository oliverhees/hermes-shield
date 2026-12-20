#!/usr/bin/env bash
# Phase 8 :: Kurzer Abschluss-Check. Ehrlich: zeigt auch, was noch offen ist.

phase_report() {
  step "Fertig · Was jetzt gilt"
  [ "$DRY_RUN" = "1" ] && { skip "Im Trockenlauf gibt es nichts zu pruefen"; return 0; }

  local pw
  pw="$(sshd -T 2>/dev/null | awk '/^passwordauthentication /{print $2}')"
  [ "$pw" = "no" ] && ok "SSH: nur Schluessel" || warn "SSH: Passwort-Login noch erlaubt"

  if ufw status 2>/dev/null | grep -i '^Status: active' >/dev/null; then
    ok "Firewall aktiv"
    if ufw status | grep -E '^22/tcp' >/dev/null; then
      warn "Port 22 ist noch aus dem Internet offen. Wenn der Tunnel laeuft: --lockdown"
    else
      ok "Port 22 nur aus dem Tunnel (Lockdown)"
    fi
  else
    warn "Firewall aus"
  fi

  wg show wg0 >/dev/null 2>&1 && ok "Tunnel laeuft ($WG_SERVER_IP, UDP $WG_PORT)" || warn "Tunnel laeuft nicht"

  if id -nG "$HERMES_USER" 2>/dev/null | grep -qwE 'sudo|wheel|admin|docker'; then
    warn "$HERMES_USER hat Admin-Rechte – Schutz aufgehoben"
  else
    ok "Hermes laeuft als $HERMES_USER ohne Admin-Rechte"
  fi
  systemctl is-enabled "$UPDATE_UNIT.timer" >/dev/null 2>&1 && ok "Auto-Update jede Nacht" || warn "Auto-Update aus"
  [ -f "$APP_KEY" ] && ok "App-Zugang angelegt ($APP_DIR)" || skip "App-Zugang noch nicht angelegt (--app)"
  [ -f "$DESKTOP_KEY" ] && ok "Desktop-App-Zugang angelegt (Benutzer $HERMES_USER)" || skip "Desktop-App-Zugang noch nicht angelegt (--desktop)"
  [ -f "$APP_MD" ] && ok "Alle Zugangsdaten in einer Datei: $APP_MD"
  [ "${MODUS:-}" = "setup" ] && return 0

  local ip; ip="$(state_get server.public_ip)"
  printf '\n  %sSo geht es weiter:%s\n' "$C_BOLD" "$C_RESET"
  printf '   1. Tunnel auf dem Laptop:  scp root@%s:%s/laptop.conf ./hermes-tunnel.conf\n' "$ip" "$WG_DIR"
  printf '      -> in WireGuard importieren und einschalten\n'
  printf '   2. Hermes einrichten:      sudo %s/install.sh --hermes-setup\n' "$SCRIPT_DIR"
  printf '   3. App-Zugang anlegen:     sudo %s/install.sh --app\n' "$SCRIPT_DIR"
  printf '   4. Dann durch den Tunnel:  ssh root@%s  und dort  --lockdown\n\n' "$WG_SERVER_IP"
}

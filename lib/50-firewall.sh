#!/usr/bin/env bash
# Phase 6 :: Firewall, MIT WATCHDOG
# Phase 9 :: Lockdown (optional, --lockdown), MIT WATCHDOG
#
# Hermes braucht KEINE offenen Ports: Telegram/Discord/Slack baut er selbst
# von innen nach aussen auf. Eingehend bleibt also nur:
#   - WireGuard (UDP)
#   - SSH (22) – bis zum Lockdown, danach nur noch aus dem Tunnel
# Ausgehend bleibt alles offen (LLM-APIs, GitHub, Messenger).
#
# Hermes laeuft NICHT in Docker. Das Docker-ufw-Problem gibt es hier nicht.

FW_ROLLBACK="ufw --force disable; ufw --force reset >/dev/null 2>&1 || true"

# Aeltere Versionen haben "ufw limit 22/tcp" gesetzt. Das sperrt den eigenen
# Laptop aus, sobald start.sh schnell hintereinander Dateien holt.
# Hier wird die Regel einmalig auf "allow" umgestellt (erst allow, dann limit
# loeschen – Port 22 ist dabei keinen Moment zu).
fw_unlimit_ssh() {
  have ufw || return 0
  ufw status 2>/dev/null | grep -E '^22/tcp +LIMIT' >/dev/null || return 0
  [ "$DRY_RUN" = "1" ] && { printf '  %s[trocken]%s ufw allow 22/tcp; ufw delete limit 22/tcp\n' "$C_DIM" "$C_RESET"; return 0; }
  # ufw ersetzt die Regel je nach Version direkt ("Rule updated") oder legt
  # eine zweite an – darum danach noch limit loeschen und das Ergebnis pruefen.
  ufw allow 22/tcp comment 'SSH (bis Lockdown)' >/dev/null 2>&1 || true
  ufw --force delete limit 22/tcp >/dev/null 2>&1 || true
  if ufw status 2>/dev/null | grep -E '^22/tcp +LIMIT' >/dev/null; then
    warn "SSH-Bremse der Firewall liess sich nicht entfernen. Von Hand: ufw allow 22/tcp, dann ufw delete limit 22/tcp"
  else
    ok "SSH-Bremse der Firewall entfernt (sperrte sonst dich selbst aus)"
  fi
}

phase_firewall() {
  step "Phase 6 · Firewall"
  if state_has "phase.firewall" && ufw status 2>/dev/null | grep -i '^Status: active' >/dev/null; then
    fw_unlimit_ssh
    skip "Firewall bereits aktiv"
    return 0
  fi
  [ "$FIREWALL_TOOL" = "ufw" ] || { warn "Nur ufw wird automatisch eingerichtet ($OS_NAME hat $FIREWALL_TOOL)."; return 0; }
  have ufw || pkg_install ufw

  say "  Eingehend offen bleibt nur: SSH (22) und der Tunnel (UDP $WG_PORT)."
  say "  Alles andere ist zu. Hermes selbst braucht keinen offenen Port."
  say "  Sicherheitsnetz: 10-Minuten-Timer, rollt alles zurueck, wenn du nicht bestaetigst."
  printf '\n'
  ask_yn "Firewall jetzt scharf schalten?" "j" || { skip "Phase uebersprungen"; return 0; }

  watchdog_arm "firewall" 10 "$FW_ROLLBACK"

  if [ "$DRY_RUN" = "1" ]; then
    printf '  %s[trocken]%s ufw reset; deny incoming; allow outgoing; allow 22/tcp; allow %s/udp; allow in on wg0; enable\n' \
      "$C_DIM" "$C_RESET" "$WG_PORT"
  else
    ufw --force reset >/dev/null 2>&1
    ufw default deny incoming >/dev/null
    ufw default allow outgoing >/dev/null
    # allow statt limit: ufw-limit sperrt ab 6 Verbindungen in 30 s – das
    # schafft das Laptop-Script allein (Dateien holen) -> "Connection refused".
    # Brute-Force bremst fail2ban; Passwort-Login ist sowieso aus.
    ufw allow 22/tcp comment 'SSH (bis Lockdown)' >/dev/null
    ufw allow "$WG_PORT/udp" comment 'WireGuard' >/dev/null
    ufw allow in on wg0 comment 'alles aus dem Tunnel' >/dev/null \
      || { watchdog_disarm "firewall"; die "ufw hat die Tunnel-Regel (wg0) nicht angenommen." "Firewall bleibt aus."; }
    if ! ufw --force enable >/dev/null 2>&1; then
      bash -c "$FW_ROLLBACK" >/dev/null 2>&1
      watchdog_disarm "firewall"
      die "ufw liess sich nicht aktivieren. Alles wurde zurueckgenommen." "Ausgabe oben lesen."
    fi
    ok "Firewall aktiv"
  fi

  state_set "phase.firewall" "$(date -Iseconds)"
  guard_confirm "firewall" "ssh root@$(state_get server.public_ip)" "$FW_ROLLBACK"
  next_up "Firewall aktiv: nur SSH und Tunnel kommen rein" "Hermes wird installiert."
}

phase_lockdown() {
  step "Phase 9 · Lockdown: SSH nur noch durch den Tunnel"
  have ufw && ufw status 2>/dev/null | grep -i '^Status: active' >/dev/null \
    || die "Die Firewall ist nicht aktiv." "Erst sudo ./install.sh --apply laufen lassen."
  if state_has "phase.lockdown" && ! ufw status 2>/dev/null | grep -E '^22/tcp' >/dev/null; then
    skip "Lockdown ist schon aktiv"
    return 0
  fi

  # Harte Vorbedingung: Du musst beweisen, dass der Tunnel bei dir laeuft.
  detect_session
  case "$SESSION_KIND:$SSH_CLIENT_IP" in
    ssh:10.9.0.*) ok "Du bist durch den Tunnel verbunden ($SSH_CLIENT_IP). Gut." ;;
    console:*)    ok "Lokale Konsole – hier sperrt dich nichts aus" ;;
    *)
      [ "$FORCE" = "1" ] && warn "Nicht durch den Tunnel verbunden – weiter wegen --force" \
        || die "Du bist NICHT durch den Tunnel verbunden${SSH_CLIENT_IP:+ (sondern von $SSH_CLIENT_IP)}." \
               "Tunnel auf dem Laptop aktivieren, dann:  ssh root@$WG_SERVER_IP  und dort --lockdown starten."
      ;;
  esac

  say "  Danach ist Port 22 aus dem Internet zu. Rein kommst du nur noch so:"
  say "    1. WireGuard-Tunnel an"
  say "    2. ssh root@$WG_SERVER_IP"
  say "  Notfall: Rescue-/VNC-Konsole deines Hosters (NOTFALL.md)."
  printf '\n'
  local def="n"; [ -n "${LAPTOP_DRIVER:-}" ] && def="j"
  ask_yn "Port 22 jetzt aus dem Internet schliessen?" "$def" || { skip "Lockdown abgebrochen"; return 0; }

  local rollback="ufw allow 22/tcp comment 'SSH (bis Lockdown)'; rm -f $STATE_DIR/phase.lockdown"
  watchdog_arm "lockdown" 10 "$rollback"
  if [ "$DRY_RUN" = "1" ]; then
    printf '  %s[trocken]%s ufw delete allow 22/tcp\n' "$C_DIM" "$C_RESET"
  else
    ufw --force delete limit 22/tcp >/dev/null 2>&1 || true
    ufw --force delete allow 22/tcp >/dev/null 2>&1 || true
    ufw status | grep -E '^22/tcp' >/dev/null && { bash -c "$rollback"; watchdog_disarm "lockdown"; die "Regel fuer 22 liess sich nicht entfernen." "ufw status ansehen."; }
    ok "Port 22 aus dem Internet zu"
  fi
  state_set "phase.lockdown" "$(date -Iseconds)"
  # App-Daten neu schreiben: der SSH-Host ist ab jetzt die Tunnel-Adresse.
  [ "$DRY_RUN" != "1" ] && [ -f "$APP_KEY" ] && app_export >/dev/null && ok "App-Daten aktualisiert (SSH host jetzt $WG_SERVER_IP)"
  guard_confirm "lockdown" "ssh root@$WG_SERVER_IP   (mit Tunnel an!)" "$rollback"
  next_up "Lockdown aktiv. Von aussen ist jetzt nur noch der Tunnel-Port offen." \
          "Nichts mehr. Dein Server ist so dicht wie es geht."
}

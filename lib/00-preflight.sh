#!/usr/bin/env bash
# Phase 0 :: Preflight-Gate
#
# Regel: Hier wird NICHTS geaendert. Fehlt eine Bedingung, bricht das Script
# mit genau einem klaren Satz ab.

phase_preflight() {
  step "Phase 0 · Preflight"

  need_root
  ok "Root-Rechte vorhanden"

  detect_system
  case "$SUPPORT_TIER" in
    1) ok "System: $OS_NAME ($ARCH) – getestet" ;;
    2) warn "System: $OS_NAME ($ARCH) – nicht getestet, sollte aber laufen" ;;
    0) [ "$FORCE" = "1" ] \
         && warn "System: $OS_NAME – unbekannt, weiter wegen --force" \
         || die "Dieses System kennt das Script nicht: $OS_NAME" \
                "Ubuntu 26.04 LTS (oder 24.04 / Debian 12/13) nehmen. Oder mit --force trotzdem starten." ;;
  esac
  [ "$OS_FAMILY" = "debian" ] || warn "Getestet ist nur Debian/Ubuntu. Firewall-Teil braucht ufw."

  if have systemctl && [ -d /run/systemd/system ]; then
    ok "systemd aktiv"
  else
    die "Kein systemd gefunden." "Hermes laeuft als systemd-Dienst. Einen normalen VPS mit Ubuntu/Debian nehmen."
  fi

  watchdog_available \
    && ok "Watchdog verfuegbar (Rueckfall-Timer moeglich)" \
    || die "Es gibt keine Moeglichkeit, einen Rueckfall-Timer zu setzen." "Paket 'at' installieren, dann erneut starten."

  # --- Wie bist du verbunden? ---------------------------------------------
  detect_session
  case "$SESSION_KIND" in
    ssh)
      ok "Du bist per SSH verbunden${SSH_CLIENT_IP:+ (von $SSH_CLIENT_IP)}"
      state_set "ssh.client_ip" "$SSH_CLIENT_IP"
      case "$SSH_CLIENT_IP" in
        10.9.0.*) state_set "ssh.via_tunnel" 1; ok "…und zwar durch den Tunnel" ;;
      esac
      ;;
    console) ok "Du sitzt an der lokalen Konsole – hier kann dich keine Firewall aussperren" ;;
    *)
      [ "$FORCE" = "1" ] \
        && warn "Sitzungsart nicht erkennbar – weiter wegen --force" \
        || die "Ich kann nicht erkennen, wie du mit dem Server verbunden bist." \
               "Per SSH von deinem Laptop auf den Server. Wenn du sicher bist: mit --force starten."
      ;;
  esac

  # --- SSH-Key --------------------------------------------------------------
  local keys=0 f
  for f in /root/.ssh/authorized_keys /home/*/.ssh/authorized_keys; do
    [ -f "$f" ] && keys=$(( keys + $(grep -cv '^\s*\(#\|$\)' "$f" 2>/dev/null || echo 0) ))
  done
  if [ "$keys" -gt 0 ]; then
    ok "$keys SSH-Key(s) hinterlegt"
  else
    warn "Kein SSH-Key gefunden – die SSH-Haertung wird uebersprungen"
  fi
  state_set "ssh.keys" "$keys"

  # --- Ressourcen -----------------------------------------------------------
  local ram_mb frei_mb
  ram_mb="$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)"
  frei_mb="$(df -Pm / | awk 'NR==2{print $4}')"
  if [ "${ram_mb:-0}" -ge 1800 ]; then ok "RAM: ${ram_mb} MB"
  else warn "RAM: nur ${ram_mb} MB – ich lege Swap an. Fuer lokale Modelle viel zu wenig."; fi
  [ "${frei_mb:-0}" -ge 5000 ] && ok "Freier Speicher: ${frei_mb} MB" \
    || warn "Nur ${frei_mb} MB frei – Hermes plus Browser-Tools brauchen ein paar GB"

  if curl -fsS --max-time 8 -o /dev/null https://github.com 2>/dev/null; then
    ok "Internetverbindung steht"
  elif [ "$DRY_RUN" = "1" ]; then
    warn "Kein Internet erreichbar – beim echten Lauf waere hier Schluss"
  else
    die "Kein Internet erreichbar." "Ohne Internet kann weder etwas installiert noch Hermes geladen werden."
  fi

  printf '\n  %sBevor es weitergeht:%s Oeffne die Rescue-/VNC-Konsole deines Hosters\n' "$C_BOLD" "$C_RESET"
  printf '  in einem Browser-Tab. Steht in NOTFALL.md. Das ist dein Rettungsanker.\n\n'
  if [ "$ASSUME_YES" != "1" ] && [ "$DRY_RUN" != "1" ] && ! state_has "preflight.rescue_ok"; then
    ask_yn "Rescue-Konsole offen und einsatzbereit?" "n" \
      || die "Abgebrochen – zu Recht." "NOTFALL.md lesen, Zugang testen, dann neu starten."
    state_set "preflight.rescue_ok" 1
  fi

  state_set "phase.preflight" "$(date -Iseconds)"
}

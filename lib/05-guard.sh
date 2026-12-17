#!/usr/bin/env bash
# Sicherheitsnetz fuer riskante Schritte (SSH, Firewall, Lockdown)
#
# Ablauf: Watchdog ist scharf -> Aenderung ist drin -> du testest in einem
# ZWEITEN Terminal -> du sagst hier ja oder nein.
#   ja    -> Timer entschaerft, Aenderung bleibt
#   nein  -> sofort zurueckrollen (kein 10-Minuten-Warten)
#   nichts (Verbindung tot) -> nach 10 Minuten rollt der Timer selbst zurueck

# guard_confirm <name> <testbefehl-fuer-den-user> <rollback-befehl>
guard_confirm() {
  local name="$1" testcmd="$2" rollback="$3"
  [ "$DRY_RUN" = "1" ] && return 0

  # Gefuehrter Weg: Das Laptop-Script testet von AUSSEN und bestaetigt.
  # Wir uebergeben und beenden; beim naechsten Aufruf geht es weiter.
  if [ -n "${LAPTOP_DRIVER:-}" ]; then
    laptop_env_set "phase" "$name"
    laptop_env_set "watchdog" "$name"
    next_up "\"$name\" ist aktiv, Rueckfall-Timer laeuft" \
            "Dein Laptop-Script testet von aussen und bestaetigt." "Nichts. Zuschauen."
    exit 0
  fi

  printf '\n  %sJetzt testen:%s Auf dem Laptop ein ZWEITES Terminal oeffnen (dieses hier offen lassen!):\n' "$C_YELLOW$C_BOLD" "$C_RESET"
  printf '      %s%s%s\n' "$C_BOLD" "$testcmd" "$C_RESET"
  printf '  Kommt ein Prompt, bist du drin.\n\n'

  if [ "$ASSUME_YES" = "1" ]; then
    warn "--yes: Timer bleibt scharf. Bestaetigen mit: sudo ./install.sh --confirm"
    return 0
  fi

  if ask_yn "Hat der Login im zweiten Terminal geklappt?" "n"; then
    watchdog_disarm "$name"
    return 0
  fi

  warn "Okay, ich nehme \"$name\" sofort zurueck."
  bash -c "$rollback" >/dev/null 2>&1 || true
  watchdog_disarm "$name" >/dev/null
  state_clear "phase.$name"
  die "\"$name\" wurde zurueckgenommen. Alles ist wie vorher." \
      "Log ansehen ($LOG_FILE) oder in der Community fragen. Danach einfach erneut starten."
}

#!/usr/bin/env bash
# Phase 7 :: Hermes Agent installieren + automatisch aktuell halten
#
# Installiert wird mit dem OFFIZIELLEN Installer von Nous Research, immer die
# neueste stabile Version (Kanal "stable"). Als Benutzer $HERMES_USER, nie
# als root.
#
# Auto-Update: ein systemd-Timer ruft jede Nacht "hermes update" auf. Das
# folgt dem stable-Kanal, also nur fertigen Releases. Ein laufendes Gateway
# startet Hermes dabei selbst neu.

HERMES_INSTALLER_URL="https://hermes-agent.nousresearch.com/install.sh"
UPDATE_SCRIPT="/usr/local/sbin/hermes-shield-update"
UPDATE_UNIT="hermes-shield-update"

hermes_bin() { printf '/home/%s/.local/bin/hermes' "$HERMES_USER"; }

phase_hermes() {
  step "Phase 7 · Hermes Agent (neueste stabile Version)"
  [ "$DRY_RUN" = "1" ] || id "$HERMES_USER" >/dev/null 2>&1 || die "Benutzer $HERMES_USER fehlt." "Erst --apply laufen lassen."

  local flags="--non-interactive --skip-computer-use --no-gateway-service"
  [ "${HERMES_NO_BROWSER:-0}" = "1" ] && flags="$flags --skip-browser"

  if [ "${MODUS:-}" = "setup" ] && state_has "phase.hermes" && [ -x "$(hermes_bin)" ]; then
    skip "Hermes ist schon installiert"
    return 0
  fi
  if [ -x "$(hermes_bin)" ]; then
    skip "Hermes ist schon installiert – ich hole nur das neueste Update"
    run as_hermes "hermes update </dev/null"
  else
    say "  Offizieller Installer von Nous Research, als Benutzer $HERMES_USER."
    say "  Ohne Computer-Use (braucht ein Server nicht)${HERMES_NO_BROWSER:+, ohne Browser-Tools}."
    say "  Dauert ein paar Minuten."
    printf '\n'
    run as_hermes "curl -fsSL $HERMES_INSTALLER_URL | bash -s -- $flags"
  fi

  if [ "$DRY_RUN" != "1" ]; then
    [ -x "$(hermes_bin)" ] || die "Hermes ist nach der Installation nicht da." \
      "Log ansehen: /home/$HERMES_USER/.hermes/logs/install.log"
    grep -q '.local/bin' "/home/$HERMES_USER/.bashrc" 2>/dev/null \
      || printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "/home/$HERMES_USER/.bashrc"
    local v; v="$(as_hermes "hermes --version" 2>/dev/null | head -n1)"
    ok "Hermes installiert${v:+: $v}"
    state_set "hermes.version" "${v:-unbekannt}"
  fi

  hermes_autoupdate
  state_set "phase.hermes" "$(date -Iseconds)"
  next_up "Hermes ist drauf und haelt sich selbst aktuell" \
          "Hermes einrichten: Modell + Messenger." \
          "sudo ./install.sh --hermes-setup  (einmalig, fragt dich durch)"
}

hermes_autoupdate() {
  write_file "$UPDATE_SCRIPT" 755 <<SCRIPT
#!/usr/bin/env bash
# hermes-shield: holt die neueste stabile Hermes-Version. Wird vom Timer
# $UPDATE_UNIT.timer jede Nacht gestartet. Manuell: sudo $UPDATE_SCRIPT
set -uo pipefail
U="$HERMES_USER"; UID_H="\$(id -u "\$U")"
echo "\$(date -Iseconds) Hermes-Update startet"
timeout 30m runuser -u "\$U" -- env HOME="/home/\$U" \\
  XDG_RUNTIME_DIR="/run/user/\$UID_H" \\
  DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/\$UID_H/bus" \\
  PATH="/home/\$U/.local/bin:/usr/local/bin:/usr/bin:/bin" \\
  hermes update </dev/null
rc=\$?
echo "\$(date -Iseconds) Hermes-Update fertig (Code \$rc)"
exit \$rc
SCRIPT

  write_file "/etc/systemd/system/$UPDATE_UNIT.service" 644 <<UNIT
[Unit]
Description=hermes-shield: Hermes Agent aktualisieren
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
ExecStart=$UPDATE_SCRIPT
UNIT

  write_file "/etc/systemd/system/$UPDATE_UNIT.timer" 644 <<UNIT
[Unit]
Description=hermes-shield: Hermes jede Nacht aktualisieren

[Timer]
OnCalendar=*-*-* 04:15
RandomizedDelaySec=45m
Persistent=true

[Install]
WantedBy=timers.target
UNIT

  run systemctl daemon-reload
  run systemctl enable --now "$UPDATE_UNIT.timer"
  ok "Auto-Update: jede Nacht gegen 04:15 (Log: journalctl -u $UPDATE_UNIT)"
}

# --hermes-setup: interaktiv, einmalig. Modell, Messenger, Hintergrunddienst.
hermes_setup_interactive() {
  need_root
  id "$HERMES_USER" >/dev/null 2>&1 && [ -x "$(hermes_bin)" ] \
    || die "Hermes ist noch nicht installiert." "Erst: sudo ./install.sh --apply"

  step "Hermes einrichten (1/3) · Modell"
  say "  Tipp: \"hermes setup --portal\" = ein Login bei Nous fuer alles."
  say "  Oder ganz normal deinen Anbieter waehlen (OpenRouter, Anthropic, …)."
  printf '\n'
  as_hermes "hermes setup" </dev/tty || warn "hermes setup wurde abgebrochen"

  step "Hermes einrichten (2/3) · Messenger"
  say "  Hier verbindest du Telegram, Discord & Co. Hermes baut die Verbindung"
  say "  selbst nach aussen auf. Es muss KEIN Port geoeffnet werden."
  printf '\n'
  as_hermes "hermes gateway setup" </dev/tty || warn "Gateway-Setup wurde abgebrochen"

  step "Hermes einrichten (3/3) · Hintergrunddienst"
  as_hermes "hermes gateway install" && as_hermes "hermes gateway start" \
    && ok "Hermes laeuft jetzt dauerhaft im Hintergrund (auch nach Neustart)" \
    || warn "Dienst nicht gestartet. Spaeter: sudo -iu $HERMES_USER, dann hermes gateway install"

  printf '\n'
  as_hermes "hermes doctor" || true
  next_up "Hermes ist eingerichtet" "Schreib ihm im Messenger. Wenn alles laeuft: --lockdown."
}

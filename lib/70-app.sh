#!/usr/bin/env bash
# Phase 8 :: Zugang fuer die Hermes-App (Handy)
#
# Die App verbindet sich so:   Handy --SSH--> Server --> 127.0.0.1:9120 (Hermes-Webapp)
# Dafuer braucht sie:
#   1. SSH-Host, Port, Benutzer und eine SCHLUESSELDATEI (privater SSH-Schluessel)
#   2. Gateway-Host 127.0.0.1 und Port 9120
#   3. Benutzername und Passwort fuer die Hermes-Webapp
#
# Sicherheit:
#   - Eigener SSH-Benutzer "$APP_USER" mit eigenem Schluessel. Er darf NUR den
#     Tunnel zu 127.0.0.1:9120 aufbauen: keine Shell, kein Terminal, keine
#     anderen Ziele (restrict + permitopen in authorized_keys, Shell nologin).
#   - Die Webapp lauscht nur auf 127.0.0.1. Von aussen ist 9120 nie offen.
#   - Nach --lockdown ist SSH nur noch durch den WireGuard-Tunnel erreichbar.
#     Auf dem Handy muss dann der WireGuard-Tunnel AN sein.

APP_USER="${APP_USER:-hermesapp}"
APP_PORT="${APP_PORT:-9120}"
APP_DIR="$STATE_DIR/app"
APP_KEY="$APP_DIR/hermes-app-key"
APP_INFO="$APP_DIR/verbindung.txt"
APP_JSON="$APP_DIR/verbindung.json"

app_ssh_host() {
  # Nach dem Lockdown geht SSH nur noch durch den Tunnel.
  if state_has "phase.lockdown"; then printf '%s' "$WG_SERVER_IP"; else state_get server.public_ip; fi
}

phase_app() {
  step "Phase 8 · Zugang fuer die Hermes-App"
  [ -x "$(hermes_bin)" ] || die "Hermes ist noch nicht installiert." "Erst --apply laufen lassen."

  say "  Die App baut einen SSH-Tunnel zum Server und spricht dann mit Hermes"
  say "  auf 127.0.0.1:$APP_PORT. Ich lege dafuer an:"
  say "   · einen SSH-Benutzer \"$APP_USER\", der NUR diesen Tunnel darf"
  say "   · eine Schluesseldatei fuer die App"
  say "   · Benutzername und Passwort fuer die Hermes-Webapp"
  printf '\n'

  # --- 1. Tunnel-Benutzer -----------------------------------------------------
  if id "$APP_USER" >/dev/null 2>&1; then
    skip "Benutzer $APP_USER gibt es schon"
  else
    run useradd --create-home --shell /usr/sbin/nologin --comment "Hermes-App Tunnel" "$APP_USER"
    run passwd -l "$APP_USER"
    ok "Benutzer $APP_USER angelegt (keine Shell, kein Passwort)"
  fi

  # --- 2. Schluessel -----------------------------------------------------------
  if [ "$DRY_RUN" = "1" ]; then
    printf '  %s[trocken]%s ed25519-Schluessel in %s erzeugen, nur Tunnel nach 127.0.0.1:%s erlauben\n' \
      "$C_DIM" "$C_RESET" "$APP_DIR" "$APP_PORT"
  else
    mkdir -p "$APP_DIR"; chmod 700 "$APP_DIR"
    if [ -f "$APP_KEY" ]; then
      skip "Schluessel gibt es schon (bleibt, sonst muesstest du die App neu einrichten)"
    else
      ssh-keygen -q -t ed25519 -N "" -C "hermes-app@$(hostname)" -f "$APP_KEY" \
        || die "Schluessel liess sich nicht erzeugen." "ssh-keygen pruefen."
      chmod 600 "$APP_KEY"
      ok "Schluesseldatei erzeugt (ed25519, OpenSSH-Format)"
    fi
    local home="/home/$APP_USER"
    install -d -m 700 -o "$APP_USER" -g "$APP_USER" "$home/.ssh"
    printf 'restrict,port-forwarding,permitopen="127.0.0.1:%s",permitopen="localhost:%s" %s\n' \
      "$APP_PORT" "$APP_PORT" "$(cat "$APP_KEY.pub")" > "$home/.ssh/authorized_keys"
    chown "$APP_USER:$APP_USER" "$home/.ssh/authorized_keys"
    chmod 600 "$home/.ssh/authorized_keys"
    ok "$APP_USER darf nur den Tunnel zu 127.0.0.1:$APP_PORT oeffnen, sonst nichts"
  fi

  # --- 3. Webapp an, nur lokal -------------------------------------------------
  say "  Schalte die Hermes-Webapp ein (nur auf 127.0.0.1). Beim ersten Mal wird sie gebaut, das dauert."
  run as_hermes "hermes webapp --no-open --host 127.0.0.1 --port $APP_PORT </dev/null"

  # --- 4. Zugangsdaten fuer die Webapp ----------------------------------------
  local web_user web_pw=""
  web_user="$(state_get app.web_user)"
  [ -n "$web_user" ] || web_user="$(state_get adminuser.name)"
  [ -n "$web_user" ] || web_user="admin"
  web_user="$(ask_value 'Benutzername fuer die App-Anmeldung?' "$web_user")"
  if [ "$DRY_RUN" = "1" ]; then
    printf '  %s[trocken]%s zufaelliges Passwort erzeugen, hermes webapp password --username %s --password-stdin\n' \
      "$C_DIM" "$C_RESET" "$web_user"
  else
    if [ -f "$APP_DIR/.web_pw" ] && [ "$web_user" = "$(state_get app.web_user)" ]; then
      web_pw="$(cat "$APP_DIR/.web_pw")"
      skip "Passwort fuer $web_user gibt es schon"
    else
      # 24 Zeichen, nur Buchstaben und Ziffern: gut abtippbar, trotzdem stark.
      web_pw="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)"
      printf '%s\n' "$web_pw" | as_hermes "hermes webapp password --username '$web_user' --password-stdin" \
        || die "Hermes hat das Passwort nicht angenommen." "Spaeter: sudo -iu $HERMES_USER hermes webapp password"
      umask 077; printf '%s' "$web_pw" > "$APP_DIR/.web_pw"; umask 022
      state_set "app.web_user" "$web_user"
      as_hermes "hermes gateway restart -y" >/dev/null 2>&1 || warn "Gateway-Neustart klappte nicht. Spaeter: sudo ./install.sh --hermes-setup"
      ok "Anmeldung fuer die App: Benutzer $web_user, Passwort erzeugt"
    fi

    # Selbsttest: antwortet die Webapp lokal?
    local t=0
    until curl -fsS --max-time 3 -o /dev/null "http://127.0.0.1:$APP_PORT/" 2>/dev/null; do
      t=$(( t + 5 )); [ "$t" -ge 60 ] && break; sleep 5
    done
    if curl -fsS --max-time 3 -o /dev/null "http://127.0.0.1:$APP_PORT/" 2>/dev/null; then
      ok "Hermes-Webapp antwortet auf 127.0.0.1:$APP_PORT"
    else
      warn "Webapp antwortet (noch) nicht auf $APP_PORT. Pruefen: sudo -iu $HERMES_USER hermes webapp --status"
    fi
    ss -Hltn "sport = :$APP_PORT" 2>/dev/null | grep -qvE '127\.0\.0\.1|\[::1\]' \
      && warn "Achtung: Port $APP_PORT lauscht nicht nur lokal! Die Firewall blockt ihn trotzdem."

    app_export "$web_user" "$web_pw"
  fi

  state_set "phase.app" "$(date -Iseconds)"
  laptop_env_set "app_dir" "$APP_DIR"
  next_up "App-Zugang steht" "Daten in die App eintragen (siehe Kasten oben)."
}

# Alles, was die App braucht, an EINER Stelle. Wird nach dem Lockdown neu
# geschrieben, weil sich dann der SSH-Host aendert.
app_export() {
  local web_user="${1:-$(state_get app.web_user)}" web_pw="${2:-}"
  [ -n "$web_pw" ] || web_pw="$(cat "$APP_DIR/.web_pw" 2>/dev/null)"
  [ -f "$APP_KEY" ] || return 0
  local host name lock="nein"
  host="$(app_ssh_host)"; name="$(hostname)"
  state_has "phase.lockdown" && lock="ja"

  umask 077
  cat > "$APP_INFO" <<INFO
HERMES-APP · VERBINDUNG                    erstellt $(date '+%d.%m.%Y %H:%M')
=====================================================================

  ▸ SERVER
    SSH host ........... $host
    SSH port ........... 22
    SSH username ....... $APP_USER
    SSH authentication . Private key   ->  Datei: hermes-app-key

  ▸ GATEWAY
    Gateway host ....... 127.0.0.1
    Gateway port ....... $APP_PORT
    Name ............... $name

  ▸ SIGN IN
    Method ............. Password
    Username ........... $web_user
    Password ........... $web_pw
    Remember password .. an

=====================================================================
  WireGuard-Tunnel auf dem Handy noetig: $lock
  $( [ "$lock" = "ja" ] && printf 'SSH geht nur noch durch den Tunnel. Erst Tunnel AN, dann App verbinden.' || printf 'Nach --lockdown wird der SSH host zu %s (dann Tunnel noetig).' "$WG_SERVER_IP")

  Diese Datei und hermes-app-key sind wie ein Haustuerschluessel.
  Nicht in Chats, Mails oder Cloud-Ordner legen. Nach dem Eintragen loeschen.
INFO

  # Maschinenlesbar, z. B. fuer ein spaeteres Import-Feature der App.
  local key_json
  key_json="$(awk '{printf "%s\\n", $0}' "$APP_KEY")"
  cat > "$APP_JSON" <<JSON
{
  "name": "$name",
  "ssh": {
    "host": "$host",
    "port": 22,
    "username": "$APP_USER",
    "auth": "private_key",
    "private_key": "$key_json"
  },
  "gateway": { "host": "127.0.0.1", "port": $APP_PORT },
  "sign_in": { "method": "password", "username": "$web_user", "password": "$web_pw" },
  "wireguard_required": $( [ "$lock" = "ja" ] && echo true || echo false ),
  "wireguard_server_ip": "$WG_SERVER_IP"
}
JSON
  chmod 600 "$APP_INFO" "$APP_JSON"
  umask 022
  laptop_env_set "app_ssh_host" "$host"

  printf '\n'
  sed 's/^/  /' "$APP_INFO"
  printf '\n  %sSchluessel aufs Handy:%s QR-Code scannen, Text kopieren, in der App "Paste" druecken.\n' "$C_BOLD" "$C_RESET"
  printf '  (Oder die Datei hermes-app-key per Kabel/AirDrop uebertragen und "Import a private key".)\n\n'
  qrencode -t ansiutf8 < "$APP_KEY" 2>/dev/null || warn "qrencode fehlt – Datei $APP_KEY manuell uebertragen"
  printf '\n  Spaeter nochmal anzeigen:  sudo %s/install.sh --app-info\n' "${SCRIPT_DIR:-/opt/hermes-shield}"
  log "APP export geschrieben ($APP_DIR)"
}

app_show() {
  need_root
  [ -f "$APP_INFO" ] || die "Es gibt noch keinen App-Zugang." "Erst: sudo ./install.sh --app"
  app_export
}

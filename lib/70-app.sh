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

  # --- 3. Zugangsdaten fuer die Webapp (VOR dem Start, damit sie gleich gelten) ---
  local web_user web_pw="" neu=0
  web_user="$(state_get app.web_user)"
  [ -n "$web_user" ] || web_user="$(state_get adminuser.name)"
  [ -n "$web_user" ] || web_user="admin"
  while :; do
    web_user="$(ask_value 'Benutzername fuer die App-Anmeldung?' "$web_user")"
    [[ "$web_user" =~ ^[A-Za-z0-9._-]{1,32}$ ]] && break
    warn "Nur Buchstaben, Ziffern, Punkt, Strich, Unterstrich."
  done
  if [ "$DRY_RUN" = "1" ]; then
    printf '  %s[trocken]%s zufaelliges Passwort, hermes webapp password --username %s --password-stdin\n' "$C_DIM" "$C_RESET" "$web_user"
  else
    if [ -f "$APP_DIR/.web_pw" ] && [ "$web_user" = "$(state_get app.web_user)" ] && [ "${APP_NEW_PW:-0}" != "1" ]; then
      web_pw="$(cat "$APP_DIR/.web_pw")"
    else
      app_set_password "$web_user" || die "Hermes hat das Passwort nicht angenommen." "Spaeter: sudo ./install.sh --app"
      web_pw="$(cat "$APP_DIR/.web_pw")"; neu=1
    fi
  fi

  # --- 4. Webapp einschalten ---------------------------------------------------
  # WICHTIG: Auf 127.0.0.1 laesst Hermes KEINE Passwort-Anmeldung zu (dann nur per
  # Einmal-Link am Server). Deshalb binden wir an die Tunnel-Adresse $WG_SERVER_IP:
  #   - Hermes verlangt dort Benutzer + Passwort (genau das, was die App will)
  #   - Hermes bindet automatisch zusaetzlich 127.0.0.1:$APP_PORT, dort kommt die App
  #     per SSH-Tunnel an ("Gateway host 127.0.0.1")
  #   - aus dem Internet bleibt der Port zu: die Adresse gibt es nur im Tunnel,
  #     und die Firewall laesst von aussen nichts rein
  # ip_nonlocal_bind: Hermes darf die Adresse binden, auch wenn er beim Hochfahren
  # schneller ist als der Tunnel.
  write_file /etc/sysctl.d/99-hermes-shield.conf 644 <<'SYSCTL'
# hermes-shield: Hermes-Webapp darf die Tunnel-Adresse binden, bevor wg0 oben ist
net.ipv4.ip_nonlocal_bind = 1
SYSCTL
  run_soft sysctl -q -p /etc/sysctl.d/99-hermes-shield.conf
  say "  Schalte die Hermes-Webapp ein. Beim ersten Mal wird sie gebaut, das dauert."
  run as_hermes "hermes webapp --no-open --host $WG_SERVER_IP --port $APP_PORT </dev/null"
  run_soft as_hermes "hermes gateway restart -y </dev/null"

  if [ "$DRY_RUN" != "1" ]; then
    # --- 5. Selbsttest: genau die Anmeldung, die die App macht -------------------
    local code t=0
    printf '  Teste die Anmeldung wie die App '
    while :; do
      code="$(app_login_test "$web_user" "$web_pw")"
      case "$code" in 200|401|403|404) break ;; esac
      t=$(( t + 5 )); [ "$t" -ge 90 ] && break
      printf '.'; sleep 5
    done
    printf '\n'
    case "$code" in
      200) ok "Anmeldung klappt (Benutzer $web_user) – genau so wie in der App" ;;
      401)
        if [ "$neu" = "0" ]; then
          warn "Altes Passwort passt nicht mehr. Ich setze ein neues."
          app_set_password "$web_user" && web_pw="$(cat "$APP_DIR/.web_pw")"
          run_soft as_hermes "hermes gateway restart -y </dev/null"; sleep 8
          code="$(app_login_test "$web_user" "$web_pw")"
          [ "$code" = "200" ] && ok "Anmeldung klappt mit dem neuen Passwort" \
            || warn "Anmeldung klappt immer noch nicht (HTTP $code). Log: sudo -iu $HERMES_USER hermes gateway status"
        else
          warn "Hermes lehnt das frisch gesetzte Passwort ab (HTTP 401). Pruefen: sudo -iu $HERMES_USER hermes webapp --status"
        fi ;;
      403) warn "Hermes laesst keine Passwort-Anmeldung zu (HTTP 403). Webapp laeuft vermutlich noch nur auf 127.0.0.1." ;;
      404) warn "Die Passwort-Anmeldung ist in Hermes nicht aktiv (HTTP 404). Gateway neu starten: sudo -iu $HERMES_USER hermes gateway restart" ;;
      429) warn "Zu viele Fehlversuche (HTTP 429). In ein paar Minuten nochmal: sudo ./install.sh --app" ;;
      *)   warn "Webapp antwortet nicht auf 127.0.0.1:$APP_PORT (HTTP ${code:-keine Antwort}). Pruefen: sudo -iu $HERMES_USER hermes webapp --status" ;;
    esac
    ss -Hltn "sport = :$APP_PORT" 2>/dev/null | grep -E '0\.0\.0\.0|\[::\]|\*:' >/dev/null \
      && warn "Achtung: Port $APP_PORT lauscht auf ALLEN Adressen. Die Firewall blockt ihn, trotzdem bitte melden."
    [ "$neu" = "1" ] && ok "Anmeldung fuer die App: Benutzer $web_user, Passwort neu erzeugt"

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

# Neues zufaelliges Passwort setzen und merken. 20 Zeichen, nur Buchstaben und
# Ziffern ohne Verwechsler (0/O, 1/l/I): gut abtippbar, trotzdem stark.
app_set_password() {
  local user="$1" pw
  pw="$(LC_ALL=C tr -dc 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789' </dev/urandom | head -c 20)"
  printf '%s\n' "$pw" | as_hermes "hermes webapp password --username '$user' --password-stdin" >/dev/null 2>&1 || return 1
  mkdir -p "$APP_DIR"; umask 077; printf '%s' "$pw" > "$APP_DIR/.web_pw"; umask 022
  state_set "app.web_user" "$user"
}

# HTTP-Code der Passwort-Anmeldung, genau wie die App sie macht (durch 127.0.0.1).
app_login_test() {
  curl -s -o /dev/null -w '%{http_code}' --max-time 8 \
    -H 'Content-Type: application/json' -H "Host: 127.0.0.1:$APP_PORT" \
    --data "{\"provider\":\"basic\",\"username\":\"$1\",\"password\":\"$2\"}" \
    "http://127.0.0.1:$APP_PORT/auth/password-login" 2>/dev/null
}

app_show() {
  need_root
  [ -f "$APP_INFO" ] || die "Es gibt noch keinen App-Zugang." "Erst: sudo ./install.sh --app"
  app_export
}

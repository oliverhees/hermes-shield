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
#
# Die DESKTOP-App arbeitet anders (geprueft im Quellcode von hermes-agent,
# apps/desktop/electron/remote-lifecycle.ts + ssh-gateway-attach.ts):
#   Laptop --SSH--> Server, dann fuehrt sie dort BEFEHLE aus:
#     bash -lc 'command -v hermes', ~/.local/bin/hermes, hermes gateway attach …
#   und leitet danach einen Loopback-Port weiter.
#   -> Sie muss sich als der Benutzer einloggen, dem Hermes gehoert ($HERMES_USER).
#      Mit "$APP_USER" (keine Shell, kein Hermes) meldet sie "Hermes is not installed".
#   -> Login nur per Schluessel (sie nutzt ssh mit BatchMode, Passwort geht nicht).
#   Dafuer bekommt $HERMES_USER einen EIGENEN Desktop-Schluessel:
#     restrict,pty,port-forwarding,permitopen nur auf 127.0.0.1/localhost
#   Kein Agent-/X11-Forwarding, keine Weiterleitung zu anderen Rechnern.
#   Ehrlich: Wer diesen Schluessel hat, hat eine Shell als $HERMES_USER (ohne
#   root, ohne sudo ausser hermes-apt). Genau das kann Hermes selbst auch.

APP_USER="${APP_USER:-hermesapp}"
APP_PORT="${APP_PORT:-9120}"
APP_DIR="$STATE_DIR/app"
APP_KEY="$APP_DIR/hermes-app-key"
APP_INFO="$APP_DIR/verbindung.txt"
APP_JSON="$APP_DIR/verbindung.json"
APP_MD="$APP_DIR/ZUGANGSDATEN.md"
DESKTOP_KEY="$APP_DIR/hermes-desktop-key"
DESKTOP_MARK="hermes-shield-desktop"
APP_SSHD_DROPIN="/etc/ssh/sshd_config.d/01-hermes-shield-app.conf"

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
  fi

  # --- 6. Zugang fuer die Desktop-App (Mac/Windows/Linux) ---------------------
  app_desktop_access
  app_sshd_limits

  if [ "$DRY_RUN" != "1" ]; then
    app_desktop_test
    app_export "$web_user" "$web_pw"
  fi

  state_set "phase.app" "$(date -Iseconds)"
  laptop_env_set "app_dir" "$APP_DIR"
  next_up "App-Zugang steht (Handy + Desktop)" "Daten in die Apps eintragen. Alles steht in ZUGANGSDATEN.md."
}

# Desktop-App: eigener Schluessel fuer den Benutzer $HERMES_USER.
# Die authorized_keys von $HERMES_USER wird ALS $HERMES_USER geschrieben, nie als
# root: Hermes kann seinen Home-Ordner selbst veraendern (z. B. einen Symlink auf
# /etc/shadow legen). root wuerde dem folgen, ein normaler Benutzer nicht.
app_desktop_access() {
  say "  Desktop-App: Sie loggt sich als \"$HERMES_USER\" ein (dort wohnt Hermes)."
  if [ "$DRY_RUN" = "1" ]; then
    printf '  %s[trocken]%s ed25519-Schluessel %s erzeugen, fuer %s eintragen (restrict,pty,nur Loopback-Weiterleitung)\n' \
      "$C_DIM" "$C_RESET" "$DESKTOP_KEY" "$HERMES_USER"
    return 0
  fi
  mkdir -p "$APP_DIR"; chmod 700 "$APP_DIR"
  if [ -f "$DESKTOP_KEY" ]; then
    skip "Desktop-Schluessel gibt es schon (bleibt)"
  else
    ssh-keygen -q -t ed25519 -N "" -C "$DESKTOP_MARK@$(hostname)" -f "$DESKTOP_KEY" \
      || die "Desktop-Schluessel liess sich nicht erzeugen." "ssh-keygen pruefen."
    chmod 600 "$DESKTOP_KEY"
    ok "Desktop-Schluessel erzeugt (ed25519)"
  fi

  local zeile
  zeile="restrict,pty,port-forwarding,permitopen=\"127.0.0.1:*\",permitopen=\"localhost:*\" $(cat "$DESKTOP_KEY.pub")"
  # Alte Zeile von uns ersetzen, alle anderen Zeilen bleiben unangetastet.
  # setsid + Ausgaben weg: der Prozess als $HERMES_USER bekommt KEIN Terminal von
  # root in die Hand (sonst koennte Hermes per TIOCSTI Tasten in root-Shell schieben).
  if printf '%s\n' "$zeile" | setsid -w runuser -u "$HERMES_USER" -- env HOME="/home/$HERMES_USER" MARK="$DESKTOP_MARK@" sh -c '
      umask 077; cd "$HOME" || exit 1
      mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh" || exit 1
      f="$HOME/.ssh/authorized_keys"
      [ -L "$f" ] && rm -f "$f"
      touch "$f" || exit 1
      { grep -vF "$MARK" "$f" || true; cat; } > "$f.neu" && mv -f "$f.neu" "$f" && chmod 600 "$f"' >/dev/null 2>&1; then
    ok "Desktop-Schluessel fuer $HERMES_USER eingetragen (nur Loopback-Weiterleitung, kein Agent/X11)"
  else
    warn "Konnte den Desktop-Schluessel nicht eintragen. Spaeter: sudo ./install.sh --app"
  fi
}

# SSH-Grenzen fuer die beiden App-Benutzer, zusaetzlich zu den Optionen in
# authorized_keys. Wichtig: "port-forwarding" in authorized_keys erlaubt auch
# -R (einen Port AUF dem Server oeffnen). permitopen begrenzt nur -L.
# Die Apps brauchen nur -L, also: AllowTcpForwarding local.
# Eigene Datei, wird vor dem Neuladen mit sshd -t geprueft. Betrifft nur diese
# zwei Benutzer, dein Admin-Login bleibt unberuehrt.
app_sshd_limits() {
  write_file "$APP_SSHD_DROPIN" 644 <<CONF
# hermes-shield: Grenzen fuer die App-Zugaenge (Handy: $APP_USER, Desktop: $HERMES_USER)
Match User $APP_USER,$HERMES_USER
    AllowTcpForwarding local
    PermitOpen 127.0.0.1:* localhost:*
    AllowStreamLocalForwarding no
    AllowAgentForwarding no
    X11Forwarding no
    PermitTunnel no
    GatewayPorts no
    PasswordAuthentication no
    KbdInteractiveAuthentication no
CONF
  [ "$DRY_RUN" = "1" ] && return 0
  if sshd -t 2>/dev/null; then
    ssh_reload && ok "SSH-Grenzen fuer die App-Benutzer aktiv (nur -L, kein -R, kein Agent)"
  else
    rm -f "$APP_SSHD_DROPIN"
    warn "SSH-Grenzen fuer die App-Benutzer passten nicht zu diesem sshd und wurden entfernt."
  fi
}

# Nachruesten auf Servern, die den App-Zugang schon haben (vor dem Desktop-Fix).
# Fragt nichts, aendert nichts am Handy-Zugang.
app_desktop_upgrade() {
  step "Zugang fuer die Desktop-App"
  [ -x "$(hermes_bin)" ] || die "Hermes ist noch nicht installiert." "Erst --apply laufen lassen."
  [ -f "$APP_KEY" ] || die "Es gibt noch keinen App-Zugang." "Erst: sudo ./install.sh --app"
  app_desktop_access
  app_sshd_limits
  [ "$DRY_RUN" = "1" ] && return 0
  app_desktop_test
  app_export >/dev/null
  ok "ZUGANGSDATEN.md aktualisiert: $APP_MD"
  next_up "Desktop-App-Zugang steht" "In der Desktop-App als SSH-Verbindung eintragen (siehe ZUGANGSDATEN.md)."
}

# Prueft genau das, was die Desktop-App beim Verbinden prueft.
app_desktop_test() {
  local ssh_opts=(-i "$DESKTOP_KEY" -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=8
                  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
  local aus
  aus="$(timeout 30 ssh -n "${ssh_opts[@]}" "$HERMES_USER@127.0.0.1" \
        'sh -c '"'"'test -x "$HOME/.local/bin/hermes" && command -v python3 >/dev/null && echo HERMES_OK'"'"'' 2>&1)"
  case "$aus" in
    *HERMES_OK*) ok "Desktop-Test: Login als $HERMES_USER klappt, Hermes wird gefunden" ;;
    *Permission\ denied*) warn "Desktop-Test: Schluessel wird abgelehnt. Pruefen: ls -la /home/$HERMES_USER/.ssh" ;;
    *) warn "Desktop-Test fehlgeschlagen: $(printf '%s' "$aus" | tail -n1 | tr -cd '[:print:]' | cut -c1-160)" ;;
  esac
  if timeout 30 ssh -n "${ssh_opts[@]}" "$HERMES_USER@127.0.0.1" \
       '"$HOME/.local/bin/hermes" gateway tickets --probe --json </dev/null' >/dev/null 2>&1; then
    ok "Desktop-Test: Gateway nimmt Desktop-Verbindungen an (gateway attach)"
  else
    skip "Gateway-Anbindung nicht bestaetigt. Die Desktop-App nutzt dann ihren Ersatzweg (serve --isolated)."
  fi
}

# Alles, was die Apps brauchen, an EINER Stelle. Wird nach dem Lockdown neu
# geschrieben, weil sich dann der SSH-Host aendert.
#   verbindung.txt    Kurzfassung Handy-App (zum Abtippen, wird angezeigt)
#   verbindung.json   maschinenlesbar
#   ZUGANGSDATEN.md   ALLES: Handy, Desktop, Tunnel, Schluessel, Hilfe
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

  Desktop-App (Mac/Windows/Linux): siehe ZUGANGSDATEN.md
    SSH host $HERMES_USER@$host:22, Schluesseldatei hermes-desktop-key

  Diese Datei und die Schluessel sind wie ein Haustuerschluessel.
  Nicht in Chats, Mails oder Cloud-Ordner legen. Nach dem Eintragen loeschen.
INFO

  # Maschinenlesbar, z. B. fuer ein spaeteres Import-Feature der App.
  local key_json desk_json=""
  key_json="$(awk '{printf "%s\\n", $0}' "$APP_KEY")"
  [ -f "$DESKTOP_KEY" ] && desk_json="$(awk '{printf "%s\\n", $0}' "$DESKTOP_KEY")"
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
  "desktop": {
    "ssh_host": "$HERMES_USER@$host:22",
    "hermes_path": "$(hermes_bin)",
    "private_key": "$desk_json",
    "remote_url": "http://$WG_SERVER_IP:$APP_PORT"
  },
  "wireguard_required": $( [ "$lock" = "ja" ] && echo true || echo false ),
  "wireguard_server_ip": "$WG_SERVER_IP"
}
JSON
  app_write_md "$host" "$name" "$lock" "$web_user" "$web_pw"
  chmod 600 "$APP_INFO" "$APP_JSON" "$APP_MD"
  umask 022
  laptop_env_set "app_ssh_host" "$host"
  laptop_env_set "app_md" "$APP_MD"

  printf '\n'
  sed 's/^/  /' "$APP_INFO"
  printf '\n  %sSchluessel aufs Handy:%s QR-Code scannen, Text kopieren, in der App "Paste" druecken.\n' "$C_BOLD" "$C_RESET"
  printf '  (Oder die Datei hermes-app-key per Kabel/AirDrop uebertragen und "Import a private key".)\n\n'
  qrencode -t ansiutf8 < "$APP_KEY" 2>/dev/null || warn "qrencode fehlt – Datei $APP_KEY manuell uebertragen"
  printf '\n  %sAlles zusammen (Handy + Desktop):%s %s\n' "$C_BOLD" "$C_RESET" "$APP_MD"
  printf '  Spaeter nochmal anzeigen:  sudo %s/install.sh --app-info\n' "${SCRIPT_DIR:-/opt/hermes-shield}"
  log "APP export geschrieben ($APP_DIR)"
}

# Die eine Datei mit allem. Markdown, damit sie ueberall gut lesbar ist
# (Editor, GitHub, Obsidian, Passwortmanager-Notiz).
app_write_md() {
  local host="$1" name="$2" lock="$3" web_user="$4" web_pw="$5"
  local wg_hinweis
  if [ "$lock" = "ja" ]; then
    wg_hinweis="**Ja.** SSH geht nur noch durch den Tunnel. Erst WireGuard AN, dann die App verbinden."
  else
    wg_hinweis="Noch nicht (Lockdown fehlt). Nach \`--lockdown\` wird der SSH-Host zu \`$WG_SERVER_IP\`."
  fi
  {
    cat <<MD
# 🛡️ Hermes-Server \`$name\` · Deine Zugangsdaten

> Erstellt am $(date '+%d.%m.%Y um %H:%M') von hermes-shield.
>
> ⚠️ **Diese Datei ist ein Generalschlüssel.** Sie enthält Passwörter und private Schlüssel.
> In den Passwortmanager legen (als sichere Notiz) und danach hier löschen.
> Nicht in Chats, Mails oder Cloud-Ordner.

---

## 🧭 Auf einen Blick

| Was | Wert |
|---|---|
| Server (Name) | \`$name\` |
| SSH-Host | \`$host\` |
| WireGuard nötig? | $wg_hinweis |
| Handy-App: SSH-Benutzer | \`$APP_USER\` (Schlüssel: \`hermes-app-key\`) |
| Desktop-App: SSH-Benutzer | \`$HERMES_USER\` (Schlüssel: \`hermes-desktop-key\`) |
| App-Anmeldung | \`$web_user\` / \`$web_pw\` |

**Warum zwei Benutzer?**

- 📱 Die **Handy-App** braucht nur einen Tunnel zur Webapp. Ihr Benutzer \`$APP_USER\` darf genau das, sonst nichts.
- 💻 Die **Desktop-App** startet Hermes-Befehle direkt auf dem Server. Sie muss sich deshalb als \`$HERMES_USER\` einloggen, dort wohnt Hermes.
- ❌ Desktop mit \`$APP_USER\` = Fehler *"Hermes is not installed on the remote host"*.

---

## 📱 1. Handy-App

### Schritt 1 · WireGuard aufs Handy

- [ ] WireGuard-App installieren
- [ ] Plus → **"Aus QR-Code erstellen"** → QR scannen
  (QR nochmal zeigen: \`sudo /opt/hermes-shield/install.sh --handy-qr\`)
- [ ] Tunnel **AN**

### Schritt 2 · Hermes-App → Connect

| Feld | Eintrag |
|---|---|
| SSH host | \`$host\` |
| SSH port | \`22\` |
| SSH username | \`$APP_USER\` |
| SSH authentication | **Private key** → Paste oder Import (Schlüssel unten) |
| Gateway host | \`127.0.0.1\` |
| Gateway port | \`$APP_PORT\` |
| Name | \`$name\` |
| Sign in → Method | **Password** |
| Username | \`$web_user\` |
| Password | \`$web_pw\` |
| Remember password | an |

### Schlüssel für die Handy-App (\`hermes-app-key\`)

\`\`\`text
MD
    cat "$APP_KEY"
    cat <<MD
\`\`\`

---

## 💻 2. Desktop-App (Mac, Windows, Linux)

**Vorher:** WireGuard auf dem Laptop **AN**.

### Weg A · SSH (empfohlen)

Chats laufen auf dem Server weiter, auch wenn du die App schließt.

1. Schlüssel speichern (macht das Laptop-Script automatisch):
   - Mac/Linux: \`~/.ssh/hermes-shield/<name>-desktop\`
   - Windows: \`%USERPROFILE%\\.ssh\\hermes-shield\\<name>-desktop\`
2. Eintrag in \`~/.ssh/config\` (macht das Laptop-Script automatisch):

\`\`\`text
Host <name>-desktop
    HostName $host
    User $HERMES_USER
    IdentityFile ~/.ssh/hermes-shield/<name>-desktop
    IdentitiesOnly yes
    HostKeyAlias hermes-shield-<name>
    ServerAliveInterval 30
\`\`\`

3. Desktop-App → **Settings → Machines → Add** → Art **SSH**

| Feld | Eintrag |
|---|---|
| SSH host | \`<name>-desktop\` (der Eintrag aus Schritt 2) |
| Hermes path | \`$(hermes_bin)\` (darf auch leer bleiben) |

4. **Save connection** → **Test** → warten auf *"Reachable"* ✅

> 💡 \`<name>\` ist der Name, den du im Laptop-Script vergeben hast.
> Kommt die Datei vom Laptop-Script, steht ganz unten dein fertiger Eintrag.

**Test im Terminal** (muss den Pfad zu hermes ausgeben):

\`\`\`bash
ssh <name>-desktop 'command -v hermes || ls ~/.local/bin/hermes'
\`\`\`

### Weg B · Remote-URL (ohne SSH, nur im Tunnel)

Falls Weg A nicht klappt. Geht nur mit WireGuard AN.

| Feld | Eintrag |
|---|---|
| Art | **Remote machine** |
| URL | \`http://$WG_SERVER_IP:$APP_PORT\` |
| Anmeldung | **Sign in** → \`$web_user\` / \`$web_pw\` |

### Schlüssel für die Desktop-App (\`hermes-desktop-key\`)

\`\`\`text
MD
    if [ -f "$DESKTOP_KEY" ]; then cat "$DESKTOP_KEY"; else printf '(noch nicht erzeugt: sudo /opt/hermes-shield/install.sh --app)\n'; fi
    cat <<MD
\`\`\`

---

## 🌐 3. WireGuard-Tunnel

| Was | Wert |
|---|---|
| Server im Tunnel | \`$WG_SERVER_IP\` |
| Port (UDP) | \`$WG_PORT\` |
| Laptop | \`10.9.0.2\` |
| Handy | \`10.9.0.3\` |

### Handy-Tunnel (\`wireguard-handy.conf\`)

\`\`\`ini
MD
    if [ -f "$WG_DIR/handy.conf" ]; then cat "$WG_DIR/handy.conf"; else printf '(nicht vorhanden)\n'; fi
    cat <<MD
\`\`\`

### Laptop-Tunnel (\`wireguard-laptop.conf\`)

\`\`\`ini
MD
    if [ -f "$WG_DIR/laptop.conf" ]; then cat "$WG_DIR/laptop.conf"; else printf '(nicht vorhanden)\n'; fi
    cat <<MD
\`\`\`

---

## 🆘 4. Wenn etwas nicht geht

| Problem | Lösung |
|---|---|
| Desktop: *"Hermes is not installed on the remote host"* | Falscher Benutzer. SSH host muss \`$HERMES_USER\` nutzen (Weg A), **nicht** \`$APP_USER\`. |
| Desktop: *"Permission denied (publickey)"* | Schlüssel fehlt in \`~/.ssh/config\` oder falsche Datei. Laptop-Script nochmal starten. |
| Desktop/Handy: Zeitüberschreitung | WireGuard-Tunnel ist aus. Einschalten. |
| Handy: Login abgelehnt | Neues Passwort: \`sudo /opt/hermes-shield/install.sh --app-new-password\` |
| Alles nochmal anzeigen | \`sudo /opt/hermes-shield/install.sh --app-info\` |
| Zustand prüfen | \`sudo /opt/hermes-shield/install.sh --status\` |
| Ausgesperrt | \`NOTFALL.md\` im Repo |

---

## 🔐 5. Sicherheit in einem Satz pro Punkt

- Von außen ist nur UDP \`$WG_PORT\` (WireGuard) offen. Alles andere geht nur im Tunnel.
- \`$APP_USER\` (Handy): keine Shell, darf nur den Tunnel zu \`127.0.0.1:$APP_PORT\`.
- \`$HERMES_USER\` (Desktop): Shell ohne root, sudo nur fuer \`hermes-apt\` (Pakete aus den offiziellen Quellen). Weiterleitung nur auf \`127.0.0.1\`, kein Agent- oder X11-Forwarding.
- Wer \`hermes-desktop-key\` hat, kann alles, was Hermes kann. Schlüssel also gut wegschließen.
- Schlüssel verloren? Neu erzeugen: auf dem Server \`/var/lib/hermes-shield/app/hermes-desktop-key*\` löschen, dann \`sudo /opt/hermes-shield/install.sh --desktop\`.
MD
  } > "$APP_MD"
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

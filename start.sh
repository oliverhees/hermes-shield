#!/usr/bin/env bash
#
#   hermes-shield · Start auf deinem Laptop (Mac und Linux)
#
#   Ein Befehl, der Rest wird erklaert:
#     curl -fsSL https://raw.githubusercontent.com/oliverhees/hermes-shield/main/start.sh -o start.sh && bash start.sh
#
#   Was dieses Script macht:
#     1. SSH-Schluessel anlegen und sauber in ~/.ssh/config eintragen
#     2. Dich durch die Server-Bestellung fuehren (netcup, Contabo, Hetzner, …)
#     3. Ersten Login testen (notfalls einmal mit dem Root-Passwort vom Anbieter)
#     4. Den Server-Teil hochladen und dort starten
#     5. Nach jedem riskanten Schritt von aussen pruefen und bestaetigen
#     6. WireGuard auf deinem Laptop einrichten und den Tunnel testen
#     7. Hermes einrichten und alle Daten fuer die Hermes-App bereitlegen
#
#   Es kann jederzeit abgebrochen und neu gestartet werden. Es merkt sich, wo es war.
#
set -uo pipefail

REPO_TARBALL="https://github.com/oliverhees/hermes-shield/archive/refs/heads/main.tar.gz"
STATE_HOME="$HOME/.hermes-shield"
KEY_DIR="$HOME/.ssh/hermes-shield"
SSH_CONFIG="$HOME/.ssh/config"
SERVER_DIR="/opt/hermes-shield"
SRV_STATE="/var/lib/hermes-shield"
WG_PORT="51821"
EXIT_REBOOT=75

# ---------------------------------------------------------------------------
# Ausgabe
# ---------------------------------------------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_RESET=$'\033[0m'; C_DIM=$'\033[2m'; C_BOLD=$'\033[1m'
  C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_BLUE=$'\033[34m'
else
  C_RESET=""; C_DIM=""; C_BOLD=""; C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""
fi
say()  { printf '%s\n' "$*"; }
ok()   { printf '  %s✓%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '  %s!%s %s\n' "$C_YELLOW" "$C_RESET" "$*"; }
err()  { printf '  %s✗%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
skip() { printf '  %s–%s %s\n' "$C_DIM" "$C_RESET" "$*"; }
step() { printf '\n%s%s%s\n%s%s%s\n' "$C_BOLD" "$*" "$C_RESET" "$C_DIM" "$(printf '─%.0s' $(seq 1 ${#1}))" "$C_RESET"; }
die()  { printf '\n%s ABBRUCH %s %s\n' "$C_RED$C_BOLD" "$C_RESET" "$1" >&2; [ -n "${2:-}" ] && printf '  Das hilft: %s\n' "$2" >&2; printf '\n' >&2; exit 1; }

next_up() {
  printf '\n'
  printf '  %s✓ Erledigt:%s      %s\n' "$C_GREEN$C_BOLD" "$C_RESET" "$1"
  printf '  %s▶ Als Naechstes:%s %s\n' "$C_BLUE$C_BOLD" "$C_RESET" "$2"
  [ -n "${3:-}" ] && printf '  %s⏸ Du musst jetzt:%s %s\n' "$C_YELLOW$C_BOLD" "$C_RESET" "$3"
  printf '\n'
}
pause_enter() { flush_tty; printf '  %s[Enter] wenn du so weit bist%s ' "$C_BOLD" "$C_RESET"; read -r _ </dev/tty || true; }
# Tasten, die waehrend des Wartens gedrueckt wurden, verwerfen. Sonst beantwortet
# ein frueheres Enter die naechste Frage, bevor sie ueberhaupt gelesen wurde.
flush_tty() { local _x; while read -r -t 0.05 -n 1 _x </dev/tty 2>/dev/null; do :; done; }
ask_value() { local a; flush_tty; read -r -p "  $1 [$2] " a </dev/tty || a=""; printf '%s' "${a:-$2}"; }
ask_yn() {
  local a hint; [ "${2:-n}" = "j" ] && hint="[J/n]" || hint="[j/N]"
  flush_tty
  read -r -p "  $1 $hint " a </dev/tty || a=""; a="${a:-${2:-n}}"
  # tr statt ${a,,}: das bash 3.2 auf dem Mac kennt die Kleinschreib-Ersetzung nicht.
  case "$(printf '%s' "$a" | tr '[:upper:]' '[:lower:]')" in j|ja|y|yes) return 0 ;; *) return 1 ;; esac
}

trap 'printf "\n\n  Abgebrochen. Kein Problem: einfach nochmal starten, ich mache da weiter, wo wir waren.\n\n"; exit 130' INT

# ---------------------------------------------------------------------------
# Zustand (lokal, pro Server)
# ---------------------------------------------------------------------------
mkdir -p "$STATE_HOME"; chmod 700 "$STATE_HOME"
state_file() { printf '%s/%s.env' "$STATE_HOME" "$NAME"; }
state_set() { local f; f="$(state_file)"; touch "$f"; grep -v "^$1=" "$f" > "$f.tmp" 2>/dev/null || true; printf '%s=%s\n' "$1" "$2" >> "$f.tmp"; mv "$f.tmp" "$f"; }
state_get() { sed -n "s/^$1=//p" "$(state_file)" 2>/dev/null | head -n1; }

# ---------------------------------------------------------------------------
# System
# ---------------------------------------------------------------------------
OS="$(uname -s)"
case "$OS" in
  Darwin) OS="mac" ;;
  Linux)  OS="linux" ;;
  *) die "Dieses Script laeuft auf Mac und Linux." "Auf Windows: PowerShell oeffnen und start.ps1 verwenden (siehe README)." ;;
esac
for t in ssh ssh-keygen scp curl tar; do
  command -v "$t" >/dev/null 2>&1 || die "Das Programm '$t' fehlt auf deinem Rechner." "Auf dem Mac: Xcode-Kommandozeilenwerkzeuge installieren (xcode-select --install). Auf Linux: openssh-client installieren."
done

clipboard() {
  if command -v pbcopy >/dev/null 2>&1; then pbcopy; return 0; fi
  if command -v wl-copy >/dev/null 2>&1; then wl-copy; return 0; fi
  if command -v xclip >/dev/null 2>&1; then xclip -selection clipboard; return 0; fi
  cat >/dev/null; return 1
}

# ssh_ok: kommt man rein? (ohne Rueckfragen, Hostkey beim ersten Mal annehmen)
# Der letzte Fehler landet in SSH_LAST_ERR, damit wir ihn zeigen koennen.
SSH_LAST_ERR=""
ssh_ok() {
  SSH_LAST_ERR="$(ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new "$NAME" true 2>&1 >/dev/null)"
}

# Anbieter vergeben IP-Adressen wieder. Ein alter Fingerabdruck in known_hosts
# fuer diese IP gehoert dann zu einem fremden, laengst geloeschten Server.
# Bei einem gerade frisch bestellten Server darf der Eintrag weg.
forget_hostkey() {
  local ip="$1"
  ssh-keygen -F "$ip" >/dev/null 2>&1 || return 0
  ssh-keygen -R "$ip" >/dev/null 2>&1 && skip "Alter Fingerabdruck fuer $ip aus known_hosts entfernt (IP wurde frueher schon mal vergeben)"
}

# wait_ssh <sekunden>: wartet, bis der Server per SSH antwortet
wait_ssh() {
  local max="${1:-180}" t=0
  printf '  Warte auf den Server '
  while [ "$t" -lt "$max" ]; do
    ssh_ok && { printf '\n'; return 0; }
    # Server antwortet, lehnt aber ab: Warten bringt nichts, sofort zur Auswahl.
    case "$SSH_LAST_ERR" in
      *"Permission denied"*|*"HOST IDENTIFICATION HAS CHANGED"*) printf '\n'; return 1 ;;
    esac
    printf '.'; sleep 5; t=$(( t + 5 ))
  done
  printf '\n'; return 1
}

# Host-Block in ~/.ssh/config schreiben (ersetzt einen bestehenden Block gleichen Namens)
write_ssh_config() {
  local user="$1" host="${2:-}"
  mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
  [ -f "$SSH_CONFIG" ] || { touch "$SSH_CONFIG"; chmod 600 "$SSH_CONFIG"; }
  # bestehenden Block entfernen: von "Host NAME" bis vor den naechsten "Host "
  awk -v name="$NAME" '
    /^Host / { drop = ($2 == name) }
    !drop { print }
  ' "$SSH_CONFIG" > "$SSH_CONFIG.tmp" && mv "$SSH_CONFIG.tmp" "$SSH_CONFIG"
  {
    printf 'Host %s\n' "$NAME"
    [ -n "$host" ] && printf '    HostName %s\n' "$host"
    printf '    User %s\n' "$user"
    printf '    IdentityFile %s/%s\n' "$KEY_DIR" "$NAME"
    printf '    IdentitiesOnly yes\n'
    printf '    ServerAliveInterval 30\n'
  } >> "$SSH_CONFIG"
  chmod 600 "$SSH_CONFIG"
}

# Eigener Host-Block fuer die Desktop-App (Benutzer hermes, eigener Schluessel).
# write_desktop_ssh_config <alias> <host> <user> <schluesseldatei>
# HostKeyAlias: jeder hermes-shield-Server hat im Tunnel dieselbe IP (10.9.0.1).
# So kommen sich mehrere Server in known_hosts nicht in die Quere.
write_desktop_ssh_config() {
  local alias="$1" host="$2" user="$3" key="$4"
  mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
  [ -f "$SSH_CONFIG" ] || { touch "$SSH_CONFIG"; chmod 600 "$SSH_CONFIG"; }
  awk -v name="$alias" '
    /^Host / { drop = ($2 == name) }
    !drop { print }
  ' "$SSH_CONFIG" > "$SSH_CONFIG.tmp" && chmod 600 "$SSH_CONFIG.tmp" && mv "$SSH_CONFIG.tmp" "$SSH_CONFIG"
  {
    printf 'Host %s\n' "$alias"
    printf '    HostName %s\n' "$host"
    printf '    User %s\n' "$user"
    printf '    IdentityFile %s\n' "$key"
    printf '    IdentitiesOnly yes\n'
    printf '    HostKeyAlias hermes-shield-%s\n' "$NAME"
    printf '    ServerAliveInterval 30\n'
  } >> "$SSH_CONFIG"
  chmod 600 "$SSH_CONFIG"
}

# laptop.env vom Server lesen -> lokale Variablen
read_server_env() {
  local raw=""
  for _ in 1 2 3; do
    raw="$(ssh -o BatchMode=yes -o ConnectTimeout=8 "$NAME" "sudo cat $SRV_STATE/laptop.env 2>/dev/null || cat $SRV_STATE/laptop.env 2>/dev/null" 2>/dev/null || true)"
    [ -n "$raw" ] && break
    sleep 5
  done
  S_PHASE="$(printf '%s\n' "$raw" | sed -n 's/^phase=//p' | tail -n1)"
  S_ADMIN="$(printf '%s\n' "$raw" | sed -n 's/^admin_user=//p' | tail -n1)"
  S_WGCONF="$(printf '%s\n' "$raw" | sed -n 's/^wg_client_conf=//p' | tail -n1)"
  S_WGIP="$(printf '%s\n' "$raw" | sed -n 's/^wg_server_ip=//p' | tail -n1)"
  S_REBOOT="$(printf '%s\n' "$raw" | sed -n 's/^reboot=//p' | tail -n1)"
  S_WATCHDOG="$(printf '%s\n' "$raw" | sed -n 's/^watchdog=//p' | tail -n1)"
  S_APPDIR="$(printf '%s\n' "$raw" | sed -n 's/^app_dir=//p' | tail -n1)"
  S_APPHOST="$(printf '%s\n' "$raw" | sed -n 's/^app_ssh_host=//p' | tail -n1)"
}

# Server-Script starten (interaktiv). Gibt den Exit-Code zurueck.
run_server() {
  local sudo_prefix="" rc=0
  [ "$(state_get user)" != "root" ] && sudo_prefix="sudo "
  ssh -t -o ConnectTimeout=10 "$NAME" "${sudo_prefix}$SERVER_DIR/install.sh --setup" || rc=$?
  return "$rc"
}


# Kommt man durch den Tunnel auf den Server?
tunnel_ok() {
  ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new \
      -o HostName="${WGIP:-10.9.0.1}" "$NAME" true >/dev/null 2>&1
}

# ---------------------------------------------------------------------------
# Schritt 5 · WireGuard auf dem Laptop (sobald der Server die Firewall scharf
# hat; danach geht es auf dem Server weiter, ab jetzt DURCH den Tunnel)
# ---------------------------------------------------------------------------
# Wireguird: GTK-Oberflaeche fuer WireGuard unter Linux. Liest /etc/wireguard.
wireguird_installed() {
  command -v wireguird >/dev/null 2>&1 || [ -x /usr/local/bin/wireguird ] || [ -x /opt/wireguird/wireguird ]
}

setup_tunnel() {
  step "Schritt 5 · Dein Tunnel"
  say "  Gleich ist SSH nur noch durch den Tunnel erreichbar. Ich richte WireGuard"
  say "  auf diesem Rechner ein und schalte den Tunnel ein."
  printf '\n'
  WGCONF="$STATE_HOME/$NAME-laptop.conf"
  # Linux-Interface-Namen duerfen hoechstens 15 Zeichen haben.
  WG_IF="${NAME:0:15}"; WG_IF="${WG_IF%-}"
  if [ -n "$S_WGCONF" ]; then
    ssh -o BatchMode=yes "$NAME" "sudo cat $S_WGCONF" > "$WGCONF" 2>/dev/null && chmod 600 "$WGCONF" \
      && ok "Tunnel-Datei geholt: $WGCONF" || warn "Tunnel-Datei konnte nicht geholt werden"
  fi
  WGIP="${S_WGIP:-10.9.0.1}"

  case "$OS" in
    mac)
      if [ -d "/Applications/WireGuard.app" ]; then
        ok "WireGuard-App ist installiert"
      else
        say "  Ich oeffne den App Store mit der WireGuard-App. Bitte installieren."
        open "macappstore://apps.apple.com/app/wireguard/id1451685025" 2>/dev/null || say "  https://apps.apple.com/app/wireguard/id1451685025"
        pause_enter
      fi
      open -a WireGuard 2>/dev/null || true
      next_up "Tunnel-Datei liegt bereit" "Tunnel in der App importieren und einschalten." \
        "In WireGuard: \"Tunnel aus Datei importieren\" → $WGCONF → dann \"Aktivieren\"."
      pause_enter
      ;;
    linux)
      if ! command -v wg >/dev/null 2>&1; then
        say "  Ich installiere WireGuard (fragt nach deinem Passwort)."
        if command -v apt-get >/dev/null 2>&1; then sudo apt-get install -y -q wireguard-tools
        elif command -v dnf >/dev/null 2>&1; then sudo dnf install -y wireguard-tools
        elif command -v pacman >/dev/null 2>&1; then sudo pacman -S --noconfirm wireguard-tools
        else warn "Paketmanager unbekannt, bitte wireguard-tools selbst installieren"; fi
      fi
      # Wireguird (und jede andere wg-quick-Oberflaeche) liest NUR /etc/wireguard.
      # Was der NetworkManager importiert, sieht Wireguird nicht. Darum:
      # Wireguird da -> /etc/wireguard + wg-quick, sonst NetworkManager.
      local cname; cname="$(basename "$WGCONF" .conf)"
      if wireguird_installed || ! command -v nmcli >/dev/null 2>&1; then
        # Ein frueher per NetworkManager importierter Tunnel wuerde sich mit
        # diesem streiten (gleiche Adresse) -> weg damit.
        if command -v nmcli >/dev/null 2>&1 && nmcli -t -f NAME connection show 2>/dev/null | grep -qxF "$cname"; then
          sudo nmcli connection down "$cname" >/dev/null 2>&1 || true
          sudo nmcli connection delete "$cname" >/dev/null 2>&1 && ok "Alten NetworkManager-Tunnel $cname entfernt"
        fi
        sudo install -d -m 700 /etc/wireguard \
          && sudo install -m 600 "$WGCONF" "/etc/wireguard/$WG_IF.conf" \
          && ok "Tunnel abgelegt: /etc/wireguard/$WG_IF.conf"
        if ip link show "$WG_IF" >/dev/null 2>&1; then
          ok "Tunnel ist schon an ($WG_IF)"
        else
          sudo wg-quick up "$WG_IF" && ok "Tunnel an (wg-quick $WG_IF)"
        fi
        wireguird_installed && say "  In Wireguird heisst der Tunnel  $WG_IF  (falls er fehlt: F5 druecken)."
      elif sudo nmcli connection import type wireguard file "$WGCONF" >/dev/null 2>&1; then
        sudo nmcli connection modify "$cname" connection.autoconnect no >/dev/null 2>&1 || true
        sudo nmcli connection up "$cname" >/dev/null 2>&1 && ok "Tunnel an (NetworkManager: $cname)"
      else
        sudo install -d -m 700 /etc/wireguard \
          && sudo install -m 600 "$WGCONF" "/etc/wireguard/$WG_IF.conf" \
          && sudo wg-quick up "$WG_IF" && ok "Tunnel an (wg-quick $WG_IF)"
      fi
      ;;
  esac

  if tunnel_ok; then
    ok "SSH durch den Tunnel klappt: $WGIP"
  else
    warn "SSH durch den Tunnel klappt noch nicht."
    if ssh -o BatchMode=yes -o ConnectTimeout=8 "$NAME" "sudo wg show wg0 latest-handshakes" 2>/dev/null | awk '{s+=$2} END {exit (s>0)?0:1}'; then
      say "  Der Server sieht deinen Laptop schon. Kurz warten, dann Enter."
    else
      say "  Der Server hat von deinem Laptop noch NIE ein Tunnel-Paket bekommen (UDP $WG_PORT)."
      say "  Haeufigste Ursache: Die Firewall in der Konsole deines Anbieters laesst UDP $WG_PORT nicht durch."
      say "  Dort eine Regel ergaenzen: Eingehend, UDP, Port $WG_PORT, Quelle: alle (IPv4 + IPv6)."
      say "  Zweite Moeglichkeit: Tunnel auf dem Laptop nicht an (Mac: WireGuard-App, Schalter / Linux: Wireguird bzw. sudo wg-quick up $WG_IF)."
    fi
    say "  Wenn erledigt: Enter, ich teste nochmal."
    pause_enter
  fi
  if tunnel_ok; then
    ssh -o BatchMode=yes "$NAME" "sudo bash -c 'mkdir -p $SRV_STATE; echo ok > $SRV_STATE/tunnel.ok'" >/dev/null 2>&1
    # Ab jetzt geht ALLES durch den Tunnel. Dann sperrt uns der Lockdown nicht aus.
    write_ssh_config "$(state_get user)" "$WGIP"
    state_set tunnel ok
    ok "Ab jetzt laeuft  ssh $NAME  durch den Tunnel ($WGIP)"
    return 0
  fi
  return 1
}

# Port von aussen offen? (nur Verbindungsaufbau, nichts wird gesendet)
port_open() { (exec 3<>"/dev/tcp/$1/$2") >/dev/null 2>&1; }
port_open_timeout() {
  # bash hat kein eingebautes Timeout fuer /dev/tcp: im Hintergrund probieren
  local host="$1" port="$2" pid
  ( port_open "$host" "$port" ) & pid=$!
  ( sleep 6; kill "$pid" 2>/dev/null ) & local killer=$!
  if wait "$pid" 2>/dev/null; then kill "$killer" 2>/dev/null; return 0; fi
  kill "$killer" 2>/dev/null; return 1
}

# ===========================================================================
printf '\n%s  hermes-shield%s  %sDein Agent. Dein Server. Dein Schluessel.%s\n\n' "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET"
say "  Ich fuehre dich Schritt fuer Schritt. Wenn ich dich brauche, steht da"
say "  \"Du musst jetzt\". Enter ist fast immer die richtige Antwort."
printf '\n'

# ---------------------------------------------------------------------------
# Schritt 1 · Name und Schluessel
# ---------------------------------------------------------------------------
step "Schritt 1 · Dein Schluessel"
say "  Ein SSH-Schluessel ist wie ein Haustuerschluessel fuer den Server: zwei Haelften,"
say "  eine bleibt bei dir (privat), die andere kommt auf den Server (oeffentlich)."
printf '\n'
versuche=0
while :; do
  NAME="$(ask_value 'Wie soll dein Server heissen? (kurz, klein, ohne Leerzeichen)' 'hermes')"
  [[ "$NAME" =~ ^[a-z0-9][a-z0-9-]{0,30}$ ]] && break
  warn "Nur Kleinbuchstaben, Ziffern und Bindestrich."
  versuche=$(( versuche + 1 )); [ "$versuche" -ge 10 ] && die "Zehnmal kein gueltiger Name." "Beispiel: hermes oder mein-agent"
done
state_set name "$NAME"
[ -n "$(state_get user)" ] || state_set user root

mkdir -p "$KEY_DIR"; chmod 700 "$KEY_DIR"
KEY="$KEY_DIR/$NAME"
if [ -f "$KEY" ]; then
  skip "Schluessel $KEY gibt es schon, ich nehme den"
else
  say "  Du kannst den Schluessel mit einem Passwort schuetzen (empfohlen) oder Enter fuer ohne."
  ssh-keygen -t ed25519 -f "$KEY" -C "hermes-shield $NAME" </dev/tty || die "Schluessel konnte nicht erzeugt werden."
  ok "Schluessel erzeugt: $KEY"
fi
# Steht der Tunnel schon (Wiederholungslauf)? Dann direkt darueber.
if [ "$(state_get tunnel)" = "ok" ]; then
  write_ssh_config "$(state_get user)" "10.9.0.1"
else
  write_ssh_config "$(state_get user)" "$(state_get ip)"
fi
ok "Eintrag in ~/.ssh/config: ab jetzt reicht  ssh $NAME"

PUBKEY="$(tr -d '\r\n' < "$KEY.pub")"
PUBKEY_TXT="$STATE_HOME/$NAME-schluessel.txt"
printf '%s\n' "$PUBKEY" > "$PUBKEY_TXT"

# Schluessel zum Kopieren bereitstellen. Aus dem Terminal kopiert, bricht die
# lange Zeile gern um, dann lehnt Hetzner ihn ab. Deshalb: Zwischenablage, sonst
# eine Textdatei im Editor oeffnen, aus der man sauber kopiert.
show_pubkey() {
  if printf '%s' "$PUBKEY" | clipboard; then
    ok "Schluessel liegt in der Zwischenablage: einfach mit Strg+V / Cmd+V einfuegen"
  else
    warn "Keine Zwischenablage gefunden. Ich oeffne den Schluessel in einem Texteditor."
    case "$OS" in
      mac)   open -e "$PUBKEY_TXT" 2>/dev/null ;;
      linux) xdg-open "$PUBKEY_TXT" >/dev/null 2>&1 & ;;
    esac
    say "  Dort alles markieren (Strg+A) und kopieren (Strg+C). Datei: $PUBKEY_TXT"
    say "  (Linux-Tipp fuer die Zukunft: Paket wl-clipboard oder xclip installieren.)"
  fi
  say "  Wichtig: Der Schluessel ist EINE Zeile:  ssh-ed25519 AAAA… hermes-shield $NAME"
  say "  Bricht er beim Einfuegen um, nimmt Hetzner ihn nicht an."
}

printf '%s' "$PUBKEY" | clipboard && ok "Oeffentlicher Schluessel ist in der Zwischenablage" \
  || warn "Keine Zwischenablage gefunden. In Schritt 2 oeffne ich den Schluessel im Texteditor."
next_up "Schluessel liegt in $KEY_DIR, SSH-Eintrag \"$NAME\" steht" \
        "Server bestellen. Ich sage dir, worauf es ankommt."

# ---------------------------------------------------------------------------
# Schritt 2 · Server bestellen (anbieterneutral)
# ---------------------------------------------------------------------------
step "Schritt 2 · Server bestellen"
if [ "$(state_get tunnel)" = "ok" ] && ssh_ok; then
  skip "Server antwortet schon durch den Tunnel, Bestellung uebersprungen"
elif [ -n "$(state_get ip)" ] && ssh_ok; then
  skip "Server $(state_get ip) antwortet schon, Bestellung uebersprungen"
else
  printf '  Neuen Server bestellen oder einen bestehenden komplett neu aufsetzen?\n'
  printf '    %s1%s  Neuer Server\n' "$C_BOLD" "$C_RESET"
  printf '    %s2%s  Bestehenden Server neu aufsetzen (alles darauf wird geloescht!)\n' "$C_BOLD" "$C_RESET"
  printf '       Gut, wenn du alte Server behalten willst, z. B. weil es den Tarif nicht mehr gibt.\n\n'
  wahl="$(ask_value 'Deine Wahl (1 oder 2)' "$( [ "$(state_get modus)" = "bestehend" ] && echo 2 || echo 1)")"
  if [ "$wahl" = "2" ]; then state_set modus bestehend; else state_set modus neu; fi

  printf '\n  Dein oeffentlicher Schluessel:\n\n'
  printf '%s\n\n' "$PUBKEY"
  show_pubkey
  printf '\n'


  if [ "$(state_get modus)" = "bestehend" ]; then
    cat <<ANLEITUNG
  $(printf '%s' "$C_YELLOW$C_BOLD")ACHTUNG:$(printf '%s' "$C_RESET") Neu aufsetzen loescht ALLES auf dem Server. Wichtige Daten vorher sichern.

  So geht es bei Hetzner (https://console.hetzner.cloud):

   1. ZUERST deinen neuen Schluessel bei Hetzner hinterlegen:
      Links "Security" → "SSH Keys" → "SSH-Key hinzufuegen" → Schluessel von oben einfuegen
      (Den brauchen wir gleich fuer das Rescue-System, falls der Login nicht klappt.)
   2. Server anklicken → Reiter "Rebuild" → Image "Ubuntu 26.04" → "Rebuild"
      Der Server und seine IP bleiben, nur die Platte wird neu gemacht.
   3. Reiter "Firewalls": Eingehend erlauben  TCP 22  und  UDP $WG_PORT  (sonst nichts)
   4. Kommst du mit deinem Schluessel nicht rein? Kein Problem: Dann startest du gleich das
      Rescue-System MIT diesem Schluessel, und ich trage ihn auf der Platte ein.
      Du brauchst KEINEN neuen Server.

  Andere Anbieter (netcup, Contabo, …): Im Kundenpanel "Neuinstallation" bzw. "Reinstall"
  mit Ubuntu 26.04 waehlen. Das Root-Passwort aus der Mail brauchen wir gleich.

ANLEITUNG
  else
    cat <<ANLEITUNG
  Egal ob netcup, Contabo, Hetzner oder ein anderer Anbieter, es kommt auf das hier an:

   1. Betriebssystem:  Ubuntu 26.04 LTS (empfohlen, oder 24.04 / Debian 12/13)
   2. Groesse:         2 GB RAM reichen fuer Hermes mit Cloud-Modellen (OpenRouter, Claude, …)
                       Lokale Modelle? Dann deutlich mehr RAM.
   3. SSH-Schluessel:  Wenn der Anbieter ein Feld dafuer hat: Schluessel von oben einfuegen.
                       Kein Feld (z. B. nur Root-Passwort per Mail)? Auch okay, dann trage ich
                       den Schluessel gleich mit deinem Root-Passwort selbst ein.
   4. Firewall in der Anbieter-Konsole (falls es eine gibt, z. B. Hetzner):
         Eingehend erlauben:   TCP 22 (SSH)   und   UDP $WG_PORT (dein Tunnel, WICHTIG)
         Sonst nichts. Hermes braucht keine offenen Ports.
      Keine Anbieter-Firewall (z. B. netcup, Contabo)? Kein Problem: Die Firewall auf
      dem Server baut das Script selbst.
   5. Rescue-/VNC-Konsole des Anbieters einmal oeffnen und den Tab offen lassen.
      Das ist dein Notausgang, falls spaeter etwas klemmt.

ANLEITUNG
  fi
  pause_enter
  versuche=0
  while :; do
    IP="$(ask_value 'IP-Adresse des Servers (IPv4)' "$(state_get ip)")"
    [[ "$IP" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] && break
    warn "Das sieht nicht nach einer IPv4-Adresse aus (z. B. 65.21.12.34)."
    versuche=$(( versuche + 1 )); [ "$versuche" -ge 10 ] && die "Zehnmal keine gueltige IP-Adresse." "Die IPv4 steht in der Serverliste deines Anbieters."
  done
  state_set ip "$IP"
  if [ "$(state_get modus)" = "bestehend" ]; then
    # Neu aufgesetzt = alter Zustand ist ungueltig (neue Schluessel, neuer Fingerabdruck).
    state_set tunnel ""; state_set confirmed ""; state_set user root
    ssh-keygen -R "10.9.0.1" >/dev/null 2>&1 || true
  fi
  write_ssh_config "$(state_get user)" "$IP"
  forget_hostkey "$IP"
fi
next_up "Server bestellt, Adresse $(state_get ip) eingetragen" \
        "Ich teste, ob dein Schluessel am Server passt."

# ---------------------------------------------------------------------------
# Schritt 3 · Erster Login (notfalls einmal per Root-Passwort den Schluessel eintragen)
# ---------------------------------------------------------------------------
install_key_with_password() {
  say "  Ich trage deinen Schluessel jetzt mit dem Root-Passwort ein."
  say "  Gleich fragt SSH nach dem Passwort aus der Mail deines Anbieters (Eingabe bleibt unsichtbar)."
  printf '\n'
  ssh -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive \
      -o StrictHostKeyChecking=accept-new "root@$(state_get ip)" \
      "umask 077; mkdir -p ~/.ssh && grep -qxF '$PUBKEY' ~/.ssh/authorized_keys 2>/dev/null || echo '$PUBKEY' >> ~/.ssh/authorized_keys" </dev/tty \
    && ok "Schluessel auf dem Server eingetragen" || warn "Hat nicht geklappt (Passwort falsch? Server noch nicht fertig?)"
}

# Hetzner-Rescue: Schluessel direkt auf die Platte schreiben. Fuer Server, bei
# denen man den Schluessel nicht mehr aendern kann (Rebuild behaelt die alten Keys).
# Erste Zeile, die der SSH-Server schickt, z. B. "SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13"
# ssh-keyscan schreibt das Banner als Kommentar auf stderr und hat ein Timeout.
ssh_banner() {
  ssh-keyscan -T 6 -p 22 "$1" 2>&1 >/dev/null | grep -o 'SSH-2\.0-.*' | head -n1
}

install_key_via_rescue() {
  cat <<RESCUE

  $(printf '%s' "$C_BOLD")Schluessel ueber das Rescue-System eintragen$(printf '%s' "$C_RESET")

  $(printf '%s' "$C_BOLD")Weg A (empfohlen, ohne Passwort) – in dieser Reihenfolge:$(printf '%s' "$C_RESET")

   1. ZUERST den Schluessel bei Hetzner hinterlegen (falls noch nicht passiert):
      Hetzner Console → links "Security" → "SSH Keys" → "SSH-Key hinzufuegen"
      Schluessel einfuegen (siehe unten: Zwischenablage oder Texteditor)

   2. DANN das Rescue-System MIT diesem Schluessel starten:
      Dein Server → Reiter "Rescue" → Betriebssystem linux64
      → bei "SSH-Key" genau diesen Schluessel ANHAKEN
      → "Rescue aktivieren & Neustart"   (NICHT "Root-Passwort zuruecksetzen")
      War Rescue schon aktiv? Erst "Rescue deaktivieren", dann neu mit Schluessel aktivieren.

   3. Etwa 60 Sekunden warten, dann hier Enter

  $(printf '%s' "$C_BOLD")Weg B (mit Passwort):$(printf '%s' "$C_RESET")
   Wie oben, aber ohne SSH-Key. Hetzner zeigt dann ein Rescue-Passwort.
   Einfuegen im Terminal: Strg+Umschalt+V (Linux) bzw. Cmd+V (Mac), man sieht nichts.

  Ich logge mich ins Rescue-System ein, trage deinen Schluessel auf der
  Platte ein und starte den Server normal neu.

RESCUE
  show_pubkey
  printf '\n'
  pause_enter
  local skript
  skript="$(cat <<SKRIPT
set -e
dev="\$(blkid -L cloudimg-rootfs 2>/dev/null || true)"
if [ -z "\$dev" ]; then
  dev="\$(lsblk -rpbno NAME,FSTYPE,SIZE | awk '\$2=="ext4"{print \$3, \$1}' | sort -n | tail -n1 | cut -d' ' -f2)"
fi
[ -n "\$dev" ] || { echo KEINE_ROOTPARTITION; exit 3; }
mkdir -p /mnt/hs
mount "\$dev" /mnt/hs
[ -d /mnt/hs/etc/ssh ] || { umount /mnt/hs; echo KEIN_LINUX; exit 4; }
install -d -m 700 /mnt/hs/root/.ssh
grep -qxF '$PUBKEY' /mnt/hs/root/.ssh/authorized_keys 2>/dev/null || echo '$PUBKEY' >> /mnt/hs/root/.ssh/authorized_keys
chmod 600 /mnt/hs/root/.ssh/authorized_keys
sync; umount /mnt/hs
echo SCHLUESSEL_OK
(sleep 2; reboot) >/dev/null 2>&1 &
SKRIPT
)"
  local aus="" t=0 ropts
  ropts=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=10)
  # Erst abwarten, bis wirklich das Rescue-System laeuft. Erkennbar am SSH-Banner:
  # Hetzners Rescue ist Debian, dein installiertes System Ubuntu. Solange noch
  # Ubuntu antwortet, lehnt es den Schluessel ab, das sagt also noch nichts.
  local banner="" rescue=0
  printf '  Warte auf das Rescue-System '
  while [ "$t" -lt 240 ]; do
    banner="$(ssh_banner "$(state_get ip)")"
    case "$banner" in
      *Ubuntu*) printf 'u' ;;                       # noch das normale System
      *SSH-*)   rescue=1; break ;;                  # anderes System = Rescue
      *)        printf '.' ;;                       # startet gerade neu
    esac
    sleep 10; t=$(( t + 10 ))
  done
  printf '\n'
  if [ "$rescue" -eq 0 ]; then
    warn "Nach 4 Minuten antwortet immer noch das normale Ubuntu, nicht das Rescue-System."
    say  "  Das heisst: Rescue ist nicht aktiv oder der Server wurde nicht neu gestartet."
    say  "  In der Hetzner Console pruefen: Reiter Rescue zeigt \"aktiv\"? Sonst Reiter Power → Neustart."
    return 0
  fi
  ok "Rescue-System antwortet ($(printf '%s' "$banner" | tr -d '\r' | cut -c1-40))"

  # Weg A: mit deinem Schluessel (falls beim Rescue angehakt)
  aus="$(printf '%s\n' "$skript" | ssh "${ropts[@]}" -o BatchMode=yes -o IdentitiesOnly=yes \
        -i "$KEY" "root@$(state_get ip)" 'bash -s' 2>&1)"
  # Weg B: Passwort
  case "$aus" in
    *SCHLUESSEL_OK*|*KEINE_ROOTPARTITION*|*KEIN_LINUX*) ;;
    *)
      say "  Das Rescue-System nimmt deinen Schluessel nicht (beim Rescue nicht angehakt, oder bei Hetzner"
      say "  ist er beim Einfuegen kaputtgegangen). Jetzt mit dem Rescue-Passwort (Eingabe bleibt unsichtbar)."
      aus="$(printf '%s\n' "$skript" | ssh "${ropts[@]}" -o PubkeyAuthentication=no \
            -o PreferredAuthentications=password,keyboard-interactive \
            "root@$(state_get ip)" 'bash -s' 2>&1)" ;;
  esac
  case "$aus" in
    *SCHLUESSEL_OK*)
      ok "Schluessel auf der Platte eingetragen. Der Server startet jetzt normal neu."
      forget_hostkey "$(state_get ip)"
      sleep 25 ;;
    *KEINE_ROOTPARTITION*) warn "Ich finde die Systempartition nicht. Wurde der Server schon per Rebuild neu aufgesetzt?" ;;
    *KEIN_LINUX*)          warn "Auf der Platte liegt kein Linux. Erst Rebuild mit Ubuntu 26.04, dann nochmal." ;;
    *)
      warn "Hat nicht geklappt: $(printf '%s' "$aus" | tail -n2 | tr '\n' ' ')"
      say  "  Haeufigste Gruende:"
      say  "   · \"Root-Passwort zuruecksetzen\" statt \"Rescue aktivieren & Neustart\" geklickt"
      say  "   · Rescue aktiviert, aber der Server ist noch nicht neu gestartet (Reiter Power → Neustart)"
      say  "   · Passwort beim Einfuegen verstuemmelt → Weg A mit SSH-Key nehmen" ;;
  esac
}

step "Schritt 3 · Erster Login"
versuche=0
until wait_ssh 120; do
  versuche=$(( versuche + 1 )); [ "$versuche" -ge 10 ] && die "Nach zehn Anlaeufen kein Login." "Laeuft der Server? IP richtig? Dann start.sh erneut."
  err "Ich komme nicht auf den Server."
  case "$SSH_LAST_ERR" in
    *"REMOTE HOST IDENTIFICATION HAS CHANGED"*)
      say "  SSH kennt diese IP mit einem anderen Fingerabdruck (die IP hatte frueher einen anderen Server)."
      forget_hostkey "$(state_get ip)"; continue ;;
    *"Permission denied"*)
      say "  Der Server antwortet, kennt deinen Schluessel aber noch nicht. Zwei Wege:"
      say "    1  Ich habe ein Root-Passwort (Mail vom Anbieter, z. B. netcup/Contabo)"
      say "    2  Hetzner: ueber das Rescue-System (wenn der Schluessel sich nicht aendern laesst)"
      weg="$(ask_value 'Welcher Weg? (1 oder 2, Enter = nochmal versuchen)' '')"
      case "$weg" in
        1) install_key_with_password ;;
        2) install_key_via_rescue ;;
      esac
      continue ;;
    *"Connection refused"*)  say "  SSH sagt: Verbindung abgelehnt. Der Server bootet wahrscheinlich noch." ;;
    *"timed out"*|*"No route"*) say "  SSH sagt: keine Antwort. IP pruefen, oder der Server ist noch nicht fertig." ;;
    "") ;;
    *) say "  SSH sagt: $(printf '%s' "$SSH_LAST_ERR" | tail -n1)" ;;
  esac
  antwort="$(ask_value 'Nochmal warten = Enter, oder die richtige IP eintippen' "$(state_get ip)")"
  if [[ "$antwort" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] && [ "$antwort" != "$(state_get ip)" ]; then
    state_set ip "$antwort"; write_ssh_config "$(state_get user)" "$antwort"; forget_hostkey "$antwort"
  fi
done
ok "Login klappt: ssh $NAME"
next_up "Du kommst per Schluessel auf den Server" \
        "Ich lade den Server-Teil hoch und starte ihn. Ab jetzt redet der Server mit dir."

# ---------------------------------------------------------------------------
# Schritt 4 · Server-Teil hochladen und starten (Schleife bis fertig)
# ---------------------------------------------------------------------------
step "Schritt 4 · Einrichtung auf dem Server"
sudo_prefix=""; [ "$(state_get user)" != "root" ] && sudo_prefix="sudo "
ssh -o BatchMode=yes "$NAME" "${sudo_prefix}bash -c 'set -e; mkdir -p $SERVER_DIR; curl -fsSL $REPO_TARBALL | tar xz -C $SERVER_DIR --strip-components=1; chmod +x $SERVER_DIR/install.sh'" \
  || die "Der Server-Teil liess sich nicht hochladen." "Hat der Server Internet? Nochmal starten."
ok "Server-Teil liegt unter $SERVER_DIR"
ssh -o BatchMode=yes "$NAME" "${sudo_prefix}bash -c 'mkdir -p $SRV_STATE; grep -q ^driver= $SRV_STATE/laptop.env 2>/dev/null || echo driver=laptop >> $SRV_STATE/laptop.env'" >/dev/null 2>&1

runde=0
while :; do
  runde=$(( runde + 1 )); [ "$runde" -gt 25 ] && die "Zu viele Durchlaeufe. Irgendetwas haengt." "Ausgabe oben in der Community posten."
  printf '\n  %s──── Server-Ausgabe ────%s\n' "$C_DIM" "$C_RESET"
  run_server; rc=$?
  printf '  %s──── Ende Server-Ausgabe ────%s\n\n' "$C_DIM" "$C_RESET"
  read_server_env

  # Neustart noetig?
  if [ "$rc" -eq "$EXIT_REBOOT" ] || [ "$S_REBOOT" = "pending" ]; then
    say "  Der Server startet neu. Das dauert etwa eine Minute."
    ssh -o BatchMode=yes "$NAME" "sudo sed -i '/^reboot=/d' $SRV_STATE/laptop.env; sudo systemd-run --on-active=2s /sbin/reboot" >/dev/null 2>&1 || true
    sleep 20
    wait_ssh 300 || die "Der Server ist nach dem Neustart nicht erreichbar." "In der Konsole deines Anbieters nachsehen, ob er laeuft. Dann start.sh erneut."
    continue
  fi

  # Neuer Admin-Benutzer? Dann ab jetzt als dieser einloggen.
  if [ -n "$S_ADMIN" ] && [ "$(state_get user)" != "$S_ADMIN" ]; then
    host_now="$(state_get ip)"; [ "$(state_get tunnel)" = "ok" ] && host_now="10.9.0.1"
    write_ssh_config "$S_ADMIN" "$host_now"
    if ssh_ok; then
      state_set user "$S_ADMIN"; ok "Ab jetzt loggst du dich als $S_ADMIN ein: ssh $NAME"
    else
      write_ssh_config "root" "$host_now"; warn "Login als $S_ADMIN klappt noch nicht, ich bleibe bei root."
    fi
  fi

  # Rueckfall-Timer aktiv? Dann von aussen testen und bestaetigen.
  if [ -n "$S_WATCHDOG" ] && [ "$(state_get confirmed)" != "$S_WATCHDOG" ]; then
    step "Pruefung von aussen (Timer laeuft)"
    fehl=0; pub="$(state_get ip)"
    case "$S_WATCHDOG" in
      ssh)
        ssh_ok && ok "Login per Schluessel klappt" || { err "Login klappt NICHT"; fehl=1; }
        if ssh -o BatchMode=yes -o PubkeyAuthentication=no -o ConnectTimeout=8 "$NAME" true 2>/dev/null; then
          err "Login OHNE Schluessel klappt noch (sollte nicht)"; fehl=1
        else
          ok "Ohne Schluessel kommt niemand rein"
        fi
        ;;
      firewall)
        ssh_ok && ok "SSH geht weiterhin" || { err "SSH geht NICHT mehr"; fehl=1; }
        if port_open_timeout "$pub" 9120; then err "Port 9120 (Hermes-App) ist von aussen offen"; fehl=1
        else ok "Port 9120 ist von aussen zu"; fi
        ;;
      lockdown)
        tunnel_ok && ok "SSH durch den Tunnel klappt" || { err "SSH durch den Tunnel klappt NICHT"; fehl=1; }
        if port_open_timeout "$pub" 22; then err "Port 22 ist von aussen noch offen"; fehl=1
        else ok "Port 22 ist von aussen zu – nur noch der Tunnel kommt rein"; fi
        ;;
    esac
    if [ "$fehl" -eq 0 ]; then
      if ssh -o BatchMode=yes "$NAME" "sudo $SERVER_DIR/install.sh --confirm" >/dev/null 2>&1; then
        ok "Bestaetigt, Rueckfall-Timer entschaerft"; state_set confirmed "$S_WATCHDOG"
        ssh -o BatchMode=yes "$NAME" "sudo sed -i '/^watchdog=/d' $SRV_STATE/laptop.env" >/dev/null 2>&1
      else
        warn "Konnte nicht bestaetigen. Der Timer rollt in 10 Minuten zurueck; danach einfach start.sh erneut."
      fi
    else
      warn "Ich bestaetige NICHT. Der Server nimmt die Aenderung in 10 Minuten von selbst zurueck."
      say  "  Danach start.sh erneut starten, dann versuchen wir es nochmal."
      exit 1
    fi
    continue
  fi

  if [ "$S_PHASE" = "tunnel" ]; then
    until setup_tunnel; do
      ask_yn "Tunnel nochmal versuchen?" "j" || { warn "Ohne Tunnel geht es nicht weiter. Spaeter: bash start.sh erneut."; exit 1; }
    done
    continue
  fi
  [ "$S_PHASE" = "done" ] && break
  if [ "$rc" -eq 255 ]; then
    # 255 = ssh selbst kam nicht durch (nicht das Server-Script).
    warn "Der Server laesst gerade keine SSH-Verbindung zu."
    say "  Haeufigster Grund: zu viele Verbindungen in kurzer Zeit -> die Firewall"
    say "  bremst kurz. Das loest sich von selbst. Wir warten 45 Sekunden."
    sleep 45
    if ! ssh_ok; then
      warn "Immer noch kein Zugang: ${SSH_LAST_ERR:-unbekannter Fehler}"
      say "  Hilfe: In der Web-Konsole deines Anbieters als root einloggen und eingeben:"
      say "    ufw allow 22/tcp"
      say "    ufw delete limit 22/tcp"
      say "  Danach hier weitermachen."
    fi
    ask_yn "Nochmal versuchen?" "j" || exit 1
  elif [ "$rc" -ne 0 ]; then
    warn "Der Server-Teil ist mit Fehler beendet (Code $rc). Siehe Ausgabe oben."
    ask_yn "Nochmal versuchen?" "j" || exit 1
  fi
done

# ---------------------------------------------------------------------------
# Schritt 6 · Alles fuer die Hermes-App auf deinen Rechner holen
# ---------------------------------------------------------------------------
step "Schritt 6 · Daten fuer die Hermes-App"
APP_LOCAL="$HOME/hermes-shield-app-$NAME"
mkdir -p "$APP_LOCAL"; chmod 700 "$APP_LOCAL"
APPDIR="${S_APPDIR:-$SRV_STATE/app}"
APP_MD_LOCAL="$APP_LOCAL/ZUGANGSDATEN.md"
DESK_ALIAS="$NAME-desktop"
DESK_KEY="$KEY_DIR/$DESK_ALIAS"
# Nur was du brauchst. Alte Dateien frueherer Versionen weg, damit nichts verwirrt.
rm -f "$APP_LOCAL"/hermes-app-key* "$APP_LOCAL"/verbindung.json "$APP_LOCAL"/hermes-desktop-key* 2>/dev/null
TMP_DESK="$(mktemp -d)"; chmod 700 "$TMP_DESK"
( umask 077
  for f in ZUGANGSDATEN.md verbindung.txt hermes-handy-key; do
    ssh -o BatchMode=yes "$NAME" "sudo cat $APPDIR/$f" > "$APP_LOCAL/$f" 2>/dev/null || rm -f "$APP_LOCAL/$f"
  done
  ssh -o BatchMode=yes "$NAME" "sudo cat $SRV_STATE/wireguard/handy.conf" > "$APP_LOCAL/wireguard-handy.conf" 2>/dev/null || rm -f "$APP_LOCAL/wireguard-handy.conf"
  ssh -o BatchMode=yes "$NAME" "sudo cat $APPDIR/hermes-desktop-key" > "$TMP_DESK/key" 2>/dev/null || rm -f "$TMP_DESK/key"
)
chmod 600 "$APP_LOCAL"/* 2>/dev/null || true

# --- Desktop-App: Schluessel + ~/.ssh/config, dann genau so testen wie die App ---
desk_ok=""
if [ -s "$TMP_DESK/key" ]; then
  mkdir -p "$KEY_DIR"; chmod 700 "$KEY_DIR"
  cp "$TMP_DESK/key" "$DESK_KEY"; chmod 600 "$DESK_KEY"
  ssh-keygen -y -f "$DESK_KEY" > "$DESK_KEY.pub" 2>/dev/null || rm -f "$DESK_KEY.pub"
  desk_host="${S_APPHOST:-${S_WGIP:-10.9.0.1}}"
  write_desktop_ssh_config "$DESK_ALIAS" "$desk_host" "hermes" "$DESK_KEY"
  ok "Desktop-App vorbereitet: Eintrag \"$DESK_ALIAS\" in ~/.ssh/config"
  # shellcheck disable=SC2016  # $HOME soll auf dem Server aufgeloest werden
  if ssh -n -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new "$DESK_ALIAS" \
       'command -v hermes >/dev/null && echo HERMES_OK' 2>/dev/null | grep -q HERMES_OK; then
    ok "Desktop-Test: klappt (genau so verbindet sich die App)"
    desk_ok=1
  else
    warn "Desktop-Test hat nicht geklappt. WireGuard auf dem Laptop AN? Dann start.sh nochmal starten."
  fi
else
  warn "Kein Desktop-Schluessel vom Server bekommen. start.sh einfach nochmal starten."
fi
rm -rf "$TMP_DESK"

# --- Die eine Datei: Platzhalter fuellen, Status anhaengen ---------------------
if [ -s "$APP_MD_LOCAL" ]; then
  ( umask 077; sed "s/<name>/$NAME/g" "$APP_MD_LOCAL" > "$APP_MD_LOCAL.tmp" ) && mv "$APP_MD_LOCAL.tmp" "$APP_MD_LOCAL"
  chmod 600 "$APP_MD_LOCAL"
  cat >> "$APP_MD_LOCAL" <<MD

---

**Geprüft am $(date '+%d.%m.%Y %H:%M') von deinem Laptop:** Desktop-Zugang $( [ -n "$desk_ok" ] && printf '✅ klappt' || printf '⚠️ noch nicht (WireGuard AN, dann start.sh nochmal)' )
MD
fi

if [ -s "$APP_MD_LOCAL" ]; then
  ok "Alles liegt in: $APP_LOCAL"
  say "    ZUGANGSDATEN.md         ← DIE Anleitung. Alles steht hier drin."
  say "    hermes-handy-key        Schluessel fuer die Handy-App"
  say "    wireguard-handy.conf    Tunnel fuers Handy"
  say "    verbindung.txt          Kurzfassung zum Abtippen"
  printf '\n  %s📄 Hier ansehen:%s %s\n' "$C_BOLD" "$C_RESET" "$APP_MD_LOCAL"
  printf '     Link:      file://%s\n\n' "$APP_MD_LOCAL"
  # Gleich oeffnen, damit niemand suchen muss.
  if [ "$OS" = "mac" ]; then
    open -e "$APP_MD_LOCAL" 2>/dev/null || open "$APP_LOCAL" 2>/dev/null
  elif command -v xdg-open >/dev/null 2>&1 && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    xdg-open "$APP_MD_LOCAL" >/dev/null 2>&1 &
  fi
else
  warn "App-Daten konnten nicht geholt werden. start.sh einfach nochmal starten."
fi

if ask_yn "QR-Codes fuers Handy jetzt anzeigen (Tunnel + Schluessel)?" "j"; then
  ssh -t "$NAME" "sudo $SERVER_DIR/install.sh --handy-qr"
  printf '\n  %sErst den Tunnel-QR in der WireGuard-App scannen, dann Enter fuer den Schluessel.%s\n' "$C_BOLD" "$C_RESET"
  pause_enter
  ssh -t "$NAME" "sudo $SERVER_DIR/install.sh --app-info"
fi

# ---------------------------------------------------------------------------
# Fertig
# ---------------------------------------------------------------------------
step "Fertig"
cat <<FERTIG

  $(printf '%s' "$C_BOLD")So kommst du ab jetzt rein:$(printf '%s' "$C_RESET")

   Server:     Tunnel an, dann  ssh $NAME     (Benutzer $(state_get user), Schluessel in $KEY_DIR)
   Hermes:     schreib ihm im Messenger, den du eingerichtet hast

   $(printf '%s' "$C_BOLD")Jetzt nur noch die Apps einrichten:$(printf '%s' "$C_RESET")
   → Oeffne  $APP_MD_LOCAL
   → Mach Schritt fuer Schritt, was dort steht. Mehr nicht.

   Kurz:  Handy  = Benutzer hermes + Schluessel hermes-handy-key
          Laptop = Desktop-App → SSH host  $DESK_ALIAS

  Von aussen ist nur noch der Tunnel-Port offen. Ohne Tunnel: nichts. Genau so soll es sein.

  $(printf '%s' "$C_YELLOW")Wichtig:$(printf '%s' "$C_RESET") Der Ordner $APP_LOCAL ist dein Generalschluessel.
  Nach dem Eintragen in die App loeschen oder in deinen Passwortmanager legen.

  Ausgesperrt? NOTFALL.md im Repo, oder die Rescue-Konsole deines Anbieters.
  Zustand pruefen:  ssh $NAME sudo $SERVER_DIR/install.sh --status

FERTIG

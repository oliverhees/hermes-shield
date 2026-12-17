#!/usr/bin/env bash
# Phase 7b :: Pakete fuer Hermes – ohne ihm root zu geben
#
# Hermes braucht fuer viele Repos Systempakete (Compiler, Bibliotheken, Tools).
# Volles sudo waere root. Deshalb bekommt er GENAU EINEN Befehl mit Root-Rechten:
#
#     sudo hermes-apt <paket> [paket …]     Pakete aus den offiziellen Quellen
#     sudo hermes-apt --update              Paketlisten aktualisieren
#     sudo hermes-apt --search <begriff>    Paket suchen
#
# Der Wrapper prueft jeden Paketnamen streng. Damit sind die bekannten Wege
# von "apt install" zu root zu (lokale .deb-Dateien, -o-Optionen, Hooks,
# fremde Paketquellen). Pakete, die Zugang oder Schutz veraendern (SSH, sudo,
# Firewall, VPN, Docker), sind gesperrt. Jede Installation landet im Log.
#
# Dazu kommt eine Grundausstattung, mit der die meisten Repos sofort laufen.

HERMES_APT="/usr/local/sbin/hermes-apt"
HERMES_APT_SUDOERS="/etc/sudoers.d/hermes-shield-apt"
HERMES_APT_LOG="/var/log/hermes-apt.log"

# Grundausstattung fuer typische Repos (Python, Node, C/C++, Rust-Builds, Medien)
HERMES_BASE_PKGS="build-essential pkg-config git curl wget unzip zip jq ripgrep \
python3-dev python3-venv python3-pip libssl-dev libffi-dev zlib1g-dev \
libsqlite3-dev sqlite3 ffmpeg imagemagick cmake"

phase_hermes_apt() {
  step "Phase 7b · Pakete fuer Hermes (ohne root)"
  if state_has "phase.hermes_apt" && [ -x "$HERMES_APT" ] && [ -f "$HERMES_APT_SUDOERS" ]; then
    skip "Bereits eingerichtet (sudo hermes-apt)"
    return 0
  fi
  say "  Hermes braucht fuer viele Repos Pakete. Volles sudo waere aber root."
  say "  Deshalb bekommt er genau EINEN Befehl:  sudo hermes-apt <paket>"
  say "  Der installiert nur Pakete aus den offiziellen Ubuntu-Quellen, sonst nichts."
  say "  Gesperrt bleiben: SSH, sudo, Firewall, VPN, Docker. Jede Installation wird protokolliert."
  printf '\n'
  ask_yn "Hermes so Pakete installieren lassen?" "j" || { skip "Uebersprungen – Hermes nutzt nur pip/npm/uv in seinem Ordner"; return 0; }

  # --- Grundausstattung ------------------------------------------------------
  say "  Installiere eine Grundausstattung, mit der die meisten Repos sofort laufen …"
  # shellcheck disable=SC2086  # Paketliste soll aufgeteilt werden
  pkg_install $HERMES_BASE_PKGS || warn "Nicht alle Grundpakete gingen. Hermes kann sie spaeter selbst nachholen."

  # --- Der Wrapper -----------------------------------------------------------
  write_file "$HERMES_APT" 755 <<'WRAPPER'
#!/usr/bin/env bash
# hermes-shield: Hermes darf hiermit Pakete aus den offiziellen Quellen
# installieren. Nichts anderes. Aufruf: sudo hermes-apt <paket> [paket …]
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
LOG=/var/log/hermes-apt.log
WER="${SUDO_USER:-$(id -un)}"

hilfe() {
  cat <<'H'
hermes-apt – Pakete aus den offiziellen Quellen installieren
  sudo hermes-apt <paket> [paket …]   installieren (max. 30 auf einmal)
  sudo hermes-apt --update            Paketlisten aktualisieren
  sudo hermes-apt --search <begriff>  Paket suchen
  sudo hermes-apt --list              von hermes-apt installierte Pakete
Keine Optionen, keine Versionen, keine .deb-Dateien, keine fremden Quellen.
H
}

[ $# -ge 1 ] || { hilfe; exit 2; }
case "$1" in
  -h|--help) hilfe; exit 0 ;;
  --update)  [ $# -eq 1 ] || { hilfe; exit 2; }
             echo "$(date -Iseconds) $WER update" >> "$LOG"
             exec apt-get update -q ;;
  --search)  [ $# -eq 2 ] && [[ "$2" =~ ^[A-Za-z0-9][A-Za-z0-9+._-]{0,63}$ ]] || { hilfe; exit 2; }
             exec apt-cache search --names-only -- "$2" ;;
  --list)    [ $# -eq 1 ] || { hilfe; exit 2; }
             exec grep ' install ' "$LOG" ;;
  -*)        echo "Optionen sind nicht erlaubt: $1" >&2; exit 2 ;;
esac

[ $# -le 30 ] || { echo "Hoechstens 30 Pakete auf einmal." >&2; exit 2; }
for p in "$@"; do
  # Nur echte Paketnamen: kein /, kein :, kein =, kein fuehrender Strich.
  [[ "$p" =~ ^[a-z0-9][a-z0-9+.-]{1,99}$ ]] || { echo "Ungueltiger Paketname: $p" >&2; exit 2; }
  case "$p" in
    sudo|sudo-*|doas|openssh-server|openssh-sftp-server|dropbear*|telnetd*|\
    ufw|iptables*|nftables|firewalld|fail2ban|wireguard*|tailscale|openvpn*|zerotier*|\
    docker*|containerd*|runc|podman*|lxd*|lxc*|incus*|snapd|qemu-system*|libvirt*|\
    apt|apt-*|dpkg|dpkg-*|unattended-upgrades|systemd|systemd-*|login|passwd|\
    polkit*|policykit*|pkexec|cron|anacron|at|xinetd|inetutils-inetd|netcat-traditional)
      echo "Gesperrt (veraendert Zugang oder Schutz des Servers): $p" >&2
      echo "$(date -Iseconds) $WER GESPERRT $p" >> "$LOG"
      exit 3 ;;
  esac
done

# Muss es das Paket in den Quellen geben? (verhindert Tippfehler-Kaskaden)
for p in "$@"; do
  apt-cache show -- "$p" >/dev/null 2>&1 || { echo "Paket nicht gefunden: $p  (erst: sudo hermes-apt --update)" >&2; exit 4; }
done

echo "$(date -Iseconds) $WER install $*" >> "$LOG"
apt-get install -y -q --no-install-recommends \
  -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold -- "$@"
WRAPPER

  # --- sudo nur fuer genau diesen Befehl -----------------------------------
  write_file "$HERMES_APT_SUDOERS" 440 <<SUDO
# hermes-shield: Hermes darf mit Root-Rechten NUR hermes-apt ausfuehren.
Defaults!$HERMES_APT env_reset, !setenv
$HERMES_USER ALL=(root) NOPASSWD: $HERMES_APT
SUDO
  if [ "$DRY_RUN" != "1" ]; then
    if ! visudo -cf "$HERMES_APT_SUDOERS" >/dev/null 2>&1; then
      rm -f "$HERMES_APT_SUDOERS"
      die "Die sudo-Regel fuer hermes-apt war fehlerhaft und wurde entfernt." "Bitte nochmal starten."
    fi
    touch "$HERMES_APT_LOG"; chmod 644 "$HERMES_APT_LOG"
    # Selbsttest: darf hermes genau das, und sonst nichts?
    if sudo -u "$HERMES_USER" sudo -n "$HERMES_APT" --help >/dev/null 2>&1; then
      ok "Hermes darf:  sudo hermes-apt <paket>"
    else
      warn "Selbsttest fehlgeschlagen: hermes kann hermes-apt nicht per sudo aufrufen."
    fi
    if sudo -u "$HERMES_USER" sudo -n true >/dev/null 2>&1; then
      warn "ACHTUNG: hermes hat mehr sudo-Rechte als hermes-apt. Pruefen: sudo -l -U $HERMES_USER"
    else
      ok "Sonst hat Hermes keine Root-Rechte"
    fi
  fi

  # --- Hermes davon erzaehlen (AGENTS.md im Home wird als Kontext gelesen) --
  write_file "/home/$HERMES_USER/AGENTS.md" 644 <<AGENTS
# Server-Regeln (von hermes-shield)

Du laeufst als Benutzer \`$HERMES_USER\` ohne root. Das ist Absicht.

## Pakete installieren
- Systempakete: \`sudo hermes-apt <paket> [paket …]\` (nur offizielle Ubuntu-Quellen)
  - Paketlisten aktualisieren: \`sudo hermes-apt --update\`
  - Suchen: \`sudo hermes-apt --search <begriff>\`
- Python: \`uv\` oder \`python3 -m venv\` im Projektordner, nie \`sudo pip\`
- Node: \`npm install\` im Projekt, globale Tools mit \`npm config set prefix ~/.local\`
- Rust/Go: \`cargo install\` / \`go install\` landen in deinem Home

## Gibt es nicht
- \`sudo\` fuer alles andere, Docker, Firewall, SSH, Dienste des Systems
- Fehlt dir etwas davon: frag deinen Admin, statt es zu umgehen.
AGENTS
  [ "$DRY_RUN" = "1" ] || chown "$HERMES_USER:$HERMES_USER" "/home/$HERMES_USER/AGENTS.md"

  state_set "phase.hermes_apt" "$(date -Iseconds)"
  next_up "Hermes kann Pakete installieren, ohne root zu haben" "Zugang fuer die Hermes-App."
}

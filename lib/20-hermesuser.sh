#!/usr/bin/env bash
# Phase 3 :: Eigener Benutzer fuer Hermes – OHNE sudo
#
# Das ist der wichtigste Schutz ueberhaupt: Hermes fuehrt Shell-Befehle aus.
# Laeuft er als root, kann ein manipulierter Prompt den ganzen Server
# uebernehmen. Als normaler Benutzer kommt er nur an seinen eigenen Ordner.

HERMES_USER="${HERMES_USER:-hermes}"

phase_hermesuser() {
  step "Phase 3 · Benutzer \"$HERMES_USER\" (ohne Admin-Rechte)"
  if id "$HERMES_USER" >/dev/null 2>&1; then
    skip "Benutzer $HERMES_USER gibt es schon"
  else
    say "  Hermes bekommt einen eigenen Benutzer ohne sudo."
    say "  Warum: Selbst wenn jemand Hermes austrickst, kommt er nicht an das System."
    run useradd --create-home --shell /bin/bash --comment "Hermes Agent" "$HERMES_USER"
    run passwd -l "$HERMES_USER"
    ok "Benutzer $HERMES_USER angelegt (kein Passwort, kein sudo)"
  fi

  # Sicherheitsnetz: falls jemand ihn spaeter in sudo/wheel packt, warnen.
  if id -nG "$HERMES_USER" 2>/dev/null | grep -qwE 'sudo|wheel|admin|docker'; then
    warn "$HERMES_USER ist in einer Admin-Gruppe ($(id -nG "$HERMES_USER")). Das hebt den Schutz auf."
    warn "Entfernen mit: sudo gpasswd -d $HERMES_USER <gruppe>"
  fi

  run chmod 750 "/home/$HERMES_USER"
  # Lingering: die User-Dienste (Hermes-Gateway) laufen auch ohne Login.
  run loginctl enable-linger "$HERMES_USER"
  ok "Hermes-Dienste duerfen ohne Login weiterlaufen (linger)"

  state_set "phase.hermesuser" "$(date -Iseconds)"
  next_up "Benutzer $HERMES_USER bereit" "Der VPN-Tunnel wird eingerichtet."
}

# Befehl als Hermes-Benutzer mit funktionierender User-systemd-Umgebung.
as_hermes() {
  local uid; uid="$(id -u "$HERMES_USER")"
  sudo -u "$HERMES_USER" -H env \
    XDG_RUNTIME_DIR="/run/user/$uid" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
    PATH="/home/$HERMES_USER/.local/bin:/usr/local/bin:/usr/bin:/bin" \
    bash -lc "$*"
}

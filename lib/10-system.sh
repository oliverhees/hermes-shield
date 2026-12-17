#!/usr/bin/env bash
# Phase 1 :: Updates, Grundpakete, Grundschutz (risikofrei fuer den Zugang)

phase_system() {
  step "Phase 1 · Updates und Grundschutz"
  if state_has "phase.system"; then
    skip "Bereits erledigt"
    return 0
  fi
  say "  Alle Updates, automatische Sicherheitsupdates, Tuersteher gegen Rateversuche."
  say "  Dauert ein paar Minuten."
  printf '\n'

  case "$PKG" in
    apt)
      run env DEBIAN_FRONTEND=noninteractive apt-get update -q
      run env DEBIAN_FRONTEND=noninteractive apt-get upgrade -y -q \
        -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold
      # git/curl/tar/coreutils(sha256sum) verlangt der Hermes-Installer,
      # libatomic1 braucht seine Laufzeit auf glibc-Systemen.
      pkg_install curl ca-certificates git tar coreutils xz-utils libatomic1 \
        ufw fail2ban unattended-upgrades wireguard-tools qrencode
      write_file /etc/apt/apt.conf.d/20auto-upgrades 644 <<'CONF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
CONF
      run_soft systemctl enable --now unattended-upgrades
      ok "Pakete aktuell, Sicherheitsupdates laufen ab jetzt automatisch"
      ;;
    dnf)
      run dnf upgrade -y -q
      pkg_install curl ca-certificates git tar coreutils xz libatomic fail2ban \
        dnf-automatic wireguard-tools qrencode
      run systemctl enable --now dnf-automatic.timer
      ok "Pakete aktuell, Sicherheitsupdates automatisch"
      ;;
    *) warn "Updates fuer $OS_FAMILY werden nicht automatisch eingespielt." ;;
  esac

  # --- Uhrzeit ----------------------------------------------------------------
  run_soft timedatectl set-timezone Europe/Berlin
  # Ubuntu 26.04 nutzt chrony statt systemd-timesyncd. Den nehmen, der da ist.
  if systemctl list-unit-files chrony.service >/dev/null 2>&1 && systemctl cat chrony.service >/dev/null 2>&1; then
    run_soft systemctl enable --now chrony && ok "Zeitzone Europe/Berlin, Uhr stellt sich selbst (chrony)"
  elif systemctl cat systemd-timesyncd.service >/dev/null 2>&1; then
    run_soft systemctl enable --now systemd-timesyncd && ok "Zeitzone Europe/Berlin, Uhr stellt sich selbst (timesyncd)"
  else
    pkg_install chrony && run_soft systemctl enable --now chrony && ok "Zeitzone Europe/Berlin, Uhr stellt sich selbst (chrony)"
  fi

  # --- Swap: kleine VPS ohne Swap kippen beim Installieren um ---------------
  if swapon --show 2>/dev/null | grep -q . ; then
    skip "Swap – bereits vorhanden"
  else
    run_soft fallocate -l 2G /swapfile || run dd if=/dev/zero of=/swapfile bs=1M count=2048 status=none
    run chmod 600 /swapfile
    run mkswap /swapfile
    run swapon /swapfile
    if [ "$DRY_RUN" = "1" ]; then
      printf '  %s[trocken]%s /swapfile in /etc/fstab eintragen\n' "$C_DIM" "$C_RESET"
    else
      grep -q '^/swapfile' /etc/fstab || printf '/swapfile none swap sw 0 0\n' >> /etc/fstab
    fi
    ok "2 GB Swap angelegt"
  fi

  # --- fail2ban -----------------------------------------------------------------
  write_file /etc/fail2ban/jail.d/hermes-shield.local 644 <<CONF
[DEFAULT]
bantime  = 1h
findtime = 10m
maxretry = 5
backend  = systemd
ignoreip = 127.0.0.0/8 $WG_SUBNET

[sshd]
enabled = true
CONF
  run systemctl enable --now fail2ban
  run systemctl restart fail2ban
  ok "fail2ban sperrt IPs nach 5 Fehlversuchen fuer eine Stunde"

  write_file /etc/logrotate.d/hermes-shield 644 <<'CONF'
/var/log/hermes-shield.log {
    weekly
    rotate 8
    compress
    missingok
    notifempty
}
CONF

  state_set "phase.system" "$(date -Iseconds)"
  if [ -f /var/run/reboot-required ] && [ "$DRY_RUN" != "1" ]; then
    warn "Ein Neustart ist faellig (neuer Kernel). Mache ich nicht automatisch."
    say  "  Am Ende einfach: sudo reboot. Danach laeuft alles von selbst wieder an."
  fi
  next_up "Updates und Grundschutz aktiv" "Ein eigener Benutzer fuer Hermes wird angelegt."
}

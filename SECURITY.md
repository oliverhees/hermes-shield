# Sicherheitslücken melden · Reporting security issues

hermes-shield läuft als root auf fremden Servern und erzeugt Zugangsschlüssel. Eine Lücke hier ist keine Kleinigkeit.
*hermes-shield runs as root and creates access keys. A flaw here is not a small thing.*

**Bitte nicht als öffentliches Issue melden. · Please do not open a public issue.**

## So geht es · How to report

1. E-Mail an / email to **support@aiianer.de**, Betreff / subject `[hermes-shield] Security`
2. Was, auf welchem System (Distro, Version), wie reproduzierbar. Auszug aus `/var/log/hermes-shield.log` hilft – IPs und Hostnamen vorher schwärzen.
   *What, on which system, how to reproduce. A redacted excerpt of the log helps.*
3. Antwort innerhalb von **72 Stunden**. Bis zum Fix bitten wir um Vertraulichkeit.
   *Reply within **72 hours**. Please keep it confidential until a fix is out.*

## Was zählt · What counts

- Das Script kann den Zugang kappen, **ohne** dass vorher ein Rückfall-Timer scharf ist
- Der App-Benutzer (`hermesapp`) kann mehr als den Tunnel zu `127.0.0.1:9120` (Shell, andere Ziele, Agent-Forwarding, `-R`)
- Der Desktop- oder Handy-Schlüssel (`hermes-desktop-key`, `hermes-handy-key`, Benutzer `hermes`) kann mehr als eine Shell als `hermes`: Weiterleitung zu anderen Rechnern als `127.0.0.1`, `-R`, Agent- oder X11-Forwarding, oder irgendetwas mit root-Rechten
- Der Hermes-Benutzer bekommt Root- oder sudo-Rechte, oder `hermes-apt` lässt sich zu mehr als einer Paketinstallation aus den offiziellen Quellen missbrauchen
- Schlüssel, Passwörter oder WireGuard-Configs mit zu weiten Dateirechten oder im Log
- Port 9120 oder ein anderer Hermes-Port wird von außen erreichbar
- Alles, wodurch der Server am Ende weniger dicht ist als vorher

*Lockout without a timer · the app user can do more than the 9120 tunnel · the desktop/phone key can do more than a shell as `hermes` with loopback-only forwarding · the Hermes user gets root/sudo · keys, passwords or configs world-readable or logged · port 9120 reachable from outside · anything that leaves the server less secure than before.*

## Bewusste Entscheidung · By design

Desktop- und Handy-App von Hermes brauchen eine Shell als `hermes` (sie starten `hermes`-Befehle per SSH, die Handy-App hat zusätzlich ein Terminal). Wer `hermes-desktop-key` oder `hermes-handy-key` hat, kann deshalb alles, was Hermes selbst kann, aber nicht mehr: kein root, kein sudo außer `hermes-apt`, Weiterleitung nur auf `127.0.0.1`.
*The Hermes desktop and phone apps need a shell as `hermes`. Holding `hermes-desktop-key` or `hermes-handy-key` equals what Hermes itself can do, nothing more.*

## Was nicht zählt · Not a security issue

- Lücken in Hermes Agent selbst → bitte direkt an Nous Research melden
- Das Script läuft auf einem nicht unterstützten System nicht

Danke, dass du hinschaust. *Thanks for looking.*

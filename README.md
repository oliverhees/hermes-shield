<div align="center">

**🇩🇪 Deutsch** · [🇬🇧 English](README.en.md)

**🚧 STATUS: v0.1.0 · Gebaut und geprüft (shellcheck, Trockenlauf), Live-Durchlauf auf echten Servern steht aus.**

![hermes-shield – Dein Agent. Dein Server. Dein Schlüssel.](docs/assets/hermes-shield-release.jpg)

# 🛡️ HERMES-SHIELD

**hermes-shield sichert deinen Server ab und ist für die Verwendung mit der neuen Hermes-App gemacht.**

Vom leeren (oder alten) VPS zum abgeschotteten Server für [Hermes Agent](https://github.com/NousResearch/hermes-agent), inklusive fertigem Zugang für die Hermes-App auf dem Handy. Ein Befehl auf dem Laptop, ohne dass du dich aussperrst.

[![Lizenz: MIT](https://img.shields.io/badge/Lizenz-MIT-blue.svg)](LICENSE)
[![Status](https://img.shields.io/badge/Status-v0.1.0%20ungetestet-orange.svg)](#-status)
[![shellcheck](https://github.com/oliverhees/hermes-shield/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/oliverhees/hermes-shield/actions/workflows/shellcheck.yml)
[![Offene Ports](https://img.shields.io/badge/offene%20Ports-nur%20WireGuard-black.svg)](#-was-am-ende-offen-ist)
[![Community](https://img.shields.io/badge/Community-AIIANER-black.svg)](https://aiianer.de)

[Schnellstart](#-schnellstart) · [Schritt für Schritt](#-schritt-für-schritt-anleitung) · [Bestehenden Server neu aufsetzen](#-bestehenden-server-neu-aufsetzen) · [Hermes-App verbinden](#-hermes-app-verbinden) · [Befehle](#-alle-befehle) · [Ich bin ausgesperrt](NOTFALL.md)

</div>

> 📱 **Gemacht für die neue Hermes-App.** Am Ende hast du alles, was die App beim Verbinden abfragt: SSH-Host, Benutzer, **Schlüsseldatei**, Gateway-Host und -Port, Login. Fertig zum Eintragen oder per QR-Code aufs Handy. → [Hermes-App verbinden](#-hermes-app-verbinden)
>
> 🛡️ **Und der Server ist dabei dicht:** SSH nur mit Schlüssel, Firewall zu, kein offener Port außer dem WireGuard-Tunnel, Hermes ohne root.

> ⚠️ **Inoffizielles Community-Tool.** hermes-shield ist nicht von Nous Research. Es installiert Hermes Agent mit dem **offiziellen** Installer von Nous Research und baut die Absicherung drumherum. „Hermes“ ist ein Name von Nous Research.

---

## 📋 Inhalt

- [Worum geht es?](#-worum-geht-es)
- [Was am Ende offen ist](#-was-am-ende-offen-ist)
- [Was du brauchst](#-was-du-brauchst)
- [Schnellstart](#-schnellstart)
- [Schritt-für-Schritt-Anleitung](#-schritt-für-schritt-anleitung)
- [Bestehenden Server neu aufsetzen](#-bestehenden-server-neu-aufsetzen)
- [Hermes-App verbinden](#-hermes-app-verbinden)
- [Von Hand (ohne Laptop-Script)](#-von-hand-ohne-laptop-script)
- [Alle Befehle](#-alle-befehle)
- [Das Sicherheitsnetz](#-das-sicherheitsnetz)
- [Die Phasen im Detail](#-die-phasen-im-detail)
- [Welcher Anbieter?](#-welcher-anbieter)
- [Häufige Fragen](#-häufige-fragen)
- [Status](#-status) · [Mitmachen](#-mitmachen) · [Lizenz](#-lizenz)

---

## 🤔 Worum geht es?

Hermes Agent ist ein KI-Agent, der auf deinem Server **Befehle ausführt**. Das ist praktisch und zugleich gefährlich:

- 🐚 **Ein Agent hat eine Shell.** Läuft er als root, kann ein manipulierter Prompt den ganzen Server übernehmen.
- 🚪 **Offene Ports sind offene Türen.** Bots probieren rund um die Uhr Passwörter durch.
- 🔒 **Absichern geht schief, wenn die Reihenfolge nicht stimmt.** Machst du die Firewall zu, bevor der Schlüssel läuft, stehst du vor deinem eigenen Server.

**hermes-shield hat zwei Aufgaben:**

1. 🛡️ **Den Server absichern.** Alles in der richtigen Reihenfolge, mit Sicherheitsnetz.
2. 📱 **Ihn startklar für die neue Hermes-App machen.** Die App verbindet sich per SSH-Tunnel. hermes-shield legt dafür einen eigenen, eingeschränkten Zugang an und liefert dir alle Daten fertig.

Im Einzelnen:

| | |
|---|---|
| 🔑 | SSH nur noch mit Schlüssel, kein Passwort-Login |
| 🧱 | Firewall: eingehend **nichts** außer dem WireGuard-Tunnel |
| 🌐 | Eigener WireGuard-Tunnel für Laptop und Handy (kein Drittanbieter, kein Konto) |
| 👤 | Hermes läuft als eigener Benutzer **ohne** root und ohne sudo |
| 🔄 | Hermes aktualisiert sich jede Nacht selbst (offizieller stable-Kanal) |
| 📱 | Fertige **Schlüsseldatei + Zugangsdaten für die Hermes-App** |
| ♻️ | Alte Server weiterverwenden: **komplett neu aufsetzen** statt kündigen |
| ⏱️ | Vor jedem riskanten Schritt ein **Rückfall-Timer**: Kommst du nicht mehr rein, wird nach 10 Minuten alles zurückgerollt |

```mermaid
flowchart LR
    subgraph vorher["😱 Ohne Schutz"]
        B1["🤖 Bots"] -->|"Port 22: Passwort raten"| S1["Server<br/>Hermes als root"]
    end
    subgraph nachher["🛡️ Mit hermes-shield"]
        B2["🤖 Bots"] -.->|"alles zu"| X(("❌"))
        DU["💻📱 Du + WireGuard"] ==>|"verschlüsselt"| S2["Server"]
        S2 -->|"nur von innen nach außen"| M["Telegram / Discord<br/>LLM-APIs"]
        S2 --- H["Hermes<br/>(ohne root)"]
    end
    style S1 fill:#c62828,color:#fff
    style S2 fill:#2e7d32,color:#fff
```

---

## 🚪 Was am Ende offen ist

| Port | Von außen | Wofür |
|---|---|---|
| UDP **51821** | ✅ offen | WireGuard-Tunnel (dein einziger Eingang) |
| TCP 22 (SSH) | ❌ zu (nach `--lockdown`) | nur noch durch den Tunnel |
| TCP 9120 (Hermes-Webapp) | ❌ immer zu | nur im WireGuard-Tunnel (`10.9.0.1`) und auf `127.0.0.1`, immer mit Passwort. Die App kommt per SSH-Tunnel dran |
| alles andere | ❌ zu | – |

Hermes selbst braucht **keinen** offenen Port: Telegram, Discord und die KI-Anbieter erreicht er von innen nach außen.

> 💡 Port 51821 statt 51820 und Netz `10.9.0.x` statt `10.8.0.x`: So läuft hermes-shield **neben** einem coolify-shield-Tunnel auf demselben Laptop.

---

## 🧰 Was du brauchst

- 💻 **Laptop** mit Mac, Linux oder Windows 10/11
- 🖥️ **Einen VPS** mit Ubuntu 26.04 LTS (empfohlen, oder 24.04 / Debian 12/13), mindestens **2 GB RAM** für Cloud-Modelle
  - neu bestellt **oder** ein bestehender, den du neu aufsetzt
- 📱 Für die App: **WireGuard-App** und **Hermes-App** auf dem Handy
- 🔑 Einen API-Key oder Login für dein Modell (z. B. Nous Portal, OpenRouter, Anthropic)
- ⏱️ Etwa **30 Minuten**

---

## 🚀 Schnellstart

**Mac / Linux** (Terminal öffnen):

```bash
curl -fsSL https://raw.githubusercontent.com/oliverhees/hermes-shield/main/start.sh -o start.sh && bash start.sh
```

**Windows** (PowerShell öffnen):

```powershell
irm https://raw.githubusercontent.com/oliverhees/hermes-shield/main/start.ps1 -OutFile start.ps1; .\start.ps1
```

> Blockiert Windows das Script? Einmal `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`, dann nochmal.

Das Script führt dich durch alles. **Enter ist fast immer die richtige Antwort.** Brichst du ab, startest du einfach neu: Es macht da weiter, wo es war.

---

## 🧭 Schritt-für-Schritt-Anleitung

### Schritt 1 · Schlüssel anlegen *(Laptop, automatisch)*

- Du gibst dem Server einen kurzen Namen, z. B. `hermes`.
- Das Script legt einen SSH-Schlüssel unter `~/.ssh/hermes-shield/` an.
- In `~/.ssh/config` steht danach ein Eintrag: Ab jetzt reicht `ssh hermes`.
- Der **öffentliche** Schlüssel landet in deiner Zwischenablage.

### Schritt 2 · Server *(du klickst, das Script sagt wo)*

Du wählst:

- **1 · Neuer Server:** bei einem Anbieter deiner Wahl bestellen
  - Image: **Ubuntu 26.04**
  - SSH-Key: falls es ein Feld gibt, den Schlüssel aus der Zwischenablage einfügen
  - Anbieter-Firewall (falls vorhanden, z. B. Hetzner): eingehend **TCP 22** und **UDP 51821**
- **2 · Bestehenden Server neu aufsetzen** → [eigener Abschnitt](#-bestehenden-server-neu-aufsetzen)

Dann gibst du die **IPv4-Adresse** ein.

### Schritt 3 · Erster Login *(automatisch, notfalls einmal Passwort)*

- Klappt der Schlüssel sofort, geht es direkt weiter.
- Kennt der Server den Schlüssel noch nicht, hast du zwei Wege:
  - **Weg 1 · Root-Passwort** (Mail vom Anbieter, z. B. netcup/Contabo): Das Script trägt den Schlüssel damit ein.
  - **Weg 2 · Hetzner-Rescue:** wenn sich der Schlüssel in der Konsole nicht ändern lässt (siehe unten).

### Schritt 4 · Einrichtung auf dem Server *(Server redet mit dir)*

Das Script lädt den Server-Teil nach `/opt/hermes-shield` und startet ihn. Nach jeder Phase siehst du:

```
✓ Erledigt:      …
▶ Als Naechstes: …
⏸ Du musst jetzt: …   (nur wenn du etwas tun musst)
```

Der Reihe nach passiert:

1. Updates, automatische Sicherheitsupdates, fail2ban, Swap
2. **Dein Benutzer** mit sudo (Name fragt das Script, Standard `admin`)
3. Benutzer **`hermes`** ohne Admin-Rechte
4. **WireGuard-Tunnel**: Am Bildschirm erscheint ein QR-Code fürs Handy (WireGuard-App → Plus → „Aus QR-Code erstellen“)
5. **SSH nur noch per Schlüssel** ⏱️ Rückfall-Timer, das Laptop-Script testet von außen und bestätigt
6. **Firewall** ⏱️ Rückfall-Timer, Test von außen

### Schritt 5 · Tunnel auf dem Laptop *(fast automatisch)*

- **Mac:** Die WireGuard-App öffnet sich. „Tunnel aus Datei importieren“ → die angezeigte Datei → „Aktivieren“
- **Windows:** WireGuard wird per winget installiert, der Tunnel per Admin-Abfrage eingerichtet
- **Linux:** automatisch. Mit **Wireguird** landet der Tunnel in `/etc/wireguard/` und erscheint dort (sonst F5). Ohne Wireguird über NetworkManager oder `wg-quick`

Das Script testet `ssh` durch den Tunnel. Klappt es, läuft **ab jetzt alles durch den Tunnel**.

### Schritt 6 · Hermes *(du beantwortest ein paar Fragen)*

1. **Installation**: offizieller Installer, neueste stabile Version, als Benutzer `hermes`
2. **Auto-Update**: Ein Timer läuft jede Nacht gegen 04:15
3. **`hermes setup`**: Modell wählen (Tipp: `--portal` = ein Login bei Nous für alles)
4. **`hermes gateway setup`**: Telegram, Discord & Co. verbinden
5. Hermes läuft dauerhaft im Hintergrund, auch nach einem Neustart

### Schritt 7 · App-Zugang + Lockdown

1. **App-Zugang** → [Hermes-App verbinden](#-hermes-app-verbinden)
2. **Lockdown** ⏱️ Port 22 wird aus dem Internet geschlossen. Das Laptop-Script prüft, dass SSH durch den Tunnel geht und Port 22 von außen zu ist

### Schritt 8 · Fertig

- Die Anleitung **`ZUGANGSDATEN.md`** öffnet sich von selbst. Sie liegt in **`~/hermes-shield-app-<name>/`**
- Einfach Schritt für Schritt abarbeiten: Handy (4 Schritte), Desktop (3 Schritte)
- Auf Wunsch zeigt das Script die **QR-Codes** fürs Handy (Tunnel + Schlüssel)

> 🔐 Der Ordner `hermes-shield-app-<name>` ist dein **Generalschlüssel**. Nach dem Eintragen löschen oder in den Passwortmanager legen.

---

## ♻️ Bestehenden Server neu aufsetzen

**Warum?** Wer einen alten Server kündigt, bekommt ihn nicht zurück. Bei Hetzner gibt es manche günstigen Tarife für neue Server gar nicht mehr. Also behältst du den alten Server und setzt ihn komplett neu auf.

> ⚠️ **Neu aufsetzen löscht ALLES auf dem Server.** Wichtige Daten vorher sichern.

### Hetzner

1. Laptop-Script starten → bei Schritt 2 **„2 · Bestehenden Server neu aufsetzen“**
2. [Hetzner Console](https://console.hetzner.cloud) → Server → Reiter **Rebuild** → **Ubuntu 26.04** → Rebuild
   - Server und IP bleiben, nur die Platte wird neu gemacht
3. Reiter **Firewalls**: eingehend nur **TCP 22** und **UDP 51821**
4. IP im Script eingeben

**Das SSH-Key-Problem:** Bei Hetzner kannst du einem bestehenden Server keinen neuen SSH-Key geben. Ein Rebuild übernimmt die alten Keys. Hast du den alten Schlüssel nicht mehr, hilft das Rescue-System:

1. Das Script meldet beim Login „kennt deinen Schlüssel nicht“ → **Weg 2** wählen
2. Hetzner Console → links **Security → SSH Keys** → deinen neuen öffentlichen Schlüssel hinzufügen (das Script zeigt ihn an und legt ihn in die Zwischenablage)
3. Server → Reiter **Rescue** → linux64 → bei **SSH-Key** diesen Schlüssel **auswählen** → **Rescue aktivieren & Neustart**
   - ⚠️ **Nicht** „Root-Passwort zurücksetzen“: Das gilt fürs normale System, und dort ist der Passwort-Login aus
4. Etwa 60 Sekunden warten, dann im Script Enter

Ohne SSH-Key geht es auch: Dann zeigt Hetzner ein Rescue-Passwort, das du im Script eingibst. Der Weg mit Schlüssel ist zuverlässiger, weil beim Einfügen von Passwörtern gern Zeichen verloren gehen.

Das Script:
- loggt sich ins Rescue-System ein
- findet die Systempartition, hängt sie ein
- trägt deinen neuen Schlüssel in `/root/.ssh/authorized_keys` ein
- startet den Server **normal** neu (Rescue gilt nur für einen Start)

Danach geht es ganz normal weiter. **Kein neuer Server, kein Tarifwechsel.**

### netcup, Contabo & Co.

1. Im Kundenpanel **Neuinstallation / Reinstall** mit **Ubuntu 26.04**
2. Das neue Root-Passwort kommt per Mail oder steht im Panel
3. Im Script **Weg 1 · Root-Passwort** wählen

---

## 📦 Pakete für Hermes (ohne root)

Viele Repos brauchen Systempakete: Compiler, Bibliotheken, Tools. Volles sudo wäre aber root, und dann wäre der wichtigste Schutz weg.

**Die Lösung: Hermes bekommt genau einen Befehl mit Root-Rechten.**

```bash
sudo hermes-apt <paket> [paket …]     # installieren, nur aus den offiziellen Ubuntu-Quellen
sudo hermes-apt --update              # Paketlisten aktualisieren
sudo hermes-apt --search <begriff>    # Paket suchen
sudo hermes-apt --list                # was wurde über hermes-apt installiert?
```

| | |
|---|---|
| ✅ Erlaubt | jedes normale Paket aus den Ubuntu-Quellen (max. 30 auf einmal) |
| ❌ Verhindert | lokale `.deb`-Dateien, Optionen (`-o …`), Versionen, fremde Quellen. Das sind die bekannten Wege von `apt install` zu root |
| ❌ Gesperrt | Pakete, die Zugang oder Schutz ändern: SSH, sudo, Firewall, VPN, Docker, apt/dpkg, systemd |
| 📝 Protokoll | jede Installation in `/var/log/hermes-apt.log` |

Dazu installiert das Script eine **Grundausstattung**, mit der die meisten Repos sofort laufen: `build-essential`, `pkg-config`, `cmake`, `python3-dev`, `python3-venv`, `libssl-dev`, `libffi-dev`, `ffmpeg`, `imagemagick`, `jq`, `ripgrep` und weitere.

Hermes erfährt das über `/home/hermes/AGENTS.md`. Python-, Node-, Rust- und Go-Pakete installiert er ohnehin ohne root in seinem eigenen Ordner (`uv`, `npm`, `cargo`, `go install`).

Nachträglich einschalten: `sudo /opt/hermes-shield/install.sh --hermes-apt`

---

## 📱 Hermes-App verbinden

Die Hermes-App kann per SSH zwei Dinge:

- 💬 **SSH-Verbindung (Chat):** Sie loggt sich ein, startet Hermes-Befehle auf dem Server (`hermes gateway attach`) und spricht über einen Tunnel mit der Webapp auf `127.0.0.1:9120`.
- 🖥️ **Terminal Connection:** eine echte Shell auf dem Server, per SSH oder Mosh.

```
Handy ──WireGuard──▶ Server ──SSH (Benutzer hermes)──▶ Hermes + 127.0.0.1:9120
```

Beides geht nur als Benutzer **`hermes`**, dort wohnt Hermes. hermes-shield legt dafür an:

- 🔑 eine eigene **Schlüsseldatei** `hermes-handy-key` für den Benutzer `hermes` (gilt für SSH-Verbindung **und** Terminal)
- 🔒 Benutzername + zufälliges Passwort für die Hermes-Webapp
- 🧱 Grenzen: Weiterleitung nur auf `127.0.0.1`, kein `-R`, kein Agent-Forwarding, kein root, kein sudo (außer `hermes-apt`)
- 🐚 `mosh` für das Terminal (nur im Tunnel erreichbar)

Für Fortgeschrittene: Auf dem Server gibt es weiter den eingeschränkten Benutzer `hermesapp` (nur Chat-Tunnel, kein Terminal). Die Anleitung nutzt ihn bewusst nicht, damit es nur **einen** Weg gibt.

### Die Felder in der App

**SSH-Verbindung**

| Feld in der App | Wert |
|---|---|
| SSH host | `10.9.0.1` (nach Lockdown) · vorher die öffentliche IP |
| SSH port | `22` |
| SSH username | `hermes` |
| SSH authentication | **Private key** → `hermes-handy-key` (Import oder Paste) |
| Gateway host | `127.0.0.1` |
| Gateway port | `9120` |
| Name | frei, z. B. `Hermes` |
| Sign In → Method | **Password** |
| Username / Password | stehen in `verbindung.txt` |

**Terminal Connection**

| Feld in der App | Wert |
|---|---|
| Host | wie oben |
| Username | `hermes` |
| SSH Port | `22` |
| Terminal Protocol | **SSH** (oder Mosh, nur mit Tunnel AN) |
| Private Key | derselbe: `hermes-handy-key` |

### So kommt die Schlüsseldatei aufs Handy

- **Weg A · QR-Code (am einfachsten):** Das Script zeigt den Schlüssel als QR-Code. Mit der Handy-Kamera scannen → Text kopieren → in der App **Paste**
- **Weg B · Datei:** `hermes-handy-key` per Kabel, AirDrop oder Nearby Share aufs Handy → in der App **Import a private key**

> ⚠️ Nach dem Lockdown gilt: **Erst WireGuard-Tunnel AN, dann in der App verbinden.**

**„Dashboard sign in failed“?** Auf `127.0.0.1` lässt Hermes keine Passwort-Anmeldung zu, nur Einmal-Links am Server. hermes-shield bindet die Webapp deshalb an die Tunnel-Adresse `10.9.0.1`. Hermes verlangt dort ein Passwort und lauscht automatisch zusätzlich auf `127.0.0.1`, wo die App ankommt. Das Script testet die Anmeldung genau so, wie die App sie macht. Neues Passwort samt Test: `sudo /opt/hermes-shield/install.sh --app-new-password`

Daten und QR später nochmal anzeigen:

```bash
ssh hermes sudo /opt/hermes-shield/install.sh --app-info    # App-Daten + Schlüssel-QR
ssh hermes sudo /opt/hermes-shield/install.sh --handy-qr    # WireGuard-QR fürs Handy
```

### 💻 Desktop-App verbinden (Mac, Windows, Linux)

Wie die Handy-App loggt sich die Desktop-App per SSH ein und **startet Hermes-Befehle auf dem Server** (`command -v hermes`, `hermes gateway attach` …). Sie muss deshalb als **`hermes`** rein, mit einem **eigenen** Schlüssel.
- ❌ Mit `hermesapp` meldet sie *"Hermes is not installed on the remote host"*.

hermes-shield richtet das automatisch ein:

- 🔑 eigener Schlüssel `hermes-desktop-key` nur für die Desktop-App
- 📝 Eintrag **`<name>-desktop`** in deiner `~/.ssh/config` (Benutzer `hermes`, dieser Schlüssel)
- 🧪 Test vom Laptop aus, genau wie die App ihn macht

**In der Desktop-App** (WireGuard AN):

1. **Settings → Machines → Add** → Art **SSH**
2. **SSH host:** `<name>-desktop`
3. **Hermes path:** `/home/hermes/.local/bin/hermes` (darf auch leer bleiben)
4. **Save connection** → **Test** → *"Reachable"* ✅

Plan B ohne SSH: Art **Remote machine**, URL `http://10.9.0.1:9120`, **Sign in** mit denselben Daten wie in der Handy-App.

Schon installiert? Einfach `start.sh` / `start.ps1` nochmal starten. Der Desktop-Zugang wird nachgerüstet. Oder auf dem Server: `sudo /opt/hermes-shield/install.sh --desktop`

### 📄 Alle Zugangsdaten in einer Datei

Am Ende liegt auf deinem Laptop **`~/hermes-shield-app-<name>/ZUGANGSDATEN.md`**. Das Script zeigt den Pfad und einen `file://`-Link. Drin steht alles:

- 📱 Handy-App: SSH-Verbindung, Terminal Connection, Schlüssel
- 💻 Desktop-App: SSH host, Hermes path, Schlüssel, Plan B
- 🌐 WireGuard: Handy- und Laptop-Tunnel
- 🆘 Hilfe-Tabelle für typische Fehler

> 🔐 Die Datei ist ein **Generalschlüssel**. In den Passwortmanager legen (sichere Notiz), danach löschen.

---

## 🔧 Von Hand (ohne Laptop-Script)

Für Leute, die schon per SSH auf ihrem Server sind:

```bash
sudo mkdir -p /opt/hermes-shield
curl -fsSL https://github.com/oliverhees/hermes-shield/archive/refs/heads/main.tar.gz \
  | sudo tar xz -C /opt/hermes-shield --strip-components=1
cd /opt/hermes-shield

sudo ./install.sh                  # 1. Trockenlauf: zeigt nur, was passieren würde
sudo ./install.sh --apply          # 2. Tunnel, SSH, Firewall, Hermes
sudo ./install.sh --hermes-setup   # 3. Modell + Messenger
sudo ./install.sh --app            # 4. Zugang für die Hermes-App (Handy + Desktop)
#    Laptop-Tunnel aktivieren, dann:  ssh root@10.9.0.1
sudo ./install.sh --lockdown       # 5. SSH nur noch durch den Tunnel
```

Bei `--apply` testest du nach SSH und Firewall selbst in einem **zweiten Terminal** und bestätigst mit „ja“. Sagst du „nein“, wird sofort zurückgerollt.

---

## 📖 Alle Befehle

| Befehl | Was er tut |
|---|---|
| `sudo ./install.sh` | Trockenlauf (Standard): zeigt nur an |
| `--setup` | Geführter Weg, wird vom Laptop-Script gestartet |
| `--apply` | Alles einrichten (von Hand) |
| `--hermes-setup` | Hermes einrichten: Modell, Messenger, Hintergrunddienst |
| `--app` | Zugang für die Hermes-App anlegen |
| `--hermes-apt` | Hermes Pakete installieren lassen (`sudo hermes-apt`, ohne root) |
| `--app-info` | App-Daten und Schlüssel-QR nochmal anzeigen |
| `--desktop` | Zugang für Desktop- und Handy-App (SSH + Terminal, Benutzer `hermes`) nachrüsten oder erneuern |
| `--app-new-password` | neues Passwort für die App-Anmeldung, wird gleich getestet |
| `--handy-qr` | WireGuard-QR fürs Handy nochmal anzeigen |
| `--lockdown` | SSH nur noch durch den Tunnel |
| `--status` | Zustand, Hermes-Version, Gateway, nächstes Auto-Update |
| `--update` | Hermes sofort aktualisieren |
| `--confirm` | Rückfall-Timer entschärfen („ich komme noch rein“) |
| `--undo` | SSH, Firewall und Lockdown zurückrollen |
| `--no-browser` | Hermes ohne Browser-Tools (spart Platz und RAM) |
| `--yes` | keine Rückfragen |
| `--force` | Preflight-Warnungen übergehen |

---

## 🪂 Das Sicherheitsnetz

1. **Trockenlauf als Standard.** Ohne `--apply` / `--setup` wird nichts geändert.
2. **Rückfall-Timer.** Vor SSH, Firewall und Lockdown wird per `systemd-run` ein Timer scharf gemacht. Kommt keine Bestätigung, rollt er nach **10 Minuten** zurück.
3. **Test von außen.** Im geführten Weg prüft das Laptop-Script:
   - SSH: Schlüssel geht ✅, ohne Schlüssel geht ❌
   - Firewall: SSH geht ✅, Port 9120 von außen zu ✅
   - Lockdown: SSH durch den Tunnel ✅, Port 22 von außen zu ✅
4. **Preflight.** Root, System, systemd, Watchdog, SSH-Sitzung, Schlüssel, RAM, Platz und Internet werden geprüft, bevor sich irgendetwas ändert.
5. **Lockdown nur durch den Tunnel.** `--lockdown` verweigert den Dienst, wenn du nicht selbst durch den Tunnel verbunden bist.
6. **Backups + `--undo`.** Jede angefasste Datei liegt mit Zeitstempel unter `/var/backups/hermes-shield/`.
7. **Idempotent.** Mehrfach ausführen ist sicher. Erledigtes wird übersprungen.
8. **Log.** Jeder Schritt steht in `/var/log/hermes-shield.log`.

---

## 🧩 Die Phasen im Detail

| Phase | Datei | Was | Timer |
|---|---|---|---|
| 0 | `lib/00-preflight.sh` | Prüfen, nichts ändern | – |
| 1 | `lib/10-system.sh` | Updates, Auto-Sicherheitsupdates, fail2ban, Swap, Zeit | – |
| 2 | `lib/15-adminuser.sh` | Dein Benutzer mit sudo, Schlüssel übernommen | – |
| 3 | `lib/20-hermesuser.sh` | Benutzer `hermes` ohne sudo, linger | – |
| 4 | `lib/30-wireguard.sh` | WireGuard-Server + Laptop- und Handy-Config | – |
| 5 | `lib/40-ssh.sh` | Nur Schlüssel, kein Passwort | ⏱️ |
| 6 | `lib/50-firewall.sh` | ufw: nur SSH + Tunnel | ⏱️ |
| 7 | `lib/60-hermes.sh` | Hermes (offizieller Installer) + nächtliches Update | – |
| 7b | `lib/65-hermes-apt.sh` | Grundausstattung + `sudo hermes-apt` (nur Pakete, kein root) | – |
| 8 | `lib/70-app.sh` | App-Benutzer, Schlüssel, Webapp-Login, Export | – |
| 9 | `lib/50-firewall.sh` | Lockdown: SSH nur noch durch den Tunnel | ⏱️ |

**Dateien auf dem Server:**

| Pfad | Inhalt |
|---|---|
| `/var/lib/hermes-shield/` | Zustand (was ist erledigt) |
| `/var/lib/hermes-shield/wireguard/` | `laptop.conf`, `handy.conf` |
| `/var/lib/hermes-shield/app/` | `ZUGANGSDATEN.md`, `hermes-handy-key`, `hermes-desktop-key`, `verbindung.txt` (+ `hermes-app-key`, `verbindung.json`) |
| `/var/log/hermes-shield.log` | Protokoll |
| `/home/hermes/.hermes/` | Hermes-Daten und -Konfiguration |

---

## 🏢 Welcher Anbieter?

hermes-shield läuft bei jedem Anbieter mit Ubuntu 26.04 LTS (empfohlen), 24.04 oder Debian 12/13.

| Anbieter | Gut zu wissen |
|---|---|
| **Hetzner** | Top-Leistung, Cloud-Firewall in der Konsole. 2026 mehrfach teurer geworden, kleine Tarife oft ausverkauft → **alte Server neu aufsetzen** statt kündigen |
| **netcup** | Fester Monatspreis, deutsches Rechenzentrum. Keine Cloud-Firewall, die ufw auf dem Server reicht |
| **Contabo** | Viel RAM fürs Geld, gut für größere Setups. Festplatte und CPU schwanken mehr |
| **Mini-PC zu Hause** | Geht auch: Hermes braucht keine offenen Ports. Nur UDP 51821 im Router weiterleiten, wenn du von unterwegs rein willst |

---

## ❓ Häufige Fragen

<details>
<summary><b>Warum WireGuard und nicht Tailscale?</b></summary>

Kein Drittanbieter, kein Konto, kein Auftragsverarbeitungsvertrag. Der Tunnel läuft komplett auf deinem Server.
</details>

<details>
<summary><b>Brauche ich den Lockdown?</b></summary>

Empfohlen. Ohne Lockdown ist SSH weiter aus dem Internet erreichbar (nur mit Schlüssel, mit fail2ban). Mit Lockdown sieht ein Angreifer gar keinen SSH-Port mehr.
</details>

<details>
<summary><b>Was macht das Auto-Update genau?</b></summary>

Ein systemd-Timer (`hermes-shield-update.timer`) ruft jede Nacht `hermes update` als Benutzer `hermes` auf. Das folgt dem **stable**-Kanal von Nous Research, also nur fertigen Releases. Ein laufendes Gateway startet Hermes dabei selbst neu. Log: `journalctl -u hermes-shield-update`.
</details>

<details>
<summary><b>Kann Hermes trotzdem Programme installieren?</b></summary>

Ja. In seinem eigenen Bereich ohnehin (Python, Node, Rust, Go unter `/home/hermes`). Systempakete über `sudo hermes-apt <paket>`, siehe [Pakete für Hermes](#-pakete-für-hermes-ohne-root). Volles sudo bekommt er nicht. Genau das ist der Schutz.
</details>

<details>
<summary><b>Läuft das neben coolify-shield?</b></summary>

Ja, auf demselben Laptop. Eigenes Tunnel-Netz (`10.9.0.x`), eigener Port (51821), eigener Schlüsselordner. Auf **demselben Server** wie Coolify ist das nicht gedacht: Hermes gehört auf einen eigenen, kleinen Server.
</details>

<details>
<summary><b>Ich habe einen neuen Laptop / den Schlüssel verloren.</b></summary>

Siehe [NOTFALL.md](NOTFALL.md), Abschnitt 4: über das Rescue-System einen neuen Schlüssel eintragen, ohne den Server zu löschen.
</details>

---

## 🚧 Status

**v0.1.0:** Alle Phasen sind gebaut, shellcheck ist grün, der Trockenlauf ist geprüft. Ein Live-Durchlauf auf echten Servern (Hetzner, netcup, Contabo) steht noch aus. **Bitte zuerst auf einem Test-Server ausprobieren.** Rückmeldungen gern als Issue.

## 🤝 Mitmachen

Siehe [CONTRIBUTING.md](CONTRIBUTING.md). Sicherheitslücken bitte **nicht** als Issue, sondern nach [SECURITY.md](SECURITY.md).

## 📄 Lizenz

[MIT](LICENSE). Hermes Agent selbst steht unter der MIT-Lizenz von Nous Research.

## ™️ Marken

„Hermes“ und „Hermes Agent“ sind Namen von Nous Research. Hetzner, netcup, Contabo und WireGuard sind Marken ihrer jeweiligen Inhaber. hermes-shield steht mit keinem davon in Verbindung.

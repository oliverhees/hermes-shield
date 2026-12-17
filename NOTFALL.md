# 🆘 Ich komme nicht mehr auf meinen Server

> 🇬🇧 English version below → [I'm locked out](#-im-locked-out)

Ruhig bleiben. Lies das hier zu Ende, bevor du irgendwas anfasst.

---

## 1️⃣ Zuerst: 12 Minuten warten

hermes-shield setzt vor jeder riskanten Änderung (SSH, Firewall, Lockdown) einen **Rückfall-Timer**.
Wurde die Änderung nicht bestätigt, nimmt der Server sie nach **10 Minuten von selbst zurück**.

👉 **12 Minuten warten, dann nochmal probieren.** Meistens ist das Problem damit schon weg.

---

## 2️⃣ Nach dem Lockdown: Ist der Tunnel an?

Nach `--lockdown` geht SSH **nur noch durch den WireGuard-Tunnel**.

- ✅ WireGuard-App öffnen → Tunnel **aktivieren**
- ✅ Dann: `ssh <dein-servername>` (oder `ssh root@10.9.0.1`)
- ❌ `ssh root@<öffentliche-IP>` geht absichtlich **nicht** mehr

Die Hermes-App auf dem Handy auch: **erst Tunnel an, dann verbinden.**

---

## 3️⃣ Immer noch nichts? Notfall-Konsole

Die Notfall-Konsole deines Anbieters geht am Netzwerk vorbei. Firewall und SSH sind ihr egal.

| Anbieter | Wo |
| --- | --- |
| **Hetzner Cloud** | Console → Server → oben rechts **>_ Console**. Kein Root-Passwort? Reiter **Rescue → Root-Passwort zurücksetzen** |
| **netcup** | SCP (Server Control Panel) → **Bildschirm / VNC** |
| **Contabo** | Kundenpanel → Server → **VNC** |
| **IONOS** | Cloud Panel → Server → **Remote Console** |
| **DigitalOcean / Vultr / Linode** | **Recovery Console** in der Server-Ansicht |
| Anderer Anbieter | Im Support nach „VNC“, „Konsole“, „Recovery“ oder „Rescue“ suchen |

### Drin? Dann so reparieren

```bash
sudo /opt/hermes-shield/install.sh --undo      # SSH, Firewall und Lockdown zurück
sudo /opt/hermes-shield/install.sh --status    # Was ist gerade aktiv?
```

`--undo` lässt Hermes, seinen Benutzer und das Auto-Update in Ruhe.

---

## 4️⃣ Schlüssel verloren / neuer Laptop (Hetzner)

Kein Grund, den Server zu löschen.

1. Auf dem Laptop `bash start.sh` (bzw. `.\start.ps1`) → beim Login **Weg 2: Rescue-System** wählen
2. Hetzner Console → **Security → SSH Keys** → den angezeigten Schlüssel hinzufügen
3. Server → Reiter **Rescue** → linux64 → diesen **SSH-Key auswählen** → **Rescue aktivieren & Neustart** (nicht „Root-Passwort zurücksetzen“)
4. 60 Sekunden warten, im Script Enter

Das Script trägt deinen neuen Schlüssel direkt auf der Platte ein und startet normal neu.

---

## 5️⃣ Fragen

Log mit jedem Schritt: `/var/log/hermes-shield.log`. Vor dem Posten IPs und Hostnamen schwärzen.

---
---

# 🆘 I'm locked out

Stay calm. Read this to the end before touching anything.

## 1️⃣ First: wait 12 minutes

Before every risky change (SSH, firewall, lockdown) hermes-shield arms a **fallback timer**.
If the change was not confirmed, the server **rolls it back by itself after 10 minutes**.

👉 **Wait 12 minutes, then try again.** That usually fixes it.

## 2️⃣ After lockdown: is the tunnel on?

After `--lockdown`, SSH works **only through the WireGuard tunnel**.

- ✅ Open the WireGuard app → **activate** the tunnel
- ✅ Then: `ssh <your-server-name>` (or `ssh root@10.9.0.1`)
- ❌ `ssh root@<public-IP>` intentionally **no longer works**

Same for the Hermes app on your phone: **tunnel on first, then connect.**

## 3️⃣ Still nothing? Use the rescue console

Your provider's emergency console bypasses the network. Firewall and SSH don't matter there.

| Provider | Where |
| --- | --- |
| **Hetzner Cloud** | Console → server → top right **>_ Console**. No root password? Tab **Rescue → Reset root password** |
| **netcup** | SCP (Server Control Panel) → **Screen / VNC** |
| **Contabo** | Customer panel → server → **VNC** |
| **IONOS** | Cloud Panel → server → **Remote Console** |
| **DigitalOcean / Vultr / Linode** | **Recovery Console** in the server view |
| Other | Search the provider's help for "VNC", "console", "recovery" or "rescue" |

Once you're in:

```bash
sudo /opt/hermes-shield/install.sh --undo      # roll back SSH, firewall and lockdown
sudo /opt/hermes-shield/install.sh --status    # what is active right now?
```

## 4️⃣ Lost key / new laptop (Hetzner)

No need to delete the server.

1. On your laptop run `bash start.sh` (or `.\start.ps1`) → at login choose **option 2: rescue system**
2. Hetzner Console → **Security → SSH Keys** → add the key shown
3. Server → tab **Rescue** → linux64 → **select that SSH key** → **Enable rescue & power cycle** (not "Reset root password")
4. Wait 60 seconds, press Enter in the script

The script writes your new key straight onto the disk and reboots normally.

## 5️⃣ Questions

Full log: `/var/log/hermes-shield.log`. Redact IPs and hostnames before posting.

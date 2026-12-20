<div align="center">

[🇩🇪 Deutsch](README.md) · **🇬🇧 English**

**🚧 STATUS: v0.1.0 · Built and checked (shellcheck, dry run). A live run on real servers is still pending.**

![hermes-shield – your agent, your server, your key](docs/assets/hermes-shield-release.jpg)

# 🛡️ HERMES-SHIELD

**hermes-shield secures your server and is built for use with the new Hermes app.**

From an empty (or old) VPS to a locked-down server for [Hermes Agent](https://github.com/NousResearch/hermes-agent), including ready-made access for the Hermes app on your phone. One command on your laptop, without locking yourself out.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Status](https://img.shields.io/badge/Status-v0.1.0%20untested-orange.svg)](#-status)
[![shellcheck](https://github.com/oliverhees/hermes-shield/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/oliverhees/hermes-shield/actions/workflows/shellcheck.yml)
[![Open ports](https://img.shields.io/badge/open%20ports-WireGuard%20only-black.svg)](#-what-stays-open)

[Quickstart](#-quickstart) · [Step by step](#-step-by-step-guide) · [Reuse an existing server](#-reuse-an-existing-server) · [Connect the Hermes app](#-connect-the-hermes-app) · [Commands](#-all-commands) · [I'm locked out](NOTFALL.md#-im-locked-out)

</div>

> 📱 **Built for the new Hermes app.** At the end you have everything the app asks for when connecting: SSH host, user, **key file**, gateway host and port, sign-in. Ready to type in or to transfer to your phone via QR code. → [Connect the Hermes app](#-connect-the-hermes-app)
>
> 🛡️ **And the server is locked down:** SSH keys only, firewall closed, no open port except the WireGuard tunnel, Hermes without root.

> ⚠️ **Unofficial community tool.** hermes-shield is not made by Nous Research. It installs Hermes Agent with Nous Research's **official** installer and builds the hardening around it. "Hermes" is a Nous Research name.
>
> ℹ️ The scripts talk to you in **German** (the community is German-speaking). This guide explains every step in English so you can follow along.

---

## 🤔 What is this about?

Hermes Agent is an AI agent that **runs commands** on your server. That's useful and dangerous at the same time:

- 🐚 **An agent has a shell.** If it runs as root, one manipulated prompt can take over the whole server.
- 🚪 **Open ports are open doors.** Bots try passwords around the clock.
- 🔒 **Hardening fails when the order is wrong.** Close the firewall before your key works and you're locked out of your own server.

**hermes-shield has two jobs:**

1. 🛡️ **Secure the server.** Everything in the right order, with a safety net.
2. 📱 **Get it ready for the new Hermes app.** The app connects through an SSH tunnel. hermes-shield creates a dedicated, restricted login for it and hands you all the data.

In detail:

| | |
|---|---|
| 🔑 | SSH with keys only, no password login |
| 🧱 | Firewall: **nothing** inbound except the WireGuard tunnel |
| 🌐 | Your own WireGuard tunnel for laptop and phone (no third party, no account) |
| 👤 | Hermes runs as its own user **without** root or sudo |
| 🔄 | Hermes updates itself every night (official stable channel) |
| 📱 | Ready-made **key file + credentials for the Hermes app** |
| ♻️ | Keep old servers: **rebuild from scratch** instead of cancelling |
| ⏱️ | A **fallback timer** before every risky step: if you can't get back in, everything rolls back after 10 minutes |

---

## 🚪 What stays open

| Port | From outside | Purpose |
|---|---|---|
| UDP **51821** | ✅ open | WireGuard tunnel (your only way in) |
| TCP 22 (SSH) | ❌ closed (after `--lockdown`) | only through the tunnel |
| TCP 9120 (Hermes webapp) | ❌ always closed | only inside the WireGuard tunnel (`10.9.0.1`) and on `127.0.0.1`, always with a password. The app reaches it through an SSH tunnel |
| everything else | ❌ closed | – |

Hermes itself needs **no** open port: it reaches Telegram, Discord and the model providers from the inside out.

> 💡 Port 51821 instead of 51820 and subnet `10.9.0.x` instead of `10.8.0.x`, so hermes-shield runs **alongside** a coolify-shield tunnel on the same laptop.

---

## 🧰 What you need

- 💻 **A laptop** with macOS, Linux or Windows 10/11
- 🖥️ **A VPS** with Ubuntu 26.04 LTS (recommended, or 24.04 / Debian 12/13), at least **2 GB RAM** for cloud models
  - freshly ordered **or** an existing one you rebuild
- 📱 For the app: the **WireGuard app** and the **Hermes app** on your phone
- 🔑 An API key or login for your model (e.g. Nous Portal, OpenRouter, Anthropic)
- ⏱️ About **30 minutes**

---

## 🚀 Quickstart

**macOS / Linux** (open a terminal):

```bash
curl -fsSL https://raw.githubusercontent.com/oliverhees/hermes-shield/main/start.sh -o start.sh && bash start.sh
```

**Windows** (open PowerShell):

```powershell
irm https://raw.githubusercontent.com/oliverhees/hermes-shield/main/start.ps1 -OutFile start.ps1; .\start.ps1
```

> Windows blocks the script? Run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once, then try again.

The script guides you through everything. **Pressing Enter is almost always the right answer.** If you abort, just start again: it picks up where it left off.

---

## 🧭 Step-by-step guide

The prompts are German. Here's what each step means.

### Step 1 · Create a key *(laptop, automatic)*

- You give the server a short name, e.g. `hermes` (*"Wie soll dein Server heissen?"*).
- The script creates an SSH key in `~/.ssh/hermes-shield/`.
- It adds an entry to `~/.ssh/config`, so from now on `ssh hermes` is enough.
- The **public** key is copied to your clipboard.

### Step 2 · Server *(you click, the script tells you where)*

You choose (*"Deine Wahl (1 oder 2)"*):

- **1 · New server:** order one from any provider
  - Image: **Ubuntu 26.04**
  - SSH key: if there's a field for it, paste the key from your clipboard
  - Provider firewall (if any, e.g. Hetzner): inbound **TCP 22** and **UDP 51821**
- **2 · Rebuild an existing server** → [see below](#-reuse-an-existing-server)

Then enter the server's **IPv4 address**.

### Step 3 · First login *(automatic, password once if needed)*

- If the key works right away, it continues.
- If the server doesn't know your key yet, you get two options:
  - **Option 1 · Root password** (email from your provider, e.g. netcup/Contabo): the script installs your key with it.
  - **Option 2 · Hetzner rescue:** if the key can't be changed in the console (see below).

### Step 4 · Server setup *(the server talks to you)*

The script uploads the server part to `/opt/hermes-shield` and runs it. After every phase you see:

```
✓ Erledigt:       done
▶ Als Naechstes:  next
⏸ Du musst jetzt: your turn   (only if you need to do something)
```

In order:

1. Updates, automatic security updates, fail2ban, swap
2. **Your own user** with sudo (default name `admin`)
3. User **`hermes`** without admin rights
4. **WireGuard tunnel**: a QR code for your phone appears (WireGuard app → plus → "Create from QR code")
5. **SSH keys only** ⏱️ fallback timer; the laptop script tests from outside and confirms
6. **Firewall** ⏱️ fallback timer, outside test

### Step 5 · Tunnel on your laptop *(almost automatic)*

- **macOS:** the WireGuard app opens. "Import tunnel(s) from file" → the file shown → "Activate"
- **Windows:** WireGuard is installed via winget, the tunnel is set up after an admin prompt
- **Linux:** automatic. With **Wireguird** the tunnel goes to `/etc/wireguard/` and shows up there (otherwise press F5). Without Wireguird via NetworkManager or `wg-quick`

The script tests `ssh` through the tunnel. Once it works, **everything goes through the tunnel from now on**.

### Step 6 · Hermes *(you answer a few questions)*

1. **Install**: official installer, latest stable version, as user `hermes`
2. **Auto-update**: a timer runs every night around 04:15
3. **`hermes setup`**: pick your model (tip: `--portal` = one Nous login for everything)
4. **`hermes gateway setup`**: connect Telegram, Discord & co.
5. Hermes keeps running in the background, even after a reboot

### Step 7 · App access + lockdown

1. **App access** → [Connect the Hermes app](#-connect-the-hermes-app)
2. **Lockdown** ⏱️ port 22 is closed to the internet. The laptop script checks that SSH works through the tunnel and port 22 is closed from outside

### Step 8 · Done

- The guide **`ZUGANGSDATEN.md`** opens by itself. It lives in **`~/hermes-shield-app-<name>/`**
- Just follow it step by step: phone (4 steps), desktop (3 steps)
- If you want, the script shows the **QR codes** for your phone (tunnel + key)

> 🔐 The `hermes-shield-app-<name>` folder is your **master key**. Delete it after setting up the app, or move it into your password manager.

---

## ♻️ Reuse an existing server

**Why?** If you cancel an old server, you can't get it back. Some cheap Hetzner plans can't even be ordered as new servers anymore. So keep the old server and rebuild it from scratch.

> ⚠️ **Rebuilding wipes EVERYTHING on the server.** Back up important data first.

### Hetzner

1. Start the laptop script → in step 2 choose **"2 · Bestehenden Server neu aufsetzen"**
2. [Hetzner Console](https://console.hetzner.cloud) → server → tab **Rebuild** → **Ubuntu 26.04** → Rebuild
   - Server and IP stay, only the disk is wiped
3. Tab **Firewalls**: inbound only **TCP 22** and **UDP 51821**
4. Enter the IP in the script

**The SSH key problem:** On Hetzner you can't give an existing server a new SSH key. A rebuild keeps the old keys. If you no longer have the old key, the rescue system solves it:

1. At login the script says it doesn't know your key → choose **option 2**
2. Hetzner Console → left **Security → SSH Keys** → add your new public key (the script shows it and copies it to your clipboard)
3. Server → tab **Rescue** → linux64 → under **SSH key** **select** that key → **Enable rescue & power cycle**
   - ⚠️ **Not** "Reset root password": that applies to the normal system, where password login is disabled
4. Wait about 60 seconds, then press Enter in the script

Without an SSH key it works too: Hetzner then shows a rescue password you type into the script. The key route is more reliable, because pasted passwords often lose characters.

The script:
- logs into the rescue system
- finds and mounts the system partition
- adds your new key to `/root/.ssh/authorized_keys`
- reboots the server **normally** (rescue only lasts one boot)

Then everything continues as usual. **No new server, no plan change.**

### netcup, Contabo & others

1. In the customer panel choose **Reinstall** with **Ubuntu 26.04**
2. The new root password arrives by email or is shown in the panel
3. In the script choose **option 1 · root password**

---

## 📦 Packages for Hermes (without root)

Many repos need system packages: compilers, libraries, tools. Full sudo would mean root, and the most important protection would be gone.

**The solution: Hermes gets exactly one command with root rights.**

```bash
sudo hermes-apt <package> [package …]   # install, official Ubuntu sources only
sudo hermes-apt --update                # refresh package lists
sudo hermes-apt --search <term>         # search packages
sudo hermes-apt --list                  # what was installed via hermes-apt?
```

| | |
|---|---|
| ✅ Allowed | any regular package from the Ubuntu sources (max. 30 at once) |
| ❌ Prevented | local `.deb` files, options (`-o …`), versions, foreign sources: the known ways from `apt install` to root |
| ❌ Blocked | packages that change access or protection: SSH, sudo, firewall, VPN, Docker, apt/dpkg, systemd |
| 📝 Log | every install in `/var/log/hermes-apt.log` |

The script also installs a **base kit** so most repos work right away: `build-essential`, `pkg-config`, `cmake`, `python3-dev`, `python3-venv`, `libssl-dev`, `libffi-dev`, `ffmpeg`, `imagemagick`, `jq`, `ripgrep` and more.

Hermes learns about this from `/home/hermes/AGENTS.md`. Python, Node, Rust and Go packages it installs without root in its own folder anyway (`uv`, `npm`, `cargo`, `go install`).

Enable later: `sudo /opt/hermes-shield/install.sh --hermes-apt`

---

## 📱 Connect the Hermes app

The Hermes app can do two things over SSH:

- 💬 **SSH connection (chat):** it logs in, runs Hermes commands on the server (`hermes gateway attach`) and talks to the webapp on `127.0.0.1:9120` through a tunnel.
- 🖥️ **Terminal connection:** a real shell on the server, over SSH or Mosh.

```
Phone ──WireGuard──▶ Server ──SSH (user hermes)──▶ Hermes + 127.0.0.1:9120
```

Both only work as user **`hermes`**, the user Hermes lives in. hermes-shield creates:

- 🔑 a dedicated **key file** `hermes-handy-key` for user `hermes` (used for the SSH connection **and** the terminal)
- 🔒 a username + random password for the Hermes webapp
- 🧱 limits: forwarding to `127.0.0.1` only, no `-R`, no agent forwarding, no root, no sudo (except `hermes-apt`)
- 🐚 `mosh` for the terminal (reachable only through the tunnel)

For advanced users: the restricted user `hermesapp` (chat tunnel only, no terminal) still exists on the server. The guide deliberately does not use it, so there is only **one** way.

### The fields in the app

**SSH connection**

| Field in the app | Value |
|---|---|
| SSH host | `10.9.0.1` (after lockdown) · before that the public IP |
| SSH port | `22` |
| SSH username | `hermes` |
| SSH authentication | **Private key** → `hermes-handy-key` (import or paste) |
| Gateway host | `127.0.0.1` |
| Gateway port | `9120` |
| Name | anything, e.g. `Hermes` |
| Sign In → Method | **Password** |
| Username / Password | in `verbindung.txt` |

**Terminal connection**

| Field in the app | Value |
|---|---|
| Host | as above |
| Username | `hermes` |
| SSH Port | `22` |
| Terminal Protocol | **SSH** (or Mosh, only with the tunnel ON) |
| Private Key | the same: `hermes-handy-key` |

### Getting the key file onto your phone

- **Option A · QR code (easiest):** the script shows the key as a QR code. Scan it with your phone camera → copy the text → tap **Paste** in the app
- **Option B · File:** transfer `hermes-handy-key` via cable, AirDrop or Nearby Share → **Import a private key** in the app

> ⚠️ After lockdown: **turn the WireGuard tunnel ON first, then connect in the app.**

**"Dashboard sign in failed"?** On `127.0.0.1` Hermes allows no password sign-in, only one-time links on the server. So hermes-shield binds the webapp to the tunnel address `10.9.0.1`: Hermes requires a password there and also listens on `127.0.0.1`, where the app arrives. The script tests the sign-in exactly like the app does. New password plus test: `sudo /opt/hermes-shield/install.sh --app-new-password`

Show the data and QR codes again later:

```bash
ssh hermes sudo /opt/hermes-shield/install.sh --app-info    # app data + key QR
ssh hermes sudo /opt/hermes-shield/install.sh --handy-qr    # WireGuard QR for the phone
```

### 💻 Connect the desktop app (Mac, Windows, Linux)

Like the phone app, the desktop app logs in over SSH and **runs Hermes commands on the server** (`command -v hermes`, `hermes gateway attach` …). It must log in as **`hermes`**, with its **own** key.
- ❌ With `hermesapp` it reports *"Hermes is not installed on the remote host"*.

hermes-shield sets this up for you:

- 🔑 a separate key `hermes-desktop-key`, only for the desktop app
- 📝 an entry **`<name>-desktop`** in your `~/.ssh/config` (user `hermes`, that key)
- 🧪 a test from your laptop, exactly like the app does it

**In the desktop app** (WireGuard ON):

1. **Settings → Machines → Add** → type **SSH**
2. **SSH host:** `<name>-desktop`
3. **Hermes path:** `/home/hermes/.local/bin/hermes` (may stay empty)
4. **Save connection** → **Test** → *"Reachable"* ✅

Plan B without SSH: type **Remote machine**, URL `http://10.9.0.1:9120`, **Sign in** with the same credentials as the phone app.

Already installed? Just run `start.sh` / `start.ps1` again, the desktop access gets added. Or on the server: `sudo /opt/hermes-shield/install.sh --desktop`

### 📄 All credentials in one file

At the end your laptop has **`~/hermes-shield-app-<name>/ZUGANGSDATEN.md`** (the script prints the path and a `file://` link): phone app, desktop app, WireGuard configs, troubleshooting.

> 🔐 This file is a **master key**. Put it into your password manager (secure note), then delete it.


---

## 🔧 Manual mode (without the laptop script)

If you're already on your server via SSH:

```bash
sudo mkdir -p /opt/hermes-shield
curl -fsSL https://github.com/oliverhees/hermes-shield/archive/refs/heads/main.tar.gz \
  | sudo tar xz -C /opt/hermes-shield --strip-components=1
cd /opt/hermes-shield

sudo ./install.sh                  # 1. dry run: only shows what would happen
sudo ./install.sh --apply          # 2. tunnel, SSH, firewall, Hermes
sudo ./install.sh --hermes-setup   # 3. model + messenger
sudo ./install.sh --app            # 4. Hermes app access
#    activate the laptop tunnel, then:  ssh root@10.9.0.1
sudo ./install.sh --lockdown       # 5. SSH only through the tunnel
```

With `--apply` you test SSH and the firewall yourself in a **second terminal** and confirm with "ja" (yes). Answer "nein" (no) and it rolls back immediately.

---

## 📖 All commands

| Command | What it does |
|---|---|
| `sudo ./install.sh` | dry run (default): only shows |
| `--setup` | guided mode, started by the laptop script |
| `--apply` | set everything up (manual mode) |
| `--hermes-setup` | set up Hermes: model, messenger, background service |
| `--app` | create Hermes app access |
| `--hermes-apt` | let Hermes install packages (`sudo hermes-apt`, no root) |
| `--app-info` | show app data and key QR again |
| `--desktop` | add or renew access for the desktop and phone app (SSH + terminal, user `hermes`) |
| `--app-new-password` | new password for the app sign-in, tested right away |
| `--handy-qr` | show the phone's WireGuard QR again |
| `--lockdown` | SSH only through the tunnel |
| `--status` | state, Hermes version, gateway, next auto-update |
| `--update` | update Hermes now |
| `--confirm` | disarm fallback timers ("I can still get in") |
| `--undo` | roll back SSH, firewall and lockdown |
| `--no-browser` | Hermes without browser tools (saves disk and RAM) |
| `--yes` | no questions |
| `--force` | skip preflight warnings |

---

## 🪂 The safety net

1. **Dry run by default.** Nothing changes without `--apply` / `--setup`.
2. **Fallback timer.** Before SSH, firewall and lockdown, a `systemd-run` timer is armed. Without confirmation it rolls back after **10 minutes**.
3. **Outside test.** In guided mode the laptop script checks:
   - SSH: key works ✅, no key fails ❌
   - Firewall: SSH works ✅, port 9120 closed from outside ✅
   - Lockdown: SSH through the tunnel ✅, port 22 closed from outside ✅
4. **Preflight.** Root, OS, systemd, watchdog, SSH session, keys, RAM, disk and internet are checked before anything changes.
5. **Lockdown only through the tunnel.** `--lockdown` refuses to run unless you're connected through the tunnel yourself.
6. **Backups + `--undo`.** Every touched file is saved with a timestamp in `/var/backups/hermes-shield/`.
7. **Idempotent.** Safe to run repeatedly. Finished steps are skipped.
8. **Log.** Every step is in `/var/log/hermes-shield.log`.

---

## 🏢 Which provider?

hermes-shield works with any provider offering Ubuntu 26.04 LTS (recommended), 24.04 or Debian 12/13.

| Provider | Good to know |
|---|---|
| **Hetzner** | Great performance, cloud firewall in the console. Prices went up several times in 2026 and small plans are often sold out → **rebuild old servers** instead of cancelling |
| **netcup** | Fixed monthly price, German data center. No cloud firewall; ufw on the server is enough |
| **Contabo** | Lots of RAM for the money. Disk and CPU vary more |
| **Mini PC at home** | Works too: Hermes needs no open ports. Only forward UDP 51821 on your router if you want access on the go |

---

## ❓ FAQ

<details>
<summary><b>Why WireGuard and not Tailscale?</b></summary>

No third party, no account, no data processing agreement. The tunnel runs entirely on your server.
</details>

<details>
<summary><b>Do I need the lockdown?</b></summary>

Recommended. Without it, SSH stays reachable from the internet (keys only, with fail2ban). With it, attackers don't see an SSH port at all.
</details>

<details>
<summary><b>What does the auto-update do exactly?</b></summary>

A systemd timer (`hermes-shield-update.timer`) runs `hermes update` as user `hermes` every night. It follows Nous Research's **stable** channel, so only finished releases. Hermes restarts a running gateway itself. Log: `journalctl -u hermes-shield-update`.
</details>

<details>
<summary><b>Can Hermes still install software?</b></summary>

Yes. In its own space anyway (Python, Node, Rust, Go under `/home/hermes`). System packages via `sudo hermes-apt <package>`, see [Packages for Hermes](#-packages-for-hermes-without-root). It never gets full sudo. That's the whole point.
</details>

<details>
<summary><b>New laptop / lost key?</b></summary>

See [NOTFALL.md](NOTFALL.md#-im-locked-out), section 4: add a new key via the rescue system without deleting the server.
</details>

---

## 🚧 Status

**v0.1.0:** all phases are built, shellcheck passes, the dry run is checked. A live run on real servers (Hetzner, netcup, Contabo) is still pending. **Please try it on a test server first.** Feedback welcome as an issue.

## 🤝 Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues **not** as an issue but via [SECURITY.md](SECURITY.md).

## 📄 License

[MIT](LICENSE). Hermes Agent itself is MIT-licensed by Nous Research.

## ™️ Trademarks

"Hermes" and "Hermes Agent" are Nous Research names. Hetzner, netcup, Contabo and WireGuard are trademarks of their respective owners. hermes-shield is not affiliated with any of them.

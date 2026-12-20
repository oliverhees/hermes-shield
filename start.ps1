#
#   hermes-shield · Start auf deinem Laptop (Windows 10 und 11)
#
#   Ein Befehl, der Rest wird erklaert:
#     irm https://raw.githubusercontent.com/oliverhees/hermes-shield/main/start.ps1 -OutFile start.ps1; .\start.ps1
#
#   Falls Windows die Ausfuehrung blockiert ("... kann nicht geladen werden"):
#     Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
#   Danach den Befehl oben nochmal.
#
#   Was dieses Script macht:
#     1. SSH-Schluessel anlegen und sauber in %USERPROFILE%\.ssh\config eintragen
#     2. Dich durch die Server-Bestellung fuehren, oder einen bestehenden Server neu aufsetzen
#     3. Ersten Login testen (notfalls per Root-Passwort oder Hetzner-Rescue)
#     4. Den Server-Teil hochladen und dort starten
#     5. Nach jedem riskanten Schritt von aussen pruefen und bestaetigen
#     6. WireGuard auf deinem Laptop einrichten und den Tunnel testen
#     7. Hermes einrichten und alle Daten fuer die Hermes-App bereitlegen
#
#   Es kann jederzeit abgebrochen und neu gestartet werden. Es merkt sich, wo es war.
#
#   Laeuft mit Windows PowerShell 5.1 und PowerShell 7.
#

$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'

# Damit die Symbole und Umlaute in der Konsole ankommen.
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
} catch {
    # Aeltere Konsolen koennen das nicht. Dann eben ohne, ist nur Kosmetik.
}

$RepoTarball = 'https://github.com/oliverhees/hermes-shield/archive/refs/heads/main.tar.gz'
$StateHome   = Join-Path $HOME '.hermes-shield'
$SshHome     = Join-Path $HOME '.ssh'
$KeyDir      = Join-Path $SshHome 'hermes-shield'
$SshConfig   = Join-Path $SshHome 'config'
$ServerDir   = '/opt/hermes-shield'
$SrvState    = '/var/lib/hermes-shield'
$WgPort      = '51821'
$TunnelIp    = '10.9.0.1'
$ExitReboot  = 75
$WgExe       = 'C:\Program Files\WireGuard\wireguard.exe'

# Wird in Schritt 1 gesetzt, danach von fast allem benutzt.
$Name = ''

# ---------------------------------------------------------------------------
# Ausgabe
# ---------------------------------------------------------------------------
function Show-Say  { param([string]$Text) Write-Host $Text }
function Show-Ok   { param([string]$Text) Write-Host '  ' -NoNewline; Write-Host ([char]0x2713) -ForegroundColor Green -NoNewline; Write-Host (' ' + $Text) }
function Show-Warn { param([string]$Text) Write-Host '  ' -NoNewline; Write-Host '!' -ForegroundColor Yellow -NoNewline; Write-Host (' ' + $Text) }
function Show-Err  { param([string]$Text) Write-Host '  ' -NoNewline; Write-Host ([char]0x2717) -ForegroundColor Red -NoNewline; Write-Host (' ' + $Text) }
function Show-Skip { param([string]$Text) Write-Host '  ' -NoNewline; Write-Host ([char]0x2013) -ForegroundColor DarkGray -NoNewline; Write-Host (' ' + $Text) }

function Show-Step {
    param([string]$Text)
    Write-Host ''
    Write-Host $Text -ForegroundColor White
    Write-Host (([string][char]0x2500) * $Text.Length) -ForegroundColor DarkGray
}

function Show-NextUp {
    param([string]$Erledigt, [string]$Naechstes, [string]$DuMusst = '')
    Write-Host ''
    Write-Host '  ' -NoNewline
    Write-Host ([string][char]0x2713 + ' Erledigt:') -ForegroundColor Green -NoNewline
    Write-Host ('      ' + $Erledigt)
    Write-Host '  ' -NoNewline
    Write-Host ([string][char]0x25B6 + ' Als Naechstes:') -ForegroundColor Blue -NoNewline
    Write-Host (' ' + $Naechstes)
    if ($DuMusst -ne '') {
        Write-Host '  ' -NoNewline
        Write-Host ([string][char]0x23F8 + ' Du musst jetzt:') -ForegroundColor Yellow -NoNewline
        Write-Host (' ' + $DuMusst)
    }
    Write-Host ''
}

function Stop-WithMessage {
    param([string]$Was, [string]$Hilfe = '')
    Write-Host ''
    Write-Host ' ABBRUCH ' -ForegroundColor Red -NoNewline
    Write-Host (' ' + $Was)
    if ($Hilfe -ne '') { Write-Host ('  Das hilft: ' + $Hilfe) }
    Write-Host ''
    # Geplantes Ende, kein Strg+C. Der finally-Block soll nichts mehr dazusagen.
    $script:Durchgelaufen = $true
    exit 1
}

function Wait-Enter {
    Write-Host '  [Enter] wenn du so weit bist ' -NoNewline
    $null = Read-Host
}

function Clear-TypeAhead {
    # Waehrend des Wartens gedrueckte Tasten verwerfen
    try { while ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true) } } catch { }
}

function Read-Value {
    param([string]$Frage, [string]$Default = '')
    Clear-TypeAhead
    $antwort = Read-Host ('  ' + $Frage + ' [' + $Default + ']')
    if ($null -eq $antwort) { $antwort = '' }
    $antwort = $antwort.Trim()
    if ($antwort -eq '') { return $Default }
    return $antwort
}

function Read-YesNo {
    param([string]$Frage, [string]$Default = 'n')
    if ($Default -eq 'j') { $hint = '[J/n]' } else { $hint = '[j/N]' }
    $antwort = Read-Host ('  ' + $Frage + ' ' + $hint)
    if ($null -eq $antwort) { $antwort = '' }
    $antwort = $antwort.Trim()
    if ($antwort -eq '') { $antwort = $Default }
    switch ($antwort.ToLower()) {
        'j'   { return $true }
        'ja'  { return $true }
        'y'   { return $true }
        'yes' { return $true }
    }
    return $false
}

# ---------------------------------------------------------------------------
# Zustand (lokal, pro Server)
# ---------------------------------------------------------------------------
function Get-StateFile { return (Join-Path $StateHome ($Name + '.env')) }

function Set-State {
    param([string]$Key, [string]$Value)
    if (-not (Test-Path -LiteralPath $StateHome)) {
        $null = New-Item -ItemType Directory -Path $StateHome -Force
    }
    $datei = Get-StateFile
    $zeilen = @()
    if (Test-Path -LiteralPath $datei) {
        $zeilen = @(Get-Content -LiteralPath $datei -ErrorAction SilentlyContinue |
                    Where-Object { $_ -notmatch ('^' + [regex]::Escape($Key) + '=') })
    }
    $zeilen += ($Key + '=' + $Value)
    Write-TextFileNoBom -Path $datei -Text (($zeilen -join "`n") + "`n")
}

function Get-State {
    param([string]$Key)
    $datei = Get-StateFile
    if (-not (Test-Path -LiteralPath $datei)) { return '' }
    $treffer = @(Get-Content -LiteralPath $datei -ErrorAction SilentlyContinue |
                 Where-Object { $_ -match ('^' + [regex]::Escape($Key) + '=') })
    if ($treffer.Count -eq 0) { return '' }
    $letzte = [string]$treffer[$treffer.Count - 1]
    return $letzte.Substring($Key.Length + 1)
}

# ---------------------------------------------------------------------------
# Dateien schreiben. OpenSSH vertraegt kein BOM, deshalb ueberall ohne.
# ---------------------------------------------------------------------------
function Write-TextFileNoBom {
    param([string]$Path, [string]$Text)
    $ordner = Split-Path -Parent $Path
    if ($ordner -and -not (Test-Path -LiteralPath $ordner)) {
        $null = New-Item -ItemType Directory -Path $ordner -Force
    }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text, $utf8)
}

# ---------------------------------------------------------------------------
# Externe Programme
#
# Native EXE-Aufrufe mit 2>&1: PowerShell verpackt stderr-Zeilen in
# ErrorRecords. Genau daran trennen wir wieder, ohne dass etwas auf dem
# Bildschirm landet. Das laeuft in 5.1 und in 7 gleich.
# ---------------------------------------------------------------------------
function Invoke-Quiet {
    param([string]$Exe, [string[]]$ArgList)
    $roh = & $Exe @ArgList 2>&1
    $code = $LASTEXITCODE
    $aus = @()
    $fehler = @()
    foreach ($eintrag in @($roh)) {
        if ($eintrag -is [System.Management.Automation.ErrorRecord]) {
            $fehler += [string]$eintrag
        } else {
            $aus += [string]$eintrag
        }
    }
    return New-Object PSObject -Property @{
        Code   = $code
        Out    = $aus
        Err    = $fehler
    }
}

function Test-Programme {
    $fehlend = @()
    foreach ($prog in @('ssh.exe', 'ssh-keygen.exe', 'scp.exe', 'curl.exe')) {
        if (-not (Get-Command $prog -ErrorAction SilentlyContinue)) { $fehlend += $prog }
    }
    if ($fehlend.Count -gt 0) {
        Stop-WithMessage ('Diese Programme fehlen auf deinem Rechner: ' + ($fehlend -join ', ')) `
            'Einstellungen oeffnen, dann Apps, dann Optionale Features, dann Feature hinzufuegen, dann "OpenSSH-Client" installieren. Danach dieses Fenster schliessen, neu oeffnen und das Script erneut starten.'
    }
}

# Der Vorsatz fuer alles, was auf dem Server Rechte braucht.
function Get-SudoPrefix {
    if ((Get-State 'user') -ne 'root') { return 'sudo ' }
    return ''
}

# ssh_ok: kommt man rein? (ohne Rueckfragen, Hostkey beim ersten Mal annehmen)
# Der letzte Fehler landet in $SshLastErr, damit wir ihn zeigen koennen.
$SshLastErr = ''
function Test-SshLogin {
    $r = Invoke-Quiet 'ssh.exe' @(
        '-o', 'BatchMode=yes',
        '-o', 'ConnectTimeout=8',
        '-o', 'StrictHostKeyChecking=accept-new',
        $Name, 'true'
    )
    $script:SshLastErr = ((@($r.Err) -join "`n")).Trim()
    return ($r.Code -eq 0)
}

# Anbieter vergeben IP-Adressen wieder. Ein alter Fingerabdruck in known_hosts
# fuer diese IP gehoert dann zu einem fremden, laengst geloeschten Server.
# Bei einem gerade frisch bestellten Server darf der Eintrag weg.
function Remove-HostKey {
    param([string]$Ip)
    if ($Ip -eq '') { return }
    # -F meldet Erfolg nur, wenn ein Eintrag existiert. Sonst gibt es nichts zu tun.
    $gefunden = Invoke-Quiet 'ssh-keygen.exe' @('-F', $Ip)
    if ($gefunden.Code -ne 0) { return }
    $entfernt = Invoke-Quiet 'ssh-keygen.exe' @('-R', $Ip)
    if ($entfernt.Code -eq 0) {
        Show-Skip ('Alter Fingerabdruck fuer ' + $Ip + ' aus known_hosts entfernt (IP wurde frueher schon mal vergeben)')
    }
}

# Wartet, bis der Server per SSH antwortet.
function Wait-Ssh {
    param([int]$MaxSekunden = 180)
    Write-Host '  Warte auf den Server ' -NoNewline
    $t = 0
    while ($t -lt $MaxSekunden) {
        if (Test-SshLogin) { Write-Host ''; return $true }
        # Server antwortet, lehnt aber ab: Warten bringt nichts, sofort zur Auswahl.
        if ($script:SshLastErr -match 'Permission denied|HOST IDENTIFICATION HAS CHANGED') { Write-Host ''; return $false }
        Write-Host '.' -NoNewline
        Start-Sleep -Seconds 5
        $t = $t + 5
    }
    Write-Host ''
    return $false
}

# Host-Block in ~/.ssh/config schreiben (ersetzt einen bestehenden Block gleichen Namens)
function Write-SshConfig {
    param([string]$User, [string]$HostAdresse = '')

    if (-not (Test-Path -LiteralPath $SshHome)) {
        $null = New-Item -ItemType Directory -Path $SshHome -Force
    }

    $behalten = @()
    if (Test-Path -LiteralPath $SshConfig) {
        $drop = $false
        foreach ($zeile in @(Get-Content -LiteralPath $SshConfig -ErrorAction SilentlyContinue)) {
            $text = [string]$zeile
            if ($text -match '^\s*Host\s+(\S+)') {
                # Wie im Bash-Script: nur der erste Name hinter "Host" zaehlt.
                $drop = ($matches[1] -ceq $Name)
            }
            if (-not $drop) { $behalten += $text }
        }
    }

    $keyPfad = Join-Path $KeyDir $Name
    if ($keyPfad -match '\s') { $keyEintrag = '"' + $keyPfad + '"' } else { $keyEintrag = $keyPfad }

    $neu = @()
    $neu += ('Host ' + $Name)
    if ($HostAdresse -ne '') { $neu += ('    HostName ' + $HostAdresse) }
    $neu += ('    User ' + $User)
    $neu += ('    IdentityFile ' + $keyEintrag)
    $neu += '    IdentitiesOnly yes'
    $neu += '    ServerAliveInterval 30'

    $alles = @($behalten) + @($neu)
    Write-TextFileNoBom -Path $SshConfig -Text (($alles -join "`n") + "`n")
}

# laptop.env vom Server lesen. Setzt die S_*-Variablen im Skript-Bereich.
# Eigener Host-Block fuer die Desktop-App (Benutzer hermes, eigener Schluessel).
# HostKeyAlias: jeder hermes-shield-Server hat im Tunnel dieselbe IP (10.9.0.1).
function Write-DesktopSshConfig {
    param([string]$Alias, [string]$HostAdresse, [string]$User, [string]$KeyPfad)
    if (-not (Test-Path -LiteralPath $SshHome)) { $null = New-Item -ItemType Directory -Path $SshHome -Force }
    $behalten = @()
    if (Test-Path -LiteralPath $SshConfig) {
        $drop = $false
        foreach ($zeile in @(Get-Content -LiteralPath $SshConfig -ErrorAction SilentlyContinue)) {
            $text = [string]$zeile
            if ($text -match '^\s*Host\s+(\S+)') { $drop = ($matches[1] -ceq $Alias) }
            if (-not $drop) { $behalten += $text }
        }
    }
    if ($KeyPfad -match '\s') { $keyEintrag = '"' + $KeyPfad + '"' } else { $keyEintrag = $KeyPfad }
    $neu = @(
        ('Host ' + $Alias),
        ('    HostName ' + $HostAdresse),
        ('    User ' + $User),
        ('    IdentityFile ' + $keyEintrag),
        '    IdentitiesOnly yes',
        ('    HostKeyAlias hermes-shield-' + $Name),
        '    ServerAliveInterval 30'
    )
    $alles = @($behalten) + @($neu)
    Write-TextFileNoBom -Path $SshConfig -Text (($alles -join "`n") + "`n")
}

# Private Schluesseldatei nur fuer den eigenen Benutzer lesbar machen.
# OpenSSH fuer Windows verweigert sonst den Schluessel ("UNPROTECTED PRIVATE KEY FILE").
function Protect-KeyFile {
    param([string]$Pfad)
    # Per SID statt Benutzername: klappt auch bei Microsoft-/AzureAD-/Domain-Konten.
    try {
        $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $null = & icacls.exe $Pfad '/inheritance:r' '/grant:r' ('*' + $sid + ':F') 2>&1
        if ($LASTEXITCODE -ne 0) { Show-Warn ('Dateirechte nicht gesetzt: ' + $Pfad + ' (bitte nur fuer dich lesbar machen)') }
    } catch { Show-Warn ('Dateirechte nicht gesetzt: ' + $Pfad) }
}

function Read-ServerEnv {
    $script:S_Phase    = ''
    $script:S_Admin    = ''
    $script:S_WgConf   = ''
    $script:S_WgIp     = ''
    $script:S_Reboot   = ''
    $script:S_Watchdog = ''
    $script:S_ServerIp = ''
    $script:S_AppDir   = ''
    $script:S_AppHost  = ''

    $befehl = 'sudo cat ' + $SrvState + '/laptop.env 2>/dev/null || cat ' + $SrvState + '/laptop.env 2>/dev/null'
    $r = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', $Name, $befehl)
    if ($r.Code -ne 0) { return }

    foreach ($zeile in @($r.Out)) {
        $text = ([string]$zeile).Trim()
        if ($text -match '^phase=(.*)$')          { $script:S_Phase    = $matches[1]; continue }
        if ($text -match '^admin_user=(.*)$')     { $script:S_Admin    = $matches[1]; continue }
        if ($text -match '^wg_client_conf=(.*)$') { $script:S_WgConf   = $matches[1]; continue }
        if ($text -match '^wg_server_ip=(.*)$')   { $script:S_WgIp     = $matches[1]; continue }
        if ($text -match '^reboot=(.*)$')         { $script:S_Reboot   = $matches[1]; continue }
        if ($text -match '^watchdog=(.*)$')       { $script:S_Watchdog = $matches[1]; continue }
        if ($text -match '^server_ip=(.*)$')      { $script:S_ServerIp = $matches[1]; continue }
        if ($text -match '^app_dir=(.*)$')        { $script:S_AppDir   = $matches[1]; continue }
        if ($text -match '^app_ssh_host=(.*)$')   { $script:S_AppHost  = $matches[1]; continue }
    }
}

function Invoke-ServerSetup {
    $befehl = (Get-SudoPrefix) + $ServerDir + '/install.sh --setup'
    & ssh.exe -t -o ConnectTimeout=10 $Name $befehl
    return $LASTEXITCODE
}

# SSH durch den Tunnel?
function Test-Tunnel {
    $r = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8',
        '-o', 'StrictHostKeyChecking=accept-new', '-o', ('HostName=' + $TunnelIp), $Name, 'true')
    return ($r.Code -eq 0)
}

# Port von aussen offen? (Verbindungsaufbau mit 5 Sekunden Grenze)
function Test-PortOpen {
    param([string]$HostAdresse, [int]$Port)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($HostAdresse, $Port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne(5000, $false)) { return $false }
        $client.EndConnect($iar)
        return $true
    } catch { return $false } finally { $client.Close() }
}

# Ein Kommando per Passwort-Login ausfuehren (Skript kommt ueber stdin).
function Invoke-WithPassword {
    param([string]$Skript, [switch]$FremderHostKey)
    $argumente = @('-o', 'PubkeyAuthentication=no', '-o', 'PreferredAuthentications=password,keyboard-interactive')
    if ($FremderHostKey) {
        $argumente += @('-o', 'StrictHostKeyChecking=no', '-o', 'UserKnownHostsFile=NUL', '-o', 'LogLevel=ERROR')
    } else {
        $argumente += @('-o', 'StrictHostKeyChecking=accept-new')
    }
    $argumente += @(('root@' + (Get-State 'ip')), 'bash -s')
    # Zeilenenden auf LF, sonst stolpert bash ueber \r
    $aus = ($Skript -replace "`r", '') | & ssh.exe @argumente 2>&1
    return ((@($aus) | ForEach-Object { [string]$_ }) -join "`n")
}

function Install-KeyWithPassword {
    param([string]$PubKey)
    Show-Say '  Ich trage deinen Schluessel jetzt mit dem Root-Passwort ein.'
    Show-Say '  Gleich fragt SSH nach dem Passwort aus der Mail deines Anbieters (Eingabe bleibt unsichtbar).'
    $skript = "umask 077; mkdir -p ~/.ssh; grep -qxF '" + $PubKey + "' ~/.ssh/authorized_keys 2>/dev/null || echo '" + $PubKey + "' >> ~/.ssh/authorized_keys; echo SCHLUESSEL_OK`n"
    $aus = Invoke-WithPassword -Skript $skript
    if ($aus -match 'SCHLUESSEL_OK') { Show-Ok 'Schluessel auf dem Server eingetragen' }
    else { Show-Warn 'Hat nicht geklappt (Passwort falsch? Server noch nicht fertig?)' }
}

# Hetzner-Rescue: Schluessel direkt auf die Platte schreiben.
function Install-KeyViaRescue {
    param([string]$PubKey)
    try { Set-Clipboard -Value $PubKey } catch { }
    Write-Host ''
    Show-Say '  Schluessel ueber das Rescue-System eintragen'
    Show-Say '  Weg A (empfohlen, ohne Passwort) - in dieser Reihenfolge:'
    Show-Say '   1. ZUERST: Hetzner Console -> links "Security" -> "SSH Keys" -> "SSH-Key hinzufuegen"'
    Show-Say '      Schluessel einfuegen: liegt in der Zwischenablage (Strg+V), ist EINE Zeile'
    Show-Say '   2. DANN: Server -> Reiter "Rescue" -> linux64 -> bei "SSH-Key" diesen Schluessel ANHAKEN'
    Show-Say '      War Rescue schon aktiv? Erst deaktivieren, dann mit Schluessel neu aktivieren.'
    Show-Say '      -> "Rescue aktivieren & Neustart"   (NICHT "Root-Passwort zuruecksetzen")'
    Show-Say '   3. Etwa 60 Sekunden warten, dann hier Enter'
    Show-Say '  Weg B: wie oben ohne SSH-Key, dann das angezeigte Rescue-Passwort (Rechtsklick fuegt ein).'
    Wait-Enter
    $skript = @"
set -e
dev="`$(blkid -L cloudimg-rootfs 2>/dev/null || true)"
if [ -z "`$dev" ]; then
  dev="`$(lsblk -rpbno NAME,FSTYPE,SIZE | awk '`$2=="ext4"{print `$3, `$1}' | sort -n | tail -n1 | cut -d' ' -f2)"
fi
[ -n "`$dev" ] || { echo KEINE_ROOTPARTITION; exit 3; }
mkdir -p /mnt/hs
mount "`$dev" /mnt/hs
[ -d /mnt/hs/etc/ssh ] || { umount /mnt/hs; echo KEIN_LINUX; exit 4; }
install -d -m 700 /mnt/hs/root/.ssh
grep -qxF '$PubKey' /mnt/hs/root/.ssh/authorized_keys 2>/dev/null || echo '$PubKey' >> /mnt/hs/root/.ssh/authorized_keys
chmod 600 /mnt/hs/root/.ssh/authorized_keys
sync; umount /mnt/hs
echo SCHLUESSEL_OK
(sleep 2; reboot) >/dev/null 2>&1 &

"@
    # Erst warten, bis wirklich das Rescue-System laeuft (SSH-Banner: Rescue = Debian,
    # installiertes System = Ubuntu). Solange Ubuntu antwortet, sagt ein Fehlschlag nichts.
    $t = 0; $rescue = $false; $banner = ''
    Write-Host '  Warte auf das Rescue-System ' -NoNewline
    while ($t -lt 240) {
        $ks = Invoke-Quiet 'ssh-keyscan.exe' @('-T', '6', '-p', '22', (Get-State 'ip'))
        $banner = ((@($ks.Err) + @($ks.Out)) -join "`n")
        if ($banner -match 'SSH-2\.0-\S*') {
            if ($banner -match 'Ubuntu') { Write-Host 'u' -NoNewline } else { $rescue = $true; break }
        } else { Write-Host '.' -NoNewline }
        Start-Sleep -Seconds 10
        $t = $t + 10
    }
    Write-Host ''
    if (-not $rescue) {
        Show-Warn 'Nach 4 Minuten antwortet immer noch das normale Ubuntu, nicht das Rescue-System.'
        Show-Say  '  Rescue ist nicht aktiv oder der Server wurde nicht neu gestartet. Hetzner: Reiter Rescue / Power -> Neustart.'
        return
    }
    Show-Ok 'Rescue-System antwortet'
    $roh = ($skript -replace "`r", '') | & ssh.exe -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL -o LogLevel=ERROR `
        -o ConnectTimeout=10 -o BatchMode=yes -o IdentitiesOnly=yes -i $Key ('root@' + (Get-State 'ip')) 'bash -s' 2>&1
    $aus = ((@($roh) | ForEach-Object { [string]$_ }) -join "`n")
    if ($aus -notmatch 'SCHLUESSEL_OK|KEINE_ROOTPARTITION|KEIN_LINUX') {
        Show-Say '  Das Rescue-System nimmt deinen Schluessel nicht. Jetzt mit dem Rescue-Passwort (Eingabe bleibt unsichtbar).'
        $aus = Invoke-WithPassword -Skript $skript -FremderHostKey
    }
    if ($aus -match 'SCHLUESSEL_OK') {
        Show-Ok 'Schluessel auf der Platte eingetragen. Der Server startet jetzt normal neu.'
        Remove-HostKey (Get-State 'ip')
        Start-Sleep -Seconds 25
    } elseif ($aus -match 'KEINE_ROOTPARTITION') {
        Show-Warn 'Ich finde die Systempartition nicht. Wurde der Server schon per Rebuild neu aufgesetzt?'
    } elseif ($aus -match 'KEIN_LINUX') {
        Show-Warn 'Auf der Platte liegt kein Linux. Erst Rebuild mit Ubuntu 26.04, dann nochmal.'
    } else {
        Show-Warn ('Hat nicht geklappt: ' + $aus)
        Show-Say  '  Haeufigste Gruende: "Root-Passwort zuruecksetzen" statt "Rescue aktivieren & Neustart" geklickt,'
        Show-Say  '  oder der Server ist noch nicht neu gestartet. Am sichersten: Weg A mit SSH-Key.'
    }
}

# ---------------------------------------------------------------------------
# Schritt 5 · WireGuard auf dem Laptop. Gibt $true zurueck, wenn SSH durch
# den Tunnel klappt. Danach geht ALLES durch den Tunnel.
# ---------------------------------------------------------------------------
function Setup-Tunnel {
    Show-Step 'Schritt 5 · Dein Tunnel'
    Show-Say '  Gleich ist SSH nur noch durch den Tunnel erreichbar. Ich richte WireGuard'
    Show-Say '  auf diesem Rechner ein und schalte den Tunnel ein.'
    Write-Host ''

    $wgConfPfad = Join-Path $StateHome ($Name + '-hermes.conf')
    $wgConfOk = $false
    if ($S_WgConf -ne '') {
        $wg = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', $Name, ('sudo cat ' + $S_WgConf))
        $inhalt = (@($wg.Out) -join "`n")
        if ($wg.Code -eq 0 -and $inhalt -match '\[Interface\]') {
            Write-TextFileNoBom -Path $wgConfPfad -Text ($inhalt.TrimEnd() + "`n")
            $wgConfOk = $true
            Show-Ok ('Tunnel-Datei geholt: ' + $wgConfPfad)
        }
    } elseif (Test-Path -LiteralPath $wgConfPfad) {
        $wgConfOk = $true
        Show-Skip ('Tunnel-Datei von vorhin genommen: ' + $wgConfPfad)
    }
    if ($S_WgIp -ne '') { $script:TunnelIp = $S_WgIp }

    if (-not (Test-Path -LiteralPath $WgExe)) {
        if (Get-Command 'winget' -ErrorAction SilentlyContinue) {
            Show-Say '  Ich installiere WireGuard ueber winget. Das dauert einen Moment.'
            & winget install --id WireGuard.WireGuard -e --accept-package-agreements --accept-source-agreements | Out-Host
        }
        if (-not (Test-Path -LiteralPath $WgExe)) {
            Show-Say '  Bitte WireGuard von Hand installieren: https://www.wireguard.com/install/'
            Wait-Enter
        }
    } else {
        Show-Ok 'WireGuard ist installiert'
    }

    if ($wgConfOk -and (Test-Path -LiteralPath $WgExe)) {
        Show-Say '  Fuer den Tunnel braucht Windows einmal Administrator-Rechte. Bitte bei "Zulassen?" auf Ja.'
        $argumente = @('/installtunnelservice', ('"' + $wgConfPfad + '"'))
        $proc = Start-Process -FilePath $WgExe -ArgumentList $argumente -Verb RunAs -Wait -PassThru
        if ($null -ne $proc -and $proc.ExitCode -eq 0) {
            Show-Ok 'Tunnel eingerichtet und eingeschaltet'
        } else {
            Show-Warn 'Der Tunnel liess sich nicht automatisch einschalten.'
            Show-Say  ('  Von Hand: WireGuard oeffnen -> "Tunnel importieren" -> ' + $wgConfPfad + ' -> "Aktivieren".')
            Wait-Enter
        }
    }

    if (-not (Test-Tunnel)) {
        Show-Warn 'SSH durch den Tunnel klappt noch nicht.'
        Show-Say  ('  Haeufigste Ursache: Die Firewall in der Konsole deines Anbieters laesst UDP ' + $WgPort + ' nicht durch.')
        Show-Say  ('  Dort ergaenzen: Eingehend, UDP, Port ' + $WgPort + ', Quelle: alle (IPv4 + IPv6).')
        Show-Say  '  Zweite Moeglichkeit: Tunnel in der WireGuard-App nicht aktiviert.'
        Show-Say  '  Wenn erledigt: Enter, ich teste nochmal.'
        Wait-Enter
    }
    if (Test-Tunnel) {
        $melde = 'sudo bash -c ' + "'" + 'mkdir -p ' + $SrvState + '; echo ok > ' + $SrvState + '/tunnel.ok' + "'"
        $null = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', $Name, $melde)
        Write-SshConfig (Get-State 'user') $TunnelIp
        Set-State 'tunnel' 'ok'
        Show-Ok ('Ab jetzt laeuft  ssh ' + $Name + '  durch den Tunnel (' + $TunnelIp + ')')
        return $true
    }
    return $false
}

# ===========================================================================
$Durchgelaufen = $false

try {

Write-Host ''
Write-Host '  hermes-shield' -ForegroundColor White -NoNewline
Write-Host '  Dein Agent. Dein Server. Dein Schluessel.' -ForegroundColor DarkGray
Write-Host ''
Show-Say '  Ich fuehre dich Schritt fuer Schritt. Wenn ich dich brauche, steht da'
Show-Say '  "Du musst jetzt". Enter ist fast immer die richtige Antwort.'
Write-Host ''

Test-Programme

# ---------------------------------------------------------------------------
# Schritt 1 · Name und Schluessel
# ---------------------------------------------------------------------------
Show-Step 'Schritt 1 · Dein Schluessel'
Show-Say '  Ein SSH-Schluessel ist wie ein Haustuerschluessel fuer den Server: zwei Haelften,'
Show-Say '  eine bleibt bei dir (privat), die andere kommt auf den Server (oeffentlich).'
Write-Host ''

$Versuche = 0
while ($true) {
    $Versuche = $Versuche + 1
    if ($Versuche -gt 10) { Stop-WithMessage 'Zehnmal kein gueltiger Name.' 'Beispiel: hermes oder mein-agent' }
    $Name = Read-Value 'Wie soll dein Server heissen? (kurz, klein, ohne Leerzeichen)' 'hermes'
    if ($Name -cmatch '^[a-z0-9][a-z0-9-]{0,30}$') { break }
    Show-Warn 'Nur Kleinbuchstaben, Ziffern und Bindestrich.'
}
Set-State 'name' $Name
if ((Get-State 'user') -eq '') { Set-State 'user' 'root' }

if (-not (Test-Path -LiteralPath $KeyDir)) { $null = New-Item -ItemType Directory -Path $KeyDir -Force }
$Key = Join-Path $KeyDir $Name
if (Test-Path -LiteralPath $Key) {
    Show-Skip ('Schluessel ' + $Key + ' gibt es schon, ich nehme den')
} else {
    Show-Say '  Du kannst den Schluessel mit einem Passwort schuetzen (empfohlen) oder Enter fuer ohne.'
    & ssh-keygen.exe -t ed25519 -f $Key -C ('hermes-shield ' + $Name)
    if (-not (Test-Path -LiteralPath $Key)) { Stop-WithMessage 'Schluessel konnte nicht erzeugt werden.' }
    Show-Ok ('Schluessel erzeugt: ' + $Key)
}
if ((Get-State 'tunnel') -eq 'ok') { Write-SshConfig (Get-State 'user') $TunnelIp }
else { Write-SshConfig (Get-State 'user') (Get-State 'ip') }
Show-Ok ('Eintrag in ~/.ssh/config: ab jetzt reicht  ssh ' + $Name)

$PubKey = (Get-Content -LiteralPath ($Key + '.pub') -Raw).Trim()
try { Set-Clipboard -Value $PubKey; Show-Ok 'Oeffentlicher Schluessel ist in der Zwischenablage' }
catch { Show-Warn 'Konnte nicht in die Zwischenablage kopieren. Bitte die Zeile unten von Hand markieren.' }
Show-NextUp ('Schluessel liegt in ' + $KeyDir) 'Server bestellen oder bestehenden Server neu aufsetzen.'

# ---------------------------------------------------------------------------
# Schritt 2 · Server
# ---------------------------------------------------------------------------
Show-Step 'Schritt 2 · Server'
if ((Get-State 'ip') -ne '' -and (Test-SshLogin)) {
    Show-Skip ('Server antwortet schon, uebersprungen')
} else {
    Show-Say '  Neuen Server bestellen oder einen bestehenden komplett neu aufsetzen?'
    Show-Say '    1  Neuer Server'
    Show-Say '    2  Bestehenden Server neu aufsetzen (alles darauf wird geloescht!)'
    $vorgabe = '1'; if ((Get-State 'modus') -eq 'bestehend') { $vorgabe = '2' }
    $wahl = Read-Value 'Deine Wahl (1 oder 2)' $vorgabe
    if ($wahl -eq '2') { Set-State 'modus' 'bestehend' } else { Set-State 'modus' 'neu' }

    Write-Host ''
    Show-Say '  Dein oeffentlicher Schluessel (eine Zeile, komplett kopieren):'
    Write-Host ''
    Write-Host $PubKey -ForegroundColor White
    Write-Host ''
    try { Set-Clipboard -Value $PubKey; Show-Ok 'Schluessel liegt in der Zwischenablage: mit Strg+V einfuegen (nicht aus dem Fenster kopieren)' } catch { }
    Write-Host ''
    if ((Get-State 'modus') -eq 'bestehend') {
        Write-Host '  ACHTUNG: Neu aufsetzen loescht ALLES auf dem Server.' -ForegroundColor Yellow
        Show-Say '  Hetzner (https://console.hetzner.cloud):'
        Show-Say '   1. ZUERST links "Security" -> "SSH Keys" -> "SSH-Key hinzufuegen" -> Schluessel von oben einfuegen'
        Show-Say '      (brauchen wir gleich fuer das Rescue-System, falls der Login nicht klappt)'
        Show-Say '   2. Server anklicken -> Reiter "Rebuild" -> Ubuntu 26.04 -> "Rebuild"'
        Show-Say '      Server und IP bleiben, nur die Platte wird neu gemacht.'
        Show-Say ('   3. Reiter "Firewalls": Eingehend nur TCP 22 und UDP ' + $WgPort)
        Show-Say '   4. Login klappt nicht? Dann Rescue MIT diesem Schluessel starten, ich trage ihn ein.'
        Show-Say '  Andere Anbieter: im Panel "Neuinstallation" mit Ubuntu 26.04, Root-Passwort bereithalten.'
    } else {
        Show-Say '  Egal ob netcup, Contabo, Hetzner oder ein anderer Anbieter:'
        Show-Say '   1. Betriebssystem: Ubuntu 26.04 LTS (empfohlen, oder 24.04 / Debian 12/13)'
        Show-Say '   2. Groesse: 2 GB RAM reichen fuer Hermes mit Cloud-Modellen'
        Show-Say '   3. SSH-Schluessel: falls es ein Feld gibt, Schluessel von oben einfuegen.'
        Show-Say '      Sonst Root-Passwort aus der Mail bereithalten, ich trage den Schluessel damit ein.'
        Show-Say ('   4. Anbieter-Firewall (falls vorhanden): Eingehend nur TCP 22 und UDP ' + $WgPort)
        Show-Say '   5. Rescue-/VNC-Konsole des Anbieters im Browser offen lassen (Notausgang)'
    }
    Write-Host ''
    Wait-Enter
    $Versuche = 0
    while ($true) {
        $Versuche = $Versuche + 1
        if ($Versuche -gt 10) { Stop-WithMessage 'Zehnmal keine gueltige IP-Adresse.' 'Die IPv4 steht in der Serverliste deines Anbieters.' }
        $Ip = Read-Value 'IP-Adresse des Servers (IPv4)' (Get-State 'ip')
        if ($Ip -match '^\d{1,3}(\.\d{1,3}){3}$') { break }
        Show-Warn 'Das sieht nicht nach einer IPv4-Adresse aus (z. B. 65.21.12.34).'
    }
    Set-State 'ip' $Ip
    if ((Get-State 'modus') -eq 'bestehend') {
        Set-State 'tunnel' ''; Set-State 'confirmed' ''; Set-State 'user' 'root'
        Remove-HostKey $TunnelIp
    }
    Write-SshConfig (Get-State 'user') $Ip
    Remove-HostKey $Ip
}

# ---------------------------------------------------------------------------
# Schritt 3 · Erster Login
# ---------------------------------------------------------------------------
Show-Step 'Schritt 3 · Erster Login'
$Versuche = 0
while (-not (Wait-Ssh 120)) {
    $Versuche = $Versuche + 1
    if ($Versuche -ge 10) { Stop-WithMessage 'Nach zehn Anlaeufen kein Login.' 'Laeuft der Server? IP richtig? Dann start.ps1 erneut.' }
    Show-Err 'Ich komme nicht auf den Server.'
    if ($SshLastErr -match 'REMOTE HOST IDENTIFICATION HAS CHANGED') {
        Remove-HostKey (Get-State 'ip'); continue
    }
    if ($SshLastErr -match 'Permission denied') {
        Show-Say '  Der Server antwortet, kennt deinen Schluessel aber noch nicht. Zwei Wege:'
        Show-Say '    1  Ich habe ein Root-Passwort (Mail vom Anbieter, z. B. netcup/Contabo)'
        Show-Say '    2  Hetzner: ueber das Rescue-System'
        $weg = Read-Value 'Welcher Weg? (1 oder 2, Enter = nochmal versuchen)' ''
        if ($weg -eq '1') { Install-KeyWithPassword $PubKey }
        if ($weg -eq '2') { Install-KeyViaRescue $PubKey }
        continue
    } elseif ($SshLastErr -ne '') {
        Show-Say ('  SSH sagt: ' + (@($SshLastErr -split "`n")[-1]))
    }
    $antwort = Read-Value 'Nochmal warten = Enter, oder die richtige IP eintippen' (Get-State 'ip')
    if ($antwort -match '^\d{1,3}(\.\d{1,3}){3}$' -and $antwort -ne (Get-State 'ip')) {
        Set-State 'ip' $antwort; Write-SshConfig (Get-State 'user') $antwort; Remove-HostKey $antwort
    }
}
Show-Ok ('Login klappt: ssh ' + $Name)

# ---------------------------------------------------------------------------
# Schritt 4 · Server-Teil hochladen und starten
# ---------------------------------------------------------------------------
Show-Step 'Schritt 4 · Einrichtung auf dem Server'
$hoch = (Get-SudoPrefix) + "bash -c 'set -e; mkdir -p " + $ServerDir + '; curl -fsSL ' + $RepoTarball + ' | tar xz -C ' + $ServerDir + ' --strip-components=1; chmod +x ' + $ServerDir + "/install.sh'"
$r = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', $Name, $hoch)
if ($r.Code -ne 0) { Stop-WithMessage 'Der Server-Teil liess sich nicht hochladen.' 'Hat der Server Internet? Nochmal starten.' }
Show-Ok ('Server-Teil liegt unter ' + $ServerDir)
$treiber = (Get-SudoPrefix) + "bash -c 'mkdir -p " + $SrvState + '; grep -q ^driver= ' + $SrvState + '/laptop.env 2>/dev/null || echo driver=laptop >> ' + $SrvState + "/laptop.env'"
$null = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', $Name, $treiber)

$Runde = 0
while ($true) {
    $Runde = $Runde + 1
    if ($Runde -gt 25) { Stop-WithMessage 'Zu viele Durchlaeufe. Irgendetwas haengt.' 'Ausgabe oben in der Community posten.' }
    Write-Host '  ──── Server-Ausgabe ────' -ForegroundColor DarkGray
    $rc = Invoke-ServerSetup
    Write-Host '  ──── Ende Server-Ausgabe ────' -ForegroundColor DarkGray
    Read-ServerEnv

    if ($rc -eq $ExitReboot -or $S_Reboot -eq 'pending') {
        Show-Say '  Der Server startet neu. Das dauert etwa eine Minute.'
        $null = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', $Name, ("sudo sed -i '/^reboot=/d' " + $SrvState + '/laptop.env; sudo systemd-run --on-active=2s /sbin/reboot'))
        Start-Sleep -Seconds 20
        if (-not (Wait-Ssh 300)) { Stop-WithMessage 'Der Server ist nach dem Neustart nicht erreichbar.' 'In der Konsole deines Anbieters nachsehen. Dann start.ps1 erneut.' }
        continue
    }

    if ($S_Admin -ne '' -and (Get-State 'user') -ne $S_Admin) {
        $hostJetzt = Get-State 'ip'; if ((Get-State 'tunnel') -eq 'ok') { $hostJetzt = $TunnelIp }
        Write-SshConfig $S_Admin $hostJetzt
        if (Test-SshLogin) { Set-State 'user' $S_Admin; Show-Ok ('Ab jetzt loggst du dich als ' + $S_Admin + ' ein: ssh ' + $Name) }
        else { Write-SshConfig 'root' $hostJetzt; Show-Warn ('Login als ' + $S_Admin + ' klappt noch nicht, ich bleibe bei root.') }
    }

    if ($S_Watchdog -ne '' -and (Get-State 'confirmed') -ne $S_Watchdog) {
        Show-Step 'Pruefung von aussen (Timer laeuft)'
        $fehl = $false; $pub = Get-State 'ip'
        switch ($S_Watchdog) {
            'ssh' {
                if (Test-SshLogin) { Show-Ok 'Login per Schluessel klappt' } else { Show-Err 'Login klappt NICHT'; $fehl = $true }
                $ohne = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', '-o', 'PubkeyAuthentication=no', '-o', 'ConnectTimeout=8', $Name, 'true')
                if ($ohne.Code -eq 0) { Show-Err 'Login OHNE Schluessel klappt noch (sollte nicht)'; $fehl = $true } else { Show-Ok 'Ohne Schluessel kommt niemand rein' }
            }
            'firewall' {
                if (Test-SshLogin) { Show-Ok 'SSH geht weiterhin' } else { Show-Err 'SSH geht NICHT mehr'; $fehl = $true }
                if (Test-PortOpen $pub 9120) { Show-Err 'Port 9120 (Hermes-App) ist von aussen offen'; $fehl = $true } else { Show-Ok 'Port 9120 ist von aussen zu' }
            }
            'lockdown' {
                if (Test-Tunnel) { Show-Ok 'SSH durch den Tunnel klappt' } else { Show-Err 'SSH durch den Tunnel klappt NICHT'; $fehl = $true }
                if (Test-PortOpen $pub 22) { Show-Err 'Port 22 ist von aussen noch offen'; $fehl = $true } else { Show-Ok 'Port 22 ist von aussen zu - nur noch der Tunnel kommt rein' }
            }
        }
        if (-not $fehl) {
            $ok = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', $Name, ('sudo ' + $ServerDir + '/install.sh --confirm'))
            if ($ok.Code -eq 0) {
                Show-Ok 'Bestaetigt, Rueckfall-Timer entschaerft'; Set-State 'confirmed' $S_Watchdog
                $null = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', $Name, ("sudo sed -i '/^watchdog=/d' " + $SrvState + '/laptop.env'))
            } else {
                Show-Warn 'Konnte nicht bestaetigen. Der Timer rollt in 10 Minuten zurueck; danach start.ps1 erneut.'
            }
        } else {
            Show-Warn 'Ich bestaetige NICHT. Der Server nimmt die Aenderung in 10 Minuten von selbst zurueck.'
            Show-Say  '  Danach start.ps1 erneut starten.'
            $Durchgelaufen = $true
            exit 1
        }
        continue
    }

    if ($S_Phase -eq 'tunnel') {
        while (-not (Setup-Tunnel)) {
            if (-not (Read-YesNo 'Tunnel nochmal versuchen?' 'j')) {
                Show-Warn 'Ohne Tunnel geht es nicht weiter. Spaeter: .\start.ps1 erneut.'
                $Durchgelaufen = $true; exit 1
            }
        }
        continue
    }
    if ($S_Phase -eq 'done') { break }
    if ($rc -ne 0) {
        Show-Warn ('Der Server-Teil ist mit Fehler beendet (Code ' + $rc + '). Siehe Ausgabe oben.')
        if (-not (Read-YesNo 'Nochmal versuchen?' 'j')) { $Durchgelaufen = $true; exit 1 }
    }
}

# ---------------------------------------------------------------------------
# Schritt 6 · Alles fuer die Hermes-App holen
# ---------------------------------------------------------------------------
Show-Step 'Schritt 6 · Daten fuer die Hermes-App'
$AppLocal = Join-Path $HOME ('hermes-shield-app-' + $Name)
if (-not (Test-Path -LiteralPath $AppLocal)) { $null = New-Item -ItemType Directory -Path $AppLocal -Force }
$AppDir = $S_AppDir; if ($AppDir -eq '') { $AppDir = $SrvState + '/app' }
$AppMdLocal = Join-Path $AppLocal 'ZUGANGSDATEN.md'
$DeskAlias  = $Name + '-desktop'
$DeskKey    = Join-Path $KeyDir $DeskAlias
$geholt = 0
$dateien = @(
    @('verbindung.txt', ($AppDir + '/verbindung.txt')),
    @('verbindung.json', ($AppDir + '/verbindung.json')),
    @('hermes-app-key', ($AppDir + '/hermes-app-key')),
    @('hermes-app-key.pub', ($AppDir + '/hermes-app-key.pub')),
    @('hermes-handy-key', ($AppDir + '/hermes-handy-key')),
    @('hermes-handy-key.pub', ($AppDir + '/hermes-handy-key.pub')),
    @('hermes-desktop-key', ($AppDir + '/hermes-desktop-key')),
    @('hermes-desktop-key.pub', ($AppDir + '/hermes-desktop-key.pub')),
    @('ZUGANGSDATEN.md', ($AppDir + '/ZUGANGSDATEN.md')),
    @('wireguard-handy.conf', ($SrvState + '/wireguard/handy.conf'))
)
foreach ($d in $dateien) {
    $r = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', $Name, ('sudo cat ' + $d[1]))
    if ($r.Code -eq 0 -and $r.Out.Count -gt 0) {
        $ziel = Join-Path $AppLocal $d[0]
        Write-TextFileNoBom -Path $ziel -Text (((@($r.Out)) -join "`n") + "`n")
        if ($d[0] -notmatch '\.pub$') { Protect-KeyFile $ziel }
        if (@('verbindung.txt', 'hermes-app-key', 'ZUGANGSDATEN.md') -contains $d[0]) { $geholt = $geholt + 1 }
    }
}

# --- Desktop-App: Schluessel + ~/.ssh/config, dann genau so testen wie die App ---
$deskOk = $false
$deskQuelle = Join-Path $AppLocal 'hermes-desktop-key'
if (Test-Path -LiteralPath $deskQuelle) {
    if (-not (Test-Path -LiteralPath $KeyDir)) { $null = New-Item -ItemType Directory -Path $KeyDir -Force }
    Copy-Item -LiteralPath $deskQuelle -Destination $DeskKey -Force
    Protect-KeyFile $DeskKey
    $pubQuelle = $deskQuelle + '.pub'
    if (Test-Path -LiteralPath $pubQuelle) { Copy-Item -LiteralPath $pubQuelle -Destination ($DeskKey + '.pub') -Force }
    $deskHost = $S_AppHost; if ($deskHost -eq '') { $deskHost = $TunnelIp }
    Write-DesktopSshConfig $DeskAlias $deskHost 'hermes' $DeskKey
    Show-Ok ('Desktop-App: Eintrag "' + $DeskAlias + '" in ~/.ssh/config (Benutzer hermes, eigener Schluessel)')
    $t = Invoke-Quiet 'ssh.exe' @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=10', '-o', 'StrictHostKeyChecking=accept-new', $DeskAlias, 'test -x ~/.local/bin/hermes && echo HERMES_OK')
    if ((@($t.Out) -join ' ') -match 'HERMES_OK') {
        Show-Ok 'Desktop-Test von hier: Login als hermes klappt, Hermes wird gefunden'
        $deskOk = $true
    } else {
        Show-Warn ('Desktop-Test von hier hat nicht geklappt. Tunnel an? Dann: ssh ' + $DeskAlias)
    }
} else {
    Show-Warn ('Kein Desktop-Schluessel vom Server bekommen. Auf dem Server: sudo ' + $ServerDir + '/install.sh --desktop')
}

# --- Die eine Datei: Platzhalter fuellen, Laptop-Teil anhaengen ---------------
if (Test-Path -LiteralPath $AppMdLocal) {
    $md = [System.IO.File]::ReadAllText($AppMdLocal).Replace('<name>', $Name)
    if ($deskOk) { $testText = 'erfolgreich' } else { $testText = 'noch nicht erfolgreich (Tunnel an?)' }
    $teil = @(
        '', '---', '',
        '## 6. Auf diesem Laptop schon eingerichtet', '',
        '| Was | Wert |', '|---|---|',
        ('| Desktop-App -> **SSH host** | `' + $DeskAlias + '` |'),
        '| Desktop-App -> **Hermes path** | `/home/hermes/.local/bin/hermes` |',
        ('| Schluesseldatei Desktop | `' + $DeskKey + '` |'),
        ('| Eintrag in `~/.ssh/config` | `Host ' + $DeskAlias + '` |'),
        ('| Admin-Zugang (Terminal) | `ssh ' + $Name + '` |'),
        ('| Test Desktop-Zugang | ' + $testText + ' |'),
        ('| Dieser Ordner | `' + $AppLocal + '` |'),
        '', '**Selbst testen:**', '', '```powershell',
        ('ssh ' + $DeskAlias + ' "command -v hermes || ls ~/.local/bin/hermes"'),
        '```', ''
    )
    Write-TextFileNoBom -Path $AppMdLocal -Text ($md + ($teil -join "`n"))
    Protect-KeyFile $AppMdLocal
}

if ($geholt -ge 2) {
    Show-Ok ('Alles liegt in: ' + $AppLocal)
    Show-Say '    ZUGANGSDATEN.md         ALLES in einer Datei: Handy, Desktop, Tunnel, Hilfe'
    Show-Say '    verbindung.txt          Kurzfassung Handy-App, zum Abtippen'
    Show-Say '    hermes-handy-key        Schluessel Handy-App: SSH-Verbindung + Terminal (Benutzer hermes)'
    Show-Say '    hermes-app-key          eingeschraenkter Handy-Zugang, nur Chat (Benutzer hermesapp)'
    Show-Say '    hermes-desktop-key      Schluessel Desktop-App (schon in ~/.ssh/config eingetragen)'
    Show-Say '    wireguard-handy.conf    der Tunnel fuers Handy'
    if (Test-Path -LiteralPath $AppMdLocal) {
        Write-Host ''
        Write-Host ('  Hier ansehen: ' + $AppMdLocal) -ForegroundColor White
        Show-Say  ('  Link:         file:///' + ($AppMdLocal -replace '\\', '/'))
        Write-Host ''
    }
    try { Start-Process explorer.exe $AppLocal } catch { }
} else {
    Show-Warn ('App-Daten konnten nicht geholt werden. Auf dem Server: sudo ' + $ServerDir + '/install.sh --app-info')
}

if (Read-YesNo 'QR-Codes fuers Handy jetzt anzeigen (Tunnel + Schluessel)?' 'j') {
    & ssh.exe -t $Name ('sudo ' + $ServerDir + '/install.sh --handy-qr')
    Show-Say '  Erst den Tunnel-QR in der WireGuard-App scannen, dann Enter fuer den Schluessel.'
    Wait-Enter
    & ssh.exe -t $Name ('sudo ' + $ServerDir + '/install.sh --app-info')
}

Show-Step 'Fertig'
Write-Host ''
Write-Host '  So kommst du ab jetzt rein:' -ForegroundColor White
Show-Say ('   Server:     Tunnel an, dann  ssh ' + $Name + '   (Benutzer ' + (Get-State 'user') + ')')
Show-Say  '   Hermes:     schreib ihm im Messenger, den du eingerichtet hast'
Show-Say  '   Handy-App:  1. WireGuard-App: Tunnel AN'
Show-Say ('               2. Hermes-App -> SSH-Verbindung + Terminal Connection: Felder aus ' + (Join-Path $AppLocal 'verbindung.txt'))
Show-Say  '               3. Benutzer hermes, Private key: hermes-handy-key (Paste per QR oder Import)'
Show-Say  '   Desktop-App: Tunnel an -> Settings -> Machines -> Add -> SSH'
Show-Say ('               SSH host:  ' + $DeskAlias + '     (Benutzer hermes, Schluessel ist eingetragen)')
Write-Host ''
Write-Host ('  Alle Daten in einer Datei: ' + $AppMdLocal) -ForegroundColor White
Write-Host ''
Write-Host ('  Wichtig: Der Ordner ' + $AppLocal + ' ist dein Generalschluessel.') -ForegroundColor Yellow
Show-Say  '  Nach dem Eintragen in die App loeschen oder in deinen Passwortmanager legen.'
Show-Say  '  Ausgesperrt? NOTFALL.md im Repo, oder die Rescue-Konsole deines Anbieters.'
Write-Host ''

$Durchgelaufen = $true

} finally {
    if (-not $Durchgelaufen) {
        Write-Host ''
        Write-Host '  Abgebrochen. Kein Problem: einfach nochmal starten, ich mache da weiter, wo wir waren.'
        Write-Host ''
    }
}

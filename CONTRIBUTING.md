# Mitmachen · Contributing

Danke, dass du hier bist. Ein paar Regeln, damit das Ding für Anfänger sicher bleibt.
*Thanks for being here. A few rules to keep this safe for beginners.*

## Die unverhandelbaren Regeln · Non-negotiable rules

1. **Jeder riskante Schritt bekommt einen Watchdog.** Alles, was SSH, Firewall oder Netzwerkzugang berührt, ruft `watchdog_arm` **vor** der Änderung auf und danach `guard_confirm`. Kein Watchdog, kein Merge.
   *Every step touching SSH, firewall or network access arms a watchdog first.*
2. **Trockenlauf muss sauber durchlaufen.** Ändernde Befehle gehen durch `run` / `write_file`.
   *Dry run must pass. Changing commands go through `run` / `write_file`.*
3. **Hermes läuft nie als root.** Alles, was Hermes betrifft, geht über `as_hermes`. Der Benutzer `hermes` bekommt nie sudo, docker oder wheel.
   *Hermes never runs as root.*
4. **Der App-Benutzer darf nur den Tunnel.** `hermesapp` bleibt bei `restrict,port-forwarding,permitopen="127.0.0.1:9120"` und Shell `nologin`.
   *The app user may only open the tunnel to 127.0.0.1:9120.*
5. **Keine offenen Ports.** Hermes braucht eingehend nichts. Wer einen Port öffnen will, braucht eine sehr gute Begründung.
   *No open ports. Hermes needs nothing inbound.*
6. **Ein Satz, kein Stacktrace.** Abbrüche über `die "<was fehlt>" "<was zu tun ist>"`.
7. **Idempotent.** Vor jeder Aktion `state_has` prüfen, danach `state_set`.
8. **Reihenfolge VPN → SSH → Firewall → Tunnel-Test → Lockdown** bleibt.

## Vor dem PR · Before your PR

```bash
shellcheck -x -S warning install.sh start.sh lib/*.sh
for f in install.sh start.sh lib/*.sh; do bash -n "$f"; done
sudo ./install.sh            # Trockenlauf auf einem Test-Server
```

Die CI prüft shellcheck ebenfalls. *CI runs shellcheck too.*

## Sprache · Language

Ausgaben der Scripts sind Deutsch (Zielgruppe DACH-Community), die Doku zweisprachig.
*Script output is German, docs are bilingual. English output is welcome as a PR (one language switch, not mixed).*

## Sicherheitsprobleme · Security issues

Nicht als Issue, sondern nach [SECURITY.md](SECURITY.md). *Not as an issue — see SECURITY.md.*

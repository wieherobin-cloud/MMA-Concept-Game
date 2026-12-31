# KI-Balance: Regeln und Auswertung

29.12.2026, gemessen mit allen Regeln aus den Pull Requests 5 bis 13. „Vorher“ ist derselbe Stand ohne diese Änderung.

## Vorher und nachher

**KI gegen KI**, ganze Kämpfe über drei Runden, 216 je Stufe:

| | Normal vorher | Normal jetzt | Hard vorher | Hard jetzt |
|---|---|---|---|---|
| Kampfdauer im Schnitt | 132 s | **327 s** | 187 s | **282 s** |
| Ende in Runde 1 / 2 / 3 | 74 / 24 / 2 % | 23 / 34 / 29 % | 50 / 36 / 11 % | 25 / 48 / 21 % |
| Entscheidung oder Unentschieden | 0 % | **14 %** | 3 % | 6 % |
| Ende durch Aufgabe | 46 % | **16 %** | 34 % | 7 % |
| Siege Striker / Wrestler / BJJ | 22 / 66 / 62 % | **51 / 39 / 60 %** | 48 / 66 / 36 % | **60 / 41 / 49 %** |

Siege zählen gegen die beiden anderen Kämpfer (96 Kämpfe je Zahl, Schwankung etwa ±10 Punkte).

**Nachgestellter Spieler (Striker) gegen die KI**, Siege in 36 Kämpfen je Zahl (Schwankung etwa ±16 Punkte):

| Spielweise | Easy | Normal | Hard |
|---|---|---|---|
| Hämmern ohne Pause | 64 → **78 %** | 22 → **3 %** | 3 → 0 % |
| Wild alle Tasten | 47 → **83 %** | 3 → 0 % | 6 → 0 % |
| Nur Kopfkick | 64 → 72 % | 14 → **0 %** | 3 → 0 % |
| Schlagen und Luft holen | 92 → 92 % | 33 → 33 % | 50 → **17 %** |
| Aufmerksam: deckt und variiert | 100 → 89 % | 47 → 56 % | 69 → 58 % |
| Aufmerksam: weicht aus und kontert | 97 → 94 % | 47 → 39 % | 53 → 47 % |

Gegen den Striker auf Easy gewinnt Hämmern jetzt 92 % statt 42 %.

**Stufen gegeneinander** (je 60 Kämpfe): Normal schlägt Easy in 100 % (vorher 90 %), Hard schlägt Normal in 81 % (68 %),
Hard schlägt Easy in 100 % (100 %).

## Was sich geändert hat

Verhalten der KI (`scripts/ai/ai_controller.gd`, Zahlen in `ai_styles.gd`):

- **Wechselnder Rhythmus:** mal ruhiger, mal geschäftiger statt immer im selben Takt.
- **Kraft einteilen:** Je weniger Ausdauer, desto seltener greift sie an. Ist sie leer, geht sie auf Abstand und nimmt
  die Hände herunter. Vorher stand der Hard-Gegner oft dauerhaft leer hinter seiner Deckung.
- **Vorsicht:** Mit leerem Kopfbalken deckt sie mehr.
- **Nachsetzen im Stand:** Nach einer Kombination gegen einen Angeschlagenen tritt sie nicht mehr zurück. Der Striker
  springt auch auf Normal manchmal auf einen Gestürzten.
- **Passive Spieler** werden nach einigen Sekunden öfter angegriffen.
- **Easy** bleibt in Reichweite. **Hard** schlägt seltener zuerst und kontert mehr.
- Ringer und BJJ-Kämpfer suchen Clinch und Takedown seltener.

Regeln, für Spieler und KI gleich:

| Regel | vorher | jetzt | Name im Code |
|---|---|---|---|
| Kopfbalken-Verlust je Schaden, Schläge im Stand | 0,5 | 0,35 (heute 0,25, siehe [`kampfdauer.md`](kampfdauer.md)) | `CombatSystem.HEAD_WEAR` |
| dasselbe im Clinch und am Boden | 1,0 | 0,5 (heute 0,35) | `GrappleData.HEAD_WEAR` |
| Kleinste Chance, sich aus einer Position zu befreien | 10 % | 30 % | `ESCAPE_MIN` |
| Tempo des Würgens / Wirkung je Gegendruck / Kosten | 0,13 / 0,03 / 2 | 0,18 / 0,042 / 2,8 | `CHOKE_RATE`, `HAND_FIGHT_*` |
| Anfangsstand, wenn der Griff sitzt | 15 % | 22 % | `CHOKE_START` |
| Gegendruck mit leerer Ausdauer | voll beim Spieler, schwächer bei der KI | halb, bei beiden | `StaminaSystem.GRIP` |

Zum letzten Punkt: Wer vorher schnell genug drückte, musste nie abklopfen, egal wie müde. In der Messung vorher verlor
kein Spieler-Skript auf Normal und Hard durch Aufgabe.

## Offen

- Danach kamen Auswahl nach Situation und Kampfgedächtnis dazu, siehe `ki_ideen.md`.
- Der nächste Punkt ist inzwischen behoben, Zahlen in `ki_ideen.md`.
- **Hard ist für aufmerksame Spieler nicht messbar schwerer als Normal** (im Schnitt 53 % gegen 47 % Siege). Rund 40 Varianten
  einzelner KI-Werte änderten das nicht deutlich. Für einfachere Spielweisen ist Hard klar schwerer.
- Auf Hard gibt es noch wenige Entscheidungen, Striker gegen Striker endet dort meist in Runde 1.
- Auf Normal enden Kämpfe BJJ gegen BJJ meist mit einer Entscheidung.
- Das Abklopfen dauert in KI-Kämpfen weiter 14 bis 16 s, bei den Spieler-Skripten kürzer. Gewünscht sind 4 bis 8 s.
- Die Skripte ersetzen keinen Spieltest: Sie steuern nur den Striker.

## Nachmessen

```bash
godot --headless --path godot --script res://tests/balance_report.gd -- ai=24 level=1 seed=9000
godot --headless --path godot --script res://tests/balance_report.gd -- ai=0 players=12 seed=9000 bots=hammer,mash,paced,head_kick,smart,react
godot --headless --path godot --script res://tests/balance_report.gd -- ai=0 ladder=10 seed=9000
```

`part=0/4 out=a` bis `part=3/4 out=d` teilt einen Lauf auf vier Prozesse auf, `read=a,b,c,d` zeigt die Tabellen.
Die Startwerte ab 9000 wurden beim Abstimmen nicht benutzt.

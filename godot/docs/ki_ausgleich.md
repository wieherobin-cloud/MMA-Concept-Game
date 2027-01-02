# KI-Kämpfer ausgeglichen, mit den neuen Griffen

Aufbauend auf [`ki_clinch.md`](ki_clinch.md), mit den neuen Aufgabegriffen und der kürzeren Zeit bis zum Tap.

## Was sich ändert

Alle Werte stehen in `scripts/ai/ai_styles.gd`.

| Stufe | Änderung | Wert |
|---|---|---|
| Easy, Normal | Der Ringer hält die obere Lage am Boden besser | `top.deny` 1,0 → 1,6 (Hard: `deny_hard` 1,0) |
| Hard | Der Striker greift öfter an | `aggression_hard` 2,2 → 3,2 |
| Hard | Der Ringer sucht Takedown und Clinch seltener | `grapple_hard` 1,0 → 0,6 |
| Hard | Der BJJ-Kämpfer sucht Takedown und Clinch seltener | `grapple_hard` 2,0 → 1,2 |
| alle | Der Striker löst sich schneller aus dem Clinch | `clinch.brk` 6 → 12, `clinch.idle` 0,5 → 0,2 |

## Warum

- **Normal:** Der BJJ-Kämpfer drehte den Ringer 3,6-mal pro Kampf um (Hard: 1,7-mal). Danach saß er 74 Sekunden an
  dessen Rücken, umgekehrt waren es 29.
- **Hard:** Der Striker verlor gegen den BJJ-Kämpfer meist nach dem ersten Takedown, fast immer durch Aufgabe. Eine
  bessere Abwehr am Boden half ihm nicht. Es half, dass er im Stand mehr Druck macht und seltener dort landet.

## Siege gegen die anderen beiden

Startwerte ab 260000, beim Abstimmen nicht benutzt. 128 Kämpfe je Zahl, sie schwankt um etwa ±9 Punkte.

| | Normal vorher → jetzt | Hard vorher → jetzt |
|---|---|---|
| Striker | 48 → 49 % | 40 → 56 % |
| Ringer | 37 → 52 % | 57 → 51 % |
| BJJ-Kämpfer | 65 → 48 % | 54 → 43 % |

## Nachgestellte Spieler auf Hard (72 Kämpfe je Zahl, ±11 Punkte)

| | vorher | jetzt |
|---|---|---|
| „smart“ | 15 % | 19 % |
| „react“ | 14 % | 15 % |
| „onetwo“ | 21 % | 10 % |

Hard bleibt für Spieler im Schnitt gleich schwer. Auf Normal gewinnen sie 51, 40 und 15 %.
Hard schlägt Normal in 70 % der Kämpfe, Normal schlägt Easy immer (je 60 Kämpfe).

## Easy

Danach kam Easy dran. Dort wehrt sich kaum jemand, deshalb zählt vor allem, wer im Stand mehr austeilt: der Striker
rund 285 Schaden pro Kampf, der Ringer 50. Der Striker greift auf Easy jetzt seltener an (`aggression_easy` 0,85 statt
1,15). Normal und Hard kämpfen exakt wie vorher.

| Siege gegen die anderen beiden (128 Kämpfe je Zahl, Startwerte ab 310000) | vorher | jetzt |
|---|---|---|
| Striker | 80 % | 57 % |
| Ringer | 34 % | 50 % |
| BJJ-Kämpfer | 36 % | 42 % |

Easy bleibt leicht. Nachgestellte Spieler gewinnen (72 Kämpfe je Zahl, andere Startwerte vorher und jetzt): wildes
Drücken 76 → 71 %, nur Hämmern 78 → 82 %, mit Pausen 86 → 90 %, aufmerksam 97 → 94 %.

## Gelernt

- Bei 64 Kämpfen je Paarung sah zweimal ein Mittel gut aus, das mit anderen Startwerten nichts brachte (seltener
  umdrehen, mildere Werte auf Hard). Erst die Gegenprobe mit frischen Kämpfen zählt.

## Offen

- **Ringer gegen BJJ auf Hard:** 62 zu 38 %, der größte Rest.

## Nachmessen

```bash
godot --headless --path godot --script res://tests/balance_report.gd -- ai=32 players=0 level=2 seed=260000
godot --headless --path godot --script res://tests/balance_report.gd -- ai=0 players=24 level=2 seed=260000 bots=smart,react,onetwo
```

Mit `part=0/4` bis `part=3/4` in vier Prozessen dauert die erste Zeile etwa 2 bis 3 Minuten. Test: `tests/test_ai_grapple.gd`.

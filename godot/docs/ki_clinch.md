# KI im Clinch und Feinschliff auf Hard

Aufbauend auf [`ki_ideen.md`](ki_ideen.md) und [`clinch_kaefig.md`](clinch_kaefig.md).

## Was sich ändert

- **Ellbogen:** Die KI schlägt im Clinch jetzt auch den Ellbogen. Ist der Gegner angeschlagen, kommt er öfter. Hält
  der Gegner die Hände hoch, kommt öfter das Knie. Denselben Schlag wiederholt sie seltener (`_clinch_strike`).
- **Knie:** 5 statt 7 Schaden. Wer im Clinch nur das Knie drückte, gewann vorher fast immer.
- **Wiederholen:** Wie im Stand wird derselbe Schlag im Clinch ab dem dritten Mal schwächer und kostet mehr
  Ausdauer. Ein anderer Schlag dazwischen macht ihn wieder frisch. Das gilt für Spieler und KI.
- **Die KI liest mit:** Wiederholte Schläge im Clinch blockt sie öfter, je nach Stufe.
- **BJJ-Kämpfer auf Hard:** Er kontert im Stand viel seltener und sucht dafür öfter Clinch und Takedown
  (`counter_hard`, `grapple_hard` in `ai_styles.gd`). Easy und Normal haben diese beiden Werte nicht.

## Nur ein Schlag im Clinch (36 bis 48 Kämpfe je Zahl)

Siege einer KI, die im Clinch nur das Knie benutzt:

| | Normal vorher → jetzt | Hard vorher → jetzt |
|---|---|---|
| Ringer | 100 → 72 % | 89 → 65 % |
| BJJ-Kämpfer | 89 → 55 % | 81 → 39 % |

Nur Ellbogen oder nur kurze Schläge waren schon vorher nicht zu stark (6 bis 61 %).
Der Vergleich lief vor der Änderung am Kontern.

## Hard, vorher und jetzt

Startwerte ab 110000, beim Abstimmen nicht benutzt. 64 Kämpfe je Paarung, 32 je Gegner bei den nachgestellten Spielern.
Eine Zahl schwankt um etwa ±12 Punkte, bei 32 Kämpfen um ±17.

| KI gegen KI, Siege des Ersten | vorher | jetzt |
|---|---|---|
| Ringer – Striker | 64 % | 56 % |
| Striker – BJJ | 52 % | 38 % |
| Ringer – BJJ | 50 % | 66 % |

| Siege nachgestellter Spieler gegen den BJJ-Kämpfer | vorher | jetzt |
|---|---|---|
| „smart“ | 44 % | 38 % |
| „react“ | 41 % | 28 % |
| „onetwo“ | 41 % | 34 % |

Im Schnitt 42 → 33 %. Gegen Striker und Ringer ändert sich nichts über die Schwankung hinaus.

- **Der Striker ist auf Hard eher etwas schwach.** Fünf Messungen ohne diese Änderung ergaben 31, 36, 44, 49 und
  56 % (zusammen rund 45 %). Die 36 % aus `ki_ideen.md` lagen also am unteren Rand. Jetzt sind es 41 %. Behoben ist
  das nicht.
- Der BJJ-Kämpfer ist etwas schwerer. Der Unterschied ist bei jedem Skript da, aber klein.

## Offen

Die ersten beiden Punkte sind inzwischen gelöst, siehe [`ki_ausgleich.md`](ki_ausgleich.md).

- **Striker auf Hard:** siehe oben, er verliert vor allem gegen Ringer und BJJ-Kämpfer am Boden.
- **Der Ringer ist auf Hard der Stärkste** (rund 60 % gegen die anderen, vorher auch). Etwa 15 Varianten beim
  BJJ-Kämpfer haben daran nichts geändert. Die Ursache liegt am Boden, wo er den meisten Schaden macht.
- Auf Hard gibt es zwischen den KIs kaum Clinch (0 bis 5 % der Zeit). Ob er sich gut anfühlt, zeigt der Spieltest.

## Nachmessen

```bash
godot --headless --path godot --script res://tests/balance_report.gd -- ai=0 players=32 level=2 seed=110000 bots=smart,react,onetwo
godot --headless --path godot --script res://tests/balance_report.gd -- ai=32 level=2 seed=110000
```

Tests: `tests/test_ai_grapple.gd`, `tests/test_clinch_cage.gd`.

# Leere Ausdauer spürbar bestrafen: Regel und Auswertung

29.12.2026. Anlass ist Punkt 5 aus [`playtest_undisputed3.md`](playtest_undisputed3.md): Stures Hämmern gewann
auf Easy in 29 s, davon etwa 18 s fast ohne Ausdauer. Gemessen wird auf dem Stand mit der neuen
[KO-Regel](ko_auswertung.md); auch dort gewann Hämmern auf Easy noch 98 % der Kämpfe.

Die Regel steht in [`stamina_system.gd`](../scripts/combat/stamina_system.gd), die Tests in
[`test_stamina.gd`](../tests/test_stamina.gd).

## Woran es lag

1. **Leere Schläge kosteten fast nichts.** Bei null Ausdauer fehlten höchstens 25 % Schaden und Tempo.
2. **Der Gegner wurde allein vom Blocken leer.** Jeder Block kostete ihn gleich viel, egal wie schwach der
   Schlag war, und hielt seine Erholung an. Auf Normal stand er 71 % der Zeit bei unter 10 Ausdauer und
   konnte kaum noch antworten.

## Die Regel

Drei Stufen, dazwischen fließend. Sie gelten für Spieler und KI gleich.

| Ausdauer | ab 50 | 25 | 10 | 0 |
|---|---|---|---|---|
| Schaden und Betäubung der Schläge | 100 % | 85 % | 65 % | 50 % |
| Dauer der Schläge | × 1 | × 1 | × 1,2 | × 1,4 |
| Sprünge, Takedowns, Kraftakte am Boden | 100 % | 90 % | 70 % | 40 % |
| Druck beim Würgen | 100 % | 95 % | 75 % | 50 % |
| Antritt der Füße | 100 % | 100 % | 75 % | 55 % |
| Höchsttempo | 100 % | 100 % | 92 % | 80 % |
| Was der Sprint über das Gehen hinaus bringt | 100 % | 100 % | 60 % | 0 |
| Erholung pro Sekunde | 100 % | 100 % | 70 % | 50 % |
| Pause, bevor die Erholung beginnt | 0,6 s | 0,6 s | 0,9 s | 1,2 s |
| Schaden, der durch die Deckung geht | 15 % | 15 % | 25 % | 35 % |
| Höhe der Deckung | 100 % | 100 % | 90 % | 75 % |

- **Unter 25 fließen Kombinationen nicht mehr.** Ein Schlag muss immer länger ausklingen, bevor der nächste
  kommt. Bei null muss er ganz zu Ende sein. Ein Druck auf die Taste wird dafür länger gemerkt.
- **Die Steuerung bleibt immer da.** Bei null geht jede Aktion noch, nur langsamer und schwächer. Kein
  Schlag dauert länger als das 1,75-Fache seiner normalen Zeit.
- **Leichte Schläge machen niemanden leer.** Was ein Schlag dem Gegner an Ausdauer nimmt, richtet sich nach
  seiner echten Kraft. Unter 7 Schaden (dieselbe Grenze wie beim KO) drückt er ihn nicht unter 25 und
  hält seine Erholung nicht auf.
- **Die KI teilt sich ihre Kraft ein.** Unter ihrer Reserve deckt sie und holt Luft, statt leer zu kontern oder
  ständig auszuweichen. Die Reserve des Wrestlers liegt jetzt bei 18 statt 12. Einen Bonus hat sie nicht.
- **Nicht doppelt gezählt:** Der Abzug an der KO-Grenze (`KO_TIRED`) ist unverändert.

## Vorher und nachher: Spieler gegen KI

Ein nachgestellter Striker-Spieler gegen alle drei Kämpfertypen, 48 Kämpfe je Zeile, höchstens 180 s,
gleiche Startwerte. „Hämmern“ schlägt Cross und Haken ohne Pause. „Einteilen“ schlägt dieselben
Schläge in Dreiergruppen und holt dann Luft bis 60 Ausdauer. Der Rest zu 100 % endete ohne Sieger.

| | Siege vorher | Siege nachher | Niederlagen vorher | Niederlagen nachher |
|---|---|---|---|---|
| Easy, Hämmern | 98 % | **44 %** | 2 % | 29 % |
| Easy, Einteilen | 98 % | **100 %** | 2 % | 0 % |
| Normal, Hämmern | 46 % | **2 %** | 33 % | 96 % |
| Normal, Einteilen | 42 % | **31 %** | 54 % | 67 % |
| Hard, Hämmern | 19 % | **4 %** | 81 % | 88 % |
| Hard, Einteilen | 40 % | **38 %** | 46 % | 52 % |

| Anteil der Zeit, in der die KI unter 10 Ausdauer hat | vorher | nachher |
|---|---|---|
| Normal gegen Hämmern | 71 % | 6 % |
| Normal gegen nur Jabs | 33 % | 13 % |
| Hard gegen Hämmern | 60 % | 18 % |
| Hard gegen nur Körper-Jabs | 46 % | 15 % |

Hämmern unter 10 Ausdauer: 0,9 statt 1,9 Schläge pro Sekunde, 3,5 statt 4,4 Schaden je Treffer.
Wahllos alle Tasten zu drücken gewinnt auf Easy 27 % (vorher 79 %), auf Normal 0 % (19 %).

**Einteilen gewinnt auf Normal etwas seltener als vorher** (31 statt 42 %), weil die KI selbst nicht mehr leer
ist. Verloren geht es fast nur gegen Wrestler und BJJ. Gegen den Striker gewinnt es 88 %.
Wer zusätzlich deckt und kontert (`ai_tactics`, `smart`, 24 Kämpfe), gewinnt auf Normal 87 % (vorher 75 %)
und auf Hard 70 % (33 %).

## Vorher und nachher: KI gegen KI

324 Kämpfe wie in der KO-Auswertung.

| | vorher | nachher |
|---|---|---|
| KO | 80 | 70 |
| TKO | 14 | 16 |
| Aufgabe | 82 | 73 |
| Kein vorzeitiges Ende | 148 | 165 |
| Kampfdauer Easy / Normal / Hard | 177 / 105 / 109 s | 177 / 114 / 126 s |

Die Stufen bleiben in der Reihenfolge (je 120 Kämpfe, vorher 60): Normal schlägt Easy in 91 % (vorher 92 %),
Hard schlägt Normal in 64 % (58 %), Hard schlägt Easy in 99 % (95 %).

## Offen

- Auf Easy verliert reines Hämmern gegen den Striker jetzt die Hälfte der Kämpfe und gewinnt keinen
  vorzeitig. Ist das für Einsteiger zu hart, sind `POWER` und `STRIKE_TIME` die beiden Stellschrauben.
- Wrestler und BJJ bleiben für einfache Spielweisen auf Normal zu stark. Das gehört zur KI-Balance.
- Schweres Atmen ist noch nicht zu sehen. Das wäre Arbeit an den Animationen.
- Die Maximalausdauer sinkt weiter nur durch Körpertreffer, nicht mit der Kampfzeit.

## Nachmessen

```bash
godot --headless --path godot --script res://tests/stamina_report.gd -- only=players fights=16
```

`part=0/4 csv=a.csv` bis `part=3/4 csv=d.csv` teilt den Lauf auf vier Prozesse auf (zusammen etwa zwei
Minuten), `read=a.csv,b.csv,c.csv,d.csv` fasst sie zusammen. Die Zahlen KI gegen KI kommen aus `ko_report.gd`,
die Stufen aus `ai_league.gd -- only=difficulty`.

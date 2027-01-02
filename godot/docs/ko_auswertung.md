# KO durch klare Volltreffer: Regel und Auswertung

28.12.2026. Anlass ist Punkt 1 aus [`playtest_undisputed3.md`](playtest_undisputed3.md): Alle fünf KOs
kamen vom leeren Kopfbalken, einer durch einen Bodenschlag mit 2,5 Schaden.

Die Regel steht in [`damage_system.gd`](../scripts/combat/damage_system.gd), die Tests in
[`test_knockout.gd`](../tests/test_knockout.gd).

## Die Regel

1. **Ein KO braucht einen harten, sauberen Kopftreffer** (mindestens 7 Schaden). Cross, Haken, Uppercut,
   Ellbogen und Kopfkick schaffen das. Jabs, kurze Schläge im Clinch, Bodenschläge und alles, was in die
   Deckung geht, schaffen es nicht. Einzige Ausnahme ist ein perfekter Konter-Jab nach dem Ausweichen.
   Der Ellbogen im Clinch schafft es nur, wenn man den Gegner an den Zaun drückt.
2. **Ob der Treffer reicht, entscheidet seine Kraft gegen das, was der Gegner noch aushält.**
   - Mehr Kraft geben Wucht, ein Treffer genau auf die Kopfmitte und ein Konter.
   - Weniger aushalten lassen ein leerer Kopfbalken, wenig Ausdauer, Benommenheit und frühere Knockdowns.
3. **Ab drei Vierteln dieser Grenze gibt es einen Knockdown.**
4. **Ein leerer Kopfbalken ist nicht das Ende.** Der Kämpfer wankt einmal, danach reicht jeder harte Treffer.
5. **Der Ringrichter bricht ab (TKO), wenn sich jemand nicht mehr wehrt:**
   - am Boden nach 3 sauberen Treffern ab 4 Schaden, wenn der Kämpfer benommen ist oder sein Kopfbalken
     leer ist und er nicht deckt,
   - im Stand nach 8 sauberen Kopftreffern in Folge bei leerem Kopfbalken, wenn er weder schlägt noch
     deckt, ausweicht oder klammert (neu),
   - beim dritten Knockdown (wie bisher).

Es wird nicht gewürfelt: Gleiche Lage und gleicher Treffer ergeben immer dasselbe.

## Vorher und nachher

324 Kämpfe KI gegen KI: alle neun Paarungen, drei Stufen, je 12 Kämpfe, höchstens 180 s. Kämpfer, Ecken
und Startwerte sind in beiden Läufen gleich. „Hart“ heißt hier ab 7 Schaden.

| Ende des Kampfes | vorher | nachher |
|---|---|---|
| KO durch harten Treffer | 53 (16,4 %) | **80 (24,7 %)** |
| KO durch leichten Treffer | 52 (16,0 %) | **0** |
| TKO, Abbruch am Boden | 0 | 12 (3,7 %) |
| TKO, dritter Knockdown | 0 | 2 (0,6 %) |
| TKO, Abbruch im Stand | gab es nicht | 0 |
| Aufgabe | 76 (23,5 %) | 82 (25,3 %) |
| Kein vorzeitiges Ende | 143 (44,1 %) | 148 (45,7 %) |

| | vorher | nachher |
|---|---|---|
| Kopfbalken des Verlierers direkt vor dem KO, Mittelwert | 3 % | 25 % |
| KOs bei mindestens 20 % Kopfbalken | 1 von 105 | 38 von 80 |
| Schaden des KO-Treffers, Mittelwert | 8 | 14 |
| KOs durch Konter | 26 % | 46 % |
| Knockdowns je Kampf | 0,10 | 0,28 |
| Kürzeste Zeit auf den Füßen zwischen zwei Knockdowns | 0,6 s | 3,4 s |
| Kampfdauer Easy / Normal / Hard | 178 / 108 / 106 s | 177 / 105 / 109 s |

**Womit die KOs fielen** (in Klammern: davon als Konter)

| | vorher | nachher |
|---|---|---|
| Kopfkick | 5 (3) | 21 (9) |
| Cross | 27 (9) | 20 (12) |
| Ellbogen am Boden | 21 | 12 |
| Superman Punch | 6 (3) | 11 (8) |
| Haken | 13 (3) | 14 (7) |
| Uppercut, Ellbogen im Stand | 0 | 2 (1) |
| Jab | 23 (9) | 0 |
| Schlag am Boden | 10 | 0 |

Die Schwierigkeitsstufen bleiben in der Reihenfolge (je 60 Kämpfe): Normal schlägt Easy in 92 % (vorher
93 %), Hard schlägt Normal in 58 % (62 %), Hard schlägt Easy in 95 % (95 %).

## Was ein einzelner Treffer bewirkt

1.116 saubere Kopftreffer im Stand ab 7 Schaden, Normal und Hard, nach der Änderung:

| Schaden | KO | Knockdown | | Kopfbalken vorher | KO | Knockdown |
|---|---|---|---|---|---|---|
| 7 bis 9 | 1 % | 2 % | | über 75 % | 0 % | 2 % |
| 9 bis 13 | 4 % | 8 % | | 50 bis 75 % | 1 % | 5 % |
| 13 bis 18 | 12 % | 30 % | | 25 bis 50 % | 8 % | 18 % |
| ab 18 | 38 % | 19 % | | unter 25 % | 47 % | 28 % |

Konter gegen einen Gegner unter 50 % Kopfbalken: 30 % KO, ohne Konter 11 %.

**Jeder Einfluss zählt für sich.** Ein Haken mit 14 Schaden gegen einen Gegner mit 26 % Kopfbalken und
60 % Ausdauer ist ein Knockdown. Kommt nur eine einzige Sache dazu, ist es ein KO: 16 Schaden, genau auf
die Kopfmitte, ein Konter, 20 % Kopfbalken, keine Ausdauer, leichte Benommenheit oder ein früherer Knockdown.
Gegen einen frischen Gegner bewirkt derselbe Haken nichts. Das prüft ein eigener Test.

## Gegenprobe mit Skript-Spielern

`tests/ai_tactics.gd`, Striker gegen Striker, je 24 Kämpfe. Siege des Skripts und Kampfdauer:

| Taktik | Normal vorher | Normal nachher | Hard vorher | Hard nachher |
|---|---|---|---|---|
| Überlegt (deckt, weicht aus, variiert) | 83 %, 54 s | 75 %, 51 s | 25 %, 60 s | 33 %, 52 s |
| Weicht aus und kontert | 83 %, 49 s | 79 %, 41 s | 37 %, 52 s | 50 %, 37 s |
| Drückt wild alles | 4 %, 61 s | 0 %, 50 s | 0 %, 65 s | 0 %, 42 s |
| Nur Kopfkick | 4 %, 67 s | 25 %, 49 s | 0 %, 70 s | 20 %, 25 s |
| Nur Jab | 0 %, 35 s | 0 %, 29 s | 0 %, 27 s | 0 %, 17 s |

- Kein einzelner Knopf schlägt die KI, überlegtes Spiel bleibt klar besser.
- Stures Kopfkicken lohnt sich mehr als vorher. Das gehört in die spätere KI-Balance.
- Wer eintönig spielt, verliert schneller, weil er müde in Konter läuft.

## Grenzen aus der Spezifikation

- **Kein Knockdown ohne Ursache:** Am Kopf braucht er einen sauberen Treffer ab 6 Schaden. In den 324
  Kämpfen gab es keinen durch einen leichteren.
- **Keine Knockdown-Schleifen:** 2,5 s nach dem Aufstehen wirft nichts erneut um, ein schwerer Treffer
  lässt nur wanken. Ein KO bleibt möglich. Beim dritten Knockdown ist Schluss.
- **Kein versteckter KI-Bonus:** Die Regel weiß nicht, wer einen Kämpfer steuert. Ein Test vergleicht
  denselben Schlagabtausch mit vertauschten Ecken.

## Annahmen zur Balance

Die Spezifikation nennt dafür keine Zahlen. Alle Werte sind gesetzt und an den Kämpfen oben geprüft.

| Annahme | Wert | Name im Code |
|---|---|---|
| Kleinster Schaden für ein KO | 7 | `KO_MIN_DAMAGE` |
| Kraft, die ein frischer Kämpfer mit mittlerer Kopfabwehr aushält (Kopfkick 20, als Konter 25, nach dem Ausweichen 32) | 34 | `KO_LIMIT` |
| Rest dieser Grenze bei leerem Kopfbalken | 20 % | `KO_EMPTY` |
| Abzug ohne Ausdauer / bei voller Benommenheit | 15 % / 25 % | `KO_TIRED`, `KO_DAZED` |
| Trefferstelle: Streifer bis Kopfmitte | × 0,8 bis 1,2 | `KO_SPOT_MIN`, `KO_SPOT_MAX` |
| Konter, zusätzlich zum höheren Konterschaden | × 1,1 | `KO_COUNTER_MUL` |
| Knockdown ab diesem Anteil der Grenze | 75 % | `BIG_SHOT` |
| Kleinster Schaden für einen Knockdown durch Benommenheit | 6 | `DOWN_MIN_DAMAGE` |
| Schutz nach dem Aufstehen | 2,5 s | `GETUP_GUARD` |
| Abbruch am Boden: Treffer, Mindestschaden, Zeitfenster | 3, 4, 3 s | `GROUND_TKO_*` |
| Abbruch im Stand: Treffer, Zeitfenster | 8, 3 s | `STAND_TKO_*` |
| Kopfbalken sinkt langsamer, damit die Kämpfe gleich lang bleiben | 0,6 → 0,5 | `HEAD_WEAR` |
| Schwere Treffer benebeln etwas mehr, damit ein sauberer Kopfkick weiter wanken lässt | 1,4 → 1,45 | `DAZE_MAX_WEIGHT` |

## Offen

- Die KI setzt Angeschlagenen selten nach. Das ist KI-Arbeit und kommt später.
- Ein Schlag von unten ist zu leicht, um den oberen Kämpfer auszuknocken.
- Leere Ausdauer macht hier nur anfälliger. Die eigentliche Strafe und die danach neu gemessenen Zahlen
  stehen in [`ausdauer_auswertung.md`](ausdauer_auswertung.md).

## Nachmessen

```bash
godot --headless --path godot --script res://tests/ko_report.gd -- fights=12
```

Der Lauf dauert etwa vier Minuten. `part=0/4 csv=a.csv` bis `part=3/4 csv=d.csv` teilt ihn auf vier Prozesse
auf, `read=a.csv,b.csv,c.csv,d.csv` fasst sie zusammen.

# Nachsetzen nach einem Knockdown

Ziel: nach einem Knockdown weiter angreifen, statt zu warten, bis der Gegner aufsteht (Vorbild UFC Undisputed 3).

## So spielt es sich

Geht der Gegner zu Boden, treffen die normalen Schlagtasten ihn weiter: schon während er fällt, während er liegt
und noch kurz beim Aufstehen. Der Angreifer geht den nötigen Schritt selbst und beugt sich so weit hinunter, wie der Arm es braucht.

| So liegt er | Wann | Haltung des Angreifers |
|---|---|---|
| auf dem Rücken | Kopftreffer | breitbeinig über ihm, wenn er von den Füßen her kommt, sonst daneben |
| zusammengekrümmt auf der Seite | Körpertreffer | gebückt vor dem Kopf |
| auf einem Knie | Aufwärtshaken oder Konter | halb gebückt vor ihm |
| auf Händen und Knien, Gesicht nach unten | Beintreffer | gebückt über dem Kopf, Haken von der Seite |

| Taste | Am Boden wird daraus |
|---|---|
| Jab, Cross | Gerade nach unten |
| Haken | Haken zum Kopf, auch bei Gesicht nach unten |
| Aufwärtshaken | Aufwärtshaken unter den hängenden Kopf; liegt der Kopf auf der Matte: Hammerfaust |
| Ellbogen | fallender Ellbogen (kniet er: Haken) |
| Tritte | Tritt in die Rippen, Leg Kick gegen einen, der auf dem Rücken liegt: gegen die Beine |
| Körpertaste + Schlag | Schlag zum Körper |
| Superman Punch (P, R1 + △) | **Dive mit Schlag**: von den Füßen her in die Guard, sonst in Side Control |
| G (rechter Stick) | Dive ohne Schlag in Side Control; von hinten auf Hände und Knie: an den Rücken |

Beide Dives gehen auch schon ab 0,3 s nach Beginn des Sturzes.

**Wer unten liegt,** kann mit der Blocktaste den Kopf decken (30 % Schaden, dafür steht er etwas später auf) und auf dem
Rücken mit einer Tritttaste nach oben treten, bevor der andere an den Beinen vorbei ist.

**Regeln:** kein Tritt zum Kopf eines Gegners am Boden, kein Ellbogen von oben auf den Hinterkopf.

**Gong und Punktrichter:** Mit dem Gong ist Schluss. Ein Schlag, der noch nicht getroffen hat, wird abgebrochen, und der Angreifer
geht zurück; ein Dive in der Luft landet ohne Schlag. Ein Dive auf einen Liegenden zählt nicht als Takedown, danach zählen
wie immer die Zeit oben, bessere Positionen und Treffer.

## Zahlen (Annahmen)

Alle in `scripts/combat/follow_up_data.gd`, KI in `scripts/ai/ai_follow_up.gd`.

- Schaden 6,5 (Gerade) bis 11 (Dive), im Fallen x 1,1, jeder weitere Treffer im selben Knockdown 10 % weniger (höchstens 40 %).
- Drei harte Treffer auf einen benommenen Gegner ohne Deckung: Abbruch durch den Ringrichter, wie bisher am Boden.

Gemessen mit `tests/follow_up_report.gd`: KI gegen KI, 540 Knockdowns je Schwierigkeit, Werte je 100 Knockdowns.

| | mindestens ein Treffer | Treffer | davon im Fallen | gedeckt | Dives | davon mit Schlag | Kampf endet dabei |
|---|---|---|---|---|---|---|---|
| Leicht | 28 | 34 | 0 | 4 | 56 | 13 | 0 |
| Normal | 47 | 67 | 4 | 23 | 57 | 24 | unter 1 |
| Schwer | 68 | 101 | 19 | 18 | 75 | 46 | 1 |

Ganze Kämpfe (`tests/ko_report.gd`, 216 Kämpfe) vorher / nachher: K. o. 16,2 / 17,6 %, Abbruch am Boden 3,7 / 3,7 %,
Aufgabe 23,1 / 23,1 %. Die Computergegner schlagen sich nur in jedem fünften Kampf überhaupt nieder, deshalb ändert sich dort wenig.
Wer immer nur dieselbe Taste drückt, verliert gegen Normal etwas früher (Striker: 25 bis 42 s statt 34 bis 47 s).

## Technik

- Regeln: `scripts/combat/follow_up_system.gd` (`combat.follow`), Dive in `grapple_system.gd` (`_dive`).
- Wo der Kopf ist, liest die Simulation aus den Trefferzonen (`HurtProxy.on_the_mat`, neue Spuren `T_MAT`). Nach Änderungen an
  den Fallbewegungen deshalb `tools/hitbox/hurt_bake.gd` laufen lassen.
- Bewegungen: `scripts/animation/follow_poses.gd`. Sie werden berechnet, nicht aufgenommen: Die Beugung ergibt sich in jedem Bild
  aus der Lage des gezeichneten Gegners. Darum passt derselbe Schlag zu jeder Lage.
- Tests: `tests/test_follow_up.gd`, Gong und Punkte in `tests/test_rounds.gd`. Messung: `tests/follow_up_report.gd`. Bilder:
  `tools/qa/qa_closeup.gd -- --case=fu_back_cross_lead_hook --at=62,70,80 --view=pair_s,pair_f` (`fall_*`: im Fallen, `dive_*`: Dive).

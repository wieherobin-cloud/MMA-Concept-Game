# Mehr Kämpfe gehen über drei Runden

Vorher endete auf Normal und Hard fast jeder Kampf vor dem letzten Gong. Grund: Viele leichte Treffer nutzten den
Kopfbalken so schnell ab, dass danach fast jeder feste Schlag K.o. schlug.

## Was sich ändert

| | vorher | jetzt | Name im Code |
|---|---|---|---|
| Kopfbalken-Verlust je Schaden, im Stand | 0,35 | 0,25 | `CombatSystem.HEAD_WEAR` |
| dasselbe im Clinch und am Boden | 0,5 | 0,35 | `GrappleData.HEAD_WEAR` |

Benommenheit, Knockdowns, die K.o.-Schwelle (`KO_LIMIT`), Körper und Beine sind unverändert. Ein klarer Volltreffer
schlägt also weiter K.o.

Dazu nachgezogen, damit die drei Kampfstile gleich stark bleiben (`ai_styles.gd`): Der Striker greift auf Easy und Hard
etwas seltener an (`aggression_easy` 0,85 → 0,82, `aggression_hard` 3,2 → 2,9), der Ringer sucht auf Hard wieder öfter
den Takedown (`grapple_hard` 0,6 → 0,82). Auf Normal setzt die KI etwas seltener zum Takedown oder Clinch an
(`grapple` 0,65 → 0,5), weil der Striker dort sonst nur etwa 41 % gewann und meist am Boden verlor.

## Wie Kämpfe enden

KI gegen KI, drei Runden zu drei Minuten, frische Startwerte. Vorher: 216 Kämpfe je Stufe. Jetzt,
mit den nachgezogenen Stilen: 288 Kämpfe je Stufe.

| | Easy | Normal | Hard |
|---|---|---|---|
| Punktrichter | 40 → 60 % | 11 → 25 % | 13 → 28 % |
| K.o. | 32 → 11 % | 48 → 25 % | 54 → 37 % |
| Abbruch (TKO) | 15 → 17 % | 24 → 27 % | 23 → 23 % |
| Aufgabe | 12 → 11 % | 17 → 22 % | 9 → 10 % |
| Kampfdauer im Schnitt | 449 → 495 s | 318 → 361 s | 317 → 383 s |

Dazu kommen einige Unentschieden (0 bis 3 %).

**Volltreffer bleiben:** K.o. gegen einen Kopf, der noch mindestens halb voll ist, gab es auf Normal in 5 von 108 Kämpfen
vorher und 6 jetzt, auf Hard in 5 und 4. Weggefallen sind K.o. gegen einen schon abgenutzten Kopf.

## Über fünf Runden

108 KI-Kämpfe über 5 × 3 Minuten mit `tests/rounds_report.gd` aus PR 30, gleiche Startwerte. Vorher ist der Stand vor
PR 29:

| | Easy | Normal | Hard | zusammen |
|---|---|---|---|---|
| überstehen Runde 3 | 8 → 18 | 5 → 11 | 2 → 10 | 15 → 39 |
| erreichen Runde 5 | 4 → 8 | 2 → 4 | 1 → 4 | 7 → 16 |
| gehen bis zu den Punktrichtern | 0 → 1 | 0 → 0 | 0 → 2 | 0 → 3 |

Ein Urteil nach fünf Runden bleibt also selten. Gemessen vor der Änderung auf Normal (`grapple`).

## Siege gegen die anderen beiden

| | Easy | Normal | Hard |
|---|---|---|---|
| Striker | 67 → 56 % | 39 → 47 % | 62 → 46 % |
| Ringer | 32 → 41 % | 69 → 50 % | 41 → 55 % |
| BJJ-Kämpfer | 51 → 53 % | 42 → 53 % | 47 → 48 % |

Jede Zahl schwankt um etwa ±9 Punkte. Hard schlägt Normal in 78 % der Kämpfe, Normal schlägt Easy immer (je 60).

## Nachgestellte Spieler

Siege im Schnitt aus fünf Spielweisen (240 Kämpfe je Zahl, ±6 Punkte, gemessen vor dem Nachziehen der Stile):
Easy 91 → 86 %, Normal 25 → 24 %, Hard 15 → 14 %. Die Schwierigkeit bleibt also etwa gleich.
Die Änderung auf Normal (`grapple`) wurde mit 14 Spielweisen eigens geprüft (672 Kämpfe je Stand): 14 % vorher und nachher.

## Ausprobiert und verworfen

- **Noch langsamer (0,2 und 0,3):** Ein Drittel ging über die Zeit, auf Normal endeten aber nur noch 15 % mit K.o.
- **Striker auf Normal über einzelne Werte stärken** (öfter angreifen, mehr Abwehr gegen Takedowns, mehr Reserve, schneller
  aufstehen): kein sicherer Gewinn.
- **Niedrigere K.o.-Schwelle zum Ausgleich:** brachte kaum mehr K.o. und würde stures Kopfkicken stärken.

## Gut zu wissen

- Wer nur dasteht und Jab, Cross und Haken einsteckt, hält jetzt 127 statt 90 Sekunden durch.
- Auf Easy geht jetzt über die Hälfte der KI-Kämpfe zu den Punktrichtern. Gegen Spieler enden sie weiter vorher.

## Nachmessen

```bash
godot --headless --path godot --script res://tests/balance_report.gd -- ai=24 players=0 level=1 seed=360000
```

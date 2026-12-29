# Aufgabegriffe

Ziel: mehr als eine Aufgabe, auch von unten (Punkt 4 in [`playtest_undisputed3.md`](playtest_undisputed3.md)).

## So spielt es sich

| Position | Griff | Wer | Tastatur | Controller |
|---|---|---|---|---|
| Rücken | Rear-Naked Choke | oben | F oder G | rechter Stick ↓ |
| Side Control | Americana (Armhebel) | oben | F | rechter Stick ↓ |
| Mount | Arm Triangle | oben | F | rechter Stick ↓ |
| geschlossene Guard | Guillotine | **unten** | G | rechter Stick ← → |

- Erst greift der Angreifer zu. Sitzt der Griff, füllt sich die Anzeige. Ist sie voll, klopft der Gegner sichtbar ab.
- Der Gegner wehrt sich wie bisher: Leertaste bremst, wiederholt G drücken löst den Griff.
- Die drei neuen Griffe sitzen seltener als der Choke vom Rücken, ziehen aber schneller zu. Auch die Gegenwehr
  wirkt um denselben Faktor stärker. Geht der Griff daneben oder wird er gelöst, ist der Angreifer 0,6 s aus dem Gleichgewicht. In der Zeit kann der andere weg.
- Wer sich hektisch mit G aus der Side Control in die Guard befreit, startet nicht aus Versehen eine Guillotine.
- Nach einer Guillotine steht der Sieger auf, der Verlierer bleibt auf den Knien.

| Griff | Chance zum Zugreifen | Tempo | Dauer des Zugreifens |
|---|---|---|---|
| Rear-Naked Choke | normal | x 1,0 | x 1,0 |
| Americana | -15 Punkte | x 1,3 | x 1,4 |
| Arm Triangle | -10 Punkte | x 1,15 | x 1,4 |
| Guillotine | -15 Punkte | x 1,25 | x 1,4 |

Alle Zahlen sind Annahmen und stehen in `scripts/combat/grapple_data.gd` (`SUBS`), die Regeln in
`scripts/combat/grapple_system.gd`, Tests in `tests/test_submissions.gd`.

## KI

Der BJJ-Kämpfer sucht alle Griffe, der Ringer selten, der Striker gar nicht (er verteidigt nur). Die KI
deckt sich, wenn sie das Zugreifen sieht, und löst Griffe wie bisher: je nach Schwierigkeit 3, 5 oder 7 Mal pro Sekunde.

## Bewegungen

`scripts/animation/submission_poses.gd`: für beide Kämpfer eine Haltung beim Zugreifen, im Griff und kurz vor
dem Abklopfen. Der Druck folgt der Anzeige, das Bild bewegt sich also bis zum Ende. Die Tests prüfen mit drei
Paarungen, jeweils mit und ohne Gegenwehr, dass nichts springt, der Griff anliegt und die Körper nicht ineinander stecken.

Diese Griffe gehen von den vorhandenen Bodenpositionen aus. Folgende brauchen **neue Bewegungen für zwei Personen**,
weil sich beide Körper umlagern:

- **Armbar:** Der Angreifer schwingt ein Bein über den Kopf und liegt am Ende quer zum Gegner.
- **Triangle:** Die Beine wandern um Hals und Arm, die Hüfte dreht sich weg.
- **Beinhebel:** Beide liegen Fuß an Fuß, diese Position gibt es im Spiel nicht.
- **Guillotine im Stand** (Konter auf den Takedown): Beide fallen zusammen in die Guard.
- **Kimura:** ginge am ehesten ohne neue Position, braucht aber eine gedrehte Seitenlage.

## Messung

432 Kämpfe KI gegen KI je Fassung, 48 pro Paarung und Schwierigkeit, gleiche Startwerte, vorher → jetzt:

| | Ende durch Aufgabe | Siege des Ersten: Striker – Wrestler | Striker – BJJ | Wrestler – BJJ |
|---|---|---|---|---|
| Easy | 0 → 6 % | 100 → 98 % | 100 → 98 % | 81 → 77 % |
| Normal | 44 → 50 % | 29 → 31 % | 23 → 19 % | 46 → 50 % |
| Hard | 35 → 36 % | 46 → 46 % | 58 → 58 % | 58 → 60 % |

Bei 48 Kämpfen schwankt eine Siegquote um etwa ±14 Punkte, die Unterschiede sind also nicht gesichert.
Der Striker verlor auf Normal schon vorher oft gegen Ringer und BJJ.

| je 100 Kämpfe auf Normal | versucht | sitzt | gelöst | abgeklopft | Dauer bis zum Abklopfen |
|---|---|---|---|---|---|
| Rear-Naked Choke (vorher) | 221 | 118 | 72 | 44 | 11,9 s |
| Rear-Naked Choke (jetzt) | 179 | 94 | 60 | 29 | 11,9 s |
| Americana | 23 | 13 | 1 | 11 | 11,7 s |
| Arm Triangle | 13 | 9 | 1 | 8 | 13,1 s |
| Guillotine | 13 | 5 | 4 | 1 | 12,3 s |

Beide Tabellen sind vor der Korrektur der Trefferzonen (PR 9) gemessen. Danach enden 5, 48 und 39 % durch Aufgabe
(Easy, Normal, Hard), die Siegquoten bleiben innerhalb der Schwankung.

Auf Normal endet also gut jede dritte Aufgabe mit einem neuen Griff. Americana und Arm Triangle lösen sich
gegen die KI selten, wenn sie einmal sitzen.

```
godot --headless --path godot --script res://tests/submission_report.gd -- fights=24
godot --headless --path godot --script res://tests/test_runner.gd -- --filter=test_submissions
xvfb-run -a godot --rendering-method gl_compatibility --fixed-fps 60 --path godot --script res://tools/qa/qa_closeup.gd -- --case=sub_mount
```

## Offen

- Bis zum Abklopfen dauert es im Kampf 10 bis 14 s, gewünscht sind 4 bis 8 s. Kürzer heißt mehr Aufgaben, das
  gehört zur KI-Balance.
- Ein Duell in Stufen (Griff, Druck, fast durch), in dem beide lenken.

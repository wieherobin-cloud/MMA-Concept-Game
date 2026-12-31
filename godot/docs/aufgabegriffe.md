# Aufgabegriffe

Ziel: mehr als eine Aufgabe, auch von unten (Punkt 4 in [`playtest_undisputed3.md`](playtest_undisputed3.md)).

## So spielt es sich

| Position | Griff | Wer | Tastatur | Controller |
|---|---|---|---|---|
| Rücken | Rear-Naked Choke | oben | F oder G | rechter Stick ↓ |
| Side Control | Americana (Armhebel) | oben | F | rechter Stick ↓ |
| Mount | Arm Triangle | oben | F | rechter Stick ↓ |
| Mount | Armbar | oben | F + D | rechter Stick ↓, linker Stick → |
| geschlossene Guard | Guillotine | **unten** | G | rechter Stick ← |
| geschlossene Guard | Triangle | **unten** | G + D | rechter Stick → |
| geschlossene Guard | Beinhebel (gerader Fußhebel) | oben | F | rechter Stick ↓ |
| im Stand, der Gegner schießt | Guillotine im Stand | der Angegriffene | G | rechter Stick ← → |

- Erst greift der Angreifer zu. Sitzt der Griff, füllt sich die Anzeige. Ist sie voll, klopft der Gegner sichtbar ab.
- Der Gegner wehrt sich wie bisher: Leertaste bremst, wiederholt G drücken löst den Griff.
- Alle Griffe außer dem Choke vom Rücken sitzen seltener als der Choke vom Rücken, ziehen aber schneller zu. Auch die Gegenwehr
  wirkt um denselben Faktor stärker. Geht der Griff daneben oder wird er gelöst, ist der Angreifer 0,6 bis 1,1 s aus dem Gleichgewicht. In der Zeit kann der andere weg.
- Wer sich hektisch mit G aus der Side Control in die Guard befreit, startet nicht aus Versehen eine Guillotine.
- **Guillotine im Stand:** G drücken, während sein Takedown kommt, oder besser erst nach dem eigenen Sprawl, wenn er
  hängen bleibt (Hinweis „HIS NECK IS OPEN!“). Klappt es, sitzt der Arm um den Hals, beide fallen in die Guard und der Griff
  ist sofort zu. Klappt es nicht, kommt der Takedown durch oder der andere löst sich. Sie kostet 6 Ausdauer.
- Nach einer Guillotine oder Triangle steht der Sieger auf, der Verlierer bleibt auf den Knien.

| Griff | Chance zum Zugreifen | Tempo | Dauer des Zugreifens |
|---|---|---|---|
| Rear-Naked Choke | normal | x 1,0 | x 1,0 |
| Americana | -15 Punkte | x 1,3 | x 1,4 |
| Arm Triangle | -10 Punkte | x 1,15 | x 1,4 |
| Guillotine | -15 Punkte | x 1,25 | x 1,4 |
| Armbar | -20 Punkte | x 1,6 | x 2,2 |
| Triangle | -15 Punkte | x 1,15 | x 2,0 |
| Beinhebel | -20 Punkte | x 1,45 | x 2,15 |
| Guillotine im Stand | -40 Punkte im Schuss, -10 nach dem Sprawl | x 1,25 | sofort, dann 1,25 s Fallen |

Alle Zahlen sind Annahmen und stehen in `scripts/combat/grapple_data.gd` (`SUBS`, `MORE_SUBS`, `NECK_…`), die Regeln in
`scripts/combat/grapple_system.gd`, Tests in `tests/test_submissions.gd`
und `tests/test_submission_moves.gd`.

## KI

Der BJJ-Kämpfer sucht alle Griffe, der Ringer selten und ohne Triangle und Beinhebel, der Striker gar nicht (er verteidigt nur). Die KI
deckt sich, wenn sie das Zugreifen sieht, und löst Griffe wie bisher: je nach Schwierigkeit 3, 5 oder 7 Mal pro Sekunde.

## Bewegungen

`scripts/animation/submission_poses.gd`: für beide Kämpfer eine Haltung beim Zugreifen, im Griff und kurz vor
dem Abklopfen. Der Druck folgt der Anzeige, das Bild bewegt sich also bis zum Ende. Die Tests prüfen mit drei
Paarungen, jeweils mit und ohne Gegenwehr, dass nichts springt, der Griff anliegt und die Körper nicht ineinander stecken.

Bei Americana, Arm Triangle und Guillotine bleibt die Bodenposition gleich. Bei den neueren Griffen legen sich beide um.
Ihre Haltungen stehen in `scripts/animation/submission_keys.gd`:

- **Armbar:** Der Angreifer hockt sich neben die Schulter, schwingt das Bein über den Kopf und lässt sich zurückfallen,
  bis er quer liegt. Der Arm ist zwischen seinen Beinen gestreckt.
- **Triangle:** Die Hüfte kommt hoch, ein Unterschenkel legt sich über den Nacken, das andere Bein schließt darüber ab.
- **Beinhebel:** Der Obere setzt sich zurück, klemmt den Fuß unter die Achsel und fasst unter dem Knöchel durch.
- **Guillotine im Stand:** Arm um den Hals, hinsetzen, nach hinten in die Guard ziehen (`GrapplePoses._pull_down`).

Nach dem Abklopfen löst der Sieger erst die Beine und steht 0,7 s später auf als sonst. Der Verlierer stellt nach einem
Beinhebel die Füße auf die Matte.

Lässt einer los oder wird er gelöst, darf ihn das Nächste (Herausdrehen, Gong) nicht herumreißen: 0,9 s lang bewegen sich
Knie, Füße, Ellbogen und Hände höchstens 7,5 cm pro Bild und schwingen um das Gelenk statt hindurch
(`SubmissionPoses.leaving`, `FighterAnimator._ease_limbs`). Beim Aufstehen aus der Rückenlage setzt er sich erst auf und
dreht sich danach zum anderen. Bilder: `tools/qa/qa_closeup.gd` mit `--case=sub_mount:armbar:break` und `:bell`.

## Tempo des Duells

Nach dem Zuschnappen bleibt 1 s zum Reagieren, dann wird das Duell immer schneller, bis zum Dreifachen nach 5 s
(`SUB_PACE_…` in `grapple_data.gd`). Das gilt für alles zugleich: den Fortschritt, die Wirkung jedes Gegendrucks und die
Ausdauer, die beide zahlen. So fällt die Entscheidung in 4 bis 8 s, ohne dass eine Seite stärker wird. Wer sich gar nicht
wehrt, klopft bei den ersten Griffen nach gut 3 s ab.

Gemessen in 648 ganzen Kämpfen KI gegen KI (`tests/balance_report.gd`, ai=24, seed=150000), vorher → jetzt: vom Zuschnappen
bis zum Abklopfen im Schnitt 14,8 → 6,8 s, zwischen 4 und 8 s liegen 3 → 86 % (Rest fast immer knapp darüber, höchstens 9,2 s).

| | Ende durch Aufgabe | Striker gewinnt | Wrestler gewinnt | BJJ gewinnt |
|---|---|---|---|---|
| Easy | 9 → 7 % | 85 → 85 % | 31 → 32 % | 33 → 32 % |
| Normal | 16 → 15 % | 54 → 56 % | 39 → 37 % | 57 → 57 % |
| Hard | 12 → 12 % | 44 → 45 % | 58 → 52 % | 48 → 53 % |

## Messung der vier neuen Griffe

432 Kämpfe KI gegen KI, gleiche Startwerte, vorher (Stand mit PR 17, 19, 20, 21) → jetzt:

| | Ende durch Aufgabe | Siege des Ersten: Striker – Wrestler | Striker – BJJ | Wrestler – BJJ |
|---|---|---|---|---|
| Easy | 5 → 6 % | 98 → 98 % | 98 → 98 % | 77 → 69 % |
| Normal | 48 → 40 % | 33 → 33 % | 21 → 23 % | 46 → 58 % |
| Hard | 38 → 40 % | 50 → 50 % | 54 → 54 % | 58 → 54 % |

Alle Unterschiede liegen innerhalb der Schwankung von etwa ±14 Punkten.

| je 100 Kämpfe | Normal: versucht | sitzt | abgeklopft | Hard: versucht | sitzt | abgeklopft |
|---|---|---|---|---|---|---|
| Armbar | 4,2 | 3,5 | 2,8 (nach 8,7 s) | 1,4 | 0 | 0 |
| Triangle | 4,9 | 2,8 | 0 | 2,1 | 0,7 | 0 |
| Beinhebel | 6,2 | 4,9 | 3,5 (nach 10,7 s) | 4,9 | 2,8 | 0,7 |
| Guillotine im Stand | – | 3,5 | 0 | – | 9,7 | 2,1 (nach 11,9 s) |

Bei der Guillotine im Stand zählt die Messung nur die gelungenen Griffe.

Noch einmal zusammen mit allen offenen KI-Änderungen (PRs 14, 16, 18 und Ellbogen im Clinch), je 432 ganze Kämpfe über
drei Runden (`tests/balance_report.gd`, ai=16, seed=80000), ohne → mit den vier Griffen:

| | Ende durch Aufgabe | Striker gewinnt | Wrestler gewinnt | BJJ gewinnt |
|---|---|---|---|---|
| Easy | 12 → 12 % | 73 → 73 % | 34 → 34 % | 42 → 42 % |
| Normal | 10 → 17 % | 62 → 54 % | 38 → 38 % | 49 → 59 % |
| Hard | 13 → 14 % | 31 → 33 % | 72 → 64 % | 47 → 53 % |

Der BJJ-Kämpfer wird auf Normal und Hard eher etwas stärker. Bei 64 Kämpfen je Wert liegt das noch in der Schwankung
(etwa ±17 Punkte).

## Messung der ersten drei Griffe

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
- **Kimura**: braucht eine gedrehte Seitenlage.
- Ein Duell in Stufen (Griff, Druck, fast durch), in dem beide lenken.

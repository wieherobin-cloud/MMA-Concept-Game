# Clinch mit Käfigdruck

Ziel: Der Clinch soll ein eigenes Spiel sein und nicht nur der Weg zum Takedown
(Punkt 3 in [`playtest_undisputed3.md`](playtest_undisputed3.md)).

## So spielt es sich

| Aktion | Tastatur | Controller |
|---|---|---|
| Gegner schieben, an den Käfig drücken | Laufrichtung halten | linker Stick |
| Am Käfig herausdrehen / im freien Clinch den besseren Griff holen | G (+ A oder D) | rechter Stick ← → |
| Drehung des Gegners abwehren | Leertaste + angezeigte Richtung | R2 + Stick |
| Schlag, Knie, Beinfeger, Lösen | J, M, F, E (wie bisher) | □, ○, Stick ↓, Stick ↑ |
| Ellbogen | H | R1 + □ |

- Beide können schieben. Es zählen Ringen, Griff und Ausdauer. Drücken beide gleich stark, steht das Paar.
- Mit dem Rücken am Zaun ist man festgehalten, solange der andere drückt. Lässt er nach, kann man sich herausschieben.
- Wer drückt: Schläge x 1,2, Beinfeger +12 Punkte. Wer am Zaun steht: Schläge x 0,85, Beinfeger -20 Punkte,
  Lösen -20 Punkte, und er verliert mehr Ausdauer. Unter 25 Ausdauer nimmt das Anlehnen nichts mehr weg.
- Gelingt die Drehung, steht der andere am Zaun, und der Dreher hat den besseren Griff. Sie kündigt sich an
  und lässt sich wie die Übergänge am Boden abwehren.
- Der Ringrichter trennt nach 12 s ohne sauberen Treffer, Drehung oder neuen Käfigdruck, spätestens 30 s nach Beginn oder dem letzten Griffwechsel.
- Die gehaltene Richtung bleibt gleich, auch wenn die Kamera um das Paar schwenkt.

Alle Zahlen sind Annahmen und stehen in `scripts/combat/grapple_data.gd`, die Regeln in
`scripts/combat/grapple_system.gd` (`_move_clinch`), Tests in `tests/test_clinch_cage.gd`.

## KI

Der Ringer sucht den Käfig am stärksten, der BJJ-Kämpfer etwas weniger, der Striker will nur weg. Steht der
Gegner schon nah am Zaun, gehen Ringer und BJJ-Kämpfer öfter in den Clinch. Easy drückt selten, Hard ständig.
Welche Schläge sie im Clinch wählt und die neueste Messung: [`ki_clinch.md`](ki_clinch.md).

## Messung: 288 Kämpfe KI gegen KI, je 32 pro Zeile, gleiche Startwerte

| | Clinch-Dauer (s) vorher → jetzt | Anteil am Käfig | Siege des Ersten vorher → jetzt |
|---|---|---|---|
| Easy Striker – Wrestler | 3,6 → 3,2 | 8 % | 100 → 100 % |
| Easy Striker – BJJ | 2,7 → 2,4 | 0 % | 100 → 100 % |
| Easy Wrestler – BJJ | 3,3 → 3,9 | 18 % | 78 → 81 % |
| Normal Striker – Wrestler | 1,6 → 5,6 | 7 % | 22 → 41 % |
| Normal Striker – BJJ | 2,2 → 2,8 | 11 % | 38 → 19 % |
| Normal Wrestler – BJJ | 2,8 → 9,2 | 61 % | 59 → 44 % |
| Hard Striker – Wrestler | kein Clinch → 5,9 | 33 % | 66 → 44 % |
| Hard Striker – BJJ | 1,6 → 4,2 | 33 % | 75 → 44 % |
| Hard Wrestler – BJJ | 1,9 → 7,7 | 29 % | 53 → 50 % |

Beide Spalten sind mit der Korrektur der Trefferzonen aus #9 gemessen. Bei 32 Kämpfen schwankt eine Siegquote
um etwa ±17 Punkte, ein Unterschied zwischen zwei Quoten um etwa ±24. Gesichert wirkt nur, dass der Striker auf
Hard gegen BJJ schlechter dasteht. Das gehört in die KI-Balance.

```
godot --headless --path godot --script res://tests/clinch_report.gd -- fights=16
xvfb-run -a godot --rendering-method gl_compatibility --fixed-fps 60 --path godot res://tools/qa/qa_clinch.tscn -- --nomenu --story=turn --shots=226,236,247
```

## Bewegungen zu zweit

Alles liegt in `scripts/animation/clinch_poses.gd` (Klasse `ClinchPoses`), selbst gebaut und ohne fertige Clips.

- **Am Zaun:** Eigene Haltungen für den, der drückt, und für den, der mit dem Rücken am Zaun lehnt, je für den
  besseren und den schwächeren Griff. Sie blenden nach dem Abstand zum Zaun ein, ein Fuß nach dem anderen.
- **Griffe:** Eine Hand hält ein Körperteil des Gegners (Nacken, Rücken, Hüfte, Oberarm) so, wie er zuletzt
  gezeichnet wurde. Die Hände bleiben also dran, wenn sich beide bewegen.
- **Herausdrehen:** Der Dreher schiebt die Hüfte raus, setzt den Fuß um und dreht vor. Der andere wird
  aufgerichtet, mitgezogen und prallt mit dem Rücken an den Zaun. Die Drehung beginnt und endet jetzt weich,
  sie dauert so lange wie vorher (`GrappleData.swing_way`).
- **Griffwechsel:** Erst kommt der eine Arm innen durch, dann der andere. Wird er abgewehrt, gehen die Hände zurück.
- **Ellbogen** (`c_elbow`, Taste H, Controller R1 + □): 6 Schaden gegen 4,5 beim kurzen Schlag, aber 0,26 s statt
  0,15 s bis zum Treffer. Mit dem Zaun im Rücken kommt er von oben. Die KI benutzt ihn auch, siehe [`ki_clinch.md`](ki_clinch.md).
  Wer am Zaun drückt, trifft 1,2-mal so hart und kann damit K.o. schlagen (ab 7 Schaden): ausgeruht der
  Striker mit 7,5 bis 7,6, der Ringer knapp mit 7,0, der BJJ-Kämpfer mit höchstens 6,9 nicht. Ohne Zaun und
  aus der gedrückten Lage reicht es nie.
- **Zaun:** Kein Körperteil geht durch den Zaun, und der Rücken liegt an, egal wer gegen wen kämpft (`fence`).

Nachmessen: `tests/test_anim_clinch.gd`, Sprünge mit `tools/qa/qa_pops.gd -- --only=cage_,grip_,clinch_`, Bilder:

```
xvfb-run -a godot --rendering-method gl_compatibility --path godot --script res://tools/qa/qa_closeup.gd -- --case=cage_control_left_press --at=150,185,195,205,225 --view=pair_s,pair_t
```

Die Szenen heißen `cage_<Griff von Rot>_<Ablauf>`, `grip_left`, `grip_right` und `clinch_<Griff>_elbow`
(`tools/qa/pop_scenes.gd`, `CAGE_PLAYS`).

## Offen

Ein eigener Beinangriff am Zaun fehlt noch. Einfach und doppelt unterhaken sind nur Haltungen, keine Positionen
mit eigenen Regeln.

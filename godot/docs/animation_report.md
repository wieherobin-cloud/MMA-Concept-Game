# Detailreport: Animation, Stand, Schläge, Physik, Boden

Stand: eingefrorene Kopie der Arbeitsfassung vom **28.12.2026, 18:02** (Branch `claude/godot-port`, nicht
eingecheckt). An den Schlaganimationen wurde an dem Tag noch gearbeitet: Vor jeder Korrektur kurz prüfen, ob der
Punkt noch besteht. Zeilennummern gelten für diese Kopie. Am Spiel wurde nichts geändert.
Ergänzt `playtest_undisputed3.md` (35 Punkte aus Spielersicht).

> **Nachtrag 29.12.2026, behoben:** Nr. 1 (Arm klappt um), Nr. 3 (Sprung beim Nachsetzen), Nr. 4 (Knie beim Drehtritt),
> der Faust-Sprung beim kurzen Schlag im Clinch und die Tiefe des Frontkicks. `tests/test_anim_pops.gd` misst die vier
> Sprünge bei jedem Testlauf, `tools/qa/qa_pops.gd` gibt die ganze Tabelle aus.
> **Danach auch behoben:** Der Ellbogenschlag springt nicht mehr (größte Bewegung in einem Bild 23 statt 36 cm, Drehung
> des Arms 26° statt 72°). `test_volumes_follow_the_rendered_body` ist mit unveränderten Grenzen grün: Die Trefferzonen
> beugen den Rumpf jetzt mit, statt ihn zu verschieben, und das Taumeln läuft in Bild und Simulation nach derselben Uhr.
> Wer auf Knien oder allen Vieren ist, wird beim Nachsetzen absichtlich umgeworfen (Kopf bis 11 cm pro Bild).

## 0. Methode und Grenzen

- Echte Simulation mit 60 Schritten pro Sekunde, ein Bild pro Schritt, drei nahe Kameras (Seite, vorn, hinten),
  Körperkollision an. 81 Szenen, 12.045 gemessene Bilder.
- Pro Bild gemessen: Hände, Ellbogen, Schultern, Hüfte, Knie, Knöchel, Zehen, Kopf, Durchdringung der Körper.
- **Gemessen** = Zahl aus der Messung. **Bewiesen** = Ursache durch Gegenprobe oder Protokoll belegt.
  **Code** = aus dem Code gelesen. **Eindruck** = Urteil beim Ansehen der Bilder.
- Tempo der Schläge gilt für das Spiel, nicht für echte Kämpfer. Zielwerte unten sind Vorschläge.
- Angesehen habe ich eine Auswahl der Bildbögen, vor allem die Seitenansicht; die Messung deckt alle Szenen ab.
- **Nicht geprüft:** Hit-Stop, Zeitlupe, Ton, Kamera im Kampf, Gefühl am Controller, Käfigkontakt. Striker und
  Wrestler sind am häufigsten vertreten, BJJ nur in Stichproben.
- Taste jeweils in Bild 30. 1 Bild = 1/60 s.

## 1. Die wichtigsten Punkte

| Nr. | Problem | Beleg | Ursache | Aufwand |
|---|---|---|---|---|
| 1 | Handschuh und Arm klappen in einem Bild um 180° um | gemessen, bewiesen | Vorzeichenfehler in der Arm-IK | sehr klein |
| 2 | Superman: Standfuß gleitet 146 cm, Zehen 11,5 cm unter der Matte, kein Sprung | gemessen | Wurzel fährt, Körper springt nicht | mittel |
| 3 | Nachsetzen am Boden: der Liegende springt 52 cm in einem Bild | gemessen, Code | gemeinsamer Anker in der Mitte | klein |
| 4 | Drehtritt: Knie springt 35 + 25 cm in zwei Bildern | gemessen, bewiesen | Kniepol kreuzt die Beinachse | klein |
| 5 | Treffer schieben den Gegner nicht (0,2–1,5 cm bei Fäusten) | gemessen, Code | Rückstoß wird sofort weggebremst | klein |
| 6 | Schläge am Boden: Kopf bewegt sich 0,2–1,7 cm | gemessen | Reaktion fehlt oder ist unsichtbar klein | mittel |
| 7 | Alle KOs fallen gleich, die ersten 5–10 Bilder passiert fast nichts | gemessen, Eindruck | eine Fallkurve, nur die Seite variiert | groß |
| 8 | Standfuß gleitet bei Kicks 31–45 cm | gemessen, Code | Fuß wird flach verschoben statt gesetzt | mittel |
| 9 | Ruhehaltung, Lage am Boden und Clinch wirken eingefroren | gemessen, Eindruck | sehr kleine Ausschläge | mittel |
| 10 | Körper stecken am Boden und beim Trip 10–18 cm ineinander | gemessen | Kollision trennt nah nur die Köpfe | groß |

Empfohlene Reihenfolge: 1, 4, 3, 5 (klein, sofort sichtbar), dann 2, 8, 6, dann 7, 9, 10.

## 2. Handschuh und Arm klappen um (Nr. 1)

- **Gemessen:** Beim Striker drehen sich Oberarm, Unterarm und Hand in einem Bild um 180° um die eigene Achse.
  Ruhehaltung Bild 95 und 103, Gehen Bild 28, Kombination Bild 46, 63, 96, Kopfkick Bild 31, 34, 41 (auch die
  hintere Hand). Beim Wrestler und BJJ kam es in der Ruhehaltung nicht vor.
- **Sichtbar als:** Der Führhand-Handschuh zeigt plötzlich die Innenseite statt den Rücken.
- **Bewiesen:** `fighter_rig.gd:392` `var p := _ortho(v, a)`. `p` ist rechnerisch `cos_a * (v*cos_a - u*sin_a)`,
  normalisiert. Wechselt `cos_a` das Vorzeichen, dreht `p` um. Das passiert, wenn die Hand so nah an der Schulter
  ist, dass der Oberarm senkrecht zur Linie Schulter–Hand steht, also genau in der engen Deckung.
- **Lösung:** `var p := v * cos_a - u * sin_a`. Gegenprobe in der Kopie: 11 Sprünge in vier Szenen, danach 0.
- **Vorher prüfen:** Posen, die bisher in der umgedrehten Lage abgestimmt wurden (enge Deckung, Clinch, Boden),
  können danach anders gedrehte Unterarme zeigen; Beine laufen durch dieselbe Zeile. Handgelenk-Keys ansehen,
  Trefferzonen (`hurt_pose_bank`) neu backen und Tests laufen lassen. Das habe ich nicht getan.
- **Test dazu:** Drehung jedes Armknochens pro Bild unter 60° in Ruhe, Gehen, Deckung und jeder Kombination.

## 3. Schläge im Stand

Tempo in m/s am Schlagende; „Kette“ = Bilder vor dem Treffer, in denen Hüfte/Schulter am schnellsten drehen.

| Schlag | Treffer Bild | Spitze / bei Treffer | Kette Hüfte/Schulter | Fuß gleitet | Urteil |
|---|---|---|---|---|---|
| Jab | 37 | 9,6 / 8 | -3 / -3 | – | gut, Hüfte dreht nur 13° |
| Cross | 39 | 12,0 / 12,0 | -5 / -4 | – | **bester Schlag**, als Maßstab nehmen |
| Führhand-Haken | 41 | 7,4 / 5,0 | -4 / -4 | 5 cm | bremst vor dem Ziel |
| Schlaghand-Haken | 43 | 9,0 / 8,1 | -5 / -5 | – | gut |
| Uppercut | 41 | 12,2 / 8,5 | -4 / -4 | – | Ausholen schneller als der Schlag |
| Ellbogen | 40 | 13,5 / 9,4 | -4 / -4 | – | gut, bleibt danach am Hals hängen |
| Leg Kick | 45 | 14,5 / 14,1 | -4 / -5 | 31 cm | guter Schwung |
| Body Kick | 50 | 13,5 / 13,5 | -6 / -6 | 36 cm | Reaktion kommt spät |
| Kopfkick | 55 | 11,3 / 7,4 | -8 / -8 | 45 cm | trifft optisch 4 Bilder zu früh |
| Front Kick | 47 | 11 / 8 | -15 / -9 | 14 cm | Streckung ist langsamer als das Anziehen |
| Drehtritt | 58 | 10,2 / 10,2 | -13 / -26 | – | Knie springt danach |
| Superman | 49 (aus 1,7 m) | 14,0 / 12,3 | -3 / -3 | 146 cm | kein Sprung |

### 3.1 Gut, so lassen
- Fäuste sind genau in dem Bild auf der Haut, in dem der Treffer zählt.
- Cross: Hüfte -46°, Schulter -82°, hintere Ferse hoch, andere Hand am Kinn, zurück in Bild 52.
- Schlaghand-Haken und Ellbogen haben eine klare Drehung (Hüfte je -50°, Schulter -85° und -95°).
- Slip gegen Jab mit Cross als Konter funktioniert und zählt als Konter (12,3 Schaden).

### 3.2 Führhand-Haken
- **Gemessen:** Spitze in Bild 36 (7,4), fällt auf 3 in Bild 39, Treffer mit 5,0. Der Ellbogenwinkel von 91° stimmt.
  Beim geblockten Haken steht die Hand im gezählten Bild schon still (0,2; ein Bild vorher 10,8).
- **Lösung:** Stützpunkt zwischen Ausholen und Kontakt so legen, dass das Tempo bis zum Treffer steigt (Ziel: Spitze
  höchstens 1 Bild vor dem Treffer, mindestens 85 % davon beim Treffer). Führfuß auf dem Ballen drehen statt schieben.
  Stelle: `strike_poses.gd:401`.

### 3.3 Uppercut (`strike_poses.gd:484`)
- **Gemessen:** Hand fällt mit 12,2 m/s zur Hüfte, trifft mit 8,5. Unterarm danach 8,2 cm im Handschuh des Gegners.
- **Lösung:** Hand nur bis zum unteren Rippenbogen senken, Kraft aus gebeugten Knien und Hüfte holen, Spitze auf den
  Treffer legen. Die andere Hand bleibt am Kinn.

### 3.4 Kicks (`strike_poses.gd:651` `_roundhouse`, `:761`, `:820`)
- **Standfuß, Code:** Die Vorbereitung setzt den Führfuß auf eine neue Stelle, hebt ihn aber nur 1 cm. Er rutscht
  daher mit bis zu 4,7 cm pro Bild über die Matte.
  **Lösung:** kurzer Schritt mit 4–6 cm Fußhöhe, vor dem Anziehen des Knies aufgesetzt; danach nur noch Drehung auf
  dem Ballen. Ziel: Ballen bewegt sich nach dem Aufsetzen unter 3 cm.
- **Kopfkick, Stocker in Bild 48:** 10,4 → 3,1 → 10,0 m/s. Gegenprobe: Er bleibt auch ohne Körperkollision. Er kommt
  also **nicht** von der Kollision, sondern aus Bewegungskurve oder Kontaktanpassung. Er tritt bei 1,30 m auf, bei
  1,25 m nicht. **Lösung:** Knöcheltempo über Abstände 1,1–1,45 m in 5-cm-Schritten messen und Kurve glätten.
- **Kopfkick und Body Kick, Kontakt:** Der Fuß liegt 3–4 Bilder vor dem gezählten Treffer am Körper und wickelt sich
  dann um den Kopf. **Lösung:** Kontaktbild wie bei den Fäusten auf das Trefferbild legen und die Fläche auf
  Schienbein/Spann setzen. Nach Kontakt 2 Bilder halten, dann zurück.
- **Geblockter Kopfkick, Eindruck:** Der Fuß ragt in Bild 52–58 durch Deckung und Kopf hindurch. **Lösung:** Bei Block
  am Unterarm stoppen und abprallen, Deckung 4–6 cm mitnehmen.
- **Leg Kick, Reaktion:** Kopf bewegt sich erst 5 Bilder später, höchstens 13 cm. **Lösung:** Das getroffene Bein muss
  sofort nachgeben: Knie 8–12 cm nach innen in 3 Bildern, Fuß hebt kurz ab, dann stützen.
- **Front Kick:** Knie-Anziehen 11 m/s, Streckung 5. **Lösung:** Anziehen ruhiger, Streckung aus der Hüfte als
  schnellster Teil; Fuß nicht 7,9 cm in die Brust, sondern höchstens 2.
- **Drehtritt, bewiesen:** Der Kniepol läuft in Bild 67 fast durch die Linie Hüfte–Knöchel (Abstand nur 0,11 statt etwa
  1,0) und kippt auf die andere Seite. **Lösung:** `KNEE` + Bein-Pol im Schlüsselbild `fold` auf derselben Seite halten
  wie beim Treffer oder ein Zwischenbild einfügen; zusätzlich in `_solve_limb` die Polrichtung vom Vorbild halten, wenn
  der Rest kürzer als 0,3 ist. Test: Knie höchstens 14 cm pro Bild.
- **Drehtritt, Bild 33–38:** Pose steht fast. Schulter dreht zu früh (26 Bilder vor dem Treffer).

### 3.5 Superman (`strike_poses.gd:575`, Schub in `combat_system.gd:193`)
- **Gemessen:** Becken steigt nur 7 cm, Zehen bis 11,5 cm unter der Matte (Bild 42–56), Standfuß rutscht 12,7 cm pro
  Bild. Der Weg ist fast immer 0,8 m. Dadurch ist der Arm beim Treffer aus 1,5 m auf 54° gestaucht, aus 1,9 m
  gut gestreckt (143°).
- **Lösung:** (1) Absprung mit Körperbogen: Becken +18 bis 25 cm, beide Füße 6–10 Bilder in der Luft. (2) Schubweg aus
  dem Abstand berechnen: Ziel ist eine Armstreckung von 140–155°. (3) Unter 1,6 m einen Cross mit Schritt
  schlagen. (4) Zehen in dieser Pose auf Mattenhöhe begrenzen. (5) Landung vorn, Hände oben, klare Strafe beim Verfehlen.

### 3.6 Kombinationen und Körperschläge
- **Gemessen:** Jab–Cross–Führhand-Haken aus 1,05 m: Jab und Cross treffen, der Haken nicht. Der Abstand beträgt dann
  1,058 m, die Reichweite 1,06. Aus 0,98 m trifft er. Der Kopf des Gegners ist da schon nach hinten gegangen.
- **Lösung:** In einer Kombination einen halben Schritt nachgehen (10–15 cm), statt nur die Reichweite zu erhöhen.
- **Körper-Jab:** Ruck von 20 cm in Bild 39–42, Unterarme 7,8 cm ineinander. **Körper-Haken:** 9,3 cm Oberarm in
  Handschuh. **Lösung:** Schlagweg unter der gegnerischen Führhand durchlegen.
- Der Niveauwechsel beim Körper-Haken und das Einklappen des Gegners sehen gut aus (Eindruck).

## 4. Stand, Bewegung, Abwehr

- **Gut, gemessen:** Beim Gehen steht der Fuß fast fest (0,6–3,5 cm in 1,9 s). Drei Stile haben eigene Haltungen.
  90 % des Tempos nach 8–10 Bildern.
- **Ruhehaltung:** Fäuste bewegen sich in 4 s nur 1–3,6 cm, Kopf 0,8–2,6 cm. `fighter_animator.gd:1140` nutzt
  Ausschläge von 1–2 cm. **Lösung:** eigene kleine Handlungen alle 1,5–4 s statt mehr Zittern: Hand tastet 8–12 cm
  vor, Schulterfinte, Gewicht 4–6 cm von Fuß zu Fuß, halber Schritt, Kinn senken. Je Stil anderer Rhythmus.
  Muss bei Eingabe sofort abbrechen und darf Trefferzonen nicht verändern.
- **Gehen:** Oberkörper und Deckung sind starr, „schnell“ ist nur der gleiche Schritt schneller (Eindruck).
  **Lösung:** Schulter dreht 3–5° gegen die Hüfte, Hände federn 1–2 cm nach, schneller Schritt mit Abstoß hinten,
  15–20 cm größerer Schrittlänge und tieferem Start. Hinteren Fuß etwas höher heben.
- **Ausweichen, gemessen:** voll erreicht in 4 Bildern, dann 16 Bilder Stillstand, zurück bis Bild 57. Werte in
  `evade_system.gd:17-19`. **Lösung:** Dauer behalten, aber im Halten weiter bewegen: Slip rollt 3–5 cm weiter, Ducken
  federt in den Knien, hinten hinaus Gewicht schon auf der Konterseite. Hände bleiben am Kinn (beim Ducken sinken sie
  darunter). Ducken aus Knie und Hüfte, Oberkörper 15–25° vor.
- **Deckung:** nach 5 Bildern oben, danach unbewegt. Geblockter Cross: Kopf bewegt sich erst nach 6 Bildern, höchstens
  5 cm; Haken gleich; Kopfkick 10 cm. Die Reaktion ist da (`hit_reactions.gd:470`), aber klein und spät.
  **Lösung:** erster Ausschlag in 1–2 Bildern, Handschuhe 3–5 cm ans Gesicht, schwere Schläge 8–12 cm Rutscher,
  Unterarm auf der getroffenen Seite sichtbar stärker. Der Code begrenzt den Anstieg bewusst auf 0,1 s
  (Test `test_block_absorbs_the_impact`): Test mit anpassen.
- **Müde:** bei Ausdauer 0 kaum messbarer Unterschied zur Ruhehaltung. **Lösung:** Hände 6–10 cm tiefer, Atmung doppelt
  so stark, Mund offen, langsameres Zurückziehen, schwerer Schritt.
- **Angeschlagen:** Hände tiefer und Knie weich, aber Füße stehen. **Lösung:** ein bis zwei echte Ausgleichsschritte
  direkt nach dem Treffer, danach verspätete Korrekturen.
- **Humpeln:** Fuß rutscht 36 cm in 130 Bildern, als Humpeln kaum zu erkennen (`fighter_animator.gd:1567` ändert nur
  Neigung und Ferse). **Lösung:** im Schrittplan: Standzeit auf dem verletzten Bein 30–40 % kürzer, kurzer Schritt,
  Körper kippt über das gesunde Bein.

## 5. Physik und Trefferwirkung

- **Rückstoß, gemessen:** Fäuste schieben 0,2–1,5 cm, Body Kick 1,6, Kopfkick 4,2, Superman 6,9, Front Kick 11,5,
  Drehtritt 20,1 cm in 30 Bildern.
- **Ursache, Code:** `combat_system.gd:418` gibt höchstens etwa 1 m/s mal Stärke, gebremst wird mit 10 m/s²
  (`fighter_movement.gd:18`). Weg = v² / 20, also bei 1 m/s nur 5 cm und bei 0,4 m/s 0,8 cm.
- **Lösung:** nach einem Treffer 0,15–0,25 s lang schwächer bremsen (3–4 m/s²) und den Fuß dazu einen Schritt planen
  lassen. Ziele: Jab 2–3 cm, Cross 8, Haken 10, Body Kick 15–20, Kopfkick 20. **Achtung:** Das ändert Abstände in
  Kombinationen, daher zusammen mit 3.6 machen und Kombinationen neu testen.
- **Reaktion, gemessen:** Kopf bewegt sich 1–2 Bilder nach Kopftreffern (gut), Becken nach 3–4. Jab 7 cm, Cross 22,
  Haken 20–21, Uppercut 24, Kopfkick 34. Bei Körper- und Beintreffern erst nach 5 Bildern (zu spät).
- **Lösung:** Bei Körper- und Beintreffern den getroffenen Punkt sofort bewegen (Rippen 3–5 cm in 1–2 Bildern),
  die Schmerzreaktion darf danach kommen.
- **Unterschiede:** Cross, Haken und Ellbogen liegen fast gleichauf (20–22 cm). **Lösung:** nicht nur größer, sondern
  anders: Cross nach hinten, Haken als Drehung des Kinns, Uppercut nach oben, Kick kippt den ganzen Körper.
- **Durchdringung im Stand:** meist gut, Ausreißer Uppercut 8,2, Körper-Haken 9,3, Superman 10–11 cm danach.

## 6. Niederschlag, KO, Aufstehen, Jubel

- **Gemessen:** Nach Kopftreffern bleibt der Kopf 5 Bilder fast auf Höhe, das Becken ist nach 28–30 Bildern unten, der
  Kopf nach 40 (KO) oder 50 (Niederschlag). Höchstes Falltempo 2,3 (Niederschlag) und 3,9–4,1 m/s (KO).
- **Gemessen:** Haken, Kopfkick und Uppercut haben beim KO praktisch dieselbe Höhenkurve.
- **Code:** `down_poses.gd:946-983` wählt nach Trefferzone und KO. Kopftreffer nach hinten nutzen eine Pose, nur
  `_fall_side` ändert sich. Schlagart und Stärke kommen nicht vor.
- **Eindruck:** Er setzt sich kontrolliert hin und legt sich ab. Beim KO strecken sich danach beide Arme nach oben.
  Der Beinniederschlag wirkt wie Hinknien.
- **Lösung KO:** Körperspannung in 2–3 Bildern weg, Kopf und Knie zuerst, Becken nach 18–22 Bildern unten, Kopf schlägt
  mit einem kleinen Nachfedern auf. Mindestens vier Fälle: **steif nach hinten** (Cross), **Drehfall zur Seite** (Haken),
  **in sich zusammen** (Uppercut), **seitlich umgeworfen** (Kopfkick). Auswahl aus Schlagart, Seite und Stärke;
  dazu die Bewegung beim Treffer übernehmen (wer vorläuft, fällt nach vorn).
- **Lösung Niederschlag:** eine Hand fängt sofort ab, Blick bleibt am Gegner, danach Deckung aus der Rückenlage.
- **Liegen:** Bild 96–224 bewegungslos. **Lösung:** Atmen, Kopf heben, Beine anziehen, Füße Richtung Gegner,
  Arme schützen; bei KO dagegen wirklich ruhig.
- **Gut:** Körperniederschlag (Einklappen, Knie, Hand, Seite) und Aufstehen über Ellbogen/Hand oder alle Viere.
  Beim Körperniederschlag liegt der Handschuh im Fuß des Siegers.
- **Sieger:** steht nach dem KO etwa 1 s still (Kopf 1,6 cm), hebt dann langsam die Arme, kniet mit starren Armen
  dicht am Gegner. **Lösung:** erst ein Schritt mit Schlagbereitschaft, dann abdrehen, 1–2 m weggehen, Jubel im Gehen,
  drei bis vier Varianten je Stil. Mindestabstand 0,8 m zum Liegenden.

## 7. Clinch und Takedown

- **Takedown:** Schuss ist lesbar, dann von Bild 42–56 Stillstand in der Umklammerung. In Bild 60–70 drückt sich der
  Angreifer mit langen Armen wieder weg, danach „sitzt“ der Gegner etwa 10 Bilder in der Luft (Eindruck). Der Kopf
  bremst beim Aufprall in einem Bild von 16 auf 1 cm (gemessen).
  **Lösung:** Kontakt = Bewegung geht weiter: Kopf an die Seite, Hände hinter die Knie, Schritt durch, Becken des
  Gegners in 12–16 Bildern auf die Matte. Schultern zuerst, Kopf 2–3 Bilder später mit Nachfedern.
- **Sprawl:** gut, Hüfte geht zurück, Gewicht auf den Rücken. Am Ende steht der Verteidiger durch den Kopf des
  Angreifers hindurch auf (bis 12 cm). **Lösung:** beim Lösen einen halben Schritt zurück oder zur Seite.
- **Clinch:** Eintritt sauber, dann reglos; Kopf an Kopf. Knie trifft eher Oberschenkel/Hüfte als Bauch (Eindruck).
  Kurzer Schlag: Faust springt 25 cm in einem Bild (Bild 141). Brust und Handschuh 13 cm ineinander.
  **Lösung:** Übergang in den Schlag über 4–5 Bilder, Druck und Gegendruck mit kleinen Schritten, Griffkampf der
  Hände, Kniehöhe an Bauch oder Rippen des Gegners ausrichten.
- **Trip:** Körper laufen durcheinander (Oberarm in Brust 16,5 cm, 183 von 213 Bildern über 5 cm); der Gegner sitzt auf
  dem Schoß. **Lösung:** Bein außen einhaken, Oberkörper seitlich vorbei, gemeinsam über die Ferse kippen.
- **Nachsetzen, Code:** `grapple_system.gd:554-565` ruft `_enter_grapple` auf; `:1312` setzt den Anker in die Mitte
  beider Kämpfer. Der Liegende wird dadurch zum Anker gezogen (gemessen: ganzer Körper 52 cm in Bild 120).
  **Lösung:** Anker auf den Liegenden legen, der Angreifer legt den Weg zurück. Test: Liegender unter 3 cm pro Bild.

## 8. Boden

- **Durchdringung, gemessen (größter Wert; Bilder über 5 cm):** Guard 16 cm (190/225), Side Control 18 (164/213), Mount
  10 (133/243), Mount zu Half Guard 16 (119/153), Aufstehen 15 (60/153), Sweep 17 (153/153), Back 7 (388/453).
  Der Kollisionscode trennt unter 0,75 m Abstand nur die Köpfe (`body_collision.gd:200`).
  Ein Teil davon ist normaler Druck von Fleisch auf Fleisch; über 8 cm sieht man es.
  **Lösung:** zuerst die Haltungen und Zwischenposen einzeln entwirren, danach eine weiche Trennung für Oberschenkel,
  Becken und Brust mit 5–6 cm erlaubter Tiefe. Die Kollision allein pauschal einschalten würde Posen zerreißen.
- **Schläge am Boden:** Die Faust kommt an (18–20 cm bis Kopfmitte), aber der Kopf bewegt sich in 8 Bildern nur
  0,2–0,5 cm, bei Ellbogen 0,4–1,7. Der Untere schützt sich kaum.
  **Lösung:** Kopf dreht 15–30° mit dem Schlag und prallt an der Matte ab, Schultern folgen; Untere deckt danach
  2–3 Schläge lang, dreht sich weg oder klammert. Faust beim Ausholen 20–30 cm höher und mit Oberkörper schlagen.
- **Guard, Eindruck:** Beine liegen fast gestreckt am Rücken hoch, halten nichts. **Lösung:** Knie an die Rippen,
  Knöchel hinter dem Kreuz verschränkt, Hände kontrollieren Handgelenk oder Kopf.
- **Side Control:** von der Seite gut lesbar, aber Beine im weiten Spagat und reglos. **Lösung:** ein Knie an der Hüfte,
  anderes Bein nach hinten, Brust drückt schräg auf Brust.
- **Mount:** beste Bodenhaltung. Der Wechsel zum Rücken ist gut lesbar.
- **Back und Choke:** Griff ist klar. Danach über 350 Bilder fast nur kleine Handbewegungen. **Lösung:** drei Stufen
  (Hand am Kinn, Arm drunter, Zug nach hinten), Verteidiger zieht am Arm, Beine strampeln, Klopfen klar sichtbar.
- **Mount-Ausbruch:** Oberes Bein geht in Bild 64–88 durch den Unteren, der Obere reagiert kaum. **Sweep:** Der Obere
  bleibt passiv. **Aufstehen:** technisch schön, aber der Obere schaut nur zu.
  **Lösung:** In jeder Bewegung braucht der andere eine eigene Antwort: Gleichgewicht verlieren, Hand aufsetzen,
  Hüfte senken, Bein greifen. Bei misslungenen Versuchen muss man sehen, warum sie scheitern.
- **Haltung ohne Eingabe:** steht still. **Lösung:** gemeinsamer Atem und Druck beider Körper, 2–4 cm Gewicht, alle
  1–2 s ein Griffwechsel, abhängig davon, wer gerade gewinnt.

## 9. Prüfwerte für Tests

| Messung | Ziel |
|---|---|
| Drehung eines Armknochens pro Bild, außer Schlag | unter 60° |
| Knie, Bewegung pro Bild | unter 14 cm |
| Sprung des ganzen Körpers beim Zustandswechsel | unter 3 cm |
| Standfuß gleitet je Schlag | unter 3 cm (Drehung erlaubt) |
| Zehen unter der Matte | unter 1 cm |
| Tempo beim Treffer im Verhältnis zur Spitze | mindestens 85 % |
| Sichtbarer Kontakt gegen gezählten Treffer | höchstens 1 Bild |
| Erste Bewegung am Trefferpunkt | in 1–2 Bildern |
| Durchdringung Stand / Boden | unter 3 / 6 cm |
| Stillstand außerhalb des KO | höchstens 0,5 s |
| Höhenkurven zweier KO-Arten | deutlich verschieden |

## 10. Reihenfolge für die Umsetzung

1. **Fehler:** Armdrehung (2), Drehtritt-Knie (3.4), Anker beim Nachsetzen (7), Faustsprung im Clinch (7).
2. **Bodenhaftung:** Standfuß bei Kicks, Superman, Humpeln.
3. **Wirkung:** Rückstoß mit Schritt, Reaktion am Trefferpunkt, Kopf am Boden, Block.
4. **Fälle:** vier KO-Arten, Niederschlag mit Abfangen, Sieger geht weg.
5. **Leben:** kleine Handlungen in Ruhe, Müdigkeit, Atmen und Griffkampf im Clinch und am Boden.
6. **Boden:** Haltungen entwirren, Antworten des anderen Kämpfers, Choke in Stufen.

Nach jedem Schritt: Tests, dieselben Szenen noch einmal aufnehmen und Zahlen vergleichen, dann selbst spielen.
Nie zwei Sitzungen gleichzeitig an `scripts/animation/*`.

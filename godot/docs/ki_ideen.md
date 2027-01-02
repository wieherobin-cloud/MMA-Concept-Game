# KI: Auswahl nach Situation und Kampfgedächtnis

Stand 29.12.2026. Baut auf der Balance aus `ki_balance.md` auf. Die drei Ideen stammen aus der Recherche
„Expertenwissen für das MMA-Spiel“ (Street Fighter 6, Killer Instinct, Shadow Fight 3). Behalten wurde nur, was die KI
messbar abwechslungsreicher macht.

| Idee | Ergebnis |
|---|---|
| Aktionen nach Situation | behalten |
| Verblassendes Kampfgedächtnis | behalten |
| Druckwert (angeschlagen, müde, am Käfig: mehr Fehler) | gemessen und wieder entfernt: keine zusätzliche Abwechslung |

## Was die KI jetzt tut

Code: `scripts/ai/ai_mind.gd`. Wie stark sie danach geht, steht je Stufe in `ai_styles.gd` als `wits` (0,4 / 0,8 / 1,0).
Die Kombinationen und die Stile der Kämpfer sind dieselben, nur ihre Gewichte ändern sich.

**Situation**
- Gegner am Käfig: längere Kombinationen, Haken und Aufwärtshaken.
- Gegner mit hoher Deckung: Körper und Beine statt einzelner Schläge zum Kopf.
- Bein oder Körper schon verletzt: öfter dorthin.
- Gegner müde: länger dranbleiben. Selbst müde: kurz und ohne viele Tritte.
- Selbst am Käfig: Front Kick, um Platz zu schaffen.
- Im Rückstand schwere Schläge, in Führung leichte.

**Gedächtnis**
- Was trifft, kommt öfter. Was geblockt wird oder danebengeht, seltener (halb vergessen nach 40 s).
- Dieselbe Kombination kommt nicht gleich noch einmal (12 s).
- Sie erkennt Gewohnheiten des Spielers, auch Jab und Cross im Wechsel, und auch ständige Takedown-Versuche (15 s). Dann
  deckt sie öfter und weicht öfter aus. Wer abwechselt, wird nicht gelesen.
- Über die Rundenpause bleibt ein Teil im Kopf, in einem neuen Kampf ist alles vergessen.

## Vorher und nachher

72 KI-Kämpfe je Stufe über drei Runden, Startwerte ab 20000 (beim Abstimmen nicht benutzt). Vorher = beide Teile
abgeschaltet, das ergibt für dieselben Startwerte dieselben Kämpfe wie der Stand vor dieser Änderung.

| | Easy | Normal | Hard |
|---|---|---|---|
| Anteil Jab und Cross, Striker | 70 → 64 % | 62 → 54 % | 61 → 52 % |
| Anteil Jab und Cross, BJJ | 68 → 63 % | 63 → 57 % | 66 → 57 % |
| Anteil Jab und Cross, Ringer | 39 → 39 % | 39 → 37 % | 39 → 35 % |
| Derselbe Angriff zweimal nacheinander, Striker | 20 → 14 % | 12 → 8 % | 11 → 9 % |
| dasselbe, BJJ | 18 → 15 % | 12 → 9 % | 13 → 10 % |
| dasselbe, Ringer | 8 → 9 % | 8 → 9 % | 9 → 10 % |
| Verschiedene Angriffe unter den ersten 12, Striker | 4,5 → 5,3 | 5,7 → 6,7 | 6,3 → 6,8 |
| dasselbe, BJJ | 5,0 → 5,3 | 6,2 → 6,2 | 5,7 → 6,3 |
| Wie stark die Schlagwahl von der Situation abhängt, alle drei zusammen (1/1000 Bit) | 2 → 18 | 30 → 39 | 20 → 102 |

Der Ringer war schon vorher abwechslungsreich, bei ihm ändert sich wenig. Einzelne Werte der letzten Zeile schwanken stark;
klar ist der Unterschied nur auf Hard.

Spieler-Skripte mit einer festen Gewohnheit (60 Kämpfe je Zahl), Anteil ihrer Schläge, der sauber trifft:

| | Normal | Hard |
|---|---|---|
| nur Jab | 43 → 33 % | 41 → 41 % |
| Jab und Cross im Wechsel | 49 → 38 % | 56 → 56 % |
| nur Lowkick | 47 → 47 % | 47 → 47 % |
| abwechselnd und aufmerksam („smart“) | 39 → 37 % | 49 → 48 % |

Auf Normal bestraft sie also Eintönigkeit und lässt Abwechslung in Ruhe. Auf Hard ist davon nichts zu messen.

Balance vor der Änderung an Hard weiter unten (90 KI-Kämpfe je Stufe, sonst 72 auf Easy und 24 auf Normal und Hard):

| | vorher | nachher |
|---|---|---|
| Kampflänge Normal / Hard | 303 / 301 s | 341 / 317 s |
| Ende in Runde 1, Normal / Hard | 30 / 28 % | 16 / 16 % |
| Siege Striker / Ringer / BJJ, Normal | 55 / 34 / 61 % | 50 / 38 / 62 % |
| Siege Striker / Ringer / BJJ, Hard | 50 / 55 / 45 % | 55 / 52 / 42 % |
| Anfänger-Skripte auf Easy (hammer / mash) | 74 / 76 % | 85 / 78 % |
| Aufmerksame Spieler-Skripte (Schnitt smart, react), Normal / Hard | 54 / 57 % | 54 / 60 % |
| Hard schlägt Normal (30 Kämpfe) | 68 % | 83 % |

Bei 60 bis 90 Kämpfen sind Unterschiede unter etwa 10 bis 15 Punkten Zufall, bei 24 Kämpfen unter etwa 28. Die Balance hat sich also nicht
nachweisbar verschoben.

## Der Druckwert

Er stieg bei Treffern, Müdigkeit und am Käfig. Gebaut waren falsche Auswahl, schlechteres Schätzen der Entfernung, späte
Abwehr und, wenn angeschlagen, wildes Zurückschlagen oder Klammern. Gemessen mit und ohne ihn (72 Kämpfe je Stufe): Vielfalt
und Situationsbezug gleich, angeschlagen deckte sie auf Easy in 85 statt 93 %, auf Normal in 83 statt 85 %, auf Hard in 81
statt 74 % der Fälle. Das ist zu wenig für noch einen Regler. Menschlichere Fehler könnte er trotzdem bringen, das müsste man
im Spiel beurteilen.

## Hard ist jetzt schwerer als Normal

**Ursache:** Auf Hard schlug und konterte die KI viel, war dadurch die halbe Zeit außer Atem (unter 25 Ausdauer) und nahm dann
Treffer mit hängenden Händen.

**Änderung, nur auf Hard** (`ai_styles.gd`, Beschreibung der Felder dort):
- Sie holt früher Luft (`reserve_up`) und kürzt müde ihre Kombinationen auf zwei, dann einen Schlag (`short_from`).
- Sie greift seltener von sich aus an (`aggression`), nur der Striker nicht. Er kämpft dafür aus größerem Abstand (`outside_hard`).
- Der BJJ-Kämpfer sucht öfter Clinch und Takedown (`grapple_hard`). Ringer und BJJ tun das zusätzlich gegen jeden, der immer
  gleich boxt (`exploit`).

Easy und Normal sind unverändert: Bei gleichen Startwerten laufen je 27 Kämpfe exakt gleich ab.

72 Kämpfe je Zahl, Startwerte ab 60000 (beim Abstimmen nicht benutzt), mit den Regelkorrekturen aus PR 19. Vorher = derselbe
Stand ohne diese Änderung. Siege der Spieler-Skripte:

| Spielweise | Hard vorher | Hard jetzt | Normal zum Vergleich |
|---|---|---|---|
| aufmerksam und abwechslungsreich („smart“) | 72 % | 44 % | 54 % |
| wartet und kontert („react“) | 50 % | 18 % | 53 % |
| Jab und Cross im Wechsel | 29 % | 17 % | 25 % |
| schlägt in Dreierfolgen mit Pausen („paced“) | 26 % | 26 % | 33 % |
| Hämmern | 1 % | 4 % | 4 % |

KI gegen KI auf Hard (144 Kämpfe): Kampflänge 334 → 346 s, Ende in Runde 1 17 → 15 %, Hard schlägt Normal weiter in 78 %
(60 Kämpfe). Siege Striker / Ringer / BJJ 50/52/48 → 36/57/57 %.

## Offen

- **Striker auf Hard:** gewinnt gegen Ringer und BJJ nur 36 % (Schwankung etwa ±12 Punkte, beim Abstimmen waren es 53 %).
- **BJJ-Kämpfer auf Hard:** gegen „smart“ noch zu leicht zu schlagen (71 % Spielersiege, vorher 96 %).
- Ob sich der Gegner beim Spielen lebendiger und Hard fair anfühlt, zeigt nur der Spieltest.

## Nachmessen

```bash
godot --headless --path godot --script res://tests/variety_report.gd -- ai=8 seed=20000
godot --headless --path godot --script res://tests/variety_report.gd -- ai=8 seed=20000 off=situation,memory
godot --headless --path godot --script res://tests/variety_report.gd -- ai=0 bots=20 level=1 seed=20000
```

`part=` und `read=` wie bei `balance_report.gd`. Tests: `tests/test_ai_mind.gd`.

# Spieltest aus Sicht eines UFC-Undisputed-3-Fans

28.12.2026, Arbeitsstand auf `claude/godot-port` (mit nicht committeten Änderungen).

**Wie gespielt wurde:** 10 Kämpfe im echten Spiel, gesteuert von einem Skript über normale
Tastendrücke mit etwa 0,25 s Reaktionszeit, dazu Bilder und ein Ereignisprotokoll. Alle drei
Kämpfer, Easy, Normal und Hard. 6 Kämpfe endeten vorzeitig (5 KO, 1 Aufgabe), 4 liefen bis zum
gesetzten Zeitlimit.

**Nicht beurteilt:** Sound, Controllergefühl, Spieler gegen Spieler. Kopfbewegung hat das Skript nicht
benutzt. Während des Tests wurden Schlag-Dateien (`strike_poses.gd`, `strike_track.gd`,
`strike_contact.gd`) parallel geändert, Aussagen zur Schlagoptik sind deshalb vorläufig.
Vergleiche mit Undisputed 3 stammen aus dem Gedächtnis, nicht aus einem direkten Test.

Kennzeichnung: **[gespielt]** im Kampf beobachtet, **[Code]** im Quelltext geprüft,
**[Idee]** Vorschlag.

## Das Wichtigste zuerst

1. **KOs fühlen sich nach leerem Balken an, nicht nach Volltreffer.** (Punkt 1)
2. **Runden, Uhr und Punktrichter fehlen.** (Punkt 2)
3. **Der Clinch ist nur eine Durchgangsstation.** (Punkt 3)
4. **Es gibt nur eine Aufgabe, und die ist lang und statisch.** (Punkt 4)
5. **Mit null Ausdauer kann man endlos weiterschlagen.** (Punkt 5)

## A. Größte Lücken im Kampf

### 1. KO durch Abnutzung statt durch den einen Treffer
- **[gespielt]** Alle 5 KOs kamen, weil die Kopfgesundheit auf 0 fiel. Die Benommenheit lag dabei
  bei 1 bis 17, die Schwelle für einen Blitz-KO ist 78 (vor dem Kinn-Faktor).
- **[gespielt]** Ein Kampf endete durch einen Bodenschlag mit 2,5 Schaden aus der Half Guard.
  Das wirkt wie ein Zufallsende.
- **[gespielt]** Zwei harte Kopfkicks (21 und 23 Schaden) machten nur angeschlagen.
- **Besser:** Bei 0 Kopfgesundheit nur sehr anfällig sein. Das Ende braucht einen klaren harten
  Treffer oder einen Abbruch durch den Ringrichter. Dafür Konter und Kopfkicks mit echter
  Blitz-KO-Chance.
- **Umgesetzt**, Regel und Messung in [`ko_auswertung.md`](ko_auswertung.md).

### 2. Keine Runden, keine Uhr, keine Punktrichter
- **[Code]** Der Kampf läuft ohne Zeitlimit, der Ergebnisbildschirm schreibt immer „Round 1“.
- Ohne Runden fehlen Rundenplan, Sichern einer Führung, Rettung durch die Glocke und Erholung in der Ecke.
- **Besser:** 3 oder 5 Runden, sichtbare Uhr, Pause mit teilweiser Erholung, 10-9-Wertung mit drei
  Punktrichtern, Entscheidung als Kampfende. (In der Roadmap als Schritt 4.)
- **Stand 28.12.2026:** umgesetzt mit drei Runden (3 oder 5 Minuten), Uhr, Pause, drei Punktrichtern und
  Entscheidung, siehe [`fight_manager.gd`](../scripts/combat/fight_manager.gd). Offen sind Kämpfe über fünf Runden.

### 3. Clinch ohne eigenes Spiel
- **[gespielt]** Die beobachteten Clinches endeten meist nach 0,6 bis 2 s in einem Takedown.
- **[Code]** Es gibt eine einzige Clinch-Position mit Knie, kurzem Schlag, Beinfeger und Lösen.
- **[Code]** Der Käfig ist nur eine Grenze: Man kann niemanden dagegen drücken.
- **Besser:** Thai-Clinch, Unterhaken einfach und doppelt, Griffkampf zwischen den Positionen,
  Gegner an den Käfig drücken, dort Takedown und Dirty Boxing, Würfe.
- **Teilweise umgesetzt:** Schieben, Käfigdruck, Herausdrehen, Griffwechsel, siehe [`clinch_kaefig.md`](clinch_kaefig.md).

### 4. Nur eine Aufgabe, und sie zieht sich
- **[Code]** Einzige Aufgabe ist der Rear-Naked Choke aus der Rückenkontrolle.
- **[gespielt]** Gewürgt wurde dreimal 11 bis 13 s lang bei fast unverändertem Bild.
- **[gespielt]** Der Verteidiger klopft beim Aufgeben nicht sichtbar ab.
- **Besser:** Armbar, Triangle, Kimura, Guillotine und Beinhebel, auch von unten und als Konter auf
  einen Takedown. Ein Duell, in dem beide aktiv lenken, mit Stufen: Griff, Druck, fast durch.
  4 bis 8 s reichen. (In der Roadmap als Schritt 3.)
- **Teilweise umgesetzt:** Americana, Arm Triangle, Armbar, Triangle, Beinhebel und Guillotine (auch im Stand), sichtbares Abklopfen, siehe
  [`aufgabegriffe.md`](aufgabegriffe.md). Die Entscheidung fällt in etwa 5 bis 8 s. Noch offen: Kimura.

### 5. Ausdauer bestraft zu wenig
- **[gespielt]** Auf Easy gewann stures Cross-Haken-Hämmern in 29 s, davon etwa 18 s mit null
  oder fast null Ausdauer. Der Wrestler wurde dabei fast nur noch getroffen.
- **[Code]** Null Ausdauer kostet höchstens 25 % Schaden und 25 % Tempo, jeder Schlag bleibt erlaubt.
- **[Code]** Die Ausdauer kommt schnell zurück, eine Langzeitermüdung gibt es nur über Körpertreffer.
- **Besser:** Leer heißt leer: langsame, schwache Schläge, hängende Deckung, höhere KO-Gefahr.
  Zusätzlich sinkt die Maximalausdauer über den Kampf.
- **Umgesetzt** bis auf die sinkende Maximalausdauer, Regel und Messung in
  [`ausdauer_auswertung.md`](ausdauer_auswertung.md).

## B. Stand

6. **Gegner schlägt zu gleichförmig. [gespielt]** 25 von 27 Treffern des Normal-Strikers in einem
   Kampf waren Jab oder Cross. Fast jede Aktion war Jab, Cross, linker Haken im selben Takt.
   Es fehlen Finten, Rhythmuswechsel, Winkel und mehr Körperarbeit.
7. **Deckung ohne hoch und tief. [Code]** Eine Blocktaste schützt Kopf und Körper zugleich. In
   Undisputed 3 lebt der Stand davon, hoch oder tief zu raten. Dazu fehlen Parieren und das Fangen von Kicks.
8. **Low Kicks ohne Abwehr. [Code]** Der Block hilft nie dagegen, ein Check mit dem Schienbein fehlt.
9. **Zu wenige Schläge pro Bein und Hand. [Code]** Alle Kicks kommen mit rechts. Es fehlen Kicks mit dem
   vorderen Bein, Overhand, Backfist, Körper-Uppercut, Knie aus der Distanz und Kicks aus dem Schritt.
10. **Keine Rechtsausleger, kein Auslagenwechsel. [Code]** Alle kämpfen in derselben Auslage.
11. **Beinschaden kaum spürbar. [gespielt]** Mehrere Low Kicks senkten ein Bein nur auf 84 bis 93.
    Eine Taktik „Bein kaputt treten“ lohnt sich in dieser Kampflänge nicht.
12. **Nachsetzen nach Knockdown. [gespielt]** Der Normal-Striker stand zweimal daneben und wartete, bis
    man aufgestanden war. Genau dieser Moment ist in Undisputed 3 der Höhepunkt. Der Wrestler
    setzt dagegen gut nach.
13. **Kein Fluchtspiel für Angeschlagene. [Idee]** Klammern, Käfig entlang und Erholung sollten als
    dramatische Rettung funktionieren.

## C. Boden

14. **Positionen wechseln zu hektisch. [gespielt]** 21 Positionswechsel in 87 s Boden gegen BJJ.
    Mount fühlt sich nicht wie eine erkämpfte Belohnung an, weil sie oft nach 1 bis 4 s vorbei ist.
15. **Unten liegen frisst die Ausdauer. [gespielt]** Nach etwa 20 s Verteidigung war der untere
    Kämpfer leer, dann wurde fast jeder Versuch geblockt. Wer gegen Normal unten landet, kommt schwer zurück.
16. **Zu wenige Positionen. [Code]** Fünf Stufen. Es fehlen Full Guard gegen Open Guard, Butterfly, Rubber
    Guard, Nord-Süd, Knee on Belly, Turtle, Salaverry sowie aufrechte und flache Haltung.
17. **Ground and Pound ohne Haltung. [Code]** Hochkommen für harte Schläge gegen mehr Risiko fehlt, ebenso
    das Festhalten von unten. Schläge aus der Guard machen nur 2 bis 3 Schaden.
18. **Animation nur für eine Seite. [Projektnotiz]** Der Pfeil zeigt links oder rechts, die Bewegung
    bleibt gleich. Das macht das Lesen des Gegners unzuverlässig.
19. **Viel Anzeige statt Körpersprache. [gespielt]** Pfeil, Schild, Ring und Tastentext gleichzeitig.
    Gut zum Lernen, für Fortgeschrittene sollte es abschaltbar sein.

## D. Bild und Inszenierung

20. **Kamera im Stand zu weit weg. [gespielt]** Die Kämpfer füllen nur etwa ein Drittel der Bildhöhe,
    viel Bild geht an leere Matte. Treffer und Gesichter gehen unter. Am Boden ist die Nähe gut.
    **Behoben:** Im Stand füllt ein Kämpfer jetzt gut die Hälfte der Bildhöhe, die Bodenkamera ist gleich.
21. **Kein Ringrichter. [Code]** Trennung, Abbruch und Aufstehen passieren ohne sichtbare Figur.
22. **Keine Spuren des Kampfes. [Code]** Keine Cuts, Schwellungen, Blut oder zunehmender Schweiß.
    Nach 27 Treffern sieht der Kämpfer aus wie am Anfang. **Teilweise umgesetzt:** Rötungen, blaue
    Flecken, Schwellungen und zunehmender Schweiß dort, wo getroffen wurde. Offen: Platzwunden und Blut.
23. **Hosenfarbe widerspricht der Ecke. [gespielt]** Der blaue Wrestler in der roten Ecke gegen den roten
    Striker in der blauen Ecke ist direkt verwirrend. **Behoben:** Die Hose hat immer die Eckfarbe.
24. **Spiegelkampf nicht unterscheidbar. [gespielt]** Striker gegen Striker heißt zweimal gleicher Name und
    gleiche rote Hose, und das ist die Voreinstellung. Zweitfarbe nötig. **Behoben:** Der Blaue hat dann andere Haare,
    weiße Handschuhe, helle Streifen und heißt "Blue Viper".
25. **Wiederholung fehlt. [Code]** Zeitlupe gibt es, aber kein Replay des KOs aus anderen Winkeln.
26. **Kein Rahmenprogramm. [Code]** Einmarsch, Vorstellung, Blickduell, Kommentar und Urteilsverkündung fehlen.

## E. Umfang und Motivation

27. **Nur drei Kämpfer. [gespielt]** Es fehlen Gewichtsklassen und mehrere Kämpfer pro Stil, damit
    Duelle verschieden sind. Fiktive Kämpfer sind kein Problem.
28. **Keine Spezialitäten pro Kämpfer. [Code]** Werte unterscheiden sich, die Schlagliste ist für alle gleich.
    Eigene Moves und Stärkestufen geben Charakter.
29. **Keine Langzeitmodi. [Code]** Karriere, Training, Titelkampf, Turnier und Kämpfer-Editor fehlen.
30. **Kein Übungsmodus und kein Tutorial. [Code]** Bei so vielen Bodenregeln dringend nötig.
31. **Einstellbare Simulation. [Idee]** Schalter für einfache oder Profi-Steuerung, Ausdauer, Rundenzeit und Anzeige.
32. **Statistik zu dünn. [Code]** Es fehlen bedeutende Treffer nach Kopf, Körper und Bein, Kontrollzeit und
    Aufgabeversuche.

## F. Kleinere Fehler

33. **[gespielt]** Das Nachsetzen auf einen Niedergeschlagenen zählt und erscheint als „Takedown“.
34. **[gespielt]** Bei einem gelungenen Beinfeger erscheinen „SPRAWL“ und „TAKEDOWN“ direkt hintereinander.
35. **[gespielt]** Beim Nachsetzen sitzt der Niedergeschlagene kurz aufrecht und wird umarmt, statt nach hinten
    gedrückt zu werden.

## Was schon gut ist und bleiben sollte

- Der Boden als Richtungsduell mit Blocken und Konter ist eine starke eigene Idee.
- Getrennte Schäden an Kopf, Körper und Beinen, Konterbonus und Körpertreffer mit Zusammenklappen.
- Bodenkamera, Halle, Käfig und Menüs wirken schon wie eine Übertragung.
- Ein Kampf kann kippen: Mit 1 Kopfgesundheit gelangen noch Sweep, Rücken und Aufgabe gegen Hard.

## Empfohlene Reihenfolge

1. Schnell und spürbar: KO-Regel (1), leere Ausdauer (5), Kamera näher (20), Eckfarben (23, 24).
2. Roadmap-Schritt 3, Aufgabe-Duell (4), zusammen mit ruhigeren Positionen (14, 15).
3. Roadmap-Schritt 4, Runden und Punktrichter (2), dazu Ringrichter (21).
4. Clinch mit Käfig (3), danach hohe und tiefe Deckung mit Low-Kick-Check (7, 8).
5. Schadensspuren und Replay (22, 25), dann Kämpfer und Modi (27 bis 30).

Die Punkte zur KI (6, 12) gehören zur zurückgestellten KI-Arbeit.

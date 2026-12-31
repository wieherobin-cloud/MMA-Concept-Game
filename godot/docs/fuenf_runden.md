# Kämpfe über fünf Runden

Drei Runden zu drei Minuten bleiben der Standard. Im Fighter Select lässt sich unter ROUNDS wählen:
3 × 3, 3 × 5, 5 × 3 oder 5 × 5 Minuten. Zum Testen: `-- --rounds=5 --round-seconds=20`.

## Passen Ausdauer, Schaden und Punktrichter?

Gemessen am 31.12.2026 auf dem Stand von PR 27 mit `tests/rounds_report.gd`: KI gegen KI, 5 × 3 Minuten,
108 Kämpfe (alle neun Paarungen, je Stufe 36). An den Regeln und Werten wurde nichts geändert.

| | Easy | Normal | Hard |
|---|---|---|---|
| Kämpfe, die Runde 3 überstehen | 8 von 36 | 5 von 36 | 2 von 36 |
| Kämpfe, die Runde 5 erreichen | 4 | 2 | 1 |
| Kämpfe bis zu den Punktrichtern | 0 | 0 | 0 |
| Ausdauer zu Beginn von Runde 1, 3, 5 | 100, 73, 62 | 100, 54, 49 | 100, 54, 60 |
| Kopf zu Beginn von Runde 3, 5 | 53, 29 | 41, 17 | 39, 0 |
| Körper zu Beginn von Runde 3, 5 | 38, 5 | 41, 0 | 34, 0 |

Die Werte für Runde 5 stammen aus nur sieben Kämpfen und zeigen die Richtung, mehr nicht.

- **Ausdauer passt.** Sie sinkt von Pause zu Pause, weil Körpertreffer ihr Maximum senken, bleibt aber
  hoch genug zum Kämpfen. Auf Normal sind die
  Kämpfer in den ersten drei Runden etwa gleich oft müde.
- **Punktrichter passen.** Sie werten jede Runde einzeln, die Summen gehen bis 50. Ob sie sich über fünf
  Runden öfter uneinig sind, lässt sich nicht sagen: Kein KI-Kampf kam bis zum Urteil.
- **Schaden ist zu schnell für fünf Runden.** Er bleibt über die Pausen erhalten. In Runde 5 sind Kopf und
  Körper fast leer, und die meisten Kämpfe sind schon nach drei Runden vorbei. Das liegt am Tempo des
  Schadens, das auch bei drei Runden kaum Urteile zulässt, nicht an der Zahl der Runden.

Nicht gemessen: 5 × 5 Minuten (dort fällt der Schaden noch stärker ins Gewicht) und Kämpfe von Menschen.

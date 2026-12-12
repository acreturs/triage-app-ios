# Regelwerke (Sichtungsbäume)

Jede `*.json` in diesem Ordner ist ein Sichtungsbaum als **flache Fall-Liste**. Die ID ist der Dateiname ohne `.json`
(z. B. `mstart`). Geladen wird mit `Regelwerk.laden(url:)` aus `TriageCore`. Das Modell wählt nur einen Fall und belegt die Punkte
mit wörtlichen Zitaten. Die Kategorie bestimmt immer der Code aus dieser Datei.

## Format

```json
{
  "name": "mSTaRT",                       // optional, Anzeigename (sonst Dateiname)
  "version": "mstart-flach-v1",           // optional
  "hinweis": "Vor Einsatz prüfen …",      // optional
  "punkte": {
    "atmet": {
      "typ": "bool",                      // "bool" oder "int" (ganze Zahl) bzw. "zahl" (Kommazahl); Standard "bool"
      "text": "atmet",                    // Kurzbeschreibung für die Fall-Tabelle im Prompt
      "frage": {"de": "Atmet die Person?", "en": "Is the person breathing?"},
      "nachhaken": {"de": "Kopf überstrecken … – ist Atmung da?", "en": "Tilt the head back … – any breathing?"}
    },
    "atemfrequenz": {"typ": "int", "text": "Atemfrequenz pro Minute", "frage": "Wie schnell atmet sie?", "min": 0, "max": 80}
  },
  "reihenfolge": ["atmet", "atemfrequenz"],   // optional: Reihenfolge der Rückfragen (sonst wie in "punkte")
  "faelle": [
    {"id": "S1", "kategorie": "schwarz", "wenn": {"atmet": false}},
    {"id": "R2", "kategorie": "rot", "wenn": {"atmet": true, "atemfrequenz": ">30"},
     "massnahme": {"de": "…", "en": "…"}}
  ]
}
```

(Kommentare oben nur zur Erklärung, im echten JSON sind sie nicht erlaubt.)

- **Texte** (`frage`, `nachhaken`, `massnahme`): ein String (gilt als Deutsch) oder ein Objekt mit ISO-639-1-Codes.
  Fehlt die Sprache des Sprechers, lässt die App die deutsche Frage vom Modell übersetzen.
  `frage` fehlt: `text + "?"`. `nachhaken` fehlt: gleich `frage`. Nachgehakt wird, wenn derselbe Punkt zweimal hintereinander offen bleibt.
- **Bedingungen** in `wenn`: `true`/`false` für `bool`-Punkte, Vergleich als String für Zahlen:
  `">30"`, `"<=30"`, `">="`, `"<"`, `"=="`, `"!="`.
- **kategorie**: `rot`, `gelb`, `gruen` oder `schwarz`.
- `min`/`max`: plausibler Bereich. Werte außerhalb werden verworfen und erneut erfragt.

## Wie entschieden wird

1. Ein Fall ist *erfüllt*, wenn alle Bedingungen belegt und erfüllt sind, und *ausgeschlossen*, wenn eine widerspricht. Sonst ist er *möglich*.
2. Ist ein Fall erfüllt, gilt die gefährlichste erfüllte Kategorie (Reihenfolge rot, schwarz, gelb, grün).
3. Haben alle möglichen Fälle dieselbe Kategorie, steht sie schon fest.
4. Sonst ist die Kategorie *vorläufig* die gefährlichste noch mögliche. Die App fragt nach dem ersten offenen Punkt
   des vom Modell gewählten Falls (bzw. des gefährlichsten).

Die Fälle müssen deshalb **zusammen alle Kombinationen abdecken** und sich nicht widersprechen. Am einfachsten schreibt man
jeden Pfad des Entscheidungsbaums als eigenen Fall aus (siehe `mstart.json`).

## Eigenen Baum ergänzen

1. `Rules/meinbaum.json` nach obigem Format anlegen (am besten `mstart.json` kopieren und anpassen).
2. Punkt-Namen kurz, klein, ohne Leerzeichen (`kritische_blutung`). Das Modell nutzt sie als Schlüssel in `belege`.
3. Prüfen: `Regelwerk.laden(url:)` wirft eine deutsche Fehlermeldung bei unbekannten Punkten, falschen Vergleichen,
   doppelten Fall-IDs oder unbekanntem Typ. Ein schneller Test unter Linux/macOS: die Datei nach
   `TriageCore/Tests/TriageCoreTests/Fixtures/` kopieren, einen Test analog zu `testEigenerBaum` schreiben, `swift test`.
4. In der App erscheint der Baum über seine ID (Dateiname). `Einsatz.regelwerkID` verweist darauf.

Hinweis: `TriageCore/Tests/TriageCoreTests/Fixtures/mstart.json` ist eine Kopie von `mstart.json`. Nach Änderungen bitte mitkopieren.

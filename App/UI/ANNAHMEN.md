# App/UI – Abgleich mit TriageCore und App/Platform

Stand: abgeglichen mit den echten Signaturen in `TriageCore/Sources/TriageCore/Modelle.swift`,
`App/Platform/{AppZustand,ModellVerwaltung,TriageSitzung}.swift`, `App/TriageApp.swift`.
**Nicht kompiliert** (Linux, kein Xcode) – beim ersten Build auf dem Mac zuerst die Punkte unter „Beim ersten Build prüfen“ ansehen.

## Aufgelöste Annahmen (jetzt gegen echten Code geschrieben)

| Thema | Vorher angenommen | Tatsächlich, so benutzt |
|---|---|---|
| `PruefEintrag` | `text`/`wert`/`zitat` | nur `punkt`, `ergebnis` (ok/verworfen/hinweis/fehler), `detail`. Wird als Hinweiskarte „Nicht übernommen“ gezeigt (alles außer `ok`). |
| Checkliste | aus `sitzung.pruefung` | aus `Patient.standJSON` → `Stand` (`werte[punkt].anzeige`, `zitate[punkt]`) in `Regelwerk.reihenfolge`; „wird gefragt“ = `Bewertung.naechsterPunkt`. |
| `Gespraechsschritt` | Feldtypen unklar, tolerantes JSON | `vorlaeufig: Kategorie`, `verworfen: [String]` (Punkt-Schlüssel) – direkt typisiert; eigener JSON-Typ entfernt. |
| Vorlesen | `ModellVerwaltung.vorlesen` | `TriageSitzung.vorlesen` + UserDefaults-Schlüssel `"vorlesen"`; Einstellungen nutzen `@AppStorage("vorlesen")` (Standard: an). |
| Modellverwaltung | `modellDatei`, `importiere(von:)`, eigener Test | `ModellBackend`, `modellDateien`/`gewaehlteDatei`/`modellGroesse`/`speicherFrei`, `importieren(von:)`, `hfTokenSetzen`/`herunterladen()`/`abbrechen()`, `taetigkeit`/`fortschritt`/`fehler`/`statusText`, `modalBasisURL`/`modalModell`/`modalAudio`/`modalKeySetzen`, `initialisierenUndTesten()` → `ladezeit`/`antwortzeit`/`testAntwort`/`geraetBackend`/`geraetHoertAudio`, `loeschen(_:)`. |
| Previews | `AppZustand()` | `AppZustand(modelle:regelwerke:)` mit fest gebautem mSTaRT-Regelwerk und Backend `.attrappe`. |
| „letzte Antwort x s“ | `letzteDauer` | `TriageSitzung.letzteAntwortzeit` (`letzteDauer` ist die Aufnahmedauer). |

## Verbleibende Annahmen (Verhalten, nicht Signaturen)

1. **Reihenfolge beim Speichern:** `TriageSitzung.verarbeiten` schreibt `patient.standJSON`, bevor `phase = .bereit` gesetzt wird (ist so). Die Checkliste im Sprech-Bildschirm liest `patient.standJSON`; ändert sich diese Reihenfolge, hinkt die Checkliste einen Schritt hinterher.
2. **`Bewertung.frage` vs. `frageDeutsch`:** groß gezeigt wird die Fassung in der Gesprächssprache (`frage ?? frageDeutsch`), die deutsche kleiner darunter, wenn sie abweicht (Vorgabe des Teams: Rückfragen in der gesprochenen Sprache).
3. **Übersteuerung ohne Sitzung** (`Patient.setzeVonHand` in `Anbindung.swift`, für PatientDetailView): tut dasselbe wie `TriageSitzung.kategorieSetzen`; beim Freigeben wird mit `TriageAblauf.bewerte(stand:regelwerk:gewaehlt:nil:sprache:)` neu bewertet.
4. **Pegel** liegt in 0…1 (wird zusätzlich begrenzt).
5. **Regelwerk fehlt** (`Einsatz.regelwerkID` nicht in `AppZustand.regelwerke`): kein Rückfall auf ein anderes Regelwerk, sondern Fehlermeldung im Sprech-Bildschirm.
6. **Aufnahme startet nicht automatisch** beim Öffnen des Sprech-Bildschirms (bewusst: Mikrofon-Erlaubnis beim ersten Mal, Laufgeräusche zwischen zwei Patienten). Ein Druck auf den Knopf genügt.
7. **SwiftUI-`View` ist `@MainActor`** (SDK ab Xcode 16). Hilfsfunktionen der Views greifen ohne `await` auf `AppZustand`/`ModellVerwaltung`/`TriageSitzung` zu. Mit einem älteren SDK müssten diese Helfer `@MainActor` bekommen.

## Was die UI zusätzlich benutzt / voraussetzt

- `StartView()` braucht nur `.environment(AppZustand)` und den `modelContainer` (ist in `TriageApp.swift` so). Den `Navigator` (Navigationspfad) legt `StartView` selbst in die Umgebung.
- Info.plist: `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSMicrophoneUsageDescription` – vorhanden.
- UserDefaults-Schlüssel der UI: `einsatz.ordnung` (Liste nach Gruppe/Kategorie), `vorlesen` (geteilt mit `TriageSitzung`).
- Fotos werden vor dem Speichern auf max. 1600 px (JPEG 0.8) verkleinert (`FotoHelfer`).
- `Patient` hat keinen Rückverweis auf `Einsatz`; deshalb tragen die Navigationsziele beide (`Ziel.sichtung(Einsatz, Patient)`).

## Beim ersten Build prüfen

- `Anbindung.swift`: `extension Kategorie { init?(code:) }` (delegiert an `init(rawValue:)`), `SichtungZustand.init(sitzung:patient:regelwerk:)`.
- `Vorschau.swift`: String-Literale für `Lokalisiert?`-Parameter (`Punkt(frage:)`, `Fall(massnahme:)`).
- `AufnahmeKnopf`: Halten vs. Tippen (Grenze 0,4 s) auf echtem Gerät mit Handschuhen ausprobieren.
- `EinsatzView`: `ContentUnavailableView.search(text:)`, Swipe-Aktionen auf Zeilen mit `Button` + `.buttonStyle(.plain)`.
- SF-Symbole: `theatermasks`, `person.fill.questionmark`, `folder.badge.gearshape`, `keyboard.chevron.compact.down`, `person.text.rectangle`, `largecircle.fill.circle` – bei fehlendem Symbol bleibt die Stelle leer (kein Absturz).

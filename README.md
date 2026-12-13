# Triage-App (iOS): Sprach-Triage bei MANV, offline

Die App hört bei der Sichtung zu. Der Sanitäter spricht die Befunde frei („geht nicht, atmet, Atemfrequenz 34“),
ein Sprachmodell auf dem iPhone (Gemma-4 E4B) macht daraus strukturierte Punkte mit wörtlichem Zitat,
und das Protokoll im Code (mSTaRT 2025) ordnet die Kategorie zu: **rot, gelb, grün oder schwarz**.
Fehlt etwas, fragt die App gezielt nach, auf Wunsch laut und in der Sprache des Gesprächs.

- **Das Modell vergibt nie selbst die Kategorie.** Es liefert nur Befunde mit Zitat. Die Regeln stehen in `Rules/*.json`.
- **Offline:** Modell, Spracherkennung und Sprachausgabe laufen auf dem Gerät.
- **Der Mensch entscheidet:** Die Kategorie lässt sich jederzeit von Hand überschreiben.

> Prototyp für einen Makeathon. **Nicht für den echten Einsatz zugelassen.**

## Ablauf pro Äußerung: Methode „kern“ (Stand 13.12.2026)

Gewinner des Nachtlaufs vom 12./13.12. (Hard-Test, 250 Fälle in 6 Sprachen: 96,8 % richtig, **0 von 118 Rot-Fällen verpasst**,
im Mittel 1,1 Rückfragen; alte Fallwahl mit MedGemma: 66,8 %, 7 Rot verpasst). Code: `TriageCore/Sources/TriageCore/Kern.swift`,
1:1-Port von `triage-app/core/triage_core/kern.py` (Gleichheit wird in `KernTests` gegen 643 aufgezeichnete Python-Schritte geprüft).

1. **Extraktion (Modell):** pro Befund `{zitat, wert: ja|nein|nicht_gesagt}`, Atemfrequenz als Zahl. JSON-Schema per
   Constrained Decoding erzwungen. Die letzte Frage der App geht mit, damit „nö“ verstanden wird.
2. **Prüfungen (Code):** Zitat wirklich gesagt? Zahl steht im Zitat („9 in 15 Sekunden“ → 36)? Ein-Wort-Zitat ohne Frage?
   Würde ein Alarmwert ungefragt entwarnt?
3. **Gegencheck (Modell):** je Befund eine Ja/Nein-Frage „Sagt dieses Zitat wirklich X?“. Nur „ja“ zählt.
4. **Entscheidung (Code):** mSTaRT als Wenn-dann-Kette. Fehlt etwas, werden alle noch möglichen Kategorien ausgerechnet;
   bleibt nur eine, ist die Sichtung fertig.
5. **Rückfrage (Code):** das offene Feld, das im Mittel die meisten Kategorien ausschließt, bis zu 3 gebündelt
   („Noch kurz: …“). Nach einmal Nachhaken wird ein Feld übersprungen.

Mehrere Modellaufrufe pro Äußerung (Extraktion + Gegenchecks). Protokollvariante über die Regelwerk-ID:
`Rules/mstart.json` → mSTaRT 2025; eine Datei `feldkh*.json` → TriageEdge, `start*.json` → START.
Das Regelwerk liefert sonst nur noch Texte (Checkliste, Fall-Namen, Maßnahmen).

---

## 1. Was du brauchst

| Was | Hinweis |
|---|---|
| Mac mit Apple-Chip (M1 oder neuer) | Intel-Macs gehen eventuell auch, sind aber nicht getestet |
| Xcode (aktuelle Version aus dem App Store) | ca. 10–15 GB, der Download dauert lange, also **vorher installieren** |
| Homebrew | https://brew.sh, Installationsbefehl von dort ins Terminal kopieren |
| iPhone mit iOS 17 oder neuer | Ziel ist das iPhone 17 Pro; ältere Geräte haben eventuell zu wenig Speicher für das Modell |
| USB-Kabel iPhone ↔ Mac | |
| Kostenlose Apple-ID | Ein bezahlter Entwickler-Account ist nicht nötig |
| Hugging-Face-Konto | nur, um das Modell herunterzuladen |

## 2. Projekt erzeugen und öffnen

Im Terminal:

```bash
brew install xcodegen
git clone <REPO-URL> triage-app-ios
cd triage-app-ios
xcodegen generate
open TriageApp.xcodeproj
```

`xcodegen generate` baut aus `project.yml` das Xcode-Projekt. Das `.xcodeproj` liegt **nicht** im Git.
Nach jedem `git pull` also einfach nochmal `xcodegen generate` ausführen.

Beim ersten Öffnen lädt Xcode die Pakete (LiteRT-LM, ca. einige hundert MB). Das dauert ein paar Minuten
(unten rechts in Xcode steht dann „Resolving Package Graph“).

**Falls Xcode beim Laden der Pakete hängt oder eine Git-LFS-Fehlermeldung zeigt:**

```bash
GIT_LFS_SKIP_SMUDGE=1 xcodebuild -resolvePackageDependencies -project TriageApp.xcodeproj
```

Danach in Xcode: **File › Packages › Resolve Package Versions**.

**Falls „No such module LiteRTLM“ erscheint:** Projekt links anklicken › Target *TriageApp* › Reiter *General* ›
*Frameworks, Libraries, and Embedded Content* › **+** › *LiteRTLM* hinzufügen.

## 3. Signieren mit kostenloser Apple-ID

1. Xcode › **Settings › Accounts** › **+** › Apple ID › anmelden.
2. Links das Projekt **TriageApp** › Target **TriageApp** › Reiter **Signing & Capabilities**.
3. Haken bei **Automatically manage signing**, bei **Team** dein „(Personal Team)“ wählen.
4. Meldet Xcode, die **Bundle Identifier** sei schon vergeben: in `project.yml` `PRODUCT_BUNDLE_IDENTIFIER`
   ändern (z. B. `de.oneaim.triage.maxmuster`), `xcodegen generate` ausführen und neu öffnen.
   Oder direkt in Xcode ändern, aber dann geht die Änderung beim nächsten `xcodegen generate` verloren.
5. **Speicher-Entitlement:** Die App fordert `com.apple.developer.kernel.increased-memory-limit` an (mehr RAM fürs Modell).
   Ob das mit kostenloser Apple-ID signierbar ist, bitte ausprobieren. Meckert Xcode („Personal development teams …
   do not support the Increased Memory Limit capability“ o. ä.), den Eintrag in `App/TriageApp.entitlements` löschen.
   Die Datei ist dann ein leeres `<dict/>`. Danach erneut bauen.

## 4. Auf das iPhone bringen

1. iPhone per Kabel anschließen, entsperren, „Diesem Computer vertrauen“ bestätigen.
2. **Entwicklermodus** einschalten: iPhone › Einstellungen › Datenschutz & Sicherheit › **Entwicklermodus** › an ›
   Neustart. (Der Punkt erscheint erst, nachdem das iPhone einmal mit Xcode verbunden war.)
3. In Xcode oben das iPhone als Ziel wählen und **▶ (Run)** drücken.
4. Beim ersten Start sagt das iPhone „Nicht vertrauenswürdiger Entwickler“: iPhone › Einstellungen › Allgemein ›
   **VPN & Geräteverwaltung** › deine Apple-ID › **Vertrauen**. Dann die App erneut starten.
5. **Gültigkeit:** Mit kostenloser Apple-ID läuft die App **7 Tage**. Danach einfach wieder per Xcode aufspielen.
   Die Daten in der App (Modell, Einsätze) bleiben dabei erhalten.

## 5. Das Modell holen (Gemma-4 E4B, 3,66 GB)

1. Modellseite öffnen: https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm (kein Login, keine Lizenz-Sperre).
2. Datei **`gemma-4-E4B-it.litertlm`** herunterladen (Reiter *Files and versions*), direkt:
   https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm/resolve/main/gemma-4-E4B-it.litertlm
   Alternative: `gemma-4-E4B-it-gpu.litertlm` (3,31 GB, nur GPU, eventuell schneller; noch nicht auf dem iPhone getestet).
   Nicht die `-web`-Dateien, die sind für den Browser.
3. Die App nimmt jede `.litertlm`-Datei; liegen mehrere da, in Einstellungen › Modell auswählen.
4. Aufs iPhone bringen, eine der drei Möglichkeiten:
   - **Finder (am einfachsten):** iPhone anschließen › Finder › iPhone links auswählen › Reiter **Dateien** ›
     die `.litertlm`-Datei auf **TriageApp** ziehen. Die Übertragung dauert ein paar Minuten.
   - **In der App importieren:** Datei z. B. per AirDrop oder iCloud Drive in die Dateien-App legen,
     dann in der App › Einstellungen › Modell › *Importieren*. Die App kopiert sie mit Fortschrittsanzeige.
   - **In der App herunterladen:** Einstellungen › Modell › *Herunterladen*. Braucht WLAN und ca. 4 GB freien Speicher.
     Ein Hugging-Face-Token ist nicht nötig (wird nur mitgeschickt, falls einer hinterlegt ist).
5. In der App: Einstellungen › Modell › Backend **„Auf dem Gerät“** › **Laden & testen**.
   Angezeigt werden „Modell geladen in x s“ und „Antwortzeit x s“ (Meilenstein 1).
   Der erste Start dauert länger, weil der GPU-Cache erst angelegt wird.

## 6. Testen ohne Modell auf dem Gerät

- **Modal-Server:** Unter Einstellungen › Modell › Backend „Modal-Server“ wählen und den **API-Key** eintragen.
  Den Key bekommst du vom Team. Er steht **nirgends im Code** und liegt nur im Schlüsselbund des iPhones.
  Dieser Modus braucht Internet. Die erste Anfrage kann bis zu 2–3 Minuten dauern, weil der Server erst startet.
- **Attrappe:** funktioniert ohne Netz und ohne Modell, etwa im Simulator oder in den SwiftUI-Vorschauen.
  Sie erkennt nur ein paar Stichwörter („geht“, „atmet nicht“, Zahlen). Damit lässt sich die Oberfläche testen,
  die Triage-Qualität aber nicht.

## 7. Regelwerke ergänzen

Regelwerke sind JSON-Dateien in `Rules/` (Beispiel: `Rules/mstart.json`). Eine neue Datei dort ablegen,
`xcodegen generate`, neu bauen, fertig: Der Ordner wird komplett ins App-Bundle kopiert.
Der Dateiname ohne `.json` ist die ID, unter der ein Einsatz das Regelwerk speichert.
Den Aufbau (Punkte, Reihenfolge, Fälle) siehst du in `mstart.json`. Fehlerhafte Dateien werden beim Start
übersprungen, die Fehlermeldung steht in `AppZustand.regelwerkFehler`.

## 8. Bekannte Risiken

- **LiteRT-LM ist „Early Preview“.** Die Swift-API kann sich zwischen Versionen ändern. Die Version ist deshalb in
  `project.yml` fest auf `0.20.2` gesetzt. Vor einem Update die Release-Notes lesen.
- **Speicher:** Die Modelldatei ist 3,66 GB groß, laut Modellkarte braucht das Modell auf dem iPhone 17 Pro mit GPU
  ca. 0,5 GB Arbeitsspeicher. Stürzt die App beim Laden ab (Xcode: „Terminated due to memory issue“):
  1. prüfen, ob das Speicher-Entitlement aktiv ist (Abschnitt 3),
  2. eventuell zusätzlich `com.apple.developer.kernel.extended-virtual-addressing` in die Entitlements aufnehmen
     (falls das große Modell nicht in den Adressraum passt),
  3. andere Apps schließen.
- **GPU → CPU:** Klappt das Laden auf der GPU (Metal) nicht, versucht die App automatisch die CPU
  (langsamer, mehr RAM). Welches Backend aktiv ist, steht in den Einstellungen.
- **Audio:** Die App schickt die Aufnahme (16 kHz WAV) direkt ans Modell, wenn das Modell Audio unterstützt.
  Lässt sich der Audio-Teil nicht laden, arbeitet sie nur mit dem Text der Apple-Spracherkennung.
- **Spracherkennung offline:** Die Apple-Spracherkennung läuft nur auf dem Gerät (`requiresOnDeviceRecognition`).
  Ist für eine Sprache kein Offline-Paket installiert, gibt es kein Transkript, dann bitte tippen.
  Offline-Pakete: iPhone › Einstellungen › Allgemein › Tastatur › Diktierfunktion bzw. Sprache hinzufügen.
- **Simulator:** Das LiteRT-LM-Paket enthält eventuell keine Simulator-Version. Lässt sich die App für den Simulator
  nicht bauen, auf einem echten iPhone testen (für die UI reicht die Attrappe in den Vorschauen).
- **Latenz:** Auf CPU dauerte ein Fall im Test ca. 105 s (mehrere Modellaufrufe). Auf dem iPhone deshalb GPU nutzen
  (die App versucht GPU zuerst). Weniger Aufrufe: `KernParameter.verifySammel = true` (Gegenchecks gebündelt).
- **Keine Freigabe als Medizinprodukt.** Gemma ist ein Ausgangspunkt für Entwicklung, nicht für klinische Entscheidungen.

## 9. Ordnerstruktur

```
triage-app-ios/
├── project.yml              XcodeGen-Beschreibung (daraus entsteht das .xcodeproj)
├── Rules/                   Regelwerke (JSON), werden ins App-Bundle kopiert
├── TriageCore/              Swift-Paket: reine Logik (Prompts, Zitatprüfung, Regelwerk, Bewertung) mit Tests
└── App/
    ├── TriageApp.swift      Einstieg (@main), Datenbank, AppZustand
    ├── Info.plist           Berechtigungstexte, Dateifreigabe
    ├── TriageApp.entitlements
    ├── Data/                SwiftData-Modelle (Einsatz, Gruppe, Patient)
    ├── Platform/            Modelle (LiteRT, Modal, Attrappe), Modellverwaltung, Audio,
    │                        Spracherkennung/-ausgabe, TriageSitzung (Controller für die UI)
    ├── UI/                  Bildschirme (SwiftUI)
    └── Resources/           Assets (App-Icon, Akzentfarbe)
```

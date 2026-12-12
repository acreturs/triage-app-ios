import Foundation

/// Ablauf "Fallwahl" (Port von fallwahl.py): Das Modell wählt aus ALLEN flachen Fällen einen und belegt jeden
/// Punkt mit einem wörtlichen Zitat. Der Code prüft jedes Zitat, übernimmt nur belegte Punkte, streicht
/// widersprochene Fälle und fragt gezielt nach dem ersten offenen Punkt. Das Modell entscheidet nie selbst
/// über die Kategorie.
public enum TriageAblauf {

    /// Grundprompt (knowledge/prompts/fallwahl_v1.md + Sprachregel).
    public static let grundPrompt = """
    Du hörst einem Sanitäter bei einer Sichtung zu. Unten stehen ALLE möglichen Fälle als Liste.

    Deine Aufgabe:
    1. Schreib in "wortlaut" genau auf, was gesagt wurde (bei Audio: wörtlich mitschreiben, nichts glätten).
    2. Wähle in "fall" den Fall, der am besten passt. Wenn noch zu wenig gesagt wurde, wähle trotzdem den wahrscheinlichsten.
    3. Gib in "belege" für jeden Punkt, der GESAGT wurde, den Wert und das wörtliche Zitat an.
       Wurde ein Punkt nicht gesagt: null. Nie raten, nie aus anderen Punkten ableiten.

    Regeln:
    - Das Zitat muss Wort für Wort im Gesagten stehen.
    - Verneinungen beachten: "keine starke Blutung" heißt kritische_blutung = false.
    - Korrigiert sich der Sanitäter ("nee, doch …"), gilt die letzte Aussage.
    - Zahlen als Zahl: "zweiundzwanzig" = 22. "6 in 15 Sekunden" = 24.
    - Geht es um mehrere Personen, nur die aktuelle Person.
    - Gib in "sprache" die Sprache der Äußerung an (ISO-639-1, z. B. "de", "en"); schreibe "wortlaut" in der Originalsprache. Zitate wörtlich in Originalsprache.
    """

    static let widerspruchFrage = Lokalisiert([
        "de": "Die Angaben widersprechen sich – bitte die Befunde noch einmal kurz nennen.",
        "en": "The findings contradict each other – please state them again briefly.",
    ])

    /// Platzhalter in Zitaten, die "nicht gesagt" bedeuten.
    static let leereZitate: Set<String> = ["fehlt", "null", "none", "-", "nicht gesagt", "n/a"]

    // MARK: Prompt

    /// Fall-Tabelle wie faelle_tabelle() in Python.
    public static func faelleTabelle(_ rw: Regelwerk) -> String {
        var zeilen: [String] = []
        for c in rw.faelle {
            var bed: [String] = []
            for p in reihe(rw, c) {
                guard let soll = c.wenn[p] else { continue }
                let t = rw.punkte[p]?.text ?? p
                switch soll {
                case .bool(let b): bed.append(b ? t : "NICHT \(t)")
                case .vergleich(let s): bed.append("\(t) \(s)")
                }
            }
            zeilen.append("- \(c.id): " + bed.joined(separator: " · "))
        }
        return "Fälle:\n" + zeilen.joined(separator: "\n") + "\n\nPunkte (Namen für 'belege'): " + rw.reihenfolge.joined(separator: ", ")
    }

    /// System-Prompt: Grundprompt + optionale Zusatzanweisungen + Lage als Hintergrund + Fall-Tabelle.
    public static func systemPrompt(regelwerk: Regelwerk, lage: String, zusatz: String?) -> String {
        var s = grundPrompt
        if let z = zusatz?.trimmingCharacters(in: .whitespacesAndNewlines), !z.isEmpty {
            s += "\n\nZusätzliche Anweisungen:\n" + z
        }
        let l = lage.trimmingCharacters(in: .whitespacesAndNewlines)
        if !l.isEmpty {
            s += "\n\nLage (nur Hintergrund, keine Befunde der aktuellen Person – nie als Beleg verwenden):\n" + l
        }
        return s + "\n\n" + faelleTabelle(regelwerk)
    }

    /// User-Nachricht: {"bisher_bestaetigt": {...}, "gesagt": "..." | "(siehe Audio)"}.
    public static func userNachricht(stand: Stand, gesagt: String?) -> String {
        let bisher = JSONWert.objekt(stand.werte.keys.sorted().map { ($0, stand.werte[$0]!.json) })
        let g = gesagt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return JSONWert.objekt([("bisher_bestaetigt", bisher), ("gesagt", .text(g.isEmpty ? "(siehe Audio)" : g))]).json
    }

    /// JSON-Schema der Modell-Antwort (wie schema() in Python, plus "sprache").
    public static func jsonSchema(regelwerk rw: Regelwerk) -> String {
        var props: [(String, JSONWert)] = []
        for p in rw.reihenfolge {
            guard let spec = rw.punkte[p] else { continue }
            let typ: String = spec.istBool ? "boolean" : (spec.typ == "int" ? "integer" : "number")
            let beleg = JSONWert.objekt([
                ("type", .text("object")),
                ("properties", .objekt([("wert", .objekt([("type", .text(typ))])), ("zitat", .objekt([("type", .text("string"))]))])),
                ("required", .liste([.text("wert"), .text("zitat")])),
            ])
            props.append((p, .objekt([("anyOf", .liste([.objekt([("type", .text("null"))]), beleg]))])))
        }
        let schema = JSONWert.objekt([
            ("type", .text("object")),
            ("properties", .objekt([
                ("wortlaut", .objekt([("type", .text("string"))])),
                ("sprache", .objekt([("type", .text("string")),
                                     ("description", .text("Sprache der Äußerung als ISO-639-1-Code, z. B. de, en"))])),
                ("fall", .objekt([("enum", .liste(rw.faelle.map { .text($0.id) }))])),
                ("belege", .objekt([
                    ("type", .text("object")),
                    ("properties", .objekt(props)),
                    ("required", .liste(props.map { .text($0.0) })),
                ])),
            ])),
            ("required", .liste([.text("wortlaut"), .text("sprache"), .text("fall"), .text("belege")])),
        ])
        return schema.json
    }

    // MARK: Prüfung der Belege

    private static func pruefeBelege(_ belege: JSONWert?, text: String, rw: Regelwerk) -> (ok: [(String, Wert, String)], log: [PruefEintrag]) {
        var ok: [(String, Wert, String)] = []
        var log: [PruefEintrag] = []
        guard case .objekt(let felder)? = belege else { return (ok, log) }
        for (p, b) in felder {
            guard let spec = rw.punkte[p], case .objekt = b else { continue }
            let roh = b["wert"] ?? .null
            let zitat = (b["zitat"]?.alsText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if case .null = roh { continue }
            let platzhalter = zitat.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .\"„“"))
            if zitat.isEmpty || leereZitate.contains(platzhalter) { continue }

            var wert: Wert?
            switch roh {
            case .bool(let x) where spec.istBool: wert = .bool(x)
            case .zahl(let z) where !spec.istBool: wert = .zahl(z)
            default: wert = nil
            }
            var grund: String?
            if wert == nil {
                grund = "falscher Typ"
            } else if !Belegpruefung.evidenceOK(zitat, text: text) {
                grund = "Zitat wurde so nicht gesagt"
            } else if case .zahl(let z)? = wert, !Belegpruefung.belegZahlOK(z, beleg: zitat) {
                grund = "Zahl im Zitat passt nicht zum Wert"
            } else if case .zahl(let z)? = wert, !((spec.min ?? -1e9) <= z && z <= (spec.max ?? 1e9)) {
                grund = "außerhalb des plausiblen Bereichs"
            }
            let anzeige = wert?.anzeige ?? roh.json
            log.append(PruefEintrag(punkt: p, ergebnis: grund == nil ? "ok" : "verworfen",
                                    detail: "„\(zitat)“ → \(anzeige)" + (grund.map { " – \($0)" } ?? "")))
            if grund == nil, let wert { ok.append((p, wert, zitat)) }
        }
        return (ok, log)
    }

    // MARK: Hauptschritt

    /// Verarbeitet eine Modell-Antwort: Zitate prüfen, Stand fortschreiben, bewerten.
    /// Zitate werden gegen `gesagt`, sonst `unabhaengigesTranskript`, sonst den Wortlaut des Modells geprüft
    /// (letzteres mit Hinweis-Eintrag, weil dann nichts Unabhängiges zum Abgleich da ist).
    public static func verarbeite(antwort: String, gesagt: String?, unabhaengigesTranskript: String?, stand: Stand,
                                  regelwerk rw: Regelwerk) -> (stand: Stand, bewertung: Bewertung, schritt: Gespraechsschritt, pruefung: [PruefEintrag]) {
        func nichtLeer(_ s: String?) -> String? {
            guard let s, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return s
        }
        let quelle = nichtLeer(gesagt) ?? nichtLeer(unabhaengigesTranskript)
        var log: [PruefEintrag] = []
        var gewaehlt: String?
        var sprache: String?
        var wortlaut = quelle ?? ""
        var neu = stand

        do {
            guard let a = antwort.firstIndex(of: "{"), let e = antwort.lastIndex(of: "}"), a < e else {
                throw JSONFehler("Keine JSON-Antwort des Modells gefunden")
            }
            let d = try JSONWert.parse(String(antwort[a...e]))
            guard case .objekt = d else { throw JSONFehler("Antwort ist kein JSON-Objekt") }
            gewaehlt = d["fall"]?.alsText
            sprache = d["sprache"]?.alsText.flatMap(Lokalisiert.sprachcode)
            if quelle == nil {
                wortlaut = d["wortlaut"]?.alsText ?? ""
                log.append(PruefEintrag(punkt: "-", ergebnis: "hinweis",
                                        detail: "Kein unabhängiges Transkript – Zitate gegen den Wortlaut des Modells geprüft."))
            }
            let (ok, l2) = pruefeBelege(d["belege"], text: wortlaut, rw: rw)
            log += l2
            for (p, w, z) in ok {
                neu.werte[p] = w
                neu.zitate[p] = z
            }
        } catch {
            log.append(PruefEintrag(punkt: "-", ergebnis: "fehler", detail: "Modell-Antwort nicht lesbar: \(error)"))
        }

        let bew = bewerte(stand: neu, regelwerk: rw, gewaehlt: gewaehlt, sprache: sprache)
        neu.zuletztGefragt = bew.naechsterPunkt
        let schritt = Gespraechsschritt(wortlaut: wortlaut, sprache: sprache, appFrage: bew.frage ?? bew.frageDeutsch,
                                        kategorie: bew.kategorie, vorlaeufig: bew.vorlaeufig,
                                        verworfen: log.filter { $0.ergebnis == "verworfen" }.map(\.punkt))
        return (neu, bew, schritt, log)
    }

    // MARK: Bewertung (reine Logik, ohne Modell)

    /// Punkte eines Falls in Regelwerk-Reihenfolge (unbekannte hinten, alphabetisch).
    private static func reihe(_ rw: Regelwerk, _ c: Fall) -> [String] {
        rw.reihenfolge + c.wenn.keys.filter { !rw.reihenfolge.contains($0) }.sorted()
    }

    private static func lokal(_ l: Lokalisiert, _ sprache: String?) -> String? {
        l.text(sprache) ?? l.text("de") ?? l.text(nil)
    }

    /// Fälle abgleichen, Kategorie oder nächste Rückfrage bestimmen.
    /// `gewaehlt`: vom Modell gewählter Fall (bestimmt, wonach gefragt wird). `sprache`: Zielsprache der Rückfrage.
    public static func bewerte(stand: Stand, regelwerk rw: Regelwerk, gewaehlt: String?, sprache: String?) -> Bewertung {
        var faelle: [FallStatus] = []
        for c in rw.faelle {
            var bed: [(punkt: String, status: String)] = []
            for p in reihe(rw, c) {
                guard let soll = c.wenn[p] else { continue }
                let st: String
                if let ist = stand.werte[p] { st = soll.erfuellt(ist) ? "ok" : "widerspricht" } else { st = "offen" }
                bed.append((p, st))
            }
            let s = bed.contains(where: { $0.status == "widerspricht" }) ? "ausgeschlossen"
                : (bed.allSatisfy { $0.status == "ok" } ? "erfuellt" : "moeglich")
            faelle.append(FallStatus(id: c.id, kategorie: c.kategorie, status: s, bedingungen: bed,
                                     massnahme: c.massnahme.flatMap { lokal($0, sprache) }))
        }
        let rest = faelle.filter { $0.status != "ausgeschlossen" }
        let fertig = rest.filter { $0.status == "erfuellt" }
        let kats = Set(rest.map(\.kategorie))
        let moeglich = kats.sorted { $0.gefahrRang < $1.gefahrRang }

        var b = Bewertung(kategorie: nil, vorlaeufig: .rot, fall: nil, naechsterPunkt: nil, frage: nil, frageDeutsch: nil,
                          nachhaken: false, faelle: faelle, moeglich: moeglich, massnahmen: [])
        if let best = fertig.min(by: { $0.kategorie.gefahrRang < $1.kategorie.gefahrRang }) {
            b.kategorie = best.kategorie; b.vorlaeufig = best.kategorie; b.fall = best.id
        } else if kats.count == 1, let k = kats.first {
            b.kategorie = k; b.vorlaeufig = k; b.fall = rest.map(\.id).joined(separator: "/")
        } else if !rest.isEmpty {
            b.vorlaeufig = moeglich[0]
            let ziel = rest.first(where: { $0.id == gewaehlt }) ?? rest.min(by: { $0.kategorie.gefahrRang < $1.kategorie.gefahrRang })!
            if let p = ziel.bedingungen.first(where: { $0.status == "offen" })?.punkt, let punkt = rw.punkte[p] {
                let nach = stand.zuletztGefragt == p
                let l = nach ? punkt.nachhaken : punkt.frage
                b.naechsterPunkt = p
                b.nachhaken = nach
                b.frage = l.text(sprache)
                b.frageDeutsch = l.text("de") ?? l.text(nil)
            }
        } else {
            b.frage = widerspruchFrage.text(sprache)
            b.frageDeutsch = widerspruchFrage.text("de")
        }
        b.massnahmen = rest.filter { $0.status == "erfuellt" }.compactMap(\.massnahme)
        return b
    }

    // MARK: Übersetzung

    static let sprachnamen: [String: String] = [
        "de": "Deutsch", "en": "Englisch", "fr": "Französisch", "es": "Spanisch", "it": "Italienisch",
        "pt": "Portugiesisch", "nl": "Niederländisch", "pl": "Polnisch", "cs": "Tschechisch", "sk": "Slowakisch",
        "hu": "Ungarisch", "ro": "Rumänisch", "bg": "Bulgarisch", "hr": "Kroatisch", "sr": "Serbisch",
        "bs": "Bosnisch", "sq": "Albanisch", "el": "Griechisch", "tr": "Türkisch", "ru": "Russisch",
        "uk": "Ukrainisch", "ar": "Arabisch", "fa": "Persisch", "ku": "Kurdisch", "ps": "Paschtu",
        "ti": "Tigrinya", "so": "Somali", "zh": "Chinesisch", "ja": "Japanisch", "vi": "Vietnamesisch",
        "hi": "Hindi", "ur": "Urdu",
    ]

    /// Sprachname auf Deutsch, z. B. "fr" -> "Französisch"; unbekannt -> ICU-Name oder der Code.
    public static func sprachname(_ code: String) -> String {
        let c = Lokalisiert.sprachcode(code) ?? code
        return sprachnamen[c] ?? Locale(identifier: "de").localizedString(forLanguageCode: c) ?? c
    }

    /// Prompt, um eine Rückfrage ohne hinterlegte Übersetzung vom Modell übersetzen zu lassen.
    public static func uebersetzungsPrompt(frage: String, zielsprache: String) -> (system: String, user: String) {
        let code = Lokalisiert.sprachcode(zielsprache) ?? zielsprache
        let name = sprachname(code)
        let system = """
        Du übersetzt kurze Rückfragen und Anweisungen eines Sanitäters bei einer Sichtung (Massenanfall von Verletzten) in die Zielsprache \(name) (ISO-639-1: \(code)).
        Übersetze knapp und so, wie man es laut sagen würde. Medizinische Bedeutung exakt erhalten, nichts ergänzen, nichts weglassen.
        Gib NUR die Übersetzung aus – keine Anführungszeichen, keine Erklärung.
        """
        return (system, frage)
    }
}

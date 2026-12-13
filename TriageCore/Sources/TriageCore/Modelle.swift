import Foundation

// MARK: - Kategorie

public enum Kategorie: String, Codable, CaseIterable, Sendable {
    case rot, gelb, gruen, schwarz

    /// Gefahr-Reihenfolge: vorläufig gilt die gefährlichste noch mögliche Kategorie.
    public static let gefahrReihenfolge: [Kategorie] = [.rot, .schwarz, .gelb, .gruen]
    /// 0 = gefährlichste.
    public var gefahrRang: Int { Kategorie.gefahrReihenfolge.firstIndex(of: self) ?? 0 }
}

// MARK: - Wert

/// Bestätigter Befund. JSON: true/false oder Zahl (ganzzahlige Werte ohne ".0").
public enum Wert: Codable, Equatable, Sendable {
    case bool(Bool), zahl(Double)

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        self = .zahl(try c.decode(Double.self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let b): try c.encode(b)
        case .zahl(let z):
            if z.isFinite, z == z.rounded(), abs(z) < 1e15 { try c.encode(Int64(z)) } else { try c.encode(z) }
        }
    }

    /// Anzeige: "ja"/"nein" bzw. Zahl ohne unnötige Nachkommastellen.
    public var anzeige: String {
        switch self {
        case .bool(let b): return b ? "ja" : "nein"
        case .zahl(let z): return JSONWert.zahlText(z)
        }
    }

    var json: JSONWert {
        switch self {
        case .bool(let b): return .bool(b)
        case .zahl(let z): return .zahl(z)
        }
    }
}

// MARK: - Lokalisiert

/// Text in mehreren Sprachen. JSON: String (gilt als Deutsch) ODER {"de": "...", "en": "..."}.
public struct Lokalisiert: Codable, Sendable, Equatable, ExpressibleByStringLiteral {
    /// Sprachcode (ISO-639-1, klein) -> Text.
    public var texte: [String: String]

    public init(_ text: String) { texte = ["de": text] }

    public init(_ texte: [String: String]) {
        var t: [String: String] = [:]
        for (k, v) in texte { t[Lokalisiert.sprachcode(k) ?? k] = v }
        self.texte = t
    }

    public init(stringLiteral value: String) { self.init(value) }

    /// Vorhandene Sprachen: de zuerst, dann en, dann alphabetisch.
    public var sprachen: [String] {
        texte.keys.sorted { x, y in
            let rx = x == "de" ? 0 : x == "en" ? 1 : 2, ry = y == "de" ? 0 : y == "en" ? 1 : 2
            return rx != ry ? rx < ry : x < y
        }
    }

    /// Text in der gewünschten Sprache; nil, wenn diese Sprache fehlt.
    /// Ohne Sprache: Deutsch, sonst die erste vorhandene (en, dann alphabetisch).
    public func text(_ sprache: String?) -> String? {
        guard let sprache, let code = Lokalisiert.sprachcode(sprache) else {
            return sprachen.first.flatMap { texte[$0] }
        }
        return texte[code]
    }

    /// "de-DE", "EN_us", " en " -> "de" / "en"; leer -> nil.
    public static func sprachcode(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let teil = t.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
        return teil.isEmpty ? nil : teil
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            self.init(s)
        } else {
            self.init(try c.decode([String: String].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if texte.count == 1, let de = texte["de"] { try c.encode(de) } else { try c.encode(texte) }
    }
}

// MARK: - Regelwerk-Bausteine

/// Ein Befund-Punkt des Baums (z. B. "atmet", "atemfrequenz").
public struct Punkt: Codable, Sendable {
    /// "bool", "int" (oder "zahl"/"float" für Kommazahlen)
    public var typ: String
    /// Kurzbeschreibung für die Fall-Tabelle im Prompt.
    public var text: String
    public var frage: Lokalisiert
    public var nachhaken: Lokalisiert
    public var min: Double?
    public var max: Double?

    public init(typ: String = "bool", text: String, frage: Lokalisiert? = nil, nachhaken: Lokalisiert? = nil,
                min: Double? = nil, max: Double? = nil) {
        self.typ = typ
        self.text = text
        let f = frage ?? Lokalisiert(text + "?")
        self.frage = f
        self.nachhaken = nachhaken ?? f
        self.min = min
        self.max = max
    }

    public var istBool: Bool { typ == "bool" }

    enum CodingKeys: String, CodingKey { case typ, text, frage, nachhaken, min, max }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(typ: try c.decodeIfPresent(String.self, forKey: .typ) ?? "bool",
                  text: try c.decodeIfPresent(String.self, forKey: .text) ?? "",
                  frage: try c.decodeIfPresent(Lokalisiert.self, forKey: .frage),
                  nachhaken: try c.decodeIfPresent(Lokalisiert.self, forKey: .nachhaken),
                  min: try c.decodeIfPresent(Double.self, forKey: .min),
                  max: try c.decodeIfPresent(Double.self, forKey: .max))
    }
}

/// Bedingung eines Falls: true/false oder Vergleich wie ">30", "<=30" (auch ">=", "<", "==", "!=").
/// Eine Zahl im JSON wird als "==Zahl" gelesen.
public enum Bedingung: Codable, Sendable {
    case bool(Bool), vergleich(String)

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let s = try? c.decode(String.self) { self = .vergleich(s); return }
        let z = try c.decode(Double.self)
        self = .vergleich("==" + JSONWert.zahlText(z))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let b): try c.encode(b)
        case .vergleich(let s): try c.encode(s)
        }
    }

    /// Zerlegt einen Vergleich in Operator und Zahl; nil, wenn ungültig.
    static func zerlege(_ s: String) -> (op: String, zahl: Double)? {
        let t = s.trimmingCharacters(in: .whitespaces)
        for op in [">=", "<=", "==", "!=", ">", "<", "="] where t.hasPrefix(op) {
            guard let z = Double(t.dropFirst(op.count).trimmingCharacters(in: .whitespaces)) else { return nil }
            return (op, z)
        }
        return nil
    }

    /// Ist die Bedingung mit diesem Wert erfüllt?
    public func erfuellt(_ ist: Wert) -> Bool {
        switch (self, ist) {
        case (.bool(let soll), .bool(let b)): return soll == b
        case (.vergleich(let s), .zahl(let z)):
            guard let (op, x) = Bedingung.zerlege(s) else { return false }
            switch op {
            case ">": return z > x
            case "<": return z < x
            case ">=": return z >= x
            case "<=": return z <= x
            case "!=": return z != x
            default: return z == x
            }
        default: return false
        }
    }

    /// Text für die Fall-Tabelle.
    var tabellenText: String {
        switch self {
        case .bool(let b): return b ? "true" : "false"
        case .vergleich(let s): return s
        }
    }
}

public struct Fall: Codable, Sendable {
    public var id: String
    public var kategorie: Kategorie
    public var wenn: [String: Bedingung]
    public var massnahme: Lokalisiert?

    public init(id: String, kategorie: Kategorie, wenn: [String: Bedingung], massnahme: Lokalisiert? = nil) {
        self.id = id; self.kategorie = kategorie; self.wenn = wenn; self.massnahme = massnahme
    }
}

// MARK: - Regelwerk

public enum RegelwerkFehler: Error, LocalizedError, CustomStringConvertible, Sendable {
    case ungueltigesJSON(String)
    case ungueltig(String)

    public var description: String {
        switch self {
        case .ungueltigesJSON(let s): return "Regelwerk ist kein gültiges JSON: \(s)"
        case .ungueltig(let s): return "Regelwerk ungültig: \(s)"
        }
    }
    public var errorDescription: String? { description }
}

/// Ein Sichtungsbaum als flache Fall-Liste (Format siehe Rules/README.md).
public struct Regelwerk: Codable, Sendable {
    public var id: String
    public var name: String
    public var version: String?
    public var hinweis: String?
    public var punkte: [String: Punkt]
    public var reihenfolge: [String]
    public var faelle: [Fall]

    public init(id: String, name: String? = nil, version: String? = nil, hinweis: String? = nil,
                punkte: [String: Punkt], reihenfolge: [String]? = nil, faelle: [Fall]) {
        self.id = id
        self.name = name ?? id
        self.version = version
        self.hinweis = hinweis
        self.punkte = punkte
        self.reihenfolge = reihenfolge ?? punkte.keys.sorted()
        self.faelle = faelle
    }

    enum CodingKeys: String, CodingKey { case id, name, version, hinweis, punkte, reihenfolge, faelle }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decodeIfPresent(String.self, forKey: .version)
        let id = try c.decodeIfPresent(String.self, forKey: .id) ?? version ?? "regelwerk"
        self.init(id: id,
                  name: try c.decodeIfPresent(String.self, forKey: .name),
                  version: version,
                  hinweis: try c.decodeIfPresent(String.self, forKey: .hinweis),
                  punkte: try c.decode([String: Punkt].self, forKey: .punkte),
                  reihenfolge: try c.decodeIfPresent([String].self, forKey: .reihenfolge),
                  faelle: try c.decode([Fall].self, forKey: .faelle))
    }

    /// Lädt ein Regelwerk aus JSON. `id` (z. B. Dateiname ohne .json) gilt immer; `name` fällt auf `id` zurück,
    /// `reihenfolge` auf die Reihenfolge der Punkte im JSON.
    public static func laden(json: Data, id: String) throws -> Regelwerk {
        let roh: JSONWert
        do { roh = try JSONWert.parse(json) } catch { throw RegelwerkFehler.ungueltigesJSON(String(describing: error)) }
        guard case .objekt = roh else { throw RegelwerkFehler.ungueltig("oberste Ebene muss ein Objekt sein") }
        var r: Regelwerk
        do {
            r = try JSONDecoder().decode(Regelwerk.self, from: json)
        } catch let DecodingError.keyNotFound(k, ctx) {
            throw RegelwerkFehler.ungueltig("Feld \"\(k.stringValue)\" fehlt (\(pfad(ctx.codingPath)))")
        } catch let DecodingError.typeMismatch(_, ctx) {
            throw RegelwerkFehler.ungueltig("falscher Typ bei \(pfad(ctx.codingPath)): \(ctx.debugDescription)")
        } catch let DecodingError.dataCorrupted(ctx) {
            throw RegelwerkFehler.ungueltig("ungültiger Wert bei \(pfad(ctx.codingPath)): \(ctx.debugDescription)")
        } catch {
            throw RegelwerkFehler.ungueltig(String(describing: error))
        }
        r.id = id
        if roh["name"]?.alsText == nil { r.name = id }
        if roh["reihenfolge"] == nil, case .objekt(let p)? = roh["punkte"] { r.reihenfolge = p.map(\.0) }
        try r.pruefenUndErgaenzen()
        return r
    }

    public static func laden(url: URL) throws -> Regelwerk {
        let daten: Data
        do { daten = try Data(contentsOf: url) } catch {
            throw RegelwerkFehler.ungueltig("Datei \(url.lastPathComponent) nicht lesbar: \(error.localizedDescription)")
        }
        return try laden(json: daten, id: url.deletingPathExtension().lastPathComponent)
    }

    private static func pfad(_ p: [CodingKey]) -> String {
        p.isEmpty ? "oberste Ebene" : p.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
    }

    /// Prüft das Regelwerk und hängt Punkte, die in `reihenfolge` fehlen, hinten an.
    public mutating func pruefenUndErgaenzen() throws {
        if punkte.isEmpty { throw RegelwerkFehler.ungueltig("keine Punkte definiert") }
        if faelle.isEmpty { throw RegelwerkFehler.ungueltig("keine Fälle definiert") }
        for (name, p) in punkte where !["bool", "int", "zahl", "float"].contains(p.typ) {
            throw RegelwerkFehler.ungueltig("Punkt \"\(name)\" hat unbekannten Typ \"\(p.typ)\" (erlaubt: bool, int, zahl)")
        }
        for p in reihenfolge where punkte[p] == nil {
            throw RegelwerkFehler.ungueltig("\"reihenfolge\" nennt unbekannten Punkt \"\(p)\"")
        }
        var gesehen = Set<String>()
        for f in faelle {
            if !gesehen.insert(f.id).inserted { throw RegelwerkFehler.ungueltig("Fall-ID \"\(f.id)\" doppelt") }
            if f.wenn.isEmpty { throw RegelwerkFehler.ungueltig("Fall \"\(f.id)\" hat keine Bedingungen") }
            for (p, b) in f.wenn {
                guard let punkt = punkte[p] else {
                    throw RegelwerkFehler.ungueltig("Fall \"\(f.id)\" nutzt unbekannten Punkt \"\(p)\"")
                }
                switch b {
                case .bool:
                    if !punkt.istBool { throw RegelwerkFehler.ungueltig("Fall \"\(f.id)\": Punkt \"\(p)\" ist eine Zahl, Bedingung braucht einen Vergleich wie \">30\"") }
                case .vergleich(let s):
                    if punkt.istBool { throw RegelwerkFehler.ungueltig("Fall \"\(f.id)\": Punkt \"\(p)\" ist ja/nein, Bedingung muss true/false sein") }
                    if Bedingung.zerlege(s) == nil { throw RegelwerkFehler.ungueltig("Fall \"\(f.id)\": Vergleich \"\(s)\" ungültig (z. B. \">30\", \"<=30\")") }
                }
            }
        }
        for p in punkte.keys.sorted() where !reihenfolge.contains(p) { reihenfolge.append(p) }
    }
}

// MARK: - Stand und Ergebnisse

/// Bisher bestätigte Befunde eines Patienten (wird als JSON in Patient.standJSON gespeichert).
public struct Stand: Codable, Sendable, Equatable {
    public var werte: [String: Wert]
    /// Wörtliches Zitat je bestätigtem Punkt.
    public var zitate: [String: String]
    /// Punkt, nach dem zuletzt gefragt wurde (für Nachhaken).
    public var zuletztGefragt: String?
    /// Gesprächszustand der Methode „kern“ (gefragte Felder, letzte Frage, Nachhaken); nil bei Fallwahl.
    public var kern: KernZustand?

    public init() { werte = [:]; zitate = [:]; zuletztGefragt = nil; kern = nil }

    public init(werte: [String: Wert], zitate: [String: String] = [:], zuletztGefragt: String? = nil) {
        self.werte = werte; self.zitate = zitate; self.zuletztGefragt = zuletztGefragt
    }

    enum CodingKeys: String, CodingKey { case werte, zitate, zuletztGefragt, kern }

    /// Fehlende Felder sind erlaubt ("{}" = leerer Stand).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        werte = try c.decodeIfPresent([String: Wert].self, forKey: .werte) ?? [:]
        zitate = try c.decodeIfPresent([String: String].self, forKey: .zitate) ?? [:]
        zuletztGefragt = try c.decodeIfPresent(String.self, forKey: .zuletztGefragt)
        kern = try c.decodeIfPresent(KernZustand.self, forKey: .kern)
    }
}

public struct FallStatus: Sendable {
    public var id: String
    public var kategorie: Kategorie
    /// "erfuellt" | "moeglich" | "ausgeschlossen"
    public var status: String
    /// Je Bedingung in Reihenfolge: status "ok" | "offen" | "widerspricht"
    public var bedingungen: [(punkt: String, status: String)]
    public var massnahme: String?

    public init(id: String, kategorie: Kategorie, status: String, bedingungen: [(punkt: String, status: String)], massnahme: String?) {
        self.id = id; self.kategorie = kategorie; self.status = status; self.bedingungen = bedingungen; self.massnahme = massnahme
    }
}

public struct Bewertung: Sendable {
    /// Sichere Kategorie oder nil, solange noch etwas offen ist.
    public var kategorie: Kategorie?
    /// Gefährlichste noch mögliche Kategorie (bzw. die sichere).
    public var vorlaeufig: Kategorie
    /// Erfüllter Fall (bei eindeutiger Kategorie ohne erfüllten Fall: "R2/R3/…").
    public var fall: String?
    public var naechsterPunkt: String?
    /// Rückfrage in der Zielsprache; nil, wenn keine Frage nötig ist ODER die Übersetzung fehlt (dann frageDeutsch übersetzen).
    public var frage: String?
    public var frageDeutsch: String?
    /// true, wenn dieselbe Frage schon gestellt wurde und jetzt die Nachhak-Formulierung kommt.
    public var nachhaken: Bool
    public var faelle: [FallStatus]
    /// Noch mögliche Kategorien, gefährlichste zuerst.
    public var moeglich: [Kategorie]
    public var massnahmen: [String]

    public init(kategorie: Kategorie?, vorlaeufig: Kategorie, fall: String?, naechsterPunkt: String?, frage: String?,
                frageDeutsch: String?, nachhaken: Bool, faelle: [FallStatus], moeglich: [Kategorie], massnahmen: [String]) {
        self.kategorie = kategorie; self.vorlaeufig = vorlaeufig; self.fall = fall; self.naechsterPunkt = naechsterPunkt
        self.frage = frage; self.frageDeutsch = frageDeutsch; self.nachhaken = nachhaken; self.faelle = faelle
        self.moeglich = moeglich; self.massnahmen = massnahmen
    }

    /// Frage, die ein Übersetzungsschritt braucht: vorhanden auf Deutsch, aber nicht in der Zielsprache.
    public var brauchtUebersetzung: Bool { frage == nil && frageDeutsch != nil }
}

public struct PruefEintrag: Codable, Sendable, Equatable {
    public var punkt: String
    /// "ok" | "verworfen" | "hinweis" | "fehler"
    public var ergebnis: String
    public var detail: String

    public init(punkt: String, ergebnis: String, detail: String) {
        self.punkt = punkt; self.ergebnis = ergebnis; self.detail = detail
    }
}

public struct Gespraechsschritt: Codable, Sendable, Identifiable {
    public var id: UUID
    public var zeit: Date
    /// Was gesagt wurde (Grundlage der Zitatprüfung), in Originalsprache.
    public var wortlaut: String
    public var sprache: String?
    /// Rückfrage der App nach diesem Schritt (Zielsprache, sonst Deutsch).
    public var appFrage: String?
    public var kategorie: Kategorie?
    public var vorlaeufig: Kategorie
    /// Punkte, deren Zitat verworfen wurde (Gründe in den PruefEintraegen).
    public var verworfen: [String]

    public init(id: UUID = UUID(), zeit: Date = Date(), wortlaut: String, sprache: String? = nil, appFrage: String? = nil,
                kategorie: Kategorie? = nil, vorlaeufig: Kategorie = .rot, verworfen: [String] = []) {
        self.id = id; self.zeit = zeit; self.wortlaut = wortlaut; self.sprache = sprache; self.appFrage = appFrage
        self.kategorie = kategorie; self.vorlaeufig = vorlaeufig; self.verworfen = verworfen
    }
}

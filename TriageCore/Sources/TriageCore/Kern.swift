import Foundation

// Methode „kern“ (Gewinner des Nachtlaufs 12./13.12.2026) – 1:1-Port von triage-app/core/triage_core/kern.py
// und protokoll.py. Gleichheit mit Python wird in KernTests gegen aufgezeichnete Python-Läufe geprüft.
//
// Das Modell ist nur der Stenograf, der Code ist der Arzt. Pro Äußerung:
//   1. EXTRAKTION (Modell): je Befund {zitat, wert ∈ ja/nein/nicht_gesagt}, AF als Zahl. JSON-Schema per
//      Constrained Decoding erzwungen. Die letzte App-Frage geht mit (Kurzantworten „nö“ verstehen).
//   2. PRÜFUNGEN (Code): Zitat gesagt? Zahl im Zitat? Ein-Wort-Antwort ohne Frage? Widerspruch?
//   3. GEGENCHECK (Modell): „Sagt dieses Zitat wirklich X?“ – nur „ja“ zählt, sonst bleibt das Feld offen.
//   4. ENTSCHEIDUNG (Code): mSTaRT als Wenn-dann-Kette (KernProtokoll.label); fehlt etwas, alle noch möglichen
//      Kategorien ausrechnen (KernProtokoll.offen). Bleibt nur eine übrig: fertig.
//   5. RÜCKFRAGE (Code): das offene Feld, das im Mittel die meisten Kategorien ausschließt (bis zu 3 gebündelt).

// MARK: - Protokoll (protokoll.py)

public enum KernVariante: String, Codable, Sendable, CaseIterable {
    /// mSTaRT-Checkliste 2025: AF < 10 oder > 30 → rot, keine Atmung (nach Atemweg freimachen) → schwarz.
    case mstart2025
    /// TriageEdge / Feldkrankenhaus: keine Atmung → rot, Stridor → rot.
    case feldkh
    /// START (USA): Blutung nicht im Algorithmus, nur AF > 30 → rot.
    case start
}

public typealias KernFelder = [String: Wert]

public enum KernProtokoll {
    static func zahl(_ w: Wert?) -> Double? { if case .zahl(let z)? = w { return z }; return nil }
    static func bool(_ w: Wert?) -> Bool? { if case .bool(let b)? = w { return b }; return nil }

    static func afRot(_ af: Double, _ v: KernVariante) -> Bool { af > 30 || (v != .start && af < 10) }

    /// Logischer Abschluss: AF > 0 ⇒ atmet; atmet = nein ⇒ nicht gehfähig.
    public static func schliesse(_ f: KernFelder) -> KernFelder {
        var f = f
        if let af = zahl(f["atemfrequenz"]), af > 0, f["atmet"] == nil { f["atmet"] = .bool(true) }
        if bool(f["atmet"]) == false, f["gehfaehig"] == nil { f["gehfaehig"] = .bool(false) }
        return f
    }

    /// Kategorie nach Protokoll; nil, wenn ein nötiges Feld fehlt.
    public static func label(_ f0: KernFelder, _ v: KernVariante = .mstart2025) -> Kategorie? {
        let f = schliesse(f0)
        guard let g = bool(f["gehfaehig"]) else { return nil }
        if g { return .gruen }
        if v != .start {
            guard let b = bool(f["kritische_blutung"]) else { return nil }
            if b { return .rot }
        }
        guard let a = bool(f["atmet"]) else { return nil }
        if !a { return v == .feldkh ? .rot : .schwarz }
        if v == .feldkh, bool(f["stridor"]) == true { return .rot }
        guard let af = zahl(f["atemfrequenz"]) else { return nil }
        if afRot(af, v) { return .rot }
        guard let p = bool(f["radialispuls"]) else { return nil }
        if !p { return .rot }
        guard let b2 = bool(f["befolgt"]) else { return nil }
        if !b2 { return .rot }
        if v == .feldkh, f["stridor"] == nil { return nil }
        return .gelb
    }

    /// Alle Kategorien, die durch Belegen der fehlenden Felder noch erreichbar sind (Brute-Force, klein).
    public static func offen(_ f0: KernFelder, _ v: KernVariante = .mstart2025) -> Set<Kategorie> {
        var felder = ["gehfaehig", "kritische_blutung", "atmet", "atemfrequenz", "radialispuls", "befolgt"]
        if v == .feldkh { felder.append("stridor") }
        let f = schliesse(f0)
        let fehl = felder.filter { f[$0] == nil }
        func werte(_ k: String) -> [Wert] { k == "atemfrequenz" ? [.zahl(5), .zahl(20), .zahl(40)] : [.bool(true), .bool(false)] }
        var out = Set<Kategorie>()
        func rek(_ i: Int, _ cur: KernFelder) {
            if i == fehl.count {
                if let l = label(cur, v) { out.insert(l) }
                return
            }
            let k = fehl[i]
            for w in werte(k) {
                var nxt = cur
                nxt[k] = w
                if k == "atmet", w == .bool(false), (zahl(nxt["atemfrequenz"]) ?? 0) > 0 { continue }
                if k == "atemfrequenz", bool(nxt["atmet"]) == false {
                    if w != werte(k)[0] { continue }
                    nxt["atemfrequenz"] = .zahl(0)
                }
                rek(i + 1, nxt)
            }
        }
        rek(0, f)
        return out
    }
}

// MARK: - Texte und Parameter

/// Alle Texte der Methode (Standard = Nachtlauf kern-v5). Überschreibbar, z. B. aus der Web-App übernommen.
public struct KernTexte: Codable, Sendable, Equatable {
    public var extraktion: String
    public var extraStridor: String
    public var extraPulsStreng: String
    public var verify: String
    public var verifySammel: String
    public var positiv: [String: String]
    public var positivPulsStreng: String
    public var negativ: [String: String]
    /// Rückfragen je Feld und Sprache: [Frage, Nachhaken]
    public var frage: [String: [String: [String]]]
    /// Kurzformen für Sammelfragen je Sprache
    public var kurz: [String: [String: String]]
    public var sammelEinleitung: [String: String]

    public static let standard = KernTexte(
        extraktion: """
        You extract triage findings from what a paramedic just said about ONE patient (any language).
        You get the app's last question (may be empty) and the new utterance. For EACH finding give first "zitat" (a short
        verbatim piece of the utterance that states it, or "" if not stated) and then "wert".
        Findings:
        - gehfaehig: can walk on their own. Sitting, standing up briefly, or being carried is NOT walking.
        - kritische_blutung: life-threatening / spurting / heavy external bleeding (yes); bleeding stopped, minor, or "no severe bleeding" (no).
        - atmet: is breathing (after opening the airway).
        - atemfrequenz: breaths per minute as integer ("8 in 15 seconds" = 32, number words in any language -> digits); null if no number.
        - radialispuls: radial / wrist pulse palpable.
        - befolgt: follows simple commands (squeezes hand, opens eyes ON REQUEST). Merely awake, moaning, eyes open or talking is NOT stated.
        {extra}
        Rules: wert is "ja", "nein" or "nicht_gesagt". Never guess, never infer one finding from another. Mind negations.
        If the paramedic corrects themselves, the LAST statement counts. Ignore statements about other patients.
        If the app asked about a finding and the answer is short ("yes", "nope", "no idea"), it refers to that finding;
        "don't know / not checked" = nicht_gesagt.
        """,
        extraStridor: "- stridor: inspiratory stridor / whistling breath after smoke or heat (inhalation injury).",
        extraPulsStreng: "- radialispuls: only if the paramedic actually FELT a pulse at the wrist. A hand squeeze or following commands is 'befolgt', NOT a pulse.",
        verify: "You check one claim against what a paramedic said about ONE patient (any language). Answer \"ja\" only if the quote, read in context, clearly and explicitly states the claim about THIS patient; \"nein\" if it states the opposite or something else; \"unklar\" otherwise. JSON {\"antwort\": \"ja|nein|unklar\"}.",
        verifySammel: "You check several independent claims against what a paramedic said about ONE patient (any language). For EACH claim id answer \"ja\" only if its quote, read in context, clearly and explicitly states that claim about THIS patient; \"nein\" if it states the opposite or something else; \"unklar\" otherwise. Judge each claim on its own. JSON {\"c0\": \"ja|nein|unklar\", ...}.",
        positiv: [
            "gehfaehig": "the patient can WALK on their own (sitting up or standing briefly is NOT walking)",
            "atmet": "the patient is breathing",
            "radialispuls": "a radial/wrist pulse is palpable",
            "befolgt": "the patient follows a command (e.g. squeezes hand on request)",
            "kritische_blutung": "there is life-threatening, heavy or spurting external bleeding right now (an injury, amputation or blood on clothes alone does NOT state this)",
            "stridor": "there is stridor",
        ],
        positivPulsStreng: "a pulse was actually FELT/palpated at the wrist (radial pulse) of this patient; squeezing a hand, following commands, moving, talking, skin colour or 'looks stable' do NOT state a pulse",
        negativ: [
            "kritische_blutung": "there is NO life-threatening/heavy bleeding", "stridor": "there is NO stridor",
            "gehfaehig": "the patient cannot walk", "atmet": "the patient is not breathing",
            "radialispuls": "no radial pulse", "befolgt": "the patient does not follow commands",
        ],
        frage: [
            "de": [
                "gehfaehig": ["Kann die Person selbst gehen?", "Bitte sie aufzustehen und ein paar Schritte zu gehen – klappt das?"],
                "kritische_blutung": ["Gibt es eine starke, lebensbedrohliche Blutung?", "Spritzt oder läuft Blut stark aus einer Wunde – ja oder nein?"],
                "atmet": ["Atmet die Person (nach Freimachen der Atemwege)?", "Kopf überstrecken, sehen, hören, fühlen – ist Atmung da?"],
                "atemfrequenz": ["Wie schnell atmet sie pro Minute?", "Zähl 15 Sekunden die Atemzüge und sag mir die Zahl."],
                "radialispuls": ["Ist der Puls am Handgelenk tastbar?", "Zwei Finger innen ans Handgelenk, daumenseitig – spürst du einen Puls?"],
                "befolgt": ["Befolgt die Person Aufforderungen, z. B. drückt sie deine Hand?", "Sag ihr: ‚Drück meine Hand.‘ – macht sie das?"],
                "stridor": ["Gibt es ein pfeifendes Atemgeräusch (Stridor) nach Rauch-/Hitzeeinwirkung?", "Hörst du beim Einatmen ein Pfeifen?"],
            ],
            "en": [
                "gehfaehig": ["Can the person walk on their own?", "Ask them to stand up and take a few steps – can they?"],
                "kritische_blutung": ["Is there severe, life-threatening bleeding?", "Is blood spurting or pouring from a wound – yes or no?"],
                "atmet": ["Is the person breathing (after opening the airway)?", "Tilt the head back, look, listen, feel – any breathing?"],
                "atemfrequenz": ["How many breaths per minute?", "Count the breaths for 15 seconds and tell me the number."],
                "radialispuls": ["Can you feel a pulse at the wrist?", "Two fingers on the inside of the wrist, thumb side – do you feel a pulse?"],
                "befolgt": ["Does the person follow commands, e.g. squeeze your hand?", "Tell them: 'Squeeze my hand.' – do they?"],
                "stridor": ["Is there a whistling breath sound (stridor) after smoke or heat?", "Do you hear a whistle when they breathe in?"],
            ],
        ],
        kurz: [
            "de": ["gehfaehig": "Kann sie selbst gehen?", "kritische_blutung": "Starke Blutung?", "atmet": "Atmet sie?",
                   "atemfrequenz": "Atemfrequenz pro Minute?", "radialispuls": "Puls am Handgelenk tastbar?",
                   "befolgt": "Befolgt sie Aufforderungen (Hand drücken)?", "stridor": "Pfeifendes Atemgeräusch (Stridor)?"],
            "en": ["gehfaehig": "Can they walk?", "kritische_blutung": "Severe bleeding?", "atmet": "Breathing?",
                   "atemfrequenz": "Breaths per minute?", "radialispuls": "Wrist pulse palpable?",
                   "befolgt": "Follows commands (squeeze hand)?", "stridor": "Whistling breath (stridor)?"],
        ],
        sammelEinleitung: ["de": "Noch kurz:", "en": "Quickly:"]
    )

    /// Rückfrage in einer Sprache; nil, wenn es sie dort nicht gibt (dann übersetzen lassen).
    public func frageText(felder: [String], nachhaken: Bool, sprache: String) -> String? {
        if felder.count == 1 {
            guard let paar = frage[sprache]?[felder[0]], paar.count == 2 else { return nil }
            return nachhaken ? paar[1] : paar[0]
        }
        guard let k = kurz[sprache], let e = sammelEinleitung[sprache] else { return nil }
        var teile: [String] = []
        for f in felder { guard let t = k[f] else { return nil }; teile.append(t) }
        return e + " " + teile.joined(separator: " ")
    }
}

/// Schalter der Methode (Standard = configs/kern-v5.json des Nachtlaufs).
public struct KernParameter: Codable, Sendable, Equatable {
    public var variante: KernVariante = .mstart2025
    public var verifiziere = true
    public var verifyAlarm = true
    /// Gegenchecks in einem Modellaufruf (≈ ⅓ weniger Aufrufe, auf dem Test gleich gut bei Rot).
    public var verifySammel = false
    public var fragekontext = true
    /// "wert" = nach Nutzen, "reihenfolge" = mSTaRT-Reihenfolge
    public var politik = "wert"
    public var sammelK = 3
    public var zahlFix = true
    public var gehKonsistenz = true
    public var pulsStreng = true
    public var rotKurz = false
    public var polaritaet = false
    public var maxRunden = 6
    public init() {}
}

// MARK: - Zustand und Ergebnis

/// Gesprächszustand von kern (zusätzlich zu Stand.werte), wird im Stand gespeichert.
public struct KernZustand: Codable, Sendable, Equatable {
    public var gefragt: [String] = []
    public var frageText: String? = nil
    public var uebersprungen: [String] = []
    public var nachgehakt: [String] = []
    public init() {}
}

/// Ablaufspur eines Schritts (zum Anzeigen/Debuggen, wie `trace` in Python).
public struct KernSpur: Sendable {
    public struct Aufruf: Sendable { public var zweck: String; public var system: String; public var user: String; public var schema: String; public var antwort: String }
    public struct Pruefung: Sendable { public var feld: String; public var schritt: String; public var ok: Bool; public var detail: String; public var zitat: String?; public var wert: String? }
    public struct Frage: Sendable { public var feld: String; public var erwartetOffen: Double; public var nuetzlich: Bool; public var uebersprungen: Bool; public var rang: Int? }
    public var aufrufe: [Aufruf] = []
    public var pruefungen: [Pruefung] = []
    public var moeglich: [Kategorie] = []
    public var entscheidung: String? = nil
    public var fragewahl: [Frage] = []
}

public struct KernErgebnis: Sendable {
    public var kategorie: Kategorie?
    public var vorlaeufig: Kategorie
    public var moeglich: [Kategorie]
    /// Felder der Rückfrage (leer = keine Frage)
    public var gefragteFelder: [String]
    /// true, wenn eine einzelne Frage zum zweiten Mal (Nachhaken-Formulierung) kommt
    public var nachhaken: Bool
    /// Rückfrage auf Deutsch (wie im Nachtlauf getestet)
    public var frageDeutsch: String?
    public var felder: KernFelder
    public var zitate: [String: String]
    public var zustand: KernZustand
    public var spur: KernSpur
}

/// Modellaufruf: (system, user, jsonSchema) → Antworttext.
public typealias KernModell = (_ system: String, _ user: String, _ jsonSchema: String) async throws -> String

// MARK: - Ablauf

public enum KernAblauf {
    static let BOOL = ["gehfaehig", "kritische_blutung", "atmet", "radialispuls", "befolgt"]
    static let ORDNUNG = ["gehfaehig", "kritische_blutung", "atmet", "atemfrequenz", "radialispuls", "befolgt", "stridor"]
    static let BERUHIGEND: [String: Bool] = ["gehfaehig": true, "kritische_blutung": false, "atmet": true,
                                              "radialispuls": true, "befolgt": true, "stridor": false]
    static let NEG = try! NSRegularExpression(
        pattern: "\\b(nicht|kein\\w*|nein|nee|nö|no|not|none|nothing|without|ohne|never|nie|yok|değil|hayır|ни|не|немає|ні|нет|لا|ليس|لم|غير|sin|nada|nunca|ningún|ninguna|cannot|can't|isn't|doesn't|won't|unable)\\b|n't",
        options: [.caseInsensitive])
    public static let verifySchema = #"{"type": "object", "properties": {"antwort": {"enum": ["ja", "nein", "unklar"]}}, "required": ["antwort"]}"#

    /// JSON-Schema der Extraktion (gleiche Schlüsselreihenfolge wie Python).
    public static func schema(mitStridor: Bool) -> String {
        let b = JSONWert.objekt([("type", .text("object")),
                                 ("properties", .objekt([("zitat", .objekt([("type", .text("string"))])),
                                                         ("wert", .objekt([("enum", .liste([.text("ja"), .text("nein"), .text("nicht_gesagt")]))]))])),
                                 ("required", .liste([.text("zitat"), .text("wert")]))])
        let af = JSONWert.objekt([("type", .text("object")),
                                  ("properties", .objekt([("zitat", .objekt([("type", .text("string"))])),
                                                          ("zahl", .objekt([("anyOf", .liste([.objekt([("type", .text("integer"))]), .objekt([("type", .text("null"))])]))]))])),
                                  ("required", .liste([.text("zitat"), .text("zahl")]))])
        let order = ["gehfaehig", "kritische_blutung", "atmet", "atemfrequenz", "radialispuls", "befolgt"] + (mitStridor ? ["stridor"] : [])
        return JSONWert.objekt([("type", .text("object")),
                                ("properties", .objekt(order.map { ($0, $0 == "atemfrequenz" ? af : b) })),
                                ("required", .liste(order.map { .text($0) }))]).json
    }

    public static func systemPrompt(_ t: KernTexte, _ p: KernParameter) -> String {
        let extra = [p.variante == .feldkh ? t.extraStridor : "", p.pulsStreng ? t.extraPulsStreng : ""].filter { !$0.isEmpty }
        return t.extraktion.replacingOccurrences(of: "{extra}", with: extra.joined(separator: "\n"))
    }

    static func objekt(_ s: String) -> JSONWert {
        guard let a = s.firstIndex(of: "{"), let e = s.lastIndex(of: "}"), a < e,
              let d = try? JSONWert.parse(String(s[a...e])), case .objekt = d else { return .objekt([]) }
        return d
    }

    static func rotZeichen(_ s: KernFelder, _ v: KernVariante) -> Bool {
        let af = KernProtokoll.zahl(s["atemfrequenz"])
        let atmet = KernProtokoll.bool(s["atmet"])
        if KernProtokoll.bool(s["kritische_blutung"]) == true, v != .start { return true }
        if atmet == false, v == .feldkh { return true }
        if atmet != false, let af, af > 30 || (af < 10 && af > 0 && v != .start) { return true }
        if atmet == true || (af ?? 0) > 0 {
            if KernProtokoll.bool(s["radialispuls"]) == false || KernProtokoll.bool(s["befolgt"]) == false
                || (v == .feldkh && KernProtokoll.bool(s["stridor"]) == true) { return true }
        }
        return false
    }

    /// Entscheidungswert aller offenen Felder (kleiner = nützlicher); Rang nur für nützliche, nicht übersprungene.
    public static func bewerteFragen(_ s0: KernFelder, _ v: KernVariante, uebersprungen: Set<String>, politik: String) -> [KernSpur.Frage] {
        let s = KernProtokoll.schliesse(s0)
        var felder = ORDNUNG.filter { ($0 != "stridor" || v == .feldkh) && s[$0] == nil }
        if v == .start { felder.removeAll { $0 == "kritische_blutung" } }
        let jetzt = Double(KernProtokoll.offen(s, v).count)
        var out: [(KernSpur.Frage, Int)] = []
        for (i, f) in felder.enumerated() {
            let werte: [Wert] = f == "atemfrequenz" ? [.zahl(5), .zahl(20), .zahl(40)] : [.bool(true), .bool(false)]
            var summe = 0
            for w in werte { var x = s; x[f] = w; summe += KernProtokoll.offen(x, v).count }
            let sc = Double(summe) / Double(werte.count)
            out.append((KernSpur.Frage(feld: f, erwartetOffen: sc, nuetzlich: sc < jetzt - 1e-9,
                                       uebersprungen: uebersprungen.contains(f), rang: nil), i))
        }
        let kand = out.filter { $0.0.nuetzlich && !$0.0.uebersprungen }
            .sorted { (a, b) in
                let ka = politik == "wert" ? a.0.erwartetOffen : 0, kb = politik == "wert" ? b.0.erwartetOffen : 0
                return ka != kb ? ka < kb : a.1 < b.1
            }
        var rang: [String: Int] = [:]
        for (r, x) in kand.enumerated() { rang[x.0.feld] = r + 1 }
        return out.map { var f = $0.0; f.rang = rang[f.feld]; return f }
    }

    /// Eine Äußerung verarbeiten. `text` = was gesagt wurde (leer nur bei reinem Audio: dann keine Zitatprüfung).
    public static func schritt(text: String, felder s0: KernFelder, zitate z0: [String: String], zustand st: KernZustand,
                               texte T: KernTexte = .standard, parameter p: KernParameter = KernParameter(),
                               modell: KernModell) async throws -> KernErgebnis {
        let v = p.variante
        var spur = KernSpur()
        var s = s0
        var zitate = z0
        let gefragt = st.gefragt
        let ohneText = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let POS: [String: String] = p.pulsStreng ? T.positiv.merging(["radialispuls": T.positivPulsStreng]) { $1 } : T.positiv

        // ---------- 1. Extraktion
        let system = systemPrompt(T, p)
        let appFrage = p.fragekontext ? (st.frageText ?? "") : ""
        let user = JSONWert.objekt([("app_frage", .text(appFrage)), ("gesagt", .text(text))]).json
        let sch = schema(mitStridor: v == .feldkh)
        let roh = try await modell(system, user, sch)
        spur.aufrufe.append(.init(zweck: "extraktion", system: system, user: user, schema: sch, antwort: roh))
        let d = objekt(roh)

        func log(_ f: String, _ schritt: String, _ ok: Bool, _ detail: String, _ z: String? = nil, _ w: String? = nil) {
            spur.pruefungen.append(.init(feld: f, schritt: schritt, ok: ok, detail: detail, zitat: z, wert: w))
        }

        // ---------- 2. Prüfungen im Code
        var neu: [(String, Wert)] = []
        var zitatVon: [String: String] = [:]
        if case .objekt(let paare) = d {
            for (f, vv) in paare {
                guard case .objekt = vv else { continue }
                let z = (vv["zitat"]?.alsText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                zitatVon[f] = z
                if f == "atemfrequenz" {
                    guard case .zahl(let n)? = vv["zahl"] else { continue }
                    var grund: String? = (Belegpruefung.evidenceOK(z, text: text) || ohneText) ? nil : "Zitat nicht gesagt"
                    if grund == nil, !Belegpruefung.belegZahlOK(n, beleg: z) { grund = "Zahl steht nicht im Zitat" }
                    if grund == nil, !(0...80).contains(n) { grund = "außerhalb 0–80" }
                    let nInt = Double(Int(n))
                    log(f, "beleg", grund == nil, grund ?? "Zitat gesagt, Zahl passt", z, JSONWert.zahlText(n))
                    if grund == nil { neu.removeAll { $0.0 == f }; neu.append((f, .zahl(nInt))) }
                    continue
                }
                guard let w = vv["wert"]?.alsText, w == "ja" || w == "nein" else { continue }
                let wert = w == "ja"
                var grund: String? = (Belegpruefung.evidenceOK(z, text: text) || ohneText) ? nil : "Zitat nicht gesagt"
                if grund == nil, p.polaritaet, wert == BERUHIGEND[f] {
                    let hatNeg = NEG.firstMatch(in: z, range: NSRange(z.startIndex..., in: z)) != nil
                    if (wert && hatNeg) || (!wert && !hatNeg) { grund = "Polarität fraglich" }
                }
                log(f, "beleg", grund == nil, grund ?? "Zitat steht wörtlich im Gesagten", z, w)
                if grund == nil { neu.removeAll { $0.0 == f }; neu.append((f, .bool(wert))) }
            }
        }

        // ---------- 3. Absichern + Gegencheck
        var out: [(String, Wert)] = []
        var pruef: [(String, Bool, String)] = []
        for (f, w) in neu {
            let z = zitatVon[f] ?? ""
            let kurz = z.split(whereSeparator: { $0.isWhitespace }).count < 2
            if !gefragt.contains(f), kurz, !(f == "atemfrequenz" && p.zahlFix) {
                log(f, "kurzantwort", false, "Ein-Wort-Zitat, aber nach diesem Feld wurde nicht gefragt", z, w.anzeige); continue
            }
            if f != "atemfrequenz", let alt = s[f], alt != w, !gefragt.contains(f), case .bool(let b) = w, b == BERUHIGEND[f] {
                log(f, "entwarnung", false, "würde einen Alarmwert ungefragt entwarnen", z, w.anzeige); continue
            }
            if p.verifiziere, f != "atemfrequenz", case .bool(let b) = w, (b == BERUHIGEND[f] || p.verifyAlarm), !(gefragt.contains(f) && kurz) {
                pruef.append((f, b, z)); continue
            }
            out.append((f, w))
        }
        if !pruef.isEmpty {
            var antworten: [String: String] = [:]
            if p.verifySammel, pruef.count > 1 {
                let claims: [(String, JSONWert)] = pruef.enumerated().map { (i, x) in
                    ("c\(i)", .objekt([("zitat", .text(x.2)), ("aussage", .text(x.1 ? POS[x.0] ?? x.0 : T.negativ[x.0] ?? x.0))]))
                }
                let schS = JSONWert.objekt([("type", .text("object")),
                                            ("properties", .objekt(claims.map { ($0.0, .objekt([("enum", .liste([.text("ja"), .text("nein"), .text("unklar")]))])) })),
                                            ("required", .liste(claims.map { .text($0.0) }))]).json
                let u = JSONWert.objekt([("gesagt", .text(text)), ("behauptungen", .objekt(claims))]).json
                let r = (try? await modell(T.verifySammel, u, schS)) ?? "{}"
                spur.aufrufe.append(.init(zweck: "gegencheck (gebündelt)", system: T.verifySammel, user: u, schema: schS, antwort: r))
                let a = objekt(r)
                for (i, x) in pruef.enumerated() { antworten[x.0] = a["c\(i)"]?.alsText ?? "unklar" }
            } else {
                for (f, w, z) in pruef {
                    let aussage = w ? POS[f] ?? f : T.negativ[f] ?? f
                    let u = JSONWert.objekt([("gesagt", .text(text)), ("zitat", .text(z)), ("aussage", .text(aussage))]).json
                    let r = (try? await modell(T.verify, u, verifySchema)) ?? "{}"
                    spur.aufrufe.append(.init(zweck: "gegencheck \(f)", system: T.verify, user: u, schema: verifySchema, antwort: r))
                    antworten[f] = objekt(r)["antwort"]?.alsText ?? "unklar"
                }
            }
            for (f, w, z) in pruef {
                let aussage = w ? POS[f] ?? f : T.negativ[f] ?? f
                let ok = antworten[f] == "ja"
                log(f, "gegencheck", ok, "„\(aussage)“ → Modell sagt \(antworten[f] ?? "unklar")", z, w ? "ja" : "nein")
                if ok { out.append((f, .bool(w))) }
            }
        }
        if p.gehKonsistenz, out.contains(where: { $0.0 == "gehfaehig" && $0.1 == .bool(true) }), !gefragt.contains("gehfaehig") {
            var probe = s
            for (k, w) in out where k != "gehfaehig" { probe[k] = w }
            var mitAtmung = probe
            if mitAtmung["atmet"] == nil { mitAtmung["atmet"] = .bool(true) }
            if rotZeichen(mitAtmung, v) || KernProtokoll.bool(probe["atmet"]) == false {
                out.removeAll { $0.0 == "gehfaehig" }
                log("gehfaehig", "konsistenz", false, "gehfähig = ja passt nicht zu einem Alarmbefund → nachfragen")
            }
        }

        // ---------- 4. Zustand + Entscheidung
        for (k, w) in out { s[k] = w; if let z = zitatVon[k], !z.isEmpty { zitate[k] = z } }
        s = KernProtokoll.schliesse(s)
        var kat = KernProtokoll.label(s, v)
        let mog = KernProtokoll.offen(s, v)
        spur.moeglich = Kategorie.gefahrReihenfolge.filter { mog.contains($0) }
        if kat != nil { spur.entscheidung = "Protokoll vollständig durchlaufen" }
        if kat == nil, mog.count == 1 { kat = mog.first; spur.entscheidung = "Nur noch eine Kategorie möglich" }
        if kat == nil, p.rotKurz, rotZeichen(s, v), KernProtokoll.bool(s["gehfaehig"]) != true { kat = .rot; spur.entscheidung = "Rot-Kurzschluss" }

        // ---------- 5. Rückfrage
        var ueb = Set(st.uebersprungen)
        let nach = Set(st.nachgehakt)
        var felder: [String] = []
        var frage: String? = nil
        var nachhaken = false
        if kat == nil {
            var offenGefragt: [String] = []
            for g in gefragt where s[g] == nil && !out.contains(where: { $0.0 == g }) {
                if nach.contains(g) { ueb.insert(g) } else { offenGefragt.append(g) }
            }
            let bew = bewerteFragen(s, v, uebersprungen: ueb, politik: p.politik)
            spur.fragewahl = bew
            let rang = bew.filter { $0.rang != nil }.sorted { $0.rang! < $1.rang! }.map(\.feld)
            felder = Array(rang.filter { offenGefragt.contains($0) }.prefix(p.sammelK))
            felder += Array(rang.filter { !felder.contains($0) }.prefix(max(0, p.sammelK - felder.count)))
            if felder.count == 1 {
                nachhaken = nach.contains(felder[0]) || gefragt.contains(felder[0])
            }
            if !felder.isEmpty { frage = T.frageText(felder: felder, nachhaken: nachhaken, sprache: "de") }
        }
        let vorl = kat ?? [Kategorie.rot, .schwarz, .gelb, .gruen].first(where: { mog.contains($0) }) ?? .rot
        var z = KernZustand()
        z.gefragt = felder
        z.frageText = frage
        z.uebersprungen = ueb.sorted()
        z.nachgehakt = nach.union(felder.filter { gefragt.contains($0) }).sorted()
        return KernErgebnis(kategorie: kat, vorlaeufig: vorl, moeglich: spur.moeglich, gefragteFelder: felder,
                            nachhaken: nachhaken, frageDeutsch: frage, felder: s, zitate: zitate, zustand: z, spur: spur)
    }
}

// MARK: - Anbindung an die App (Stand, Bewertung, Prüfeinträge)

extension KernAblauf {
    /// Rückfrage in der Zielsprache (nil = dort nicht hinterlegt → App lässt übersetzen) und auf Deutsch.
    static func fragen(felder: [String], nachhaken: Bool, sprache: String?, texte: KernTexte) -> (String?, String?) {
        guard !felder.isEmpty else { return (nil, nil) }
        let de = texte.frageText(felder: felder, nachhaken: nachhaken, sprache: "de")
        let code = sprache.flatMap(Lokalisiert.sprachcode) ?? "de"
        return (code == "de" ? de : texte.frageText(felder: felder, nachhaken: nachhaken, sprache: code), de)
    }

    /// Bewertung für die Oberfläche. Kategorie, Vorläufig und Rückfrage kommen aus kern; Fall-Name und Maßnahmen
    /// nur zur Anzeige aus dem Regelwerk (und nur, wenn dessen Kategorie mit kern übereinstimmt).
    public static func bewertung(kategorie: Kategorie?, vorlaeufig: Kategorie, moeglich: [Kategorie], gefragteFelder: [String],
                                 nachhaken: Bool, werte: KernFelder, regelwerk: Regelwerk, sprache: String?,
                                 texte: KernTexte = .standard) -> Bewertung {
        let rw = TriageAblauf.bewerte(stand: Stand(werte: werte), regelwerk: regelwerk, gewaehlt: nil, sprache: sprache)
        let (frage, deutsch) = fragen(felder: gefragteFelder, nachhaken: nachhaken, sprache: sprache, texte: texte)
        let passt = kategorie != nil && rw.kategorie == kategorie
        return Bewertung(kategorie: kategorie, vorlaeufig: vorlaeufig, fall: passt ? rw.fall : nil,
                         naechsterPunkt: gefragteFelder.first, frage: frage, frageDeutsch: deutsch, nachhaken: nachhaken,
                         faelle: rw.faelle, moeglich: moeglich, massnahmen: passt ? rw.massnahmen : [])
    }

    /// Bewertung aus einem gespeicherten Stand neu berechnen (ohne Modell), z. B. beim Öffnen eines Patienten.
    public static func bewertung(stand: Stand, regelwerk: Regelwerk, sprache: String?, parameter p: KernParameter = KernParameter(),
                                 texte: KernTexte = .standard) -> Bewertung {
        let s = KernProtokoll.schliesse(stand.werte)
        let mog = KernProtokoll.offen(s, p.variante)
        var kat = KernProtokoll.label(s, p.variante)
        if kat == nil, mog.count == 1 { kat = mog.first }
        let vorl = kat ?? [Kategorie.rot, .schwarz, .gelb, .gruen].first(where: { mog.contains($0) }) ?? .rot
        let z = stand.kern ?? KernZustand()
        let felder = kat == nil ? z.gefragt : []
        let nach = felder.count == 1 && z.nachgehakt.contains(felder[0])
        return bewertung(kategorie: kat, vorlaeufig: vorl, moeglich: Kategorie.gefahrReihenfolge.filter { mog.contains($0) },
                         gefragteFelder: felder, nachhaken: nach, werte: s, regelwerk: regelwerk, sprache: sprache, texte: texte)
    }

    /// Prüfschritte als Einträge für die Anzeige („ok“ / „verworfen“).
    public static func pruefEintraege(_ spur: KernSpur) -> [PruefEintrag] {
        spur.pruefungen.map { p in
            let was = [p.zitat.map { "„\($0)“" }, p.wert].compactMap { $0 }.joined(separator: " → ")
            let schritt = ["beleg": "Zitatprüfung", "gegencheck": "Gegencheck", "kurzantwort": "Kurzantwort",
                           "entwarnung": "Entwarnung", "konsistenz": "Konsistenz"][p.schritt] ?? p.schritt
            return PruefEintrag(punkt: p.feld, ergebnis: p.ok ? "ok" : "verworfen",
                                detail: (was.isEmpty ? "" : was + " – ") + "\(schritt): \(p.detail)")
        }
    }

    /// Ganzer Schritt für die App: kern ausführen, Stand fortschreiben, Bewertung und Gesprächsschritt bauen.
    public static func verarbeite(text: String, stand: Stand, regelwerk: Regelwerk, sprache: String?,
                                  parameter p: KernParameter = KernParameter(), texte: KernTexte = .standard,
                                  modell: KernModell) async throws
        -> (stand: Stand, bewertung: Bewertung, schritt: Gespraechsschritt, pruefung: [PruefEintrag], spur: KernSpur) {
        let e = try await schritt(text: text, felder: stand.werte, zitate: stand.zitate, zustand: stand.kern ?? KernZustand(),
                                  texte: texte, parameter: p, modell: modell)
        var neu = stand
        neu.werte = e.felder
        neu.zitate = e.zitate
        neu.kern = e.zustand
        neu.zuletztGefragt = e.gefragteFelder.first
        let b = bewertung(kategorie: e.kategorie, vorlaeufig: e.vorlaeufig, moeglich: e.moeglich, gefragteFelder: e.gefragteFelder,
                          nachhaken: e.nachhaken, werte: e.felder, regelwerk: regelwerk, sprache: sprache, texte: texte)
        let pr = pruefEintraege(e.spur)
        let schritt = Gespraechsschritt(wortlaut: text, sprache: sprache, appFrage: b.frage ?? b.frageDeutsch,
                                        kategorie: e.kategorie, vorlaeufig: e.vorlaeufig,
                                        verworfen: Array(Set(pr.filter { $0.ergebnis == "verworfen" }.map(\.punkt))).sorted())
        return (neu, b, schritt, pr, e.spur)
    }
}

extension KernParameter {
    /// Protokollvariante aus der Regelwerk-ID (Rules/<id>.json): "feldkh…" → TriageEdge, "start…" → START, sonst mSTaRT 2025.
    public static func fuer(regelwerk: Regelwerk) -> KernParameter {
        var p = KernParameter()
        let id = regelwerk.id.lowercased()
        if id.hasPrefix("feldkh") || id.contains("triageedge") { p.variante = .feldkh }
        else if id.hasPrefix("start") { p.variante = .start }
        return p
    }
}

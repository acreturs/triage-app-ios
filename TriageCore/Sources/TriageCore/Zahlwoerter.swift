import Foundation

/// Zahlwörter in Ziffern umwandeln: deutsch 0–199 ("fünfunddreißig" -> 35), englisch 0–99 ("thirty-four" -> 34).
/// Port von numbers.py, um englische Zahlwörter ergänzt.
public enum Zahlwoerter {
    static let einer: [String: Int] = [
        "null": 0, "ein": 1, "eins": 1, "eine": 1, "einen": 1, "zwei": 2, "zwo": 2, "drei": 3, "vier": 4,
        "fünf": 5, "fuenf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9,
    ]
    static let zehnBisNeunzehn: [String: Int] = [
        "zehn": 10, "elf": 11, "zwölf": 12, "zwoelf": 12, "dreizehn": 13, "vierzehn": 14, "fünfzehn": 15,
        "fuenfzehn": 15, "sechzehn": 16, "siebzehn": 17, "achtzehn": 18, "neunzehn": 19,
    ]
    static let zehner: [String: Int] = [
        "zwanzig": 20, "dreißig": 30, "dreissig": 30, "vierzig": 40, "fünfzig": 50, "fuenfzig": 50,
        "sechzig": 60, "siebzig": 70, "achtzig": 80, "neunzig": 90,
    ]
    static let englischEiner: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
    ]
    static let englischZehner: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fourty": 40, "fifty": 50, "sixty": 60, "seventy": 70,
        "eighty": 80, "ninety": 90,
    ]
    static let englischRest: [String: Int] = [
        "zero": 0, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
        "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
    ]

    /// Einzelnes Wort (oder Ziffernfolge) in eine Zahl umwandeln, sonst nil.
    public static func wortZuZahl(_ wort: String) -> Int? {
        var w = wort.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if !w.isEmpty, w.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) }) { return Int(w) }
        var basis = 0
        if w.hasPrefix("hundert") {
            basis = 100; w = String(w.dropFirst("hundert".count))
            if w.isEmpty { return 100 }
        } else if w.hasPrefix("einhundert") {
            basis = 100; w = String(w.dropFirst("einhundert".count))
            if w.isEmpty { return 100 }
        }
        if let n = einer[w] ?? zehnBisNeunzehn[w] ?? zehner[w] { return basis + n }
        // wie re.fullmatch(r"(\w+?)und(\w+)"): erstes "und" ab Position 1 mit nicht-leerem Rest
        let z = Array(w)
        if z.count >= 5 {
            for p in 1...(z.count - 4) where String(z[p..<p + 3]) == "und" {
                let vorne = String(z[0..<p]), hinten = String(z[(p + 3)...])
                if let e = einer[vorne], let t = zehner[hinten] { return basis + e + t }
                break
            }
        }
        if basis == 0, let n = englischEiner[w] ?? englischZehner[w] ?? englischRest[w] { return n }
        return nil
    }

    private enum Teil { case wort(String), ziffern(String), sonst(String) }

    private static func istBuchstabe(_ c: Character) -> Bool {
        if let a = c.asciiValue { return (a >= 65 && a <= 90) || (a >= 97 && a <= 122) }
        return "äöüßÄÖÜẞ".contains(c)
    }

    private static func istZiffer(_ c: Character) -> Bool {
        if let a = c.asciiValue { return a >= 48 && a <= 57 }
        return false
    }

    private static func zerlege(_ text: String) -> [Teil] {
        var teile: [Teil] = []
        var aktuell = ""
        var art = 0  // 0 sonst, 1 wort, 2 ziffern
        func abschliessen() {
            guard !aktuell.isEmpty else { return }
            teile.append(art == 1 ? .wort(aktuell) : art == 2 ? .ziffern(aktuell) : .sonst(aktuell))
            aktuell = ""
        }
        for c in text {
            let neu = istBuchstabe(c) ? 1 : istZiffer(c) ? 2 : 0
            if neu != art { abschliessen(); art = neu }
            aktuell.append(c)
        }
        abschliessen()
        return teile
    }

    /// Ersetzt Zahlwörter durch Ziffern (nur ab 2, damit "ein Patient" / "one patient" unverändert bleibt).
    /// Englische Zusammensetzungen wie "thirty-four" oder "thirty four" werden zu "34".
    public static func normalisiere(_ text: String) -> String {
        let teile = zerlege(text)
        var out = ""
        var i = 0
        while i < teile.count {
            switch teile[i] {
            case .sonst(let s):
                out += s
            case .ziffern(let s), .wort(let s):
                if case .wort = teile[i], let t = englischZehner[s.lowercased()], i + 2 < teile.count,
                   case .sonst(let trenner) = teile[i + 1],
                   trenner == "-" || trenner.allSatisfy({ $0 == " " }),
                   case .wort(let e) = teile[i + 2], let einer = englischEiner[e.lowercased()] {
                    out += String(t + einer)
                    i += 3
                    continue
                }
                if let n = wortZuZahl(s), n >= 2 { out += String(n) } else { out += s }
            }
            i += 1
        }
        return out
    }
}

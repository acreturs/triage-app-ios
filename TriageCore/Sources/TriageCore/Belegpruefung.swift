import Foundation

/// Gegenchecks zwischen Modell-Antwort und Regel-Engine (Port von checks.py).
public enum Belegpruefung {
    /// Kleinbuchstaben, Zahlwörter -> Ziffern, Satzzeichen -> Leerzeichen, Leerraum zusammenfassen.
    public static func normalisiert(_ s: String) -> String {
        let t = Zahlwoerter.normalisiere(s.precomposedStringWithCanonicalMapping.lowercased())
        var out = ""
        for c in t {
            out.append(c.isLetter || c.isNumber || c == "_" || c == " " ? c : " ")
        }
        return out.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    /// Das Zitat muss (fast) wörtlich im Text stehen: exakt enthalten oder ein Fenster gleicher Länge
    /// mit Ratcliff/Obershelp-Ähnlichkeit ≥ minRatio (Fenster-Schritt 3 wie in Python).
    public static func evidenceOK(_ beleg: String?, text: String, minRatio: Double = 0.85) -> Bool {
        guard let beleg else { return false }
        let b = Array(normalisiert(beleg).unicodeScalars)
        let t = Array(normalisiert(text).unicodeScalars)
        if b.isEmpty { return false }
        if enthaelt(t, b) { return true }
        let w = b.count
        var best = 0.0
        for i in stride(from: 0, to: max(1, t.count - w + 1), by: 3) {
            let fenster = Array(t[min(i, t.count)..<min(i + w, t.count)])
            best = max(best, SequenzVergleich(b, fenster).ratio())
        }
        return best >= minRatio
    }

    private static func enthaelt<T: Equatable>(_ heu: [T], _ nadel: [T]) -> Bool {
        if nadel.isEmpty { return true }
        if nadel.count > heu.count { return false }
        for i in 0...(heu.count - nadel.count) where heu[i] == nadel[0] {
            if Array(heu[i..<i + nadel.count]) == nadel { return true }
        }
        return false
    }

    /// Alle Zahlen im Text (nach Zahlwort-Umwandlung), Komma oder Punkt als Dezimaltrenner.
    public static func zahlen(in text: String) -> [Double] {
        let s = Array(Zahlwoerter.normalisiere(text.precomposedStringWithCanonicalMapping.lowercased()).unicodeScalars)
        func ziffer(_ i: Int) -> Bool { i < s.count && ("0"..."9").contains(s[i]) }
        var out: [Double] = []
        var i = 0
        while i < s.count {
            guard ziffer(i) else { i += 1; continue }
            var j = i
            while ziffer(j) { j += 1 }
            if j < s.count, s[j] == "." || s[j] == ",", ziffer(j + 1) {
                j += 1
                while ziffer(j) { j += 1 }
            }
            var roh = ""
            roh.unicodeScalars.append(contentsOf: s[i..<j])
            if let z = Double(roh.replacingOccurrences(of: ",", with: ".")) { out.append(z) }
            i = j
        }
        return out
    }

    /// Enthält der Beleg Zahlen, muss der Wert eine davon sein oder sich aus "x in y Sekunden" ergeben.
    public static func belegZahlOK(_ wert: Double, beleg: String?) -> Bool {
        let nums = zahlen(in: beleg ?? "")
        if nums.isEmpty { return true }
        if nums.contains(where: { abs($0 - wert) < 1e-6 }) { return true }
        if nums.count >= 2, nums[1] > 0, abs((nums[0] * 60 / nums[1]).rounded(.toNearestOrEven) - wert) <= 1 { return true }
        return false
    }

    /// Ähnlichkeit zweier Texte wie difflib.SequenceMatcher(None, a, b).ratio().
    public static func aehnlichkeit(_ a: String, _ b: String) -> Double {
        SequenzVergleich(Array(a.unicodeScalars), Array(b.unicodeScalars)).ratio()
    }
}

/// Ratcliff/Obershelp wie Pythons difflib.SequenceMatcher (isjunk = None, autojunk = True).
struct SequenzVergleich<T: Hashable> {
    let a: [T]
    let b: [T]
    private var b2j: [T: [Int]] = [:]

    init(_ a: [T], _ b: [T]) {
        self.a = a
        self.b = b
        for (i, e) in b.enumerated() { b2j[e, default: []].append(i) }
        let n = b.count
        if n >= 200 {
            let ntest = n / 100 + 1
            for (e, idx) in b2j where idx.count > ntest { b2j[e] = nil }
        }
    }

    func laengsteUebereinstimmung(_ alo: Int, _ ahi: Int, _ blo: Int, _ bhi: Int) -> (Int, Int, Int) {
        var (besti, bestj, bestsize) = (alo, blo, 0)
        var j2len: [Int: Int] = [:]
        for i in alo..<ahi {
            var neu: [Int: Int] = [:]
            for j in b2j[a[i]] ?? [] {
                if j < blo { continue }
                if j >= bhi { break }
                let k = (j2len[j - 1] ?? 0) + 1
                neu[j] = k
                if k > bestsize { (besti, bestj, bestsize) = (i - k + 1, j - k + 1, k) }
            }
            j2len = neu
        }
        // ohne isjunk ist bjunk leer: Erweiterung auch über "populäre" Elemente
        while besti > alo, bestj > blo, a[besti - 1] == b[bestj - 1] {
            besti -= 1; bestj -= 1; bestsize += 1
        }
        while besti + bestsize < ahi, bestj + bestsize < bhi, a[besti + bestsize] == b[bestj + bestsize] {
            bestsize += 1
        }
        return (besti, bestj, bestsize)
    }

    func uebereinstimmungen() -> Int {
        var summe = 0
        var stapel = [(0, a.count, 0, b.count)]
        while let (alo, ahi, blo, bhi) = stapel.popLast() {
            let (i, j, k) = laengsteUebereinstimmung(alo, ahi, blo, bhi)
            guard k > 0 else { continue }
            summe += k
            if alo < i, blo < j { stapel.append((alo, i, blo, j)) }
            if i + k < ahi, j + k < bhi { stapel.append((i + k, ahi, j + k, bhi)) }
        }
        return summe
    }

    func ratio() -> Double {
        let t = a.count + b.count
        return t == 0 ? 1.0 : 2.0 * Double(uebereinstimmungen()) / Double(t)
    }
}

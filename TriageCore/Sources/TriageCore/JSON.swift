import Foundation

/// Kleiner, plattformunabhängiger JSON-Wert mit Schlüsselreihenfolge.
/// Eigener Parser statt JSONSerialization, weil sich Bool/Zahl-Erkennung zwischen Linux und Apple unterscheidet
/// und weil die Reihenfolge der Schlüssel (z. B. von "punkte") erhalten bleiben soll.
indirect enum JSONWert {
    case null
    case bool(Bool)
    case zahl(Double)
    case text(String)
    case liste([JSONWert])
    case objekt([(String, JSONWert)])

    /// Wert zu einem Schlüssel (bei doppelten Schlüsseln gilt wie in Python der letzte).
    subscript(_ schluessel: String) -> JSONWert? {
        guard case .objekt(let felder) = self else { return nil }
        return felder.last(where: { $0.0 == schluessel })?.1
    }

    var alsText: String? { if case .text(let s) = self { return s }; return nil }

    // MARK: Ausgabe

    /// Kompaktes JSON (Nicht-ASCII bleibt lesbar, wie ensure_ascii=False).
    var json: String {
        switch self {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .zahl(let z): return JSONWert.zahlText(z)
        case .text(let s): return JSONWert.zitiere(s)
        case .liste(let l): return "[" + l.map(\.json).joined(separator: ", ") + "]"
        case .objekt(let o): return "{" + o.map { JSONWert.zitiere($0.0) + ": " + $0.1.json }.joined(separator: ", ") + "}"
        }
    }

    static func zahlText(_ z: Double) -> String {
        if z.isFinite, z == z.rounded(), abs(z) < 1e15 { return String(Int64(z)) }
        if !z.isFinite { return "null" }
        return String(z)
    }

    static func zitiere(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 {
                    let hex = String(u.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    out.unicodeScalars.append(u)
                }
            }
        }
        return out + "\""
    }

    // MARK: Einlesen

    static func parse(_ text: String) throws -> JSONWert { try parse(Data(text.utf8)) }

    static func parse(_ daten: Data) throws -> JSONWert {
        var p = Parser(bytes: [UInt8](daten))
        p.leerraum()
        let w = try p.wert()
        p.leerraum()
        guard p.i == p.bytes.count else { throw JSONFehler("Unerwartete Zeichen nach dem JSON-Ende (Position \(p.i))") }
        return w
    }

    private struct Parser {
        let bytes: [UInt8]
        var i = 0

        mutating func leerraum() {
            while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
        }

        mutating func wert() throws -> JSONWert {
            guard i < bytes.count else { throw JSONFehler("JSON endet unerwartet") }
            switch bytes[i] {
            case UInt8(ascii: "{"): return try objekt()
            case UInt8(ascii: "["): return try liste()
            case UInt8(ascii: "\""): return .text(try zeichenkette())
            case UInt8(ascii: "t"): try wort("true"); return .bool(true)
            case UInt8(ascii: "f"): try wort("false"); return .bool(false)
            case UInt8(ascii: "n"): try wort("null"); return .null
            default: return .zahl(try zahl())
            }
        }

        mutating func wort(_ w: String) throws {
            let u = Array(w.utf8)
            guard i + u.count <= bytes.count, Array(bytes[i..<i + u.count]) == u else {
                throw JSONFehler("Ungültiges JSON bei Position \(i)")
            }
            i += u.count
        }

        mutating func objekt() throws -> JSONWert {
            i += 1
            var felder: [(String, JSONWert)] = []
            leerraum()
            if i < bytes.count, bytes[i] == UInt8(ascii: "}") { i += 1; return .objekt(felder) }
            while true {
                leerraum()
                guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { throw JSONFehler("Schlüssel erwartet bei Position \(i)") }
                let k = try zeichenkette()
                leerraum()
                guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { throw JSONFehler("':' erwartet bei Position \(i)") }
                i += 1
                leerraum()
                felder.append((k, try wert()))
                leerraum()
                guard i < bytes.count else { throw JSONFehler("JSON endet unerwartet") }
                if bytes[i] == UInt8(ascii: ",") { i += 1; continue }
                if bytes[i] == UInt8(ascii: "}") { i += 1; return .objekt(felder) }
                throw JSONFehler("',' oder '}' erwartet bei Position \(i)")
            }
        }

        mutating func liste() throws -> JSONWert {
            i += 1
            var l: [JSONWert] = []
            leerraum()
            if i < bytes.count, bytes[i] == UInt8(ascii: "]") { i += 1; return .liste(l) }
            while true {
                leerraum()
                l.append(try wert())
                leerraum()
                guard i < bytes.count else { throw JSONFehler("JSON endet unerwartet") }
                if bytes[i] == UInt8(ascii: ",") { i += 1; continue }
                if bytes[i] == UInt8(ascii: "]") { i += 1; return .liste(l) }
                throw JSONFehler("',' oder ']' erwartet bei Position \(i)")
            }
        }

        mutating func hex4() throws -> UInt32 {
            guard i + 4 <= bytes.count, let v = UInt32(String(decoding: bytes[i..<i + 4], as: UTF8.self), radix: 16) else {
                throw JSONFehler("Ungültige \\u-Sequenz bei Position \(i)")
            }
            i += 4
            return v
        }

        mutating func zeichenkette() throws -> String {
            i += 1
            var out: [UInt8] = []
            while i < bytes.count {
                let c = bytes[i]
                if c == UInt8(ascii: "\"") { i += 1; return String(decoding: out, as: UTF8.self) }
                if c == UInt8(ascii: "\\") {
                    i += 1
                    guard i < bytes.count else { break }
                    let e = bytes[i]; i += 1
                    switch e {
                    case UInt8(ascii: "\""): out.append(0x22)
                    case UInt8(ascii: "\\"): out.append(0x5C)
                    case UInt8(ascii: "/"): out.append(0x2F)
                    case UInt8(ascii: "b"): out.append(0x08)
                    case UInt8(ascii: "f"): out.append(0x0C)
                    case UInt8(ascii: "n"): out.append(0x0A)
                    case UInt8(ascii: "r"): out.append(0x0D)
                    case UInt8(ascii: "t"): out.append(0x09)
                    case UInt8(ascii: "u"):
                        var v = try hex4()
                        if (0xD800...0xDBFF).contains(v), i + 6 <= bytes.count,
                           bytes[i] == UInt8(ascii: "\\"), bytes[i + 1] == UInt8(ascii: "u") {
                            i += 2
                            let lo = try hex4()
                            if (0xDC00...0xDFFF).contains(lo) {
                                v = 0x10000 + ((v - 0xD800) << 10) + (lo - 0xDC00)
                            } else {
                                v = 0xFFFD
                            }
                        }
                        let s = Unicode.Scalar(v) ?? "\u{FFFD}"
                        out.append(contentsOf: Array(String(Character(s)).utf8))
                    default: throw JSONFehler("Ungültige Escape-Sequenz bei Position \(i)")
                    }
                    continue
                }
                out.append(c)
                i += 1
            }
            throw JSONFehler("Zeichenkette nicht abgeschlossen")
        }

        mutating func zahl() throws -> Double {
            let start = i
            func ziffern() { while i < bytes.count, (0x30...0x39).contains(bytes[i]) { i += 1 } }
            if i < bytes.count, bytes[i] == UInt8(ascii: "-") { i += 1 }
            ziffern()
            if i < bytes.count, bytes[i] == UInt8(ascii: ".") { i += 1; ziffern() }
            if i < bytes.count, bytes[i] == UInt8(ascii: "e") || bytes[i] == UInt8(ascii: "E") {
                i += 1
                if i < bytes.count, bytes[i] == UInt8(ascii: "+") || bytes[i] == UInt8(ascii: "-") { i += 1 }
                ziffern()
            }
            guard i > start, let z = Double(String(decoding: bytes[start..<i], as: UTF8.self)) else {
                throw JSONFehler("Ungültiges JSON bei Position \(start)")
            }
            return z
        }
    }
}

struct JSONFehler: Error, CustomStringConvertible {
    let description: String
    init(_ meldung: String) { description = meldung }
}

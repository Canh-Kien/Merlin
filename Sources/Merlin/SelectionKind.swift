import Foundation

/// What kind of thing is highlighted, for the small icon beside the quote. A local guess from the text alone:
/// no model is asked, and a wrong guess only changes the icon.
enum SelectionKind: Equatable {
    case link, code, maths, text

    var title: String {
        switch self {
        case .link: return "Link"
        case .code: return "Code"
        case .maths: return "Maths"
        case .text: return "Text"
        }
    }

    /// An SF Symbol name.
    var symbol: String {
        switch self {
        case .link: return "link"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .maths: return "function"
        case .text: return "text.alignleft"
        }
    }

    static func of(_ selection: String) -> SelectionKind {
        // A long selection is judged by its start: enough to tell, and cheap.
        let s = String(selection.prefix(2000)).trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return .text }
        if isLink(s) { return .link }
        if matches(s, #"\\(frac|sqrt|int|sum|lim|displaystyle|begin\{[a-z]*matrix)"#) { return .maths }
        if isCode(s) { return .code }
        if isEquation(s) { return .maths }
        return .text
    }

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    /// One unbroken token that is a web or mail address. A bare domain needs a well-known ending, so `main.swift` is not one.
    private static func isLink(_ s: String) -> Bool {
        guard !s.contains(where: \.isWhitespace) else { return false }
        return matches(s, #"^(?i)(https?://|www\.|mailto:)\S+$"#)
            || matches(s, #"^(?i)[a-z0-9-]+(\.[a-z0-9-]+)*\.(com|org|net|io|dev|ai|app|edu|gov|uk|vn)(/\S*)?$"#)
    }

    /// Lines that only code has. One is enough for a short selection; a longer one needs a quarter of its lines.
    private static func isCode(_ s: String) -> Bool {
        let signs = [
            // Endings that prose does not have: a statement with a bracket, quote or "=" before ";", or an opening block.
            #"([)\]"']|=[^=]*|^\s*[\w-]+\s*:\s*[\w#%.-]+)\s*;\s*$"#,
            #"^\s*(return|break|continue)\b.*;\s*$"#,
            #"([)\]=>]|^\s*[A-Za-z_]\w*(\s+[A-Za-z_]\w*){0,2})\s*\{\s*$"#,
            #"^\s*\}\s*(else\b.*|[);,]*)$"#,
            #"\{[^{}]*\$\d[^{}]*\}"#,
            // Declarations need what follows the name in code, so "public goods" and "class interval" stay text.
            #"^\s*(def|func|class|struct|enum|const|let|var|public|private)\s+[A-Za-z_]\w*\s*[(<:={]"#,
            #"^\s*import\s+([A-Z]\w+|numpy|pandas|math|random|os|sys|re|csv|json|time)(\s+as\s+\w+)?\s*$"#,
            #"^\s*(from\s+[\w.]+\s+import\s|#include\s*[<"]|return\s+\S+$)"#,
            #"^\s*for\s+[a-z_]\w?\s+in\s+.+:\s*$|^\s*for\s+\w+\s+in\s+\w+\(.*\)\s*:\s*$"#,
            #"^\s*(if|elif|while)\s.*(==|!=|<=|>=|<|>|\(.*\)).*:\s*$|^\s*(else|try|finally)\s*:\s*$"#,
            #"=>|!=|&&|\|\||::|\+=|-="#,
            #"^\s*([a-z_]\w{2,})\s*=\s*\1\s*[-+*/]|^\s*[a-z]+_\w+\s*=\s*\S"#,
            #"^\s*(print|len|range|input|int|str|float|list)\(.*\)\s*$"#,
            #"^\s*[A-Za-z_][\w.]*\((.*["'].*)?\)\s*$"#,
            #"^\s*[A-Za-z_]\w*\.[A-Za-z_]\w*\(.*\)\s*$"#,
            #"^\s*</?[a-z][^<>]*>"#,
            #"^\s*(\$\s+)?(git|npm|pip3?|cd|swift|python3?|brew)\s+[-\w./]"#,
        ]
        // A very long line is cut to its two ends before matching: some signs would backtrack badly on it, and code shows
        // itself at the start or the end of a line.
        let lines = s.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { $0.count <= 160 ? $0 : String($0.prefix(80)) + " " + String($0.suffix(80)) }
        let hits = lines.filter { line in signs.contains { matches(line, $0) } }.count
        return hits > 0 && hits * 4 >= lines.count
    }

    /// A formula: letters and signs round an "=", a maths sign with hardly any words, or a power.
    private static func isEquation(_ s: String) -> Bool {
        guard s.count <= 200 else { return false }
        let runs = s.split { !$0.isLetter }.map(\.count)
        // "F = ma", "PV = nRT", "GDP = C + I + G + (X - M)": nothing longer than three letters.
        if runs.allSatisfy({ $0 <= 3 }), matches(s, #"^[\p{L}\d\s+\-*/^().,²³]{1,20}=[\p{L}\d\s+\-*/^().,²³√π]+$"#) { return true }
        if matches(s, #"[∫∑√≤≥≠≈π∞±×÷²³⁴]"#), runs.filter({ $0 >= 3 }).count <= 1 { return true }
        guard runs.filter({ $0 >= 4 }).count <= 2 else { return false }
        return (s.contains("=") && matches(s, #"[0-9^²³]"#)) || matches(s, #"[0-9a-z)]\^[0-9a-z({-]"#)
    }
}

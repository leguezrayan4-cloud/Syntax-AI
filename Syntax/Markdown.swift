import SwiftUI
import UIKit
import Foundation

// MARK: - Modèle de blocs Markdown

/// Type de liste (à puces ou numérotée).
enum MDListType {
    case bullet
    case ordered
}

/// Alignement d'une colonne de tableau (déduit de la ligne de séparation "---", ":--", "--:", ":-:").
enum MDTableAlign {
    case left, center, right
}

/// Un élément de liste : son texte, et d'éventuelles sous-listes/blocs imbriqués (indentation).
struct MDListItem {
    var text: String
    var children: [MDBlock] = []
}

/// Un bloc Markdown de haut niveau. Les listes contiennent elles-mêmes des `MDBlock` (via
/// `MDListItem.children`), ce qui suffit à représenter l'imbrication sans avoir besoin
/// d'un enum "indirect" (le tableau sert déjà d'indirection).
enum MDBlock {
    case heading(level: Int, text: String)
    case paragraph(text: String)
    case code(language: String?, text: String)
    case quote(text: String)
    case list(type: MDListType, start: Int, items: [MDListItem])
    case rule
    case table(header: [String], aligns: [MDTableAlign], rows: [[String]])
}

// MARK: - Analyse (parsing) du Markdown en blocs

enum MarkdownParser {
    /// Analyse un texte Markdown complet en une liste de blocs.
    static func parse(_ raw: String) -> [MDBlock] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        return parseBlocks(lines)
    }

    private static func indentOf(_ line: String) -> Int {
        var n = 0
        for ch in line {
            if ch == " " { n += 1 } else if ch == "\t" { n += 4 } else { break }
        }
        return n
    }

    private static func isBlank(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func headingMatch(_ line: String) -> (level: Int, text: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("#") else { return nil }
        var level = 0
        var idx = trimmed.startIndex
        while idx < trimmed.endIndex, trimmed[idx] == "#" {
            level += 1
            idx = trimmed.index(after: idx)
            if level >= 6 { break }
        }
        guard level > 0, level <= 6 else { return nil }
        guard idx < trimmed.endIndex, trimmed[idx] == " " else { return nil }
        var text = String(trimmed[idx...]).trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("#") { text.removeLast() }
        text = text.trimmingCharacters(in: .whitespaces)
        return (level, text)
    }

    private static func ruleMatch(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard let first = t.first, first == "-" || first == "*" || first == "_" else { return false }
        let stripped = t.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        return stripped.allSatisfy { $0 == first }
    }

    private static func fenceInfo(_ line: String) -> (marker: String, lang: String)? {
        let t = line.trimmingCharacters(in: .whitespaces)
        for marker in ["```", "~~~"] {
            if t.hasPrefix(marker) {
                let lang = String(t.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
                return (marker, lang)
            }
        }
        return nil
    }

    private static func quoteMatch(_ line: String) -> String? {
        var t = line
        var leading = 0
        while leading < 3, t.hasPrefix(" ") {
            t.removeFirst()
            leading += 1
        }
        guard t.hasPrefix(">") else { return nil }
        t.removeFirst()
        if t.hasPrefix(" ") { t.removeFirst() }
        return t
    }

    private static func bulletMatch(_ line: String) -> (indent: Int, text: String)? {
        let indent = indentOf(line)
        var t = line.trimmingCharacters(in: .whitespaces)
        guard let first = t.first, first == "-" || first == "*" || first == "+" else { return nil }
        t.removeFirst()
        guard t.hasPrefix(" ") else { return nil }
        t.removeFirst()
        return (indent, t)
    }

    private static func orderedMatch(_ line: String) -> (indent: Int, number: Int, text: String)? {
        let indent = indentOf(line)
        let t = line.trimmingCharacters(in: .whitespaces)
        var digits = ""
        var idx = t.startIndex
        while idx < t.endIndex, t[idx].isNumber {
            digits.append(t[idx])
            idx = t.index(after: idx)
        }
        guard !digits.isEmpty, let number = Int(digits) else { return nil }
        guard idx < t.endIndex, (t[idx] == "." || t[idx] == ")") else { return nil }
        idx = t.index(after: idx)
        guard idx < t.endIndex, t[idx] == " " else { return nil }
        idx = t.index(after: idx)
        return (indent, number, String(t[idx...]))
    }

    /// Lit la ligne de séparation d'un tableau ("---|:--:|--:") et en déduit les alignements.
    private static func tableSeparatorAligns(_ line: String) -> [MDTableAlign]? {
        var t = line.trimmingCharacters(in: .whitespaces)
        guard t.contains("-"), t.contains("|") || !t.contains(" ") else { return nil }
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        let cells = t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !cells.isEmpty else { return nil }
        var aligns: [MDTableAlign] = []
        for cell in cells {
            guard !cell.isEmpty else { return nil }
            var c = cell
            let left = c.hasPrefix(":")
            let right = c.hasSuffix(":")
            if left { c.removeFirst() }
            if right, !c.isEmpty { c.removeLast() }
            guard !c.isEmpty, c.allSatisfy({ $0 == "-" }) else { return nil }
            if left, right { aligns.append(.center) }
            else if right { aligns.append(.right) }
            else { aligns.append(.left) }
        }
        return aligns
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        for ch in t {
            if escaped { current.append(ch); escaped = false; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == "|" { cells.append(current); current = ""; continue }
            current.append(ch)
        }
        cells.append(current)
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func parseBlocks(_ lines: [String]) -> [MDBlock] {
        var blocks: [MDBlock] = []
        var i = 0
        let n = lines.count

        while i < n {
            let line = lines[i]
            if isBlank(line) { i += 1; continue }

            // Bloc de code balisé : ```lang … ``` (ou en cours de streaming, non encore fermé).
            if let fence = fenceInfo(line) {
                i += 1
                var body: [String] = []
                while i < n {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix(fence.marker) { i += 1; break }
                    body.append(lines[i])
                    i += 1
                }
                blocks.append(.code(language: fence.lang.isEmpty ? nil : fence.lang, text: body.joined(separator: "\n")))
                continue
            }

            // Tableau : ligne d'en-tête suivie d'une ligne de séparation "---|---".
            if line.contains("|"), i + 1 < n, let aligns = tableSeparatorAligns(lines[i + 1]) {
                let header = splitTableRow(line)
                i += 2
                var rows: [[String]] = []
                while i < n, !isBlank(lines[i]), lines[i].contains("|") {
                    rows.append(splitTableRow(lines[i]))
                    i += 1
                }
                blocks.append(.table(header: header, aligns: aligns, rows: rows))
                continue
            }

            // Règle horizontale (seulement si ce n'est pas en fait une puce "- " ou "* ").
            if ruleMatch(line), bulletMatch(line) == nil {
                blocks.append(.rule)
                i += 1
                continue
            }

            // Titre.
            if let heading = headingMatch(line) {
                blocks.append(.heading(level: heading.level, text: heading.text))
                i += 1
                continue
            }

            // Citation.
            if let first = quoteMatch(line) {
                var quoted: [String] = [first]
                i += 1
                while i < n, let more = quoteMatch(lines[i]) {
                    quoted.append(more)
                    i += 1
                }
                blocks.append(.quote(text: quoted.joined(separator: "\n")))
                continue
            }

            // Liste à puces ou numérotée (avec imbrication par indentation).
            if bulletMatch(line) != nil || orderedMatch(line) != nil {
                let (block, consumed) = parseList(lines, from: i)
                blocks.append(block)
                i += max(consumed, 1)
                continue
            }

            // Paragraphe : regroupe les lignes suivantes tant qu'aucune n'ouvre un autre bloc.
            var paragraph: [String] = [line]
            i += 1
            while i < n, !isBlank(lines[i]),
                  fenceInfo(lines[i]) == nil, headingMatch(lines[i]) == nil,
                  quoteMatch(lines[i]) == nil, bulletMatch(lines[i]) == nil,
                  orderedMatch(lines[i]) == nil, !ruleMatch(lines[i]) {
                paragraph.append(lines[i])
                i += 1
            }
            blocks.append(.paragraph(text: paragraph.joined(separator: "\n")))
        }

        return blocks
    }

    /// Analyse une liste à partir de `start`. Chaque ligne davantage indentée que le premier
    /// élément est traitée comme du contenu imbriqué (sous-liste ou suite de texte) et
    /// ré-analysée récursivement comme ses propres blocs enfants.
    private static func parseList(_ lines: [String], from start: Int) -> (MDBlock, Int) {
        let n = lines.count
        let ordered = orderedMatch(lines[start]) != nil
        let baseIndent = ordered ? (orderedMatch(lines[start])?.indent ?? 0) : (bulletMatch(lines[start])?.indent ?? 0)
        let startNumber = orderedMatch(lines[start])?.number ?? 1

        func topLevelMatch(_ line: String) -> (indent: Int, text: String)? {
            if ordered, let m = orderedMatch(line) { return (m.indent, m.text) }
            if !ordered, let m = bulletMatch(line) { return (m.indent, m.text) }
            return nil
        }

        var items: [MDListItem] = []
        var i = start

        while i < n {
            guard let top = topLevelMatch(lines[i]), top.indent <= baseIndent else { break }
            var itemLines: [String] = [top.text]
            var nestedLines: [String] = []
            i += 1

            innerLoop: while i < n {
                if isBlank(lines[i]) {
                    var j = i + 1
                    while j < n, isBlank(lines[j]) { j += 1 }
                    if j < n, indentOf(lines[j]) > baseIndent {
                        nestedLines.append("")
                        i += 1
                        continue
                    }
                    break innerLoop
                }

                let indent = indentOf(lines[i])
                if indent > baseIndent {
                    var dedented = lines[i]
                    var strip = min(indent, baseIndent + 2)
                    while strip > 0, dedented.hasPrefix(" ") {
                        dedented.removeFirst()
                        strip -= 1
                    }
                    nestedLines.append(dedented)
                    i += 1
                    continue
                }

                if topLevelMatch(lines[i]) != nil, indent == baseIndent {
                    break innerLoop
                }

                if bulletMatch(lines[i]) == nil, orderedMatch(lines[i]) == nil, indent <= baseIndent {
                    itemLines.append(lines[i].trimmingCharacters(in: .whitespaces))
                    i += 1
                    continue
                }

                break innerLoop
            }

            let children = nestedLines.isEmpty ? [] : parseBlocks(nestedLines)
            items.append(MDListItem(text: itemLines.joined(separator: " "), children: children))
        }

        return (.list(type: ordered ? .ordered : .bullet, start: startNumber, items: items), i - start)
    }
}

// MARK: - Analyse (parsing) du Markdown en ligne : gras, italique, code, barré, liens

/// Regroupe les polices et couleurs à utiliser pour le rendu d'un texte en ligne.
struct MDInlineStyle {
    let baseFont: Font
    let codeFont: Font
    let color: Color
    let codeColor: Color
    let codeBackground: Color
    let linkColor: Color

    /// Même style, en gras (utilisé pour les en-têtes de tableau).
    var bold: MDInlineStyle {
        MDInlineStyle(baseFont: baseFont.bold(), codeFont: codeFont, color: color,
                      codeColor: codeColor, codeBackground: codeBackground, linkColor: linkColor)
    }
}

private struct MDLink {
    let labelStart: Int
    let labelEnd: Int
    let url: URL
    let consumedEnd: Int
}

enum MarkdownInline {
    static func render(_ raw: String, style: MDInlineStyle) -> AttributedString {
        let chars = Array(raw)
        return renderRange(chars, 0, chars.count, bold: false, italic: false, strike: false, style: style)
    }

    private static func find(_ chars: [Character], _ target: Character, from: Int, to: Int) -> Int? {
        var i = from
        while i < to {
            if chars[i] == target { return i }
            i += 1
        }
        return nil
    }

    private static func findPair(_ chars: [Character], _ target: Character, from: Int, to: Int) -> Int? {
        var i = from
        while i + 1 < to {
            if chars[i] == target, chars[i + 1] == target { return i }
            i += 1
        }
        return nil
    }

    private static func parseLink(_ chars: [Character], at i: Int, to end: Int) -> MDLink? {
        guard chars[i] == "[" else { return nil }
        guard let closeBracket = find(chars, "]", from: i + 1, to: end) else { return nil }
        guard closeBracket + 1 < end, chars[closeBracket + 1] == "(" else { return nil }
        guard let closeParen = find(chars, ")", from: closeBracket + 2, to: end) else { return nil }
        let raw = String(chars[(closeBracket + 2)..<closeParen])
        let urlString = raw.components(separatedBy: " ").first ?? raw
        guard !urlString.isEmpty, let url = URL(string: urlString), url.scheme != nil else { return nil }
        return MDLink(labelStart: i + 1, labelEnd: closeBracket, url: url, consumedEnd: closeParen + 1)
    }

    private static func makeRun(_ text: String, bold: Bool, italic: Bool, strike: Bool, code: Bool,
                                 style: MDInlineStyle) -> AttributedString {
        guard !text.isEmpty else { return AttributedString() }
        var piece = AttributedString(text)
        if code {
            piece.font = style.codeFont
            piece.foregroundColor = style.codeColor
            piece.backgroundColor = style.codeBackground
        } else {
            var f = style.baseFont
            if bold { f = f.bold() }
            if italic { f = f.italic() }
            piece.font = f
            piece.foregroundColor = style.color
        }
        if strike { piece.strikethroughStyle = .single }
        return piece
    }

    private static func renderRange(_ chars: [Character], _ start: Int, _ end: Int,
                                     bold: Bool, italic: Bool, strike: Bool,
                                     style: MDInlineStyle) -> AttributedString {
        var result = AttributedString()
        var i = start
        var plainStart = start

        func flushPlain(upTo j: Int) {
            if j > plainStart {
                let s = String(chars[plainStart..<j])
                result += makeRun(s, bold: bold, italic: italic, strike: strike, code: false, style: style)
            }
        }

        while i < end {
            let c = chars[i]

            // Code en ligne : `texte` — rien n'est interprété à l'intérieur.
            if c == "`", let close = find(chars, "`", from: i + 1, to: end) {
                flushPlain(upTo: i)
                let content = String(chars[(i + 1)..<close])
                result += makeRun(content, bold: false, italic: false, strike: false, code: true, style: style)
                i = close + 1
                plainStart = i
                continue
            }

            // Lien : [texte](url)
            if c == "[", let link = parseLink(chars, at: i, to: end) {
                flushPlain(upTo: i)
                var inner = renderRange(chars, link.labelStart, link.labelEnd,
                                         bold: bold, italic: italic, strike: strike, style: style)
                inner.link = link.url
                inner.foregroundColor = style.linkColor
                inner.underlineStyle = .single
                result += inner
                i = link.consumedEnd
                plainStart = i
                continue
            }

            // Gras : **texte** ou __texte__
            if (c == "*" || c == "_"), i + 1 < end, chars[i + 1] == c,
               let close = findPair(chars, c, from: i + 2, to: end) {
                flushPlain(upTo: i)
                result += renderRange(chars, i + 2, close, bold: true, italic: italic, strike: strike, style: style)
                i = close + 2
                plainStart = i
                continue
            }

            // Barré : ~~texte~~
            if c == "~", i + 1 < end, chars[i + 1] == "~",
               let close = findPair(chars, "~", from: i + 2, to: end) {
                flushPlain(upTo: i)
                result += renderRange(chars, i + 2, close, bold: bold, italic: italic, strike: true, style: style)
                i = close + 2
                plainStart = i
                continue
            }

            // Italique : *texte* ou _texte_ (marqueur simple, non doublé).
            if (c == "*" || c == "_"), !(i + 1 < end && chars[i + 1] == c),
               let close = find(chars, c, from: i + 1, to: end),
               !(close + 1 < end && chars[close + 1] == c) {
                flushPlain(upTo: i)
                result += renderRange(chars, i + 1, close, bold: bold, italic: true, strike: strike, style: style)
                i = close + 1
                plainStart = i
                continue
            }

            i += 1
        }

        flushPlain(upTo: end)
        return result
    }
}

// MARK: - Rendu SwiftUI des blocs

/// Rendu Markdown complet d'un texte : titres, gras/italique, code en ligne et en bloc,
/// listes à puces/numérotées imbriquées, citations, liens, texte barré, règles horizontales
/// et tableaux. Utilisé pour afficher les réponses de l'IA.
struct MarkdownView: View {
    let text: String
    let font: AIFont
    let scale: CGFloat
    /// Curseur d'écriture (▌) affiché à la toute fin du dernier bloc pendant le streaming.
    var trailingCursor: Bool = false

    private var baseSize: CGFloat { 17 * scale }

    private var style: MDInlineStyle {
        MDInlineStyle(
            baseFont: font.font(size: baseSize),
            codeFont: .custom("JetBrainsMonoRoman-Regular", size: baseSize * 0.9),
            color: Term.text,
            codeColor: Term.text.opacity(0.92),
            codeBackground: Term.panelElevated,
            linkColor: Term.accent
        )
    }

    var body: some View {
        let blocks = MarkdownParser.parse(text)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block, isLast: index == blocks.count - 1)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: MDBlock, isLast: Bool) -> some View {
        switch block {
        case .heading(let level, let text):
            headingView(level: level, text: text, isLast: isLast)
        case .paragraph(let text):
            paragraphView(text, isLast: isLast)
        case .code(let lang, let text):
            codeBlockView(lang: lang, text: text)
        case .quote(let text):
            quoteView(text: text)
        case .list(let type, let start, let items):
            listView(type: type, start: start, items: items)
        case .rule:
            Rectangle()
                .fill(Term.border)
                .frame(height: 1)
                .padding(.vertical, 2)
        case .table(let header, let aligns, let rows):
            tableView(header: header, aligns: aligns, rows: rows)
        }
    }

    /// Détecte et affiche directement les vraies images (syntaxe Markdown ![alt](url),
    /// lien vers pollinations.ai / fichier image, ou URL HTTPS brute) au lieu d'afficher un simple lien.
    @ViewBuilder
    private func paragraphView(_ text: String, isLast: Bool) -> some View {
        let extracted = Self.extractImageURL(from: text)
        if let extracted {
            VStack(alignment: .leading, spacing: 8) {
                if !extracted.remainingText.isEmpty {
                    inlineText(extracted.remainingText, isLast: false)
                }
                GeneratedImageView(url: extracted.url, caption: extracted.caption)
            }
        } else {
            inlineText(text, isLast: isLast)
        }
    }

    private static func isDirectImageURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        guard lower.hasPrefix("https://") else { return false }
        if lower.contains("image.pollinations.ai/prompt/") { return true }
        let pathOnly = lower.split(separator: "?", maxSplits: 1).first.map(String.init) ?? lower
        return pathOnly.hasSuffix(".png") || pathOnly.hasSuffix(".jpg") || pathOnly.hasSuffix(".jpeg") || pathOnly.hasSuffix(".webp") || pathOnly.hasSuffix(".gif")
    }

    private static func extractImageURL(from text: String) -> (url: URL, caption: String?, remainingText: String)? {
        // 1) ![alt](https://...) ou [label](https://image.pollinations.ai/...)
        let mdPattern = "!?\\[([^\\]]*)\\]\\((https://[^)\\s]+)\\)"
        if let regex = try? NSRegularExpression(pattern: mdPattern) {
            let ns = text as NSString
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let rawURL = ns.substring(with: m.range(at: 2))
                let isBang = ns.substring(with: m.range).hasPrefix("!")
                if isBang || isDirectImageURL(rawURL),
                   let url = URL(string: rawURL) ?? rawURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init(string:)) {
                    let alt = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                    let remaining = ns.replacingCharacters(in: m.range, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                    return (url, alt.isEmpty ? nil : alt, remaining)
                }
            }
        }
        // 2) URL brute https://image.pollinations.ai/... ou image directe
        let urlPattern = "https://[^\\s\\)\\]>]+"
        if let regex = try? NSRegularExpression(pattern: urlPattern) {
            let ns = text as NSString
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let rawURL = ns.substring(with: m.range)
                if isDirectImageURL(rawURL),
                   let url = URL(string: rawURL) ?? rawURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init(string:)) {
                    let remaining = ns.replacingCharacters(in: m.range, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                    return (url, nil, remaining)
                }
            }
        }
        return nil
    }

    private func cursorSuffix(_ isLast: Bool) -> AttributedString {
        guard isLast, trailingCursor else { return AttributedString() }
        var cursor = AttributedString(" ▌")
        cursor.foregroundColor = Term.accent
        return cursor
    }

    private func headingView(level: Int, text: String, isLast: Bool) -> some View {
        let sizes: [CGFloat] = [26, 23, 20, 18, 17, 17]
        let size = sizes[min(max(level - 1, 0), sizes.count - 1)] * scale
        let headingStyle = MDInlineStyle(
            baseFont: font.font(size: size).bold(),
            codeFont: .custom("JetBrainsMonoRoman-Regular", size: size * 0.85),
            color: Term.text,
            codeColor: Term.text.opacity(0.92),
            codeBackground: Term.panelElevated,
            linkColor: Term.accent
        )
        return Text(MarkdownInline.render(text, style: headingStyle) + cursorSuffix(isLast))
            .padding(.top, level <= 2 ? 4 : 0)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func inlineText(_ text: String, isLast: Bool) -> some View {
        Text(MarkdownInline.render(text, style: style) + cursorSuffix(isLast))
            .lineSpacing(4)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func codeBlockView(lang: String?, text: String) -> some View {
        if (lang ?? "").lowercased().trimmingCharacters(in: .whitespaces) == "syntax-ui" {
            return AnyView(SyntaxInteractiveBlock(source: text))
        }
        return AnyView(VStack(alignment: .leading, spacing: 0) {
            if let lang = lang, !lang.isEmpty {
                Text(lang.uppercased())
                    .font(Term.mono(10))
                    .foregroundColor(Term.muted)
                    .padding(.horizontal, 11)
                    .padding(.top, 8)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(Term.mono(14 * scale))
                    .foregroundColor(Term.text)
                    .textSelection(.enabled)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
            }
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Term.border.opacity(0.7), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            Button {
                UIPasteboard.general.string = text
                Haptics.play(.success)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Term.muted)
                    .padding(8)
            }
            .buttonStyle(.plain)
        })
    }

    private func quoteView(text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Rectangle()
                .fill(Term.accent.opacity(0.55))
                .frame(width: 3)
            Text(MarkdownInline.render(text, style: style))
                .foregroundColor(Term.muted)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 2)
    }

    private func listView(type: MDListType, start: Int, items: [MDListItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                listItemView(type: type, number: start + index, item: item)
            }
        }
    }

    private func listItemView(type: MDListType, number: Int, item: MDListItem) -> AnyView {
        // AnyView : casse la récursion blockView -> listView -> listItemView -> blockView
        AnyView(VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(type == .ordered ? "\(number)." : "•")
                    .font(font.font(size: baseSize))
                    .foregroundColor(Term.muted)
                    .frame(minWidth: type == .ordered ? 22 : 12, alignment: .leading)
                Text(MarkdownInline.render(item.text, style: style))
                    .foregroundColor(Term.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !item.children.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(item.children.enumerated()), id: \.offset) { _, child in
                        blockView(child, isLast: false)
                    }
                }
                .padding(.leading, 20)
            }
        })
    }

    private func gridAlign(_ index: Int, _ aligns: [MDTableAlign]) -> HorizontalAlignment {
        guard index < aligns.count else { return .leading }
        switch aligns[index] {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }

    private func tableView(header: [String], aligns: [MDTableAlign], rows: [[String]]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { i, cell in
                        Text(MarkdownInline.render(cell, style: style.bold))
                            .fontWeight(.semibold)
                            .foregroundColor(Term.accent)
                            .gridColumnAlignment(gridAlign(i, aligns))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 9)
                    }
                }
                .background(Term.accent.opacity(0.10))
                Rectangle()
                    .fill(Term.border)
                    .frame(height: 1)
                    .gridCellColumns(max(header.count, 1))
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { i, cell in
                            Text(MarkdownInline.render(cell, style: style))
                                .foregroundColor(Term.text)
                                .gridColumnAlignment(gridAlign(i, aligns))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 8)
                        }
                    }
                    .background(rowIndex.isMultiple(of: 2) ? Term.panel.opacity(0.35) : Color.clear)
                }
            }
            .padding(8)
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panel.opacity(0.72)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border.opacity(0.72), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

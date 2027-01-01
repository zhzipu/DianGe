import Foundation

struct Term: Hashable {
    let text: String
    let reading: String
    let digits: String
    let weight: Double
    var initial: String { String(reading.prefix { $0 != " " }) }
}

// DGX1 uses 24-byte records sorted by T9 code. Each word references
// 2...6 character/readings from the unchanged base dictionary.
private final class ExtendedWords {
    private let data:Data
    private let characters:[Term]
    private var cache = [UInt64:[Term]]()
    let count:Int

    init?(url:URL,characters:[Term]) {
        guard let data = try? Data(contentsOf:url,options:.mappedIfSafe),
              data.count >= 16, data.prefix(4) == Data("DGX1".utf8) else { return nil }
        let header = data.withUnsafeBytes { (bytes:UnsafeRawBufferPointer) in
            (Int(bytes.loadUnaligned(fromByteOffset:4,as:UInt32.self)),
             Int(bytes.loadUnaligned(fromByteOffset:8,as:UInt32.self)))
        }
        guard header.0 > 0, header.1 == characters.count, data.count == 16+24*header.0 else { return nil }
        self.data = data
        self.characters = characters
        count = header.0
    }

    func lookup(_ code:String) -> [Term] {
        guard (2...20).contains(code.utf8.count) else { return [] }
        var key:UInt64 = 1
        for digit in code.utf8 {
            guard (50...57).contains(digit) else { return [] }
            key = (key << 3) | UInt64(digit-50)
        }
        if let hit = cache[key] { return hit }
        let result = data.withUnsafeBytes { (bytes:UnsafeRawBufferPointer) -> [Term] in
            func number(_ row:Int) -> UInt64 {
                bytes.loadUnaligned(fromByteOffset:16+24*row,as:UInt64.self)
            }
            var low = 0, high = count
            while low < high {
                let mid = (low+high)/2
                if number(mid) < key { low = mid+1 } else { high = mid }
            }
            var result = [Term]()
            while low < count && number(low) == key {
                let offset = 16+24*low
                low += 1
                func field(_ index:Int) -> Int {
                    Int(bytes.loadUnaligned(fromByteOffset:offset+8+2*index,as:UInt16.self))
                }
                let weight = field(0), length = field(1)
                guard weight > 0, (2...6).contains(length) else { continue }
                var parts = [Term]()
                for i in 0..<length {
                    let id = field(i+2)-1
                    guard characters.indices.contains(id) else { break }
                    parts.append(characters[id])
                }
                guard parts.count == length else { continue }
                result.append(Term(text:parts.map(\.text).joined(),
                                   reading:parts.map(\.reading).joined(separator:" "),
                                   digits:code,weight:log(Double(weight))-19))
            }
            return result
        }
        if cache.count >= 2048 { cache.removeAll(keepingCapacity:true) }
        cache[key] = result
        return result
    }
}

protocol ManagedDictionary: AnyObject {
    var wordCount: Int { get }
    var learnedCount: Int { get }
    var learning: Bool { get set }
    var predictions: Bool { get set }
    func forget()
}

extension UserDefaults {
    // Keep the pre-0.4.30 shared switches read-only so either dictionary can load first.
    func dictionaryFlag(_ key:String, legacy:String) -> Bool {
        (object(forKey:key) ?? object(forKey:legacy)) as? Bool ?? true
    }
}

final class Lexicon: ManagedDictionary {
    private var extra:ExtendedWords?
    private var learnedExtra = [String:String]()
    var extraCount:Int { extra?.count ?? 0 }
    var wordCount:Int { rowIDs.count + extraCount }
    private var table = [String: [Term]]()
    private var completions = [String: [Term]]()
    // Include learned single characters even beyond the default prefix limit.
    private var learnedInitials = [String:[Term]]()
    private var spellings = [String:[Term]]()
    private var longest = 0
    private var rowIDs = [String:Int]()
    private var continuations = [String:[String]]()
    // Derived from learned IDs, so existing selections work without a migration.
    private var phraseKeys = [String:Set<String>]()
    private var counts = [String:Int]()
    private var recent = [String]()
    private var links = [String:[String]]()
    // New phrases reference dictionary rows, including the chosen reading
    // of a polyphonic character. Never persist the document or raw keystrokes.
    private var rows = [Term?]()
    private var personal = [String:[Term]]()
    private var personalIDs = [String:String]()
    private var characterIDs = [String:Int]()
    private var recentKey:String { countKey + "-Recent" }
    private var linksKey:String { countKey + "-Next" }
    var learnedCount:Int { counts.count }
    var phraseCount:Int { personalIDs.count }
    private let preferences: UserDefaults?
    // Row IDs are meaningful only within this bundled dictionary version.
    private let countKey = "WordCounts-20261228-1"
    var learning: Bool {
        get { preferences?.dictionaryFlag("ChineseLearn",legacy:"Learn") ?? true }
        set { preferences?.set(newValue, forKey:"ChineseLearn") }
    }
    var predictions: Bool {
        get { preferences?.dictionaryFlag("ChinesePredict",legacy:"Predict") ?? true }
        set { preferences?.set(newValue, forKey:"ChinesePredict") }
    }

    func forget() {
        counts.removeAll()
        recent.removeAll()
        links.removeAll()
        phraseKeys.removeAll()
        personal.removeAll()
        personalIDs.removeAll()
        learnedExtra.removeAll()
        learnedInitials.removeAll()
        for key in [countKey,recentKey,linksKey] { preferences?.removeObject(forKey:key) }
    }
    private func id(_ text:String) -> String? {
        if let row = rowIDs[text] { return String(row) }
        return personalIDs[text] ?? learnedExtra[text]
    }
    private func decode(_ key:String) -> Term? {
        let ids = key.split(separator:".")
        guard (1...6).contains(ids.count) else { return nil }
        var parts = [Term]()
        for number in ids {
            guard let index = Int(number), rows.indices.contains(index), let term = rows[index] else { return nil }
            parts.append(term)
        }
        if parts.count == 1 { return parts[0] }
        guard parts.allSatisfy({ $0.text.count == 1 }) else { return nil }
        return Term(text:parts.map(\.text).joined(),reading:parts.map(\.reading).joined(separator:" "),
                    digits:parts.map(\.digits).joined(),weight:-6)
    }
    private func indexPhrase(_ key:String) {
        guard let phrase = decode(key), id(phrase.text) == nil else { return }
        // Preserve existing composed IDs when a personal word is later
        // included in a public release. Never count it twice in results.
        if extra?.lookup(phrase.digits).contains(where:{ $0.text == phrase.text && $0.reading == phrase.reading }) == true {
            learnedExtra[phrase.text] = key
            return
        }
        personalIDs[phrase.text] = key
        personal[phrase.digits,default:[]].append(phrase)
        longest = max(longest,phrase.digits.count)
    }
    private func trimPhrases() {
        guard personalIDs.count >= 2048 else { return }
        // Make room in batches, keeping recent choices and frequent words.
        let kept = Set(recent)
        let stale = Set(personalIDs.values.filter { !kept.contains($0) }
            .sorted { (counts[$0] ?? 0) < (counts[$1] ?? 0) }.prefix(128))
        for key in stale {
            if let term = decode(key) {
                for prefix in phrasePrefixes(term.text) {
                    phraseKeys[prefix]?.remove(key)
                    if phraseKeys[prefix]?.isEmpty == true { phraseKeys[prefix] = nil }
                }
            }
            counts.removeValue(forKey:key)
        }
        personalIDs = personalIDs.filter { !stale.contains($0.value) }
        personal = personal.compactMapValues { terms in
            let remaining = terms.filter { personalIDs[$0.text] != nil }
            return remaining.isEmpty ? nil : remaining
        }
        links = links.filter { !stale.contains($0.key) }.mapValues { $0.filter { !stale.contains($0) } }
        preferences?.set(links,forKey:linksKey)
    }
    private func indexInitial(_ term:Term) {
        guard term.text.count == 1, term.digits.count > 1 else { return }
        let digit = String(term.digits.prefix(1))
        guard completions[digit]?.contains(term) != true,
              learnedInitials[digit]?.contains(term) != true else { return }
        learnedInitials[digit,default:[]].append(term)
    }
    private func record(_ term:Term) -> String? {
        if id(term.text) == nil {
            let sounds = term.reading.split(separator:" ")
            guard (2...6).contains(sounds.count), term.text.count == sounds.count else { return nil }
            var ids = [String]()
            for (char,sound) in zip(term.text,sounds) {
                guard let row = characterIDs[String(char)+sound] else { return nil }
                ids.append(String(row))
            }
            trimPhrases()
            indexPhrase(ids.joined(separator:"."))
        }
        guard let key = id(term.text) else { return nil }
        indexInitial(term)
        if counts[key] == nil { indexContinuations(term,key:key) }
        counts[key] = min(500,counts[key,default:0]+1)
        recent.removeAll { $0 == key }
        recent.insert(key,at:0)
        if recent.count > 96 { recent.removeLast() }
        return key
    }
    func remember(_ term:Term, after previous:Term? = nil, joined:Term? = nil) {
        guard learning else { return }
        let selected = record(term)
        if let joined { _ = record(joined) }
        if let previous, let source = id(previous.text), let selected, source != selected {
            var next = links[source] ?? []
            next.insert(selected,at:0)
            links[source] = Array(next.prefix(12))
            if links.count > 1024, let stale = links.keys.first(where:{ !recent.contains($0) && $0 != source }) {
                links.removeValue(forKey:stale)
            }
            preferences?.set(links,forKey:linksKey)
        }
        preferences?.set(counts,forKey:countKey)
        preferences?.set(recent,forKey:recentKey)
    }
    func knownTerm(_ text:String) -> Term? { id(text).flatMap(decode) }

    // Recent explicit selections outrank raw dictionary order. Frequency
    // remains useful even after a word leaves the short recency list.
    private func score(_ text:String, singleDigit:Bool = false) -> Int {
        guard let key = id(text), let count = counts[key] else { return 0 }
        // A digit covers many syllables. Prefer habitual choices over a
        // one-off recent choice from a different syllable on the same key.
        let freshness = recent.firstIndex(of:key).map { (singleDigit ? 6 : 100) / (1 + $0) } ?? 0
        return 1 + min(count,30)*3 + freshness
    }
    private func ranked(_ terms:[Term], enabled:Bool, singleDigit:Bool = false) -> [Term] {
        guard enabled, terms.count > 1 else { return terms }
        var promoted = [(Term,Int)](), rest = [Term]()
        for term in terms {
            let value = score(term.text,singleDigit:singleDigit)
            if value > 0 { promoted.append((term,value)) }
            else { rest.append(term) }
        }
        guard !promoted.isEmpty else { return terms }
        return promoted.sorted { $0.1 > $1.1 }.map(\.0) + rest
    }
    private static let after: [String:[String]] = [
        "你":["好","们","的","是"],"好":["的","啊","吗","吧"],"你好":["吗","啊","世界","朋友"],
        "我":["的","们","想","是","爱你"],"我们":["一起","的","可以","明天"],
        "今天":["天气","下午","晚上","早上"],"明天":["见","早上","下午","晚上"],
        "天气":["很好","不错","怎么样"],"谢谢":["你","大家","啦","支持"],
        "中国":["人","人民","银行","移动"],"输入":["法","文字","拼音"],"九宫格":["输入法","拼音","键盘"],
        "中文":["输入法","拼音","键盘"],"晚上":["好","见","吃饭"],"可以":["吗","的","了"],
        "生日":["快乐"],"新年":["快乐"],"工作":["顺利","时间","日"],"很":["好","开心","高兴"]
    ]
    private func phrasePrefixes(_ text:String) -> [String] {
        guard (3...6).contains(text.count) else { return [] }
        return (2..<text.count).map { String(text.prefix($0)) }
    }
    private func indexContinuations(_ term:Term,key:String) {
        for prefix in phrasePrefixes(term.text) { phraseKeys[prefix,default:[]].insert(key) }
    }
    // Use the longest matching suffix of the last few committed characters.
    // The user may have entered the prefix in several separate selections.
    private func learnedTails(_ text:String,context:String) -> [Term] {
        let input = context.hasSuffix(text) ? context : text
        for n in stride(from:min(5,input.count),through:max(2,text.count),by:-1) {
            guard let keys = phraseKeys[String(input.suffix(n))] else { continue }
            var matches:[(Term,Int)] = keys.compactMap(decode).map { ($0,score($0.text)) }
            matches.sort { a,b in
                if a.1 == b.1 { return a.0.text < b.0.text }
                return a.1 > b.1
            }
            return matches.prefix(5).map { phrase,_ in
                let reading = phrase.reading.split(separator:" ").dropFirst(n).joined(separator:" ")
                return Term(text:String(phrase.text.dropFirst(n)),reading:reading,
                            digits:Self.encode(reading),weight:-6)
            }
        }
        return []
    }
    func predictionTerm(_ value:String,context:String) -> Term? {
        knownTerm(value) ?? learnedTails(String(context.suffix(1)),context:context).first { $0.text == value }
    }
    func predict(after text: String,context:String = "") -> [String] {
        guard predictions, !text.isEmpty else { return [] }
        let enabled = learning
        let values = (Self.after[text] ?? []) + (continuations[text] ?? [])
        var learned = [String]()
        if enabled, let source = id(text), let next = links[source] {
            let frequency = next.reduce(into:[String:Int]()) { $0[$1,default:0] += 1 }
            learned = next.sorted { frequency[$0,default:0] > frequency[$1,default:0] }
                .compactMap { decode($0)?.text }
        }
        if enabled {
            let tails = learnedTails(text,context:context).map(\.text)
            learned = Array(tails.prefix(1)) + learned + tails.dropFirst()
        }
        var seen = Set<String>()
        let defaults = enabled ? values.sorted { score($0) > score($1) } : values
        return Array((learned + defaults).filter { seen.insert($0).inserted }.prefix(5))
    }

    private static let keys = Array("22233344455566677778889999".utf8)
    static func encode(_ reading: String) -> String {
        String(decoding: reading.utf8.compactMap { byte -> UInt8? in
            guard byte >= 97, byte <= 122 else { return nil }
            return keys[Int(byte - 97)]
        }, as: UTF8.self)
    }

    init(file: URL, preferences:UserDefaults? = nil) throws {
        self.preferences = preferences
        counts = preferences?.dictionary(forKey:countKey) as? [String:Int] ?? [:]
        recent = preferences?.stringArray(forKey:recentKey) ?? []
        links = preferences?.dictionary(forKey:linksKey) as? [String:[String]] ?? [:]
        var characters = [Term]()
        rows.reserveCapacity(121000)
        // Split the UTF-8 TSV on its ASCII delimiters without walking
        // every Chinese grapheme before the keyboard can be shown.
        let source = Array(try Data(contentsOf:file))
        table.reserveCapacity(80000)
        rowIDs.reserveCapacity(120000)
        for (row, line) in source.split(separator:10).enumerated() {
            rows.append(nil)
            guard let first = line.firstIndex(of:9), let last = line.lastIndex(of:9), first < last,
                  let count = Double(String(decoding:line[(last+1)...],as:UTF8.self)) else { continue }
            let reading = String(decoding:line[(first+1)..<last],as:UTF8.self)
            let code = Self.encode(reading)
            let term = Term(text: String(decoding:line[..<first],as:UTF8.self), reading: reading, digits: code,
                            weight: log(count) - 19)
            rows[row] = term
            if term.text.count == 1 {
                characters.append(term)
                characterIDs[term.text+reading] = row
            }
            if rowIDs[term.text] == nil { rowIDs[term.text] = row }
            if term.text.count > 1 && count >= 100 {
                for k in 1..<term.text.count {
                    let key = String(term.text.prefix(k))
                    if continuations[key,default:[]].count < 6 {
                        continuations[key,default:[]].append(String(term.text.dropFirst(k)))
                    }
                }
            }
            longest = max(longest, code.count)
            table[code, default: []].append(term)
            if !reading.contains(" ") {
                for n in 1..<max(1, code.count) {
                    let letters = String(reading.prefix(n))
                    if spellings[letters,default:[]].count < 50 { spellings[letters,default:[]].append(term) }
                    let key = String(code.prefix(n))
                    if completions[key, default: []].count < 50 {
                        completions[key, default: []].append(term)
                    }
                }
            }
        }
        extra = ExtendedWords(url:file.deletingLastPathComponent().appendingPathComponent("extended.dgx"),
                              characters:characters)
        if extra != nil { longest = max(longest,20) }
        for key in counts.keys.sorted() {
            if key.contains(".") { indexPhrase(key) }
            if let term = decode(key) {
                indexInitial(term)
                indexContinuations(term,key:key)
            }
        }
    }

    // A partial candidate may leave unfinished T9 syllables. Use the
    // dictionary to preview each one without changing the selected term.
    fileprivate func previewSyllable(_ digits:Substring) -> String {
        var prefix = String(digits.prefix(6))
        while !prefix.isEmpty {
            if prefix.count == 1, let term = lookup(prefix).first {
                return String(term.initial.prefix(1))
            }
            if let syllable = table[prefix]?.first(where: { !$0.reading.contains(" ") }) {
                return syllable.reading
            }
            if let completion = completions[prefix]?.first {
                return String(completion.reading.prefix(prefix.count))
            }
            prefix.removeLast()
        }
        // Even a reduced dictionary can omit all entries for a key.
        guard let digit = digits.utf8.first, let index = Self.keys.firstIndex(of:digit) else { return "…" }
        return String(UnicodeScalar(97 + UInt8(index)))
    }

    // The file is sorted by frequency. Find the best complete segmentation,
    // then retain alternatives that let the user commit just the first word.
    // A digit accepts its T9 letters. Literal letters also allow a corrected
    // syllable to stay fixed while the remaining digits are still ambiguous.
    func lookup(_ code: String, fixed:[String] = [], breaks:Set<Int> = []) -> [Term] {
        guard !code.isEmpty else { return [] }
        // Each chosen syllable constrains both whole words and paths made
        // from shorter words. A path cannot split inside a chosen syllable.
        var required = [Int:String]()
        var fixedLength = 0
        for part in fixed {
            required[fixedLength] = part
            fixedLength += part.count
        }
        var raw = Array(code.utf8)
        if fixedLength > raw.count {
            // A completion such as "hao" can be selected after just "4".
            raw += Lexicon.encode(fixed.joined()).utf8.dropFirst(raw.count)
        }
        let letters = raw.contains { $0 >= 97 }
        let bytes = raw.map { (97...122).contains($0) ? Self.keys[Int($0-97)] : $0 }
        func matches(_ term:Term, _ i:Int, _ j:Int) -> Bool {
            if i < fixedLength {
                var start = i
                for part in term.reading.split(separator:" ") {
                    if start >= fixedLength { break }
                    guard let expected = required[start], expected == part else { return false }
                    start += part.count
                }
            }
            if !letters && breaks.isEmpty { return true }
            var offset = i
            var boundary = true
            for c in term.reading.utf8 {
                if c == 32 { boundary = true; continue }
                if offset == j { break }
                if raw[offset] >= 97 && raw[offset] != c { return false }
                if !boundary && breaks.contains(offset) { return false }
                boundary = false
                offset += 1
            }
            return true
        }
        let end = bytes.count
        let personalized = !counts.isEmpty && learning
        if end == 1 && !letters && fixed.isEmpty && breaks.isEmpty {
            // "3" may mean d, e or f. Don't put every complete "e" ahead
            // of high-frequency completions such as "de".
            var pool = (table[code] ?? []) + (completions[code] ?? [])
            if personalized { pool += learnedInitials[code] ?? [] }
            pool.sort { $0.weight > $1.weight }
            var seen = Set<String>()
            return ranked(pool.filter { seen.insert($0.text).inserted },
                          enabled:personalized,singleDigit:true)
        }
        var best = [Int: Term]()
        var partials: [Term] = []
        var exact: [Term] = []
        for i in stride(from: end - 1, through: 0, by: -1) {
            if i < fixedLength && required[i] == nil { continue }
            for j in stride(from: min(i + longest, end), through: i + 1, by: -1) {
                if j < fixedLength && required[j] == nil { continue }
                let piece = String(decoding: bytes[i..<j], as: UTF8.self)
                var terms = table[piece] ?? []
                if let additions = extra?.lookup(piece), !additions.isEmpty {
                    if terms.isEmpty { terms = additions }
                    else {
                        terms += additions
                        terms.sort { $0.weight > $1.weight }
                    }
                }
                if personalized, let learned = personal[piece] { terms += learned }
                if terms.isEmpty { continue }
                if i < fixedLength || letters || !breaks.isEmpty { terms = terms.filter { matches($0,i,j) } }
                terms = ranked(terms,enabled:personalized)
                guard let first = terms.first else { continue }
                if i == 0 {
                    if j == end { exact = terms } else { partials.append(contentsOf: terms) }
                }
                let candidate: Term
                if j == end { candidate = first }
                else if let tail = best[j] {
                    candidate = Term(text: first.text + tail.text,
                                     reading: first.reading + " " + tail.reading, digits: "",
                                     weight: first.weight + tail.weight)
                } else { continue }
                if candidate.weight > (best[i]?.weight ?? -.infinity) { best[i] = candidate }
            }
        }
        var result = exact
        if let combined = best[0], combined.digits.isEmpty {
            result.insert(Term(text: combined.text, reading: combined.reading, digits: code,
                               weight: combined.weight), at: exact.first.map { $0.weight > -10 || (personalized && score($0.text) > 0) } == true ? 1 : 0)
        }
        let prefixes = spellings[code] ?? completions[String(decoding:bytes,as:UTF8.self)] ?? []
        let suggestions = ranked(prefixes.filter { matches($0,0,end) },enabled:personalized)
        if result.isEmpty { result += suggestions }
        result += partials
        result += suggestions
        var seen = Set<String>()
        return result.filter { seen.insert($0.text).inserted }
    }
}

final class Composer {
    let lexicon: Lexicon
    private(set) var code = ""
    private(set) var breaks = Set<Int>()
    private(set) var fixed: [String] = []
    private var fixedLength: Int { fixed.reduce(0) { $0 + $1.count } }
    // Keep the final syllable's alternatives visible for quick correction.
    var filter: String? { fixedLength >= code.count ? fixed.last : nil }
    var readingStart: Int { fixedLength - (filter?.count ?? 0) }
    private(set) var terms: [Term] = []
    private(set) var readings: [String] = []
    init(_ lexicon: Lexicon) { self.lexicon = lexicon }
    func digit(_ key: String) {
        guard code.count < 32, key.count == 1, "23456789".contains(key) else { return }
        if fixedLength > code.count && !Lexicon.encode(fixed.joined()).hasPrefix(code + key) {
            fixed.removeLast()
        }
        code += key
        refresh()
    }
    func letter(_ value:String) {
        guard code.count < 32, value.utf8.count == 1, let c = value.utf8.first, (97...122).contains(c) else { return }
        code += value
        refresh()
    }
    func separate() {
        guard !code.isEmpty else { return }
        breaks.insert(code.count)
        refresh()
    }
    struct Segment {
        let range: Range<Int>
        let text: String
    }
    func segments(for term:Term?) -> [Segment] {
        var result = [Segment]()
        var n = 0
        for part in (term?.reading ?? "").split(separator:" ") where n < code.count {
            let end = min(code.count,n+part.count)
            let typed = String(code.dropFirst(n).prefix(end-n))
            let label = typed.allSatisfy(\.isLetter) ? typed : String(part.prefix(end-n))
            result.append(Segment(range:n..<end,text:label))
            n = end
        }
        while n < code.count {
            let end = breaks.filter { $0 > n }.min() ?? code.count
            let tail = code.dropFirst(n).prefix(end-n)
            let letters = tail.prefix(while: \.isLetter)
            let text: String
            if !letters.isEmpty {
                text = String(letters)
            } else if result.count < fixed.count {
                text = String(fixed[result.count].prefix(tail.count))
            } else {
                text = lexicon.previewSyllable(tail.prefix(while: \.isNumber))
            }
            result.append(Segment(range:n..<(n+text.count),text:text))
            n += text.count
        }
        return result
    }
    func replace(_ segment:Segment, with reading:String) {
        let r = segment.range
        guard !reading.isEmpty, r.upperBound <= code.count, code.count-r.count+reading.count <= 32 else { return }
        let delta = reading.count-r.count
        code = String(code.prefix(r.lowerBound)) + reading + String(code.dropFirst(r.upperBound))
        let old = breaks
        breaks = Set(old.filter { $0 <= r.lowerBound })
        for pos in old where pos >= r.upperBound { breaks.insert(pos+delta) }
        if r.lowerBound > 0 { breaks.insert(r.lowerBound) }
        if r.upperBound+delta < code.count { breaks.insert(r.upperBound+delta) }
        fixed.removeAll()
        refresh()
    }
    private var lastSelection:Term?
    private var fragment:Term?
    private var shortRun:Term?
    private(set) var predictionContext = ""
    private var lastTime:TimeInterval = 0
    func breakContext() {
        lastSelection = nil
        fragment = nil
        shortRun = nil
        predictionContext = ""
    }
    func clear() { breakContext(); code = ""; fixed.removeAll(); breaks.removeAll(); refresh() }
    func backspace() {
        breakContext()
        if breaks.remove(code.count) != nil { refresh(); return }
        if !fixed.isEmpty { fixed.removeLast() }
        else if !code.isEmpty { code.removeLast() }
        refresh()
    }
    func selectReading(_ value: String?) {
        if let value {
            guard readings.contains(value) else { return }
            if filter != nil { fixed.removeLast() }
            fixed.append(value)
        } else if !fixed.isEmpty {
            fixed.removeLast()
        }
        refresh()
    }
    func reload() { refresh() }
    private func learn(_ term:Term, finished:Bool) {
        guard lexicon.learning else { breakContext(); return }
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastTime > 15 { breakContext() }
        let prior = lastSelection
        // Join parts of one spelling, or a short pair selected successively.
        // Do not turn a chain of independent choices into an entire sentence.
        let pair = finished && (prior?.text.count ?? 0) + term.text.count <= 4 ? prior : nil
        let run = finished && (shortRun?.text.count ?? 0) + term.text.count <= 4 ? shortRun : nil
        let head = fragment ?? run ?? pair
        var joined:Term?
        if let head, head.text.count + term.text.count <= 6 {
            joined = Term(text:head.text + term.text, reading:head.reading + " " + term.reading,
                          digits:head.digits + term.digits,weight:-6)
        }
        lexicon.remember(term,after:prior,joined:joined)
        // Also learn mixed splits such as 我 + 的 + 世界 and 我的 + 世 + 界.
        shortRun = finished ? (joined ?? term) : nil
        predictionContext = String((predictionContext + term.text).suffix(5))
        fragment = finished ? nil : (joined ?? term)
        lastSelection = term
        lastTime = now
    }
    func acceptPrediction(_ value:String) {
        guard let term = lexicon.predictionTerm(value,context:predictionContext) else { breakContext(); return }
        learn(term,finished:true)
    }
    func take(_ term: Term, learning:Bool = true) -> String {
        if learning { learn(term,finished:term.digits.count >= code.count) }
        else { breakContext() }
        code = String(code.dropFirst(term.digits.count))
        breaks = Set(breaks.filter { $0 > term.digits.count }.map { $0-term.digits.count })
        var consumed = term.digits.count
        while consumed > 0 && !fixed.isEmpty { consumed -= fixed.removeFirst().count }
        refresh()
        return term.text
    }
    private func refresh() {
        terms = lexicon.lookup(code,fixed:fixed,breaks:breaks)
        let start = readingStart
        let tailBreaks = Set(breaks.filter { $0 > start }.map { $0 - start })
        let options = fixed.isEmpty ? terms : lexicon.lookup(String(code.dropFirst(start)),breaks:tailBreaks)
        var seen = Set<String>()
        readings = options.map(\.initial).filter { seen.insert($0).inserted }
    }
}

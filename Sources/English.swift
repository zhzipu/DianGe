import Foundation

// The editor already owns the typed letters. Suggestions only append text.
final class EnglishInput: ManagedDictionary {
    struct Choice {
        let title:String
        let insertion:String
        let nextWord:Bool
    }

    private let words:[String]
    private var ids = [String:Int]()
    private var buckets = [String:[Int]]()
    private var phrases = [String:[String]]()
    private let preferences:UserDefaults?
    // IDs follow the order of the bundled list. Change the key if it is reordered.
    private let historyKey = "EnglishHistory-v1"
    private struct History:Codable {
        var counts = [Int:Int]()
        var next = [Int:[Int]]()
    }
    private var history = History()
    private var previous = ""
    private var current = ""
    private var accepted = false
    var hasContext:Bool { !current.isEmpty || !previous.isEmpty }
    var learnedCount:Int { history.counts.count }
    var wordCount:Int { words.count }

    var learning:Bool {
        get { preferences?.dictionaryFlag("EnglishLearn",legacy:"Learn") ?? true }
        set { preferences?.set(newValue,forKey:"EnglishLearn") }
    }
    var predictions:Bool {
        get { preferences?.dictionaryFlag("EnglishPredict",legacy:"Predict") ?? true }
        set {
            preferences?.set(newValue,forKey:"EnglishPredict")
            if !newValue { clear() }
        }
    }

    init(directory:URL, preferences:UserDefaults? = nil) {
        self.preferences = preferences
        func lines(_ name:String) -> [Substring] {
            let text = try? String(contentsOf:directory.appendingPathComponent(name),encoding:.utf8)
            return (text ?? "").split(separator:"\n")
        }
        words = lines("english.txt").map(String.init)
        for (i,word) in words.enumerated() {
            ids[word] = i
            for length in 1...min(2,word.count) {
                buckets[String(word.prefix(length)),default:[]].append(i)
            }
        }
        for line in lines("english-next.txt") {
            let fields = line.split(separator:" ").map(String.init)
            if let first = fields.first { phrases[first] = Array(fields.dropFirst()) }
        }
        if let data = preferences?.data(forKey:historyKey),
           let saved = try? JSONDecoder().decode(History.self,from:data) { history = saved }
    }

    func clear() { current = ""; previous = ""; accepted = false }

    func forget() {
        clear()
        history = History()
        preferences?.removeObject(forKey:historyKey)
    }

    private func learn(_ word:String, after context:String) {
        guard let id = ids[word] else { return }
        if history.counts[id] == nil, history.counts.count >= 512,
           let least = history.counts.min(by:{ $0.value < $1.value })?.key {
            history.counts[least] = nil
            history.next[least] = nil
        }
        history.counts[id] = min(10000,(history.counts[id] ?? 0)+1)
        if let source = ids[context], history.counts[source] != nil {
            history.next[source] = [id] + (history.next[source] ?? []).prefix(11)
        }
        if let data = try? JSONEncoder().encode(history) { preferences?.set(data,forKey:historyKey) }
    }

    func type(_ letter:String) {
        guard predictions else { return }
        if current.count >= 32 { clear(); return }
        current += letter
        accepted = false
    }

    func space() {
        if current.isEmpty { clear(); return }
        let word = current.lowercased()
        if learning && !accepted { learn(word,after:previous.lowercased()) }
        previous = ids[word] == nil ? "" : current
        current = ""; accepted = false
    }

    func backspace() {
        if !current.isEmpty { current.removeLast() }
        else { current = previous; previous = "" }
        accepted = false
    }

    private func following(_ word:String,learning:Bool) -> [String] {
        var result = phrases[word] ?? []
        if learning, let id = ids[word], let recent = history.next[id] {
            let counts = recent.reduce(into:[Int:Int]()) { $0[$1,default:0] += 1 }
            let ordered = recent.sorted { counts[$0,default:0] > counts[$1,default:0] }
            result = ordered.compactMap { words.indices.contains($0) ? words[$0] : nil } + result
        }
        var seen = Set<String>()
        return result.filter { seen.insert($0).inserted }
    }

    func choices(locked:Bool, shifted:Bool) -> [Choice] {
        guard hasContext, predictions else { return [] }
        let learning = self.learning
        let prefix = current.lowercased()
        let context = previous.lowercased()
        var result = [Choice]()
        var seen = Set<String>()
        // A selected or fully typed word can lead straight to a phrase.
        if prefix.isEmpty || accepted || prefix.count >= 3 {
            for word in following(prefix.isEmpty ? context : prefix,learning:learning).prefix(6) {
                let label = locked ? word.uppercased() :
                    (shifted || word == "i" ? word.prefix(1).uppercased() + word.dropFirst() : word)
                result.append(Choice(title:label,insertion:(prefix.isEmpty ? "" : " ")+label,nextWord:true))
                seen.insert(word)
            }
        }
        guard !prefix.isEmpty, !accepted else { return result }
        var matches = following(context,learning:learning)
        if learning {
            let known = history.counts.filter { words.indices.contains($0.key) && words[$0.key].hasPrefix(prefix) }
            matches += known.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map { words[$0.key] }
        }
        let bucket = buckets[String(prefix.prefix(2))] ?? []
        matches += bucket.lazy.map { self.words[$0] }.filter { $0.hasPrefix(prefix) }.prefix(16)
        var completions = [Choice]()
        for word in matches where word != prefix && word.hasPrefix(prefix) && seen.insert(word).inserted {
            let tail = String(word.dropFirst(prefix.count))
            let insertion = locked ? tail.uppercased() : tail
            completions.append(Choice(title:current+insertion,insertion:insertion,nextWord:false))
            if completions.count == 10 { break }
        }
        // Keep longer completions reachable when the prefix is itself a word.
        result.insert(contentsOf:completions,at:min(result.count,2))
        return result
    }

    func accept(_ choice:Choice) {
        guard predictions else { return }
        if choice.nextWord && !current.isEmpty { space() }
        current = choice.title
        if learning { learn(current.lowercased(),after:previous.lowercased()) }
        accepted = true
    }
}

// SPDX-FileCopyrightText: 2026 zhzipu
// SPDX-License-Identifier: MIT OR Apache-2.0
import Foundation
let lexicon = try Lexicon(file: URL(fileURLWithPath: "Resources/words.tsv"))
// A single indexed word, not just an on-the-fly segmentation.
precondition(lexicon.extraCount == 547744 && lexicon.wordCount == 664325)
for (spelling,word) in [("ji qi xue xi","机器学习"),("da yu yan mo xing","大语言模型"),
                        ("jian tie ban","剪贴板"),("luo si fen","螺蛳粉"),("dian ge jiu jian","点格九键")] {
    let t9 = Lexicon.encode(spelling)
    for input in [t9,spelling.replacingOccurrences(of:" ",with:"")] {
        let choice = lexicon.lookup(input).first!
        precondition(choice.text == word && choice.reading == spelling && choice.digits == t9)
        precondition(lexicon.lookup(input).filter { $0.text == word }.count == 1)
    }
}
precondition(lexicon.lookup("jiqixuexi",breaks:[1]).allSatisfy { $0.text != "机器学习" })
precondition(lexicon.lookup(Lexicon.encode("jian tie ban"),fixed:["jian"]).first?.text == "剪贴板")
print("Extended dictionary size, full spelling, T9, boundaries and deduplication PASS")
let singleThree = Composer(lexicon)
singleThree.digit("3")
precondition(singleThree.terms.first?.text == "的" && singleThree.terms.first?.reading == "de")
precondition(singleThree.readings.contains("e"))
singleThree.selectReading("e")
precondition(!singleThree.terms.isEmpty && singleThree.terms.allSatisfy { $0.reading == "e" })
singleThree.backspace()
precondition(singleThree.terms.first?.text == "的")
singleThree.digit("3")
precondition(singleThree.terms.first?.text == "的")
print("Single key mixes complete syllables and initials, respects explicit readings PASS")
let state = Composer(lexicon)
for (code, word) in [("64426","你好"),("94664486","中国"),("943943","谢谢"),("962464","我爱你"),("6442694664486","你好中国"),("5468426","今天")] {
    let output = lexicon.lookup(code)
    print(code,output.prefix(5).map{ $0.text + "/" + $0.reading })
    precondition(output.first?.text == word)
}
state.digit("6"); state.digit("4")
precondition(state.readings.contains("mi") && state.readings.contains("ni"))
state.selectReading("mi")
precondition(state.terms.allSatisfy { $0.initial == "mi" })
state.backspace()
precondition(state.code == "64" && state.filter == nil)
for d in "426" { state.digit(String(d)) }
let ni = state.terms.first { $0.text == "你" }!
precondition(state.take(ni) == "你" && state.code == "426")
precondition(state.take(state.terms.first!) == "好" && state.code.isEmpty)
for d in "23456789" { state.digit(String(d)); precondition(!state.terms.isEmpty); state.clear() }
print("PASS")

func compose(_ digits:String) -> Composer {
    let c = Composer(lexicon)
    for d in digits { c.digit(String(d)) }
    return c
}
for digits in ["64426","644269","64426946644","23456789",String(repeating:"9",count:32)] {
    let c = compose(digits)
    let parts = c.segments(for:c.terms.first)
    let preview = parts.map(\.text).joined()
    precondition(preview.allSatisfy(\.isLetter) && Lexicon.encode(preview) == digits)
    precondition(parts.flatMap(\.range) == Array(0..<digits.count))
    precondition(c.code == digits && c.readings.allSatisfy { $0.allSatisfy(\.isLetter) })
}
let partial = compose("644269")
let partialParts = partial.segments(for:partial.terms.first)
precondition(partialParts.map(\.text) == ["ni","hao","w"])
partial.replace(partialParts[2],with:"wo")
precondition(partial.code == "64426wo")
precondition(partial.segments(for:partial.terms.first).map(\.text) == ["ni","hao","wo"])
let separated = compose("64426")
separated.separate()
separated.digit("9")
precondition(separated.segments(for:separated.terms.first).last?.range == 5..<6)
separated.backspace()
precondition(separated.code == "64426" && separated.terms.first?.text == "你好")
print("Pinyin preview, unfinished T9, boundaries and segment editing PASS")
let greeting = compose("64426")
greeting.selectReading("ni")
precondition(greeting.code == "64426" && greeting.readingStart == 2)
precondition(greeting.readings.prefix(4).elementsEqual(["hao","gao","gan","han"]))
precondition(greeting.terms.first?.text == "你好" && greeting.terms.allSatisfy { $0.initial == "ni" })
for next in ["gao","gan","hao"] {
    greeting.selectReading(next)
    precondition(greeting.fixed == ["ni",next])
    precondition(greeting.terms.first?.reading == "ni " + next)
    precondition(greeting.terms.allSatisfy { $0.reading == "ni " + next || $0.reading == "ni" })
}
greeting.backspace()
precondition(greeting.fixed == ["ni"] && greeting.readingStart == 2)
greeting.backspace()
precondition(greeting.fixed.isEmpty && greeting.readings.contains("mi") && greeting.code == "64426")
greeting.selectReading("mi")
greeting.selectReading("gao")
precondition(greeting.terms.contains { $0.text == "密告" })
greeting.clear()
precondition(greeting.fixed.isEmpty && greeting.readings.isEmpty)
let phrase = compose("6442694664486")
for r in ["ni","hao","zhong","guo"] {
    precondition(phrase.readings.contains(r))
    phrase.selectReading(r)
}
precondition(phrase.terms.first?.text == "你好中国")
let prefix = phrase.terms.first { $0.text == "你好" }!
precondition(phrase.take(prefix) == "你好" && phrase.fixed == ["zhong","guo"])
precondition(phrase.take(phrase.terms.first!) == "中国" && phrase.fixed.isEmpty)
let short = compose("644")
short.selectReading("ni"); short.selectReading("hao")
precondition(short.terms.first?.text == "你好")
short.backspace()
precondition(short.code == "644" && short.fixed == ["ni"])
let incremental = compose("64")
incremental.selectReading("ni")
for d in "426" { incremental.digit(String(d)) }
precondition(incremental.readings.first == "hao")
incremental.selectReading("hao")
precondition(incremental.take(incremental.terms.first!) == "你好" && incremental.code.isEmpty)
print("Progressive readings, alternatives, undo and partial commit PASS")
let name = "local.diange.test." + UUID().uuidString
let prefs = UserDefaults(suiteName:name)!
defer { prefs.removePersistentDomain(forName:name) }
let file = URL(fileURLWithPath:"Resources/words.tsv")
let learned = try Lexicon(file:file,preferences:prefs)
precondition(!learned.lookup("3").contains { $0.text == "枫" })
let maple = learned.lookup("feng").first { $0.text == "枫" }!
learned.remember(maple)
precondition(learned.lookup("3").first?.text == "枫")
let choice = learned.lookup("64426")[1]
learned.remember(choice)
let restored = try Lexicon(file:file,preferences:prefs)
precondition(restored.lookup("64426").first == choice)
precondition(restored.lookup("3").first?.text == "枫")
for _ in 0..<15 { restored.remember(restored.lookup("de").first { $0.text == "的" }!) }
restored.remember(maple)
precondition(restored.lookup("3").first?.text == "的")
precondition(restored.lookup("3").filter { $0.text == "的" }.count == 1)
precondition(restored.predict(after:"你好").first == "吗")
restored.predictions = false
precondition(restored.predict(after:"你好").isEmpty)
restored.learning = false
precondition(!restored.lookup("3").contains { $0.text == "枫" })
precondition(restored.lookup("64426").first?.text == "你好")
restored.learning = true
restored.forget()
precondition(!restored.lookup("3").contains { $0.text == "枫" })
precondition(restored.lookup("64426").first?.text == "你好")
print("Learning and predictions PASS")

// Use an isolated suite throughout, including restoration and deletion.
func training(_ lex:Lexicon, _ letters:String, _ selections:[String]) {
    let session = Composer(lex)
    for c in letters { session.letter(String(c)) }
    for value in selections {
        guard let choice = session.terms.first(where: { $0.text == value }) else {
            fatalError("missing candidate \(value) for \(session.code)")
        }
        _ = session.take(choice)
    }
    precondition(session.code.isEmpty)
}
let personal = try Lexicon(file:file,preferences:prefs)
personal.predictions = true
let raw = "linmuzhou", code = Lexicon.encode(raw)
precondition(personal.knownTerm("林沐舟") == nil)
training(personal, raw, ["林","沐","舟"])
precondition(personal.lookup(code).first?.text == "林沐舟")
precondition(personal.lookup(raw).first?.reading == "lin mu zhou")
precondition(personal.lookup(code,fixed:["jin"]).allSatisfy { $0.text != "林沐舟" })
precondition(personal.lookup(raw,breaks:[2]).allSatisfy { $0.text != "林沐舟" })
precondition(personal.lookup(raw,breaks:[3,5]).first?.text == "林沐舟")
precondition(personal.predict(after:"林").first == "沐")
let deep = personal.lookup("shi").filter { $0.reading == "shi" }[20]
personal.remember(deep)
precondition(personal.lookup("shi").first == deep)
precondition(personal.lookup(deep.digits).first == deep)
let accepted = Composer(personal)
for c in "jintian" { accepted.letter(String(c)) }
_ = accepted.take(accepted.terms.first { $0.text == "今天" }!)
accepted.acceptPrediction("晚上")
precondition(personal.predict(after:"今天").first == "晚上")
accepted.clear()
training(personal,"xingcheng",["星","橙"])
let singles = Composer(personal)
for (pinyin,character) in [("dian","点"),("ge","格"),("jian","键")] {
    for c in pinyin { singles.letter(String(c)) }
    _ = singles.take(singles.terms.first { $0.text == character }!)
}
precondition(personal.lookup("diangejian").first?.text == "点格键")
singles.clear()
for c in "mao" { singles.letter(String(c)) }
_ = singles.take(singles.terms.first { $0.text == "猫" }!)
precondition(personal.knownTerm("键猫") == nil)
let oldPhraseCount = personal.phraseCount
training(personal,"dayuyanmoxing",["大语言模型"])
precondition(personal.phraseCount == oldPhraseCount)
let count = personal.learnedCount
let phrases = personal.phraseCount
precondition(phrases >= 2)
let saved = try Lexicon(file:file,preferences:prefs)
precondition(saved.knownTerm("大语言模型")?.reading == "da yu yan mo xing")
precondition(saved.lookup("dayuyanmoxing").first?.text == "大语言模型")
precondition(saved.learnedCount == count && saved.phraseCount == phrases)
precondition(saved.lookup(code).first?.text == "林沐舟")
precondition(saved.lookup("xingcheng").first?.text == "星橙")
precondition(saved.predict(after:"星").first == "橙")
precondition(saved.predict(after:"今天").first == "晚上")
saved.learning = false
precondition(saved.lookup("xingcheng").first == lexicon.lookup("xingcheng").first)
precondition(saved.predict(after:"今天").first == "天气")
training(saved,"qiao",["桥"])
precondition(saved.knownTerm("大语言模型")?.reading == "da yu yan mo xing")
precondition(saved.lookup("dayuyanmoxing").first?.text == "大语言模型")
precondition(saved.learnedCount == count)
saved.learning = true
precondition(saved.lookup(raw).first?.text == "林沐舟")
saved.forget()
precondition(saved.knownTerm("林沐舟") == nil && saved.learnedCount == 0 && saved.phraseCount == 0)
precondition(saved.predict(after:"今天").first == "天气")
precondition(prefs.persistentDomain(forName:name)?.keys.allSatisfy { !$0.hasPrefix("WordCounts") } == true)
print("Local phrases, deep choices, context, restore, disable and clear PASS")
// A single whole-word selection must suffice, even with no adjacent-word link.
training(saved,"wodeshijie",["我的世界"])
precondition(saved.predict(after:"我的").first == "世界")
let reloaded = try Lexicon(file:file,preferences:prefs)
precondition(reloaded.predict(after:"我的").first == "世界")
precondition(reloaded.predict(after:"我的世").first == "界")
reloaded.predictions = false
precondition(reloaded.predict(after:"我的").isEmpty)
reloaded.predictions = true
reloaded.learning = false
precondition(!reloaded.predict(after:"我的").contains("世界"))
reloaded.learning = true
func commitParts(_ session:Composer,_ parts:[String]) {
    let readings = ["我":"wo","的":"de","我的":"wode","世界":"shijie","世":"shi","界":"jie"]
    for part in parts {
        for key in Lexicon.encode(readings[part]!) { session.digit(String(key)) }
        _ = session.take(session.terms.first { $0.text == part }!)
        precondition(session.code.isEmpty)
    }
}
for parts in [["我的","世界"],["我","的","世界"],["我的","世","界"],["我","的","世","界"]] {
    reloaded.forget()
    precondition(!reloaded.predict(after:"我的").contains("世界"))
    commitParts(Composer(reloaded),parts)
    let tails = reloaded.predict(after:"我的")
    precondition(tails.first == "世界" && tails.filter { $0 == "世界" }.count == 1)
    let session = Composer(reloaded)
    commitParts(session,["我","的"])
    precondition(reloaded.predict(after:"的",context:session.predictionContext).first == "世界")
    session.breakContext()
    precondition(session.predictionContext.isEmpty)
}
reloaded.forget()
training(reloaded,"dayuyanmoxing",["大语言模型"])
precondition(reloaded.predict(after:"大语言").first == "模型")
reloaded.forget()
print("Learned phrase tails, mixed segmentation, T9, reload, disable and clear PASS")
for (reading,word) in [("nihao","你好"),("zhongguo","中国"),("woaini","我爱你"),("lvcha","绿茶"),("nihaozhongguo","你好中国")] {
    precondition(lexicon.lookup(reading).first?.text == word)
}
state.clear()
for c in "xi" { state.letter(String(c)) }
state.separate()
state.backspace()
precondition(state.code == "xi" && state.breaks.isEmpty)
state.separate()
for c in "an" { state.letter(String(c)) }
precondition(state.terms.contains { $0.text == "西安" })
precondition(!state.terms.contains { $0.reading == "xian" })
state.clear()
for d in "64426" { state.digit(String(d)) }
let parts = state.segments(for:state.terms.first)
precondition(parts.map(\.text) == ["ni","hao"])
state.replace(parts[1],with:"men")
precondition(state.code == "64men" && state.terms.first?.text == "你们")
precondition(state.take(state.terms.first(where:{$0.text == "你"})!) == "你")
precondition(state.code == "men" && state.breaks.isEmpty)
print("Full pinyin, separation and correction PASS")

func testEnglish() {
    let name = "local.diange.english." + UUID().uuidString
    let prefs = UserDefaults(suiteName:name)!
    defer { prefs.removePersistentDomain(forName:name) }
    let directory = URL(fileURLWithPath:"Resources",isDirectory:true)
    func load() -> EnglishInput { EnglishInput(directory:directory,preferences:prefs) }
    var en = load()
    func type(_ text:String) {
        for letter in text {
            if letter == " " { en.space() } else { en.type(String(letter)) }
        }
    }
    func options(locked:Bool = false) -> [EnglishInput.Choice] {
        en.choices(locked:locked,shifted:false)
    }
    precondition(en.wordCount > 46000 && options().isEmpty)
    type("Hel")
    let hello = options().first!
    precondition(hello.title == "Hello" && hello.insertion == "lo")
    en.learning = false
    en.accept(hello)
    precondition(options().first?.insertion == " world")
    en.space()
    precondition(options().first?.insertion == "world" && en.learnedCount == 0)
    type("w")
    precondition(options().first?.insertion == "orld")
    en.backspace(); en.backspace()
    precondition(options().first?.insertion == " world")
    en.clear(); type("HEL")
    precondition(options(locked:true).first?.title == "HELLO")
    en.clear(); type("thank")
    precondition(options().first?.insertion == " you")
    en.learning = true
    en.clear(); type("good ")
    precondition(options().first?.title == "morning")
    type("evening ")
    en = load()
    type("good ")
    precondition(options().first?.title == "evening")
    en.learning = false
    precondition(options().first?.title == "morning")
    en.learning = true
    en.clear(); type("hel")
    en.accept(options().first { $0.title == "help" }!)
    en = load(); type("hel")
    precondition(options().first?.title == "help")
    en.forget(); en = load(); type("hel")
    precondition(options().first?.title == "hello" && en.learnedCount == 0)
    en.clear(); type("qweqqweqqweq ")
    precondition(!en.hasContext && en.learnedCount == 0)
    print("English offline vocabulary, suffixes, casing, boundaries, ranking, persistence and erase PASS")
}
testEnglish()

func testSeparateDictionaries() throws {
    let name = "local.diange.dictionaries." + UUID().uuidString
    let prefs = UserDefaults(suiteName:name)!
    defer { prefs.removePersistentDomain(forName:name) }
    func chinese() throws -> Lexicon { try Lexicon(file:file,preferences:prefs) }
    func english() -> EnglishInput { EnglishInput(directory:file.deletingLastPathComponent(),preferences:prefs) }
    prefs.set(false,forKey:"Learn")
    prefs.set(false,forKey:"Predict")
    let zh = try chinese()
    precondition(!zh.learning && !zh.predictions)
    zh.learning = true; zh.predictions = true
    zh.remember(maple)
    let en = english()
    precondition(!en.learning && !en.predictions && zh.learnedCount == 1)
    en.type("h")
    precondition(!en.hasContext)
    en.predictions = true
    for c in "hello" { en.type(String(c)) }
    en.space()
    precondition(en.learnedCount == 0)
    en.learning = true
    for c in "world" { en.type(String(c)) }
    en.space()
    en.predictions = false
    zh.learning = false
    let restored = try chinese()
    let loaded = english()
    precondition(!restored.learning && restored.predictions && restored.learnedCount == 1)
    precondition(loaded.learning && !loaded.predictions && loaded.learnedCount == 1)
    restored.forget()
    precondition(english().learnedCount == 1)
    restored.learning = true
    restored.remember(maple)
    loaded.forget()
    let finalChinese = try chinese()
    precondition(finalChinese.learnedCount == 1 && english().learnedCount == 0)
    print("Separate dictionary switches, legacy defaults, persistence and scoped deletion PASS")
}
try testSeparateDictionaries()

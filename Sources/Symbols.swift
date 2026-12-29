import Foundation

enum SymbolBook {
    struct Group {
        let title:String
        let label:String
        let keys:[String]
        init(_ title:String,_ label:String,_ symbols:String) {
            self.title = title
            self.label = label
            self.keys = symbols.split(separator:" ").map(String.init)
        }
    }
    static let shortcuts = ["'",".","“","”","：","%","-","(",")","/","@","#"]
    static let groups = [
        Group("最近使用","","_ — ； # % & ^ * + = - / ： ～ （ ） … @ “ ” 。 ， 、 ？ ！ ."),
        Group("中文标点","中","“ ” ‘ ’ ； ： …… —— （ ） 《 》 〈 〉 「 」 『 』 · ～ 。 ， 、 ？ ！ …"),
        Group("英文标点","英",#"' " ; : / \ | @ # $ % ^ & * - _ + = ~ ` . , ? ! ( )"#),
        Group("括号","{ }\n《 》","( ) [ ] { } < > （ ） 【 】 〔 〕 《 》 〈 〉 「 」 『 』 〖 〗 ｛ ｝"),
        Group("货币","$¥\n£€","¥ ￥ $ € £ ¢ ₩ ₽ ₹ ฿ ₫ ₱ ₺ ₴ ₦ ₪ ₭ ₡ ₲ ₮ ¤ 元 角 分 万 亿"),
        Group("数学","+=\n×÷","+ − × ÷ = ≠ ≈ ≤ ≥ ± ∞ √ π ∑ ∫ ∂ ∆ ∏ ∈ ∩ ∪ % ‰ ° ² ³"),
        Group("数字","一二\n三四","一 二 三 四 五 六 七 八 九 十 〇 零 百 千 万 亿 壹 贰 叁 肆 伍 陆 柒 捌 玖 拾"),
        Group("拼音","ǎ","ā á ǎ à ō ó ǒ ò ē é ě è ī í ǐ ì ū ú ǔ ù ǖ ǘ ǚ ǜ ü ê"),
        Group("假名","あ","あ い う え お か き く け こ さ し す せ そ た ち つ て と な に ぬ ね の ん"),
        Group("希腊字母","Ω","α β γ δ ε ζ η θ ι κ λ μ ν ξ ο π ρ σ τ υ φ χ ψ ω Δ Ω"),
        Group("箭头","⇄","← ↑ → ↓ ↖ ↗ ↘ ↙ ↔ ↕ ⇐ ⇑ ⇒ ⇓ ⇔ ⇧ ↩ ↪ ↺ ↻ ➜ ➤ ⇄ ⏎ ⌫ ⌘"),
        Group("图形","☆","★ ☆ ♡ ♥ ♠ ♣ ♦ ◆ ◇ ○ ● ◎ □ ■ △ ▲ ▽ ▼ ✓ ✗ ✔ ✘ ※ ✦ ☀ ☁")
    ]
}

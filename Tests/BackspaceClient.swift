// SPDX-FileCopyrightText: 2026 zhzipu
// SPDX-License-Identifier: MIT OR Apache-2.0
import AppKit

@main enum BackspaceClient {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let view = NSTextView(frame:NSRect(x:0,y:0,width:360,height:120))
        let window = NSWindow(contentRect:view.bounds,styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView = view
        window.makeFirstResponder(view)
        func pressDelete() {
            let (down,up) = ReturnKey.events(.backspace)!
            precondition(down.type == .keyDown && up.type == .keyUp)
            for event in [down,up] {
                precondition(event.flags.isEmpty && event.getIntegerValueField(.keyboardEventKeycode) == 51)
            }
            // Direct keyDown needs the character normally supplied by macOS.
            var delete = UniChar(NSDeleteCharacter)
            down.keyboardSetUnicodeString(stringLength:1,unicodeString:&delete)
            view.keyDown(with:NSEvent(cgEvent:down)!)
        }
        for input in ["你好世界","退格测试👩‍💻ABC","输入后光标继续向前"] {
            view.string = input
            view.setSelectedRange(NSRange(location:input.utf16.count,length:0))
            var expected = input
            while !expected.isEmpty {
                pressDelete()
                expected.removeLast()
                precondition(view.string == expected && view.selectedRange().location == expected.utf16.count)
            }
        }
        view.string = "甲乙丙丁戊己庚辛壬癸"
        view.setSelectedRange(NSRange(location:8,length:0))
        pressDelete()
        pressDelete()
        precondition(view.string == "甲乙丙丁戊己壬癸" && view.selectedRange().location == 6)
        view.setSelectedRange(NSRange(location:2,length:4))
        pressDelete()
        precondition(view.string == "甲乙壬癸" && view.selectedRange().location == 2)
        print("Native backspace at caret, selection, repeat and emoji PASS")
    }
}

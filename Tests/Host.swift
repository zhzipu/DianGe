// SPDX-FileCopyrightText: 2026 zhzipu
// SPDX-License-Identifier: MIT OR Apache-2.0
import AppKit
import WebKit

final class ProbeView:NSTextView {
    // Inspect only test keystrokes in this temporary, local text view.
    override func keyDown(with event:NSEvent) {
        guard CommandLine.arguments.contains("--keys"), [36,123,124].contains(event.keyCode) else {
            super.keyDown(with:event)
            return
        }
        let before = selectedRange()
        let original = string
        super.keyDown(with:event)
        let after = selectedRange()
        let expected = event.keyCode == 123 ? -1 : 1
        let edited = event.keyCode == 36
            ? string == (original as NSString).replacingCharacters(in:before,with:"\n")
            : string == original
        let ok = edited && after.location == before.location + expected && after.length == 0
        print("keyCode=\(event.keyCode) caret=\(before.location)->\(after.location) \(ok ? "PASS" : "CHECK")")
        fflush(stdout)
    }
    override func setMarkedText(_ string:Any, selectedRange:NSRange, replacementRange:NSRange) {
        super.setMarkedText(string,selectedRange:selectedRange,replacementRange:replacementRange)
        if CommandLine.arguments.contains("--delete") {
            print("replace=\(replacementRange), cursor=\(self.selectedRange()), marked=\(markedRange()), length=\(self.string.utf16.count)")
            fflush(stdout)
        }
    }
}

// A standalone text client. No direct reference to the input method.
final class TestHost: NSObject, NSApplicationDelegate, NSTextViewDelegate {
    private var focusCheck: FocusCheck?
    let window = NSWindow(contentRect:NSRect(x:75,y:300,width:450,height:180),styleMask:[.titled,.closable],backing:.buffered,defer:false)
    let view = ProbeView(frame:NSRect(x:0,y:0,width:450,height:180))
    func applicationDidFinishLaunching(_ notification:Notification) {
        if CommandLine.arguments.contains("--keys") {
            view.string = "一二三四五六七八"
            view.setSelectedRange(NSRange(location:4,length:0))
        }
        if CommandLine.arguments.contains("--delete") {
            view.string = "测试连续退格👩‍💻你好世界"
            view.setSelectedRange(NSRange(location:view.string.utf16.count,length:0))
        }
        view.delegate = self
        view.font = .systemFont(ofSize:24)
        view.textContainerInset = NSSize(width:24,height:24)
        window.title = "点格跨进程测试（临时）"
        if CommandLine.arguments.contains("--focus") {
            focusCheck = FocusCheck(window:window,editor:view)
            focusCheck?.start()
        } else if CommandLine.arguments.contains("--web") {
            window.title = "点格 WebKit 测试"
            let web = WKWebView(frame:view.frame)
            window.contentView = web
            web.loadHTMLString("<meta charset=utf-8><textarea autofocus style='font:24px system-ui;width:100%;height:95%'></textarea>",baseURL:nil)
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(web)
        } else {
            window.contentView = view
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(view)
        }
        NSApp.activate(ignoringOtherApps:true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func textDidChange(_ notification:Notification) {
        if CommandLine.arguments.contains("--keys") { return }
        print("key=\(window.isKeyWindow) focused=\(window.firstResponder === view) value=\(view.string)")
        fflush(stdout)
    }
}
@main enum Host {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = TestHost()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

// SPDX-FileCopyrightText: 2026 zhzipu
// SPDX-License-Identifier: MIT OR Apache-2.0
import AppKit
import WebKit

// Drive only this test window. Observe the installed input method's panel
// from another process, without sending keystrokes to other applications.
final class FocusCheck: NSObject, WKNavigationDelegate {
    private let window: NSWindow
    private let editor: NSTextView
    private var web: WKWebView?
    private var failed = false

    init(window:NSWindow, editor:NSTextView) {
        self.window = window
        self.editor = editor
    }
    func start() {
        let page = WKWebView(frame:editor.frame)
        page.navigationDelegate = self
        web = page
        window.contentView = page
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(page)
        page.loadHTMLString("""
            <meta charset="utf-8"><textarea id="a">选择测试</textarea><input id="d" readonly value="只读">
            <div contenteditable id="b">编辑区</div><button id="c">非输入区</button>
            """,baseURL:nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+18) { exit(2) }
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) { step(0) }

    private func step(_ i:Int) {
        let actions = ["a.focus()","a.select()","a.blur()","b.focus()","c.focus()","a.focus()","d.focus()","d.blur()"]
        // WebKit can expose selected read-only text as an active IMK range.
        // Record that limitation and require the panel to disappear on blur.
        let expected:[Bool?] = [true,true,false,true,false,true,nil,false,false,true,false,true]
        if i == expected.count {
            print(failed ? "Focus check FAILED" : "Focus check PASS")
            exit(failed ? 1 : 0)
        }
        let check = {
            let started = ProcessInfo.processInfo.systemUptime
            func sample() {
                let elapsed = ProcessInfo.processInfo.systemUptime - started
                guard self.window.isKeyWindow else { print("Test window inactive"); exit(2) }
                let id = "local.inputmethod.DianGe"
                let pids = NSRunningApplication.runningApplications(withBundleIdentifier:id).map(\.processIdentifier)
                let items = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as! [[String:Any]]
                let widths = items.compactMap { item -> Int? in
                    guard let pid = item["kCGWindowOwnerPID"] as? Int32,pids.contains(pid),
                          item["kCGWindowLayer"] as? Int == 3,
                          let rect = CGRect(dictionaryRepresentation:item["kCGWindowBounds"] as! CFDictionary) else { return nil }
                    return Int(rect.width)
                }
                guard let state = expected[i] else {
                    print("Read-only field with selection, panel widths",widths)
                    self.step(i+1)
                    return
                }
                let ok = state ? widths.contains(where:{ $0 >= 300 }) : widths.isEmpty
                if !ok && elapsed < (i == 0 ? 4 : 0.65) {
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.04) { sample() }
                    return
                }
                if !ok { self.failed = true }
                print(i, i<actions.count ? actions[i] : "native",state ? "show" : "hide",widths,ok,Int(1000*elapsed),"ms")
                fflush(stdout)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.3) { self.step(i+1) }
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+(expected[i] == nil || i == 1 ? 0.5 : 0.05)) { sample() }
        }
        if i < actions.count {
            web!.evaluateJavaScript(actions[i]) { _,error in
                if let error { print(error); exit(2) }
                check()
            }
        } else {
            if i == actions.count { window.contentView = editor }
            window.makeFirstResponder(expected[i] == true ? editor : nil)
            check()
        }
    }
}

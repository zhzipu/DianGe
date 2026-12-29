import AppKit
import InputMethodKit

final class Bubble: NSView {
    var open: () -> Void = {}
    private var origin = NSPoint.zero, down = NSPoint.zero
    private var dragged = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        NSColor(srgbRed:0.16,green:0.16,blue:0.16,alpha:1).setFill()
        NSBezierPath(ovalIn:bounds.insetBy(dx:1,dy:1)).fill()
        for i in 0..<9 {
            (i == 4 ? NSColor(srgbRed:0.13,green:0.88,blue:0.62,alpha:1) : .white).setFill()
            NSBezierPath(roundedRect:NSRect(x:14+i%3*10,y:14+i/3*10,width:6,height:6),xRadius:2,yRadius:2).fill()
        }
    }
    override func mouseDown(with event:NSEvent) {
        down = NSEvent.mouseLocation; origin = window?.frame.origin ?? .zero
        dragged = false
    }
    override func mouseDragged(with event:NSEvent) {
        let now = NSEvent.mouseLocation
        let dx = now.x-down.x, dy = now.y-down.y
        if hypot(dx,dy) > 3 { dragged = true }
        if dragged { window?.setFrameOrigin(NSPoint(x:origin.x+dx,y:origin.y+dy)) }
    }
    override func mouseUp(with event:NSEvent) {
        if !dragged { open() }
        else if let window, let screen = window.screen ?? NSScreen.main {
            window.setFrame(window.constrainFrameRect(window.frame,to:screen),display:true)
        }
    }
}

final class Keyboard {
    static let shared = Keyboard()
    let panel: PadPanel
    let pad: Pad
    let isDemo: Bool
    let canvas = NSView()
    let bubble = Bubble(frame:NSRect(x:0,y:0,width:54,height:54))
    private(set) var collapsed = false
    private var expandedFrame:NSRect?
    private var focus:EditorFocus?

    func endSession() {
        focus?.stop()
        focus = nil
        dismiss()
    }
    private func dismiss() {
        panel.orderOut(nil)
        pad.observeClipboard(false)
        pad.reset()
    }
    func followEditor(isFrontmost:@escaping ()->Bool,selection:@escaping ()->NSRange?,insert:@escaping (String,NSRange)->Void) {
        endSession()
        pad.submit = { text in insert(text,NSRange(location:NSNotFound,length:0)) }
        focus = EditorFocus(isFrontmost:isFrontmost,selection:selection) { [weak self] visible in
            guard let self else { return }
            if visible {
                self.expand()
            } else if self.panel.isVisible { self.dismiss() }
        }
        focus?.start()
    }
    private func position(_ size:NSSize) {
        let before = panel.frame
        var x = before.maxX - size.width, y = before.maxY - size.height
        if let visible = (panel.screen ?? NSScreen.main)?.visibleFrame {
            x = max(visible.minX,min(visible.maxX-size.width,x))
            y = max(visible.minY,min(visible.maxY-size.height,y))
        }
        panel.setFrame(NSRect(origin:NSPoint(x:x,y:y),size:size),display:true)
    }
    func appearance() {
        guard !collapsed else { return }
        position(pad.sizing.fitted(to:pad.availableRoom))
        canvas.bounds = pad.bounds
        panel.alphaValue = CGFloat(pad.opacity)/100
        panel.invalidateShadow()
    }
    func collapse() {
        pad.observeClipboard(false)
        if !collapsed { expandedFrame = panel.frame }
        collapsed = true
        pad.reset()
        panel.contentView = bubble
        position(NSSize(width:54,height:54))
        panel.alphaValue = 1
        panel.invalidateShadow()
    }
    func expand() {
        pad.observeClipboard(true)
        collapsed = false
        if let expandedFrame {
            panel.setFrame(expandedFrame,display:false)
            self.expandedFrame = nil
        }
        panel.contentView = canvas
        appearance()
        if isDemo { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
    }

    init() {
        isDemo = Bundle.main.object(forInfoDictionaryKey:"InputMethodConnectionName") == nil
        let url = Bundle.main.url(forResource:"words",withExtension:"tsv")!
        pad = Pad(lexicon:try! Lexicon(file:url,preferences:.standard),demo:isDemo)
        let style:NSWindow.StyleMask = isDemo ? [.borderless,.miniaturizable] : [.borderless,.nonactivatingPanel]
        panel = PadPanel(contentRect:pad.bounds,styleMask:style,backing:.buffered,defer:false)
        panel.interactive = isDemo
        panel.isMovableByWindowBackground = false
        if !isDemo { panel.animationBehavior = .none }
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.title = "点格九键"
        panel.appearance = NSAppearance(named:.darkAqua)
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        canvas.frame = pad.bounds
        canvas.addSubview(pad)
        panel.contentView = canvas
        bubble.open = { [weak self] in self?.expand() }
        bubble.toolTip = "轻点展开键盘，拖动仅移动悬浮球"
        pad.applyAppearance = { [weak self] in self?.appearance() }
        pad.hide = { [weak self] in self?.collapse() }
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x:frame.maxX-pad.bounds.width-38,y:frame.midY-pad.bounds.height/2))
        }
        panel.setFrameAutosaveName(isDemo ? "DemoPad" : "TypingPad")
        appearance()
        NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main) { [weak self] _ in
            guard let self else { return }
            if self.collapsed { self.position(self.bubble.frame.size) } else { self.appearance() }
        }
    }
}

@objc(DianGeController)
final class DianGeController: IMKInputController {
    static weak var current: DianGeController?
    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        Self.current = self
        let ui = Keyboard.shared
        let targetID = client()?.bundleIdentifier() ?? ""
        // The standalone preview already handles its own input.
        if targetID == "local.diange.preview" || targetID == "local.diange.check" {
            Self.current = nil
            ui.endSession()
            return
        }
        let appName = NSRunningApplication.runningApplications(withBundleIdentifier:targetID).first?.localizedName
        ui.pad.destination = appName ?? (targetID.isEmpty ? "当前输入框" : targetID)
        ui.followEditor(isFrontmost:{
            guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else { return false }
            return targetID.isEmpty || front.bundleIdentifier == targetID
        },selection:{ [weak self] in
            guard let self, Self.current === self else { return nil }
            return self.client()?.selectedRange()
        }) { [weak self] text, range in
            guard let self, Self.current === self, let target = self.client() else { return }
            target.insertText(text,replacementRange:range)
        }
        ui.pad.sendReturn = { [weak self] in
            guard let self, Self.current === self, self.client()?.bundleIdentifier() == targetID else { return .unavailable }
            return ReturnKey.send(to:targetID)
        }
        let sendEdit: (ReturnKey.Stroke,Int) -> ReturnKey.Result = { [weak self, weak ui] stroke,count in
            guard let self, let ui, Self.current === self, let client = self.client(),
                  client.bundleIdentifier() == targetID, client.selectedRange().location != NSNotFound,
                  Self.current === self, ui.panel.isVisible, !ui.collapsed else { return .unavailable }
            return ReturnKey.send(to:targetID,stroke:stroke,count:count)
        }
        ui.pad.sendCursor = { steps in
            sendEdit(steps < 0 ? .left : .right,abs(steps))
        }
        // Never guess a replacement range or retry a posted deletion.
        // Editors own their selections, grapheme boundaries and undo stacks.
        ui.pad.erase = { sendEdit(.backspace,1) }
    }
    override func deactivateServer(_ sender: Any!) {
        if Self.current === self {
            Self.current = nil
            Keyboard.shared.endSession()
        }
        super.deactivateServer(sender)
    }
    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask.keyDown.rawValue)
    }
    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard Self.current === self, let event else { return false }
        let ui = Keyboard.shared
        guard ui.panel.isVisible else { return false }
        if ui.collapsed {
            if event.type == .keyDown && event.charactersIgnoringModifiers == "`" && event.modifierFlags.intersection([.command,.control,.shift,.option]).isEmpty {
                ui.expand()
                return true
            }
            return false
        }
        if ui.pad.handle(event) { return true }
        ui.pad.composer.breakContext()
        if event.type == .keyDown && !ui.pad.composer.code.isEmpty { ui.pad.reset() }
        return false
    }
    override func commitComposition(_ sender: Any!) {
        // A client can end composition on every committed edit. Keep a
        // held backspace alive unless there is actual pinyin to discard.
        if Self.current === self && !Keyboard.shared.pad.isSubmitting && !Keyboard.shared.pad.composer.code.isEmpty {
            Keyboard.shared.pad.reset()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var server: IMKServer?
    var monitor: Any?
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let name = Bundle.main.infoDictionary?["InputMethodConnectionName"] as? String {
            #if CHECK
            UserDefaults.standard.removePersistentDomain(forName:Bundle.main.bundleIdentifier!)
            #endif
            server = IMKServer(name:name,bundleIdentifier:Bundle.main.bundleIdentifier!)
            #if CHECK
            DispatchQueue.main.async {
                precondition(self.server != nil)
                precondition(NSClassFromString("DianGeController") != nil)
                let client = NSTextView(frame:NSRect(x:0,y:0,width:300,height:80))
                let host = NSWindow(contentRect:client.frame,styleMask:[.titled],backing:.buffered,defer:false)
                host.contentView = client
                host.makeKeyAndOrderFront(nil)
                host.makeFirstResponder(client)
                let ui = Keyboard.shared
                var selection = NSRange(location:NSNotFound,length:0)
                var front = true
                func settle() { RunLoop.main.run(until:Date(timeIntervalSinceNow:0.38)) }
                ui.followEditor(isFrontmost:{ front },selection:{ selection }) {
                    client.insertText($0,replacementRange:$1)
                }
                settle()
                precondition(!ui.panel.isVisible)
                selection = NSRange(location:0,length:0)
                settle()
                precondition(ui.panel.isVisible && !ui.collapsed)
                ui.pad.hide()
                settle()
                precondition(ui.panel.isVisible && ui.collapsed)
                selection.location = NSNotFound
                settle()
                precondition(!ui.panel.isVisible)
                selection = NSRange(location:0,length:2)
                settle()
                precondition(ui.panel.isVisible && !ui.collapsed)
                front = false
                settle()
                precondition(!ui.panel.isVisible)
                front = true
                RunLoop.main.run(until:Date(timeIntervalSinceNow:0.75))
                precondition(ui.panel.isVisible)
                print("Caret, manual collapse, blur, selection and app switch PASS")
                ui.pad.testClient(client)
                precondition(host.firstResponder === client)
                ui.endSession()
                settle()
                precondition(!ui.panel.isVisible)
                NSApp.terminate(nil)
            }
            #endif
            return
        }
        #if CHECK
        UserDefaults.standard.removePersistentDomain(forName:Bundle.main.bundleIdentifier!)
        #endif
        let ui = Keyboard.shared
        let bar = NSMenu()
        let item = NSMenuItem()
        bar.addItem(item)
        item.submenu = NSMenu()
        item.submenu?.addItem(withTitle:"退出点格",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        NSApp.mainMenu = bar
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { event in
            if !ui.collapsed && ui.panel.isKeyWindow && ui.pad.handle(event) { return nil }
            return event
        }
        ui.pad.observeClipboard(true)
        ui.panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        #if CHECK
        DispatchQueue.main.async {
            ui.pad.testClicks()
            NSApp.terminate(nil)
        }
        #endif
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if server == nil { Keyboard.shared.expand() }
        return true
    }
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()

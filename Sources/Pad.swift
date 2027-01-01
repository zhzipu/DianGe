import AppKit

private func color(_ rgb: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
}
private let ink = color(0xF1F1F1), muted = color(0xACACAD), mint = color(0x22DF9F)
private let side = color(0x414141), paper = color(0x202020), cap = color(0x606060), tool = color(0x3E3E3E)
private func fill(_ rect: NSRect, _ shade: NSColor, _ radius: CGFloat) {
    shade.setFill()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
}

// Let the touch regions fill the window, but keep type and icons proportional.
private extension NSView {
    func fitInk(anchor:NSPoint) {
        let scale = convert(NSSize(width:1,height:1),to:nil)
        let x = abs(scale.width), y = abs(scale.height)
        guard x > 0, y > 0, abs(x-y) > 0.003 else { return }
        let t = NSAffineTransform()
        t.translateX(by:anchor.x,yBy:anchor.y)
        t.scaleX(by:min(1,y/x),yBy:min(1,x/y))
        t.translateX(by:-anchor.x,yBy:-anchor.y)
        t.concat()
    }
}

private final class PadLabel:NSTextField {
    override func draw(_ dirtyRect:NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        fitInk(anchor:NSPoint(x:alignment == .right ? bounds.maxX : bounds.minX,y:bounds.midY))
        super.draw(bounds)
    }
}

// A noninteractive overlay keeps all drag and release events on the pressed key.
private final class CharacterStrip: NSView {
    private static let pitch:CGFloat = 39
    private static let inset:CGFloat = 8
    let choices:[String]
    private var selected:Int? {
        didSet { if selected != oldValue { needsDisplay = true } }
    }
    var value:String? { selected.map { choices[$0] } }
    override var isFlipped:Bool { true }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }

    init(choices:[String], key:NSRect, available:NSRect) {
        self.choices = choices
        let width = Self.pitch*CGFloat(choices.count) + 2*Self.inset
        let left = max(available.minX+5,min(key.midX-width/2,available.maxX-5-width))
        super.init(frame:NSRect(x:left,y:key.minY-68,width:width,height:62))
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = cap.cgColor
        layer?.borderColor = NSColor.white.withAlphaComponent(0.13).cgColor
        layer?.borderWidth = 0.5
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.42)
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = NSSize(width:0,height:-4)
        self.shadow = shadow
    }
    required init?(coder:NSCoder) { fatalError() }

    func update(point:NSPoint,key:NSRect) {
        // Moving straight sideways is sufficient. The pointer may also enter the strip.
        guard point.y >= frame.minY-10, point.y <= key.maxY+10,
              point.x >= frame.minX, point.x <= frame.maxX else {
            selected = nil; return
        }
        let offset = point.x - frame.minX - Self.inset
        selected = min(choices.count-1,max(0,Int(offset/Self.pitch)))
    }
    func centerX(_ index:Int) -> CGFloat {
        Self.inset + (CGFloat(index)+0.5)*Self.pitch
    }
    override func draw(_ dirtyRect:NSRect) {
        for (i,value) in choices.enumerated() {
            let x = centerX(i)
            if selected == i {
                fill(NSRect(x:x-Self.pitch/2,y:8,width:Self.pitch,height:45),color(0x20C597),7)
            }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            fitInk(anchor:NSPoint(x:x,y:bounds.midY))
            let title = value as NSString
            let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:26),
                                                     .foregroundColor:selected == i ? NSColor.white : ink]
            let size = title.size(withAttributes:attrs)
            title.draw(at:NSPoint(x:round(x-size.width/2),y:round(bounds.midY-size.height/2)),withAttributes:attrs)
        }
    }
}

// AppKit may translate a touchscreen tap to a mouse click only after lift.
// Recognize the finger itself, limited to the keys that track a held press.
private final class KeyTouch: NSGestureRecognizer {
    private var contact:NSObjectProtocol?
    private var key:Key? { view as? Key }

    init() {
        super.init(target:nil, action:nil)
        allowedTouchTypes = [.direct]
        delaysPrimaryMouseButtonEvents = false
    }
    required init?(coder:NSCoder) { fatalError() }

    private func touch(_ phase:NSTouch.Phase, in event:NSEvent) -> NSTouch? {
        guard let key else { return nil }
        return event.touches(matching:phase,in:key).first {
            $0.type == .direct && (contact?.isEqual($0.identity) ?? true)
        }
    }

    override func touchesBegan(with event:NSEvent) {
        guard contact == nil, let key, let t = touch(.began,in:event) else { return }
        let point = t.location(in:key)
        guard key.canStartTouch(at:point) else { state = .failed; return }
        contact = t.identity
        state = .began
        key.startTouch(at:point,time:event.timestamp)
    }
    override func touchesMoved(with event:NSEvent) {
        guard contact != nil, let key, let t = touch(.moved,in:event) else { return }
        state = .changed
        key.moveTouch(to:t.location(in:key),time:event.timestamp)
    }
    override func touchesEnded(with event:NSEvent) {
        guard contact != nil, let key, let t = touch(.ended,in:event) else { return }
        let point = t.location(in:key)
        contact = nil
        state = .ended
        key.finishTouch(at:point,time:event.timestamp)
    }
    override func touchesCancelled(with event:NSEvent) {
        guard contact != nil else { return }
        contact = nil
        key?.cancelTouch()
        state = .cancelled
    }
    override func reset() {
        if contact != nil { key?.cancelTouch() }
        contact = nil
        super.reset()
    }
}

private class Key: NSButton {
    var main = "", legend = "", corner = "", symbol = ""
    var fg = ink, bg = NSColor.clear
    var size: CGFloat = 16, radius: CGFloat = 7
    var weight = NSFont.Weight.medium
    var run: () -> Void = {}
    var hovered = false
    var leftAligned = false
    var raised = false
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited,.activeAlways,.inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
    var upper = ""
    var languageBadge = false
    var confirmsEnglish = false
    var secondary:(()->Void)?
    // Keep tracking the finger while candidates are visible so a rejected
    // swipe or hold cannot become a tap (especially on the space key).
    var tapOnly = false
    var moveCursor:((_ steps:Int,_ first:Bool)->Void)?
    var cursorEnded:(()->Void)?
    // Keep each gesture with its originating key even across another row.
    private struct Press {
        let point:NSPoint
        let time:TimeInterval
        let direct:Bool
        var cursorX:CGFloat?
        var wasSwipe = false
    }
    private var press:Press?
    var choices:[String] = []
    var selectCharacter:((String)->Void)?
    private static let chooserDelay:TimeInterval = 0.30
    private var holdTimer:Timer?
    private var chooser:CharacterStrip?
    private var lastPoint = NSPoint.zero
    var showingChoices:Bool { chooser != nil }

    private func cancelHoldTimer() {
        holdTimer?.invalidate()
        holdTimer = nil
    }
    private func showChoices() {
        cancelHoldTimer()
        guard let parent = superview, window?.isVisible == true, isEnabled,
              chooser == nil, press?.wasSwipe == false, !choices.isEmpty else { return }
        let strip = CharacterStrip(choices:choices,key:frame,available:parent.bounds)
        chooser = strip
        parent.addSubview(strip,positioned:.above,relativeTo:nil)
        strip.update(point:convert(lastPoint,to:parent),key:frame)
        needsDisplay = true
        strip.needsDisplay = true
        window?.displayIfNeeded()
    }
    func enableDirectTouch() {
        guard !gestureRecognizers.contains(where:{ $0 is KeyTouch }) else { return }
        allowedTouchTypes = [.direct]
        wantsRestingTouches = false
        addGestureRecognizer(KeyTouch())
    }
    var touching:Bool { (window as? PadPanel)?.fingerKey === self }
    func canStartTouch(at point:NSPoint) -> Bool {
        guard let panel = window as? PadPanel else { return false }
        return panel.fingerKey == nil && isEnabled && bounds.contains(point)
    }
    func startTouch(at point:NSPoint,time:TimeInterval) {
        guard let panel = window as? PadPanel, canStartTouch(at:point) else { return }
        panel.fingerKey = self
        panel.fingerOrigin = convert(point,to:nil)
        lastPoint = point
        beginPress(at:point,time:time)
    }
    func moveTouch(to point:NSPoint,time:TimeInterval) {
        guard touching else { return }
        lastPoint = point
        track(point,time:time)
    }
    func finishTouch(at point:NSPoint,time:TimeInterval) {
        guard touching else { return }
        (window as? PadPanel)?.endTouch(at:convert(point,to:nil))
        finishPress(at:point,time:time)
    }
    func cancelTouch() {
        guard touching else { return }
        (window as? PadPanel)?.endTouch(at:convert(lastPoint,to:nil))
        endPress()
    }
    private var previewing = false {
        didSet { if previewing != oldValue { needsDisplay = true } }
    }
    override func mouseDown(with event:NSEvent) {
        guard isEnabled else { return }
        guard secondary != nil || tapOnly else { super.mouseDown(with:event); return }
        beginPress(at:convert(event.locationInWindow,from:nil),time:event.timestamp)
    }
    func beginPress(at point:NSPoint,time:TimeInterval) {
        endPress()
        lastPoint = point
        press = Press(point:point,time:time,direct:touching)
        previewing = false
        highlight(true)
        if !choices.isEmpty {
            let timer = Timer(fire:Date(timeIntervalSinceNow:Self.chooserDelay),interval:0,repeats:false) { [weak self] _ in
                self?.showChoices()
            }
            holdTimer = timer
            RunLoop.main.add(timer,forMode:.common)
            RunLoop.main.add(timer,forMode:.eventTracking)
        }
    }
    func track(_ point:NSPoint,time:TimeInterval) {
        guard let press else { return }
        let origin = press.point
        lastPoint = point
        // A queued drag or release can be delivered ahead of the timer.
        if holdTimer != nil && time - press.time >= Self.chooserDelay {
            showChoices()
        }
        if let chooser {
            chooser.update(point:convert(point,to:superview),key:frame)
            return
        }
        let dx = abs(point.x-origin.x)
        let rise = isFlipped ? origin.y-point.y : point.y-origin.y
        // Compare the gesture direction in window points even when the
        // user's width and height have different scale factors.
        let delta = convert(NSSize(width:dx,height:abs(rise)),to:nil)
        let horizontal = abs(delta.width), vertical = abs(delta.height)
        // Lock one axis per touch. Start further out than the step size,
        // so fine adjustments are possible only after a deliberate swipe.
        if press.direct, let moveCursor {
            let unit = abs(convert(NSSize(width:1,height:0),from:nil).width)
            let threshold = max(30,26*unit)
            let pitch = max(18,16*unit)
            if let last = press.cursorX {
                let count = Int((point.x-last)/pitch)
                if count != 0 {
                    self.press?.cursorX = last+CGFloat(count)*pitch
                    moveCursor(max(-24,min(24,count)),false)
                }
                return
            }
            if !press.wasSwipe && dx >= threshold && horizontal >= vertical*1.5 {
                cancelHoldTimer()
                let direction = point.x > origin.x ? 1 : -1
                let extra = Int((dx-threshold)/pitch)
                self.press?.cursorX = origin.x+CGFloat(direction)*(threshold+CGFloat(extra)*pitch)
                self.press?.wasSwipe = true
                highlight(false)
                moveCursor(direction*min(24,1+extra),true)
                return
            }
        }
        // About two fifths of a key, with a 20 screen-point floor when
        // zoomed out. Allow a small retreat after the preview turns green.
        let threshold = max(24,abs(convert(NSSize(width:0,height:20),from:nil).height))
        let upward = rise >= threshold * (previewing ? 0.85 : 1) && vertical > horizontal
        previewing = secondary != nil && upward
        if upward { self.press?.wasSwipe = true }
        if upward || point.y > bounds.maxY+10 { cancelHoldTimer() }
        highlight(previewing || (self.press?.wasSwipe == false && bounds.contains(point)))
    }
    override func mouseDragged(with event:NSEvent) {
        guard press != nil else { super.mouseDragged(with:event); return }
        track(convert(event.locationInWindow,from:nil),time:event.timestamp)
    }
    override func mouseUp(with event:NSEvent) {
        finishPress(at:convert(event.locationInWindow,from:nil),time:event.timestamp)
    }
    func finishPress(at point:NSPoint,time:TimeInterval) {
        guard let press else { return }
        track(point,time:time)
        if self.press?.cursorX != nil {
            endPress()
            cursorEnded?()
            return
        }
        if let chooser {
            let value = chooser.value
            endPress()
            if let value, isEnabled, window != nil { selectCharacter?(value) }
            return
        }
        let useAlternate = previewing
        let tap = isHighlighted && self.press?.wasSwipe == false
        let duration = time - press.time
        endPress()
        guard isEnabled, window != nil else { return }
        if useAlternate { secondary?() }
        else if tap { activate(held:duration) }
    }
    func endPress() {
        guard press != nil else { return }
        cancelHoldTimer()
        chooser?.removeFromSuperview()
        chooser = nil
        press = nil
        previewing = false
        highlight(false)
    }
    override func cancelOperation(_ sender:Any?) {
        if touching { cancelTouch() } else if press != nil { endPress() } else { super.cancelOperation(sender) }
    }
    override func viewWillMove(toWindow newWindow:NSWindow?) {
        if newWindow == nil { cancelTouch(); endPress() }
        super.viewWillMove(toWindow:newWindow)
    }
    func activate(held:TimeInterval) {
        if tapOnly && held >= Self.chooserDelay { return }
        if held >= 0.4, !upper.isEmpty, let secondary { secondary() } else { run() }
    }
    @objc func fire() { run() }
    override func draw(_ dirtyRect: NSRect) {
        let base = bounds.insetBy(dx: 0, dy: raised ? 1 : 0)
        if raised { fill(base.offsetBy(dx: 0, dy: 1), color(0x090909),radius) }
        if previewing {
            fill(base,mint,radius)
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            fitInk(anchor:NSPoint(x:bounds.midX,y:bounds.midY))
            let value = (upper.isEmpty ? corner : upper) as NSString
            let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:28,weight:.semibold),.foregroundColor:paper]
            let size = value.size(withAttributes:attrs)
            value.draw(at:NSPoint(x:round(bounds.midX-size.width/2),y:round(bounds.midY-size.height/2)),withAttributes:attrs)
            return
        }
        fill(base,showingChoices ? side : bg,radius)
        if !showingChoices && isEnabled && (hovered || isHighlighted) {
            fill(base, NSColor.white.withAlphaComponent(isHighlighted ? 0.22 : 0.09), radius)
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        fitInk(anchor:NSPoint(x:leftAligned ? 0 : bounds.midX,y:bounds.midY))
        let tint = isEnabled ? fg : muted.withAlphaComponent(0.32)
        if leftAligned {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            (legend as NSString).draw(in:NSRect(x:15,y:15,width:bounds.width-20,height:25),withAttributes:[.font:NSFont.systemFont(ofSize:size),.foregroundColor:tint,.paragraphStyle:style])
            return
        }
        if !symbol.isEmpty, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight)) {
            let icon = image.copy() as! NSImage
            icon.lockFocus()
            tint.setFill()
            NSRect(origin:.zero,size:icon.size).fill(using:.sourceIn)
            icon.unlockFocus()
            icon.draw(in: NSRect(x:(bounds.width-icon.size.width)/2,y:(bounds.height-icon.size.height)/2 - (legend.isEmpty ? 0 : 12),
                                 width:icon.size.width,height:icon.size.height))
            if !legend.isEmpty {
                let attr:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:13),.foregroundColor:tint]
                let w = (legend as NSString).size(withAttributes:attr).width
                (legend as NSString).draw(at:NSPoint(x:round((bounds.width-w)/2),y:60),withAttributes:attr)
            }
        } else {
            func center(_ str: String, _ font: NSFont, _ shade: NSColor, _ offset: CGFloat) {
                let attr: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:shade]
                let s = (str as NSString).size(withAttributes: attr)
                (str as NSString).draw(at: NSPoint(x:round((bounds.width-s.width)/2),
                                             y:round((bounds.height-s.height)/2 + offset)),withAttributes:attr)
            }
            if legend.contains("\n") {
                let lines = legend.components(separatedBy:"\n")
                center(lines[0],.systemFont(ofSize:11,weight:.medium),tint,-6)
                center(lines[1],.systemFont(ofSize:11,weight:.medium),tint,6)
            } else if languageBadge {
                for (text,point) in [("中",NSPoint(x:7,y:11)),("英",NSPoint(x:22,y:28))] {
                    let selected = text == legend
                    (text as NSString).draw(at:point,withAttributes:[
                        .font:NSFont.systemFont(ofSize:15,weight:selected ? .semibold : .medium),
                        .foregroundColor:selected ? mint : muted])
                }
            } else {
                center(legend.isEmpty ? main : legend, .systemFont(ofSize:size,weight:weight), tint, upper.isEmpty ? 0 : 3)
                if !upper.isEmpty {
                    center(upper,.systemFont(ofSize:11.5,weight:.semibold),color(0xACACAC),-18)
                }
            }
        }
        if !corner.isEmpty {
            let attr: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:11,weight:.semibold),.foregroundColor:color(0xA3A3A3)]
            let w = (corner as NSString).size(withAttributes:attr).width
            (corner as NSString).draw(at:NSPoint(x:bounds.width-w-6,y:5),withAttributes:attr)
        }
    }
}

// Keep this button mounted across candidate updates so a held press owns
// its mouse-up. The timer never queues extra deletions after a slow client.
private final class BackspaceKey: Key {
    private var timer: Timer?
    private var tracking = false
    var isHeld: Bool { tracking }
    var clearCandidates: (() -> Void)?
    private var swipeOrigin: NSPoint?
    private var swiped = false
    private(set) var armed = false {
        didSet { if armed != oldValue { needsDisplay = true } }
    }

    override func draw(_ dirtyRect:NSRect) {
        guard armed else { super.draw(dirtyRect); return }
        fill(bounds.insetBy(dx:0,dy:1),mint,radius)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        fitInk(anchor:NSPoint(x:bounds.midX,y:bounds.midY))
        let text = "清空" as NSString
        let attrs:[NSAttributedString.Key:Any] = [
            .font:NSFont.systemFont(ofSize:17,weight:.medium), .foregroundColor:paper
        ]
        let size = text.size(withAttributes:attrs)
        text.draw(at:NSPoint(x:round(bounds.midX-size.width/2),y:round(bounds.midY-size.height/2)),withAttributes:attrs)
    }

    func stop() {
        tracking = false
        swipeOrigin = nil
        armed = false
        swiped = false
        timer?.invalidate()
        timer = nil
        highlight(false)
    }
    private func inside(_ point: NSPoint) -> Bool {
        bounds.contains(convert(point,from:nil))
    }
    override func mouseDown(with event:NSEvent) {
        guard isEnabled else { return }
        beginHold()
    }
    override func beginPress(at point:NSPoint,time:TimeInterval) {
        if !tracking { beginHold(from:clearCandidates == nil ? nil : point) }
    }
    override func track(_ point:NSPoint,time:TimeInterval) {
        guard tracking else { return }
        guard let origin = swipeOrigin else {
            if !bounds.contains(point) { stop() }
            return
        }
        let left = origin.x - point.x
        let dy = abs(point.y - origin.y)
        let distance = max(24,abs(convert(NSSize(width:20,height:0),from:nil).width))
        // Keep tracking across the left edge, including a start near that edge.
        let delta = convert(NSSize(width:abs(left),height:dy),to:nil)
        let movingLeft = abs(delta.width) > abs(delta.height) && left > 0
        if !bounds.contains(point) && !movingLeft { stop(); return }
        if movingLeft && (left >= distance/2 || !bounds.contains(point)) {
            timer?.invalidate()
            timer = nil
        }
        armed = movingLeft && left >= distance * (armed ? 0.8 : 1)
        if armed { swiped = true }
        highlight(!swiped && bounds.contains(point))
    }
    override func finishPress(at point:NSPoint,time:TimeInterval) {
        track(point,time:time)
        let clear = armed
        let tap = swipeOrigin != nil && !swiped && bounds.contains(point)
        stop()
        if clear { clearCandidates?() }
        else if tap { run() }
    }
    override func endPress() { stop() }
    func beginHold(from origin:NSPoint? = nil) {
        stop()
        tracking = true
        highlight(true)
        // When a swipe is possible, defer the first edit until lift or repeat.
        // This protects committed text even if only predictions remain.
        swipeOrigin = origin
        if origin == nil { run() }
        guard tracking else { return }
        let timer = Timer(fire:Date(timeIntervalSinceNow:0.4),interval:0.10,repeats:true) { [weak self] tick in
            // A nonactivating panel can receive a local press while the
            // global mouse state still belongs to the target application.
            guard let self, self.tracking, self.window?.isVisible == true else {
                tick.invalidate()
                self?.stop()
                return
            }
            self.swipeOrigin = nil
            self.run()
        }
        self.timer = timer
        RunLoop.main.add(timer,forMode:.common)
    }
    override func mouseDragged(with event:NSEvent) {
        if !inside(event.locationInWindow) { stop() }
    }
    override func mouseExited(with event:NSEvent) {
        super.mouseExited(with:event)
        if !touching { stop() }
    }
    override func mouseUp(with event:NSEvent) { stop() }
    override func cancelOperation(_ sender: Any?) { stop() }
    override func viewWillMove(toWindow newWindow:NSWindow?) {
        if newWindow == nil { stop() }
        super.viewWillMove(toWindow:newWindow)
    }
}

final class PadPanel: NSPanel {
    // On some touchscreens AppKit also delivers a compatibility mouse event.
    // Keep the guard on the panel since committing a character rebuilds its keys.
    fileprivate weak var fingerKey:Key?
    fileprivate var fingerOrigin = NSPoint.zero
    private var fingerEnd = NSPoint.zero
    private var liftTime = -1.0
    private var confirmedArea = NSRect.zero
    private var confirmedAt = -1.0
    fileprivate func endTouch(at point:NSPoint) {
        fingerEnd = point
        liftTime = ProcessInfo.processInfo.systemUptime
        if let key = fingerKey, key.confirmsEnglish {
            // A delayed synthesized click must not hit the new Return key.
            // Direct touches still go through KeyTouch without a delay.
            confirmedArea = key.convert(key.bounds,to:nil)
            confirmedAt = liftTime
        }
        fingerKey = nil
    }
    fileprivate func isTouchEcho(_ point:NSPoint,now:TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        if fingerKey != nil { return true }
        if now-confirmedAt < 0.5 && confirmedArea.contains(point) { return true }
        guard now-liftTime < 0.12 else { return false }
        return [fingerOrigin,fingerEnd].contains { hypot(point.x-$0.x,point.y-$0.y) <= 22 }
    }
    override func sendEvent(_ event:NSEvent) {
        switch event.type {
        case .leftMouseDown,.leftMouseDragged,.leftMouseUp,.rightMouseDown,.rightMouseUp:
            if isTouchEcho(event.locationInWindow) { return }
        default: break
        }
        super.sendEvent(event)
    }

    var interactive = false
    override var canBecomeKey: Bool { interactive }
    override var canBecomeMain: Bool { false }
}

// Only a contact that starts on this grip can move the expanded keyboard.
// Reuse the direct touch path so crossing a key during a drag cannot type.
private final class DragHandle: Key {
    private var anchor: NSPoint?

    override func draw(_ dirtyRect:NSRect) {
        let bar = NSRect(x:0,y:bounds.midY-2,width:bounds.width,height:4)
        fill(bar, NSColor.white.withAlphaComponent(anchor == nil ? 0.8 : 1), 2)
    }
    override func beginPress(at point:NSPoint,time:TimeInterval) {
        anchor = convert(point,to:nil)
        needsDisplay = true
    }
    override func track(_ point:NSPoint,time:TimeInterval) {
        guard let window, let anchor else { return }
        let location = convert(point,to:nil)
        let dx = location.x-anchor.x, dy = location.y-anchor.y
        guard hypot(dx,dy) >= 3 else { return }
        var frame = window.frame.offsetBy(dx:dx,dy:dy)
        let finger = window.convertPoint(toScreen:location)
        if let screen = NSScreen.screens.first(where:{ $0.frame.contains(finger) }) ?? window.screen {
            let area = screen.visibleFrame
            frame.origin.x = max(area.minX,min(area.maxX-frame.width,frame.minX))
            frame.origin.y = max(area.minY,min(area.maxY-frame.height,frame.minY))
        }
        window.setFrameOrigin(frame.origin)
    }
    override func finishPress(at point:NSPoint,time:TimeInterval) {
        track(point,time:time)
        endPress()
    }
    override func endPress() {
        anchor = nil
        needsDisplay = true
    }
    override func mouseDown(with event:NSEvent) {
        // Some touch drivers deliver only the translated press.
        guard bounds.contains(convert(event.locationInWindow,from:nil)) else { return }
        window?.performDrag(with:event)
    }
}

private final class CursorSurface:Key {
    override func draw(_ dirtyRect:NSRect) {}
}

// Keep the contact on a stationary view as the rows below it are recycled.
private final class ScrollSurface:Key {
    private weak var scroll:NSScrollView?
    private weak var pressed:Key?
    private let horizontal:Bool
    private var origin = NSPoint.zero
    private var initial:CGFloat = 0, last:CGFloat = 0, lastTime:TimeInterval = 0
    private var velocity:CGFloat = 0
    private var dragged = false
    private var timer:Timer?
    override var isFlipped:Bool { true }
    override func draw(_ dirtyRect:NSRect) {}
    override func scrollWheel(with event:NSEvent) { stop(); scroll?.scrollWheel(with:event) }

    init(_ scroll:NSScrollView, horizontal:Bool) {
        self.scroll = scroll
        self.horizontal = horizontal
        super.init(frame:scroll.frame)
        title = ""; isBordered = false; focusRingType = .none
        setAccessibilityElement(false)
        tapOnly = true
        enableDirectTouch()
    }
    required init?(coder:NSCoder) { fatalError() }

    private func item(at point:NSPoint) -> Key? {
        guard bounds.contains(point), let doc = scroll?.documentView, let clip = doc.superview else { return nil }
        return doc.hitTest(clip.convert(point,from:self)) as? Key
    }
    var offset:CGFloat {
        guard let clip = scroll?.contentView else { return 0 }
        return horizontal ? clip.bounds.minX : clip.bounds.minY
    }
    func move(to target:CGFloat) {
        guard let scroll, let doc = scroll.documentView else { return }
        let length = horizontal ? doc.frame.width-bounds.width : doc.frame.height-bounds.height
        let value = max(0,min(target,length))
        scroll.contentView.scroll(to:horizontal ? NSPoint(x:value,y:0) : NSPoint(x:0,y:value))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
    override func beginPress(at point:NSPoint,time:TimeInterval) {
        let braking = timer != nil
        stop()
        origin = point; initial = offset; last = offset; lastTime = time
        dragged = false; velocity = 0
        pressed = braking ? nil : item(at:point)
        pressed?.highlight(true)
    }
    override func track(_ point:NSPoint,time:TimeInterval) {
        let x = origin.x-point.x, y = origin.y-point.y
        guard dragged || hypot(x,y) >= 7 else { return }
        dragged = true
        pressed?.highlight(false); pressed = nil
        move(to:initial+(horizontal ? x : y))
        let dt = time-lastTime
        if dt > 0 && (last != offset || dt > 0.08) {
            velocity = dt > 0.12 ? 0 : max(-1700,min(1700,(offset-last)/dt))
            last = offset; lastTime = time
        }
    }
    override func finishPress(at point:NSPoint,time:TimeInterval) {
        track(point,time:time)
        let tap = pressed
        let coast = dragged && abs(velocity) > 110 && time-lastTime < 0.08
        endPress()
        if coast {
            let tick = Timer(timeInterval:1/60,repeats:true) { [weak self] timer in
                guard let self, self.window != nil else { timer.invalidate(); return }
                let before = self.offset
                self.move(to:before+self.velocity/60)
                self.velocity *= 0.9
                if before == self.offset || abs(self.velocity) < 20 { self.stop() }
            }
            timer = tick
            RunLoop.main.add(tick,forMode:.common)
        } else if let tap, tap === item(at:point), tap.isEnabled { tap.run() }
    }
    override func endPress() {
        pressed?.highlight(false); pressed = nil
        stop()
    }
    private func stop() { timer?.invalidate(); timer = nil }
}

private final class ReadingList:NSView {
    override var isFlipped:Bool { true }
}

final class Pad: NSView {
    static let width: CGFloat = 456
    private let backspace = BackspaceKey(frame:.zero)
    private let dragHandle = DragHandle(frame:.zero)
    private(set) var composer: Composer
    let demo: Bool
    var destination = "当前输入框"
    var submit: (String) -> Void = { _ in }
    private(set) var isSubmitting = false
    var erase: () -> ReturnKey.Result = { .sent }
    var sendReturn: () -> ReturnKey.Result = { .unavailable }
    var sendCursor: (Int) -> ReturnKey.Result = { _ in .unavailable }
    private var editStatus = ReturnKey.Result.sent
    private var editAction = "移动光标"
    private var sampleCaret:Int?
    private var draftCaret:Int?
    private weak var localPreview:NSTextField?
    private var returnStatus = ReturnKey.Result.sent
    var hide: () -> Void = {}
    var applyAppearance: () -> Void = {}
    private(set) var settings = false
    private var confirming = false
    private var englishSettings = false
    private lazy var english = EnglishInput(directory:Bundle.main.resourceURL!,preferences:defaults)
    private var englishOptions = [EnglishInput.Choice]()
    private var confirmedReturnCode:UInt16?
    private var firstEnglishChoice:EnglishInput.Choice? {
        guard mode == .english, pageView == .keys, !settings, !active else { return nil }
        return englishOptions.first
    }
    private var previousWord = ""
    private var suggestions: [String] {
        mode == .chinese ? composer.lexicon.predict(after:previousWord,context:composer.predictionContext) : []
    }
    private let defaults = UserDefaults.standard
    private var sizeDraft:SizeDraft?
    var sizing:PanelSizing { PanelSizing(base:bounds.size,defaults:defaults) }
    var availableRoom:NSSize {
        (window?.screen ?? NSScreen.main)?.visibleFrame.size ?? bounds.size
    }
    var zoom:Int {
        get { sizing.zoom }
        set { sizing.zoom = newValue }
    }
    var opacity: Int {
        get { min(100,max(50,defaults.object(forKey:"Opacity") as? Int ?? 100)) }
        set { defaults.set(min(100,max(50,newValue)),forKey:"Opacity") }
    }

    private var sample = ""
    private var copied = false
    private var start = 0, next = 0, pages = [Int]()
    private var readingOffset: CGFloat = 0
    private weak var reader: NSScrollView?
    private var expanded = false
    private var singlesOnly = false
    private weak var menuPan:ScrollSurface?
    private weak var railPan:ScrollSurface?
    private weak var stripPan:ScrollSurface?
    private weak var menuRows:CandidateRows?
    private var menuTerms:[Term] { singlesOnly ? composer.terms.filter { $0.text.count == 1 } : composer.terms }
    private enum ShiftState {
        case off, once, locked
        var symbol:String {
            switch self {
            case .off: return "shift"
            case .once: return "shift.fill"
            case .locked: return "capslock.fill"
            }
        }
        mutating func consumeOnce() {
            if self == .once { self = .off }
        }
    }
    private var shift = ShiftState.off
    private enum Page { case keys, layouts, faces, shelf }
    private var pageView = Page.keys
    private var full:Bool {
        get { defaults.bool(forKey:"FullPinyin") }
        set { defaults.set(newValue,forKey:"FullPinyin") }
    }
    private var qwerty:Bool { mode == .english || (full && mode == .chinese) }
    private var revision:(original:Composer, segment:Composer.Segment)?
    private var draft:String?
    private var draftIndex:Int?
    private var phrases = false
    private var clearing = false
    private var emojiGroup = 1
    private var emojiOffset:CGFloat = 0
    private weak var emojiScroll:Strip?
    private weak var candidateScroll:Strip?
    private var recent:[String] {
        get { defaults.stringArray(forKey:"RecentFaces") ?? [] }
        set { defaults.set(Array(newValue.prefix(40)),forKey:"RecentFaces") }
    }
    #if CHECK
    private let shelf = Shelf(board:NSPasteboard.withUniqueName(),prefs:.standard)
    #else
    private let shelf = Shelf(board:.general,prefs:.standard)
    #endif
    func observeClipboard(_ active:Bool) { shelf.watch(active) }
    private var traditional: Bool {
        get { defaults.bool(forKey:"Traditional") }
        set { defaults.set(newValue,forKey:"Traditional") }
    }
    private enum Mode { case chinese, number, punctuation, english }
    private var mode = Mode.chinese {
        didSet {
            if oldValue == .english { english.clear(); englishOptions = [] }
            if mode == .chinese { shift = .off }
            else { shift.consumeOnce() }
        }
    }
    private var baseMode = Mode.chinese
    private var symbolGroup = 0
    private var symbolOffset:CGFloat = 0
    private weak var symbolTabs:Strip?
    private var symbolRecents:[String] { defaults.stringArray(forKey:"RecentSymbols") ?? [] }
    private var symbolSnapshot = SymbolBook.groups[0].keys
    private var top: CGFloat { demo ? 66 : 0 }
    private var gridY: CGFloat { top + 76 }
    private var active: Bool { !composer.code.isEmpty }
    // Predictions follow a committed word and leave normal key gestures available.
    private var blocksKeyGestures: Bool { active || revision != nil }
    private var extended: Bool { expanded && active && mode == .chinese }
    private func displayWord(_ text:String) -> String {
        guard traditional else { return text }
        return text.applyingTransform(StringTransform("Simplified-Traditional"),reverse:false) ?? text
    }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow:Bool { false }
    init(lexicon: Lexicon, demo: Bool) {
        self.demo = demo
        composer = Composer(lexicon)
        super.init(frame:NSRect(x:0,y:0,width:Self.width,height:demo ? 462 : 396))
        wantsLayer = true
        layer?.cornerRadius = 17
        layer?.masksToBounds = true
        layer?.backgroundColor = paper.cgColor
        layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        layer?.borderWidth = 1
        // Same width as the painted bar, with five points above and below
        // for finger contact. Keep the destination label outside this view.
        dragHandle.frame = NSRect(x:bounds.midX-78,y:bounds.maxY-19,width:156,height:14)
        dragHandle.isBordered = false
        dragHandle.focusRingType = .none
        dragHandle.setAccessibilityLabel("拖动白条移动键盘")
        dragHandle.enableDirectTouch()
        addSubview(dragHandle)
        shelf.changed = { [weak self] in
            if let self, self.pageView == .shelf && !self.phrases && !self.clearing { self.render() }
        }
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        if settings {
            if sizeDraft != nil { return }
            for y in [49,113,217,270] {
                fill(NSRect(x:14,y:y,width:428,height:y < 217 ? 56 : 47),color(0x333333),10)
            }
            return
        }
        if demo {
            fill(NSRect(x:8,y:8,width:440,height:58),color(0x303030),11)
        }
        if pageView == .layouts {
            fill(NSRect(x:14,y:top+90,width:428,height:214),side,17)
            fill(NSRect(x:26,y:top+102,width:102,height:91).offsetBy(dx:full ? 104 : 0,dy:0),cap,16)
        }
        if pageView == .shelf { fill(NSRect(x:144,y:top+12,width:168,height:40),color(0x303030),10) }
        if pageView == .keys && mode == .punctuation {
            fill(NSRect(x:396,y:top+16,width:0.5,height:25),color(0x505050),0)
        }
        if pageView == .keys && extended {
            fill(NSRect(x:5,y:gridY,width:77,height:265),color(0x373737),8)
            fill(NSRect(x:125,y:top+30,width:206,height:41),color(0x303030),10)
        }
        if pageView == .keys && !extended && !qwerty && mode != .punctuation {
            fill(NSRect(x:5,y:gridY+2,width:77,height:196),color(0x0B0B0B),7)
            fill(NSRect(x:5,y:gridY+1,width:77,height:196),side,7)
        }
    }

    @discardableResult
    private func label(_ title: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat,
                       _ size: CGFloat, _ fg: NSColor, _ weight: NSFont.Weight = .regular,
                       trailing: Bool = false) -> NSTextField {
        let field = PadLabel(labelWithString:title)
        field.font = .systemFont(ofSize:size,weight:weight)
        field.textColor = fg
        field.lineBreakMode = trailing ? .byTruncatingHead : .byTruncatingTail
        field.alignment = trailing ? .right : .left
        field.frame = NSRect(x:x,y:y,width:w,height:ceil(size*1.5))
        field.toolTip = title
        addSubview(field)
        return field
    }
    @discardableResult
    private func button(_ name:String, _ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,
                        _ bg:NSColor = .clear, _ fg:NSColor = ink, _ size:CGFloat = 15,
                        legend:String = "", corner:String = "", upper:String = "", icon:String = "",
                        raised:Bool = false, enabled:Bool = true, detached:Bool = false,
                        action:@escaping (Pad)->Void) -> Key {
        let b = Key(frame:NSRect(x:x,y:y,width:w,height:h))
        b.main = name; b.legend = legend; b.corner = corner; b.symbol = icon; b.size = size
        b.bg = bg; b.fg = fg; b.raised = raised
        b.weight = size >= 18 ? .regular : .medium
        b.title = ""; b.isBordered = false; b.focusRingType = .none
        b.setAccessibilityLabel(legend.isEmpty ? name : name + " " + legend)
        b.isEnabled = enabled
        b.run = { [weak self] in if let self { action(self) } }
        b.target = b; b.action = #selector(Key.fire)
        if !icon.isEmpty || !legend.isEmpty { b.toolTip = name }
        b.upper = upper
        let alternate = upper.isEmpty ? corner : upper
        if !alternate.isEmpty {
            b.enableDirectTouch()
            b.tapOnly = blocksKeyGestures
        }
        if !alternate.isEmpty && !b.tapOnly {
            b.secondary = { [weak self] in
                self?.shift.consumeOnce()
                self?.output(alternate)
            }
            b.toolTip = (upper.isEmpty ? "上滑输入 " : "上滑或长按输入 ") + alternate
            b.setAccessibilityHelp(b.toolTip)
        }
        if settings { b.enableDirectTouch() }
        if !detached { addSubview(b) }
        return b
    }

    private func render() {
        if pageView != .shelf || phrases { shelf.dismissPreview() }
        let keepDelete = !settings && ((pageView == .faces && editStatus == .sent) || pageView == .keys)
        for view in subviews where view !== dragHandle && (!keepDelete || view !== backspace) {
            view.removeFromSuperview()
        }
        needsDisplay = true
        if settings { renderSettings(); return }
        if demo { renderSample() }
        switch pageView {
        case .layouts: renderLayouts()
        case .faces:
            if editStatus != .sent { renderKeyNotice(editStatus,action:editAction) }
            else { renderFaces() }
        case .shelf: renderShelf()
        case .keys: renderKeys()
        }
        renderFooter()
        if (pageView == .keys && !extended) || pageView == .faces {
            installCursorGestures()
        }
    }

    private func installCursorGestures() {
        func surface(_ frame:NSRect) -> Key {
            let area = CursorSurface(frame:frame)
            area.title = ""; area.isBordered = false; area.setAccessibilityElement(false)
            return area
        }
        // The footer is also usable on the emoji page, where the grid
        // already scrolls sideways. Its hit area ends above the drag handle.
        let footer = surface(NSRect(x:80,y:top+348,width:296,height:28))
        addSubview(footer)
        var targets = [footer]
        if pageView == .keys {
            let firstRow = mode == .punctuation ? top+58 : gridY
            let lastRow = mode == .punctuation ? top+257 : top+342
            let gaps = surface(NSRect(x:0,y:firstRow,width:bounds.width,height:lastRow-firstRow))
            addSubview(gaps,positioned:.below,relativeTo:nil)
            for case let key as Key in subviews where key !== backspace && !(key is ScrollSurface) && key.frame.minY >= firstRow && key.frame.minY < lastRow {
                targets.append(key)
            }
        }
        let hadNotice = editStatus != .sent || returnStatus != .sent
        for key in targets {
            key.enableDirectTouch()
            key.moveCursor = { [weak self] steps, first in self?.slideCursor(steps,first:first) }
            key.cursorEnded = { [weak self] in
                guard let self else { return }
                // Wait until lift to replace the prediction strip so the key
                // keeps receiving every step of the same drag.
                if !self.blocksKeyGestures && self.editStatus == .sent &&
                    (!self.previousWord.isEmpty || (self.mode == .english && self.english.hasContext)) {
                    if self.mode == .english { self.english.clear() }
                    self.previousWord = ""
                    self.render()
                } else if hadNotice || self.editStatus != .sent { self.render() }
            }
        }
    }
    private func renderKeys() {
        englishOptions = mode == .english && editStatus == .sent && returnStatus == .sent
            ? english.choices(locked:shift == .locked,shifted:shift == .once) : []
        if mode == .punctuation { renderSymbols(); return }
        if editStatus != .sent && !active {
            renderKeyNotice(editStatus,action:editAction)
        } else if returnStatus != .sent && !active {
            renderKeyNotice(returnStatus,action:"回车")
        } else if active {
            renderCandidates()
        } else if !englishOptions.isEmpty {
            renderEnglish(englishOptions)
        } else if !suggestions.isEmpty {
            renderPredictions()
        } else if revision != nil {
            label("输入替换拼音，选词后回到原句",15,top+24,427,16,mint)
        } else if draft != nil {
            label("编辑常用语",15,top+24,255,17,mint)
            button("全清",355,top+17,82,37,side,ink,15) { p in p.draft = ""; p.draftCaret = nil; p.update() }
        } else { renderTools() }
        if extended {
            renderExpanded()
        } else if qwerty {
            renderQwerty()
        } else {
            renderNineKeys()
            renderControls()
            renderBottom()
        }
    }

    private func renderSample() {
        label("点格   /   试写",18,14,150,12,muted,.medium)
        button("清空",274,9,49,25,.clear,muted,12,enabled:!sample.isEmpty) { p in
            p.sample = ""; p.sampleCaret = nil; p.reset()
        }
        button(copied ? "已复制" : "复制",329,9,56,25,.clear,mint,12,enabled:!sample.isEmpty) { p in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(p.sample, forType:.string)
            p.copied = true; p.render()
        }
        button("退出",405,10,32,25,.clear,muted,12,icon:"xmark") { _ in NSApp.terminate(nil) }
        let text = preview(sample,caret:sampleCaret)
        localPreview = label(sample.isEmpty ? (full ? "按 n i h a o，选「你好」" : "按 6 4 4 2 6，选「你好」") : text,
              17,34,415,sample.isEmpty ? 16 : 19,sample.isEmpty ? muted : ink,
              trailing:text.count > 20)
    }

    private func openSettings() {
        englishSettings = mode == .english || ((mode == .number || mode == .punctuation) && baseMode == .english)
        confirming = false
        composer.breakContext()
        pageView = .keys; sizeDraft = nil; settings = true; render()
    }
    private func switchMode(_ nextMode:Mode) {
        composer.breakContext()
        previousWord = ""
        returnStatus = .sent
        if mode == nextMode {
            mode = nextMode == .english ? .chinese : baseMode
        } else {
            if mode == .chinese || mode == .english { baseMode = mode }
            mode = nextMode
        }
        if mode == .punctuation {
            symbolGroup = 0; symbolOffset = 0
            let recent = symbolRecents
            let rest = SymbolBook.groups[0].keys.filter { !recent.contains($0) }
            symbolSnapshot = Array((recent + rest).prefix(26))
        }
        update()
    }
    private func renderTools() {
        func toolButton(_ index:Int, _ name:String, _ symbol:String, text:String = "",
                        selected:Bool = false, _ action:@escaping (Pad)->Void) {
            let b = button(name,14+CGFloat(index)*55.5,top+16,39,39,
                           selected ? color(0x494949) : tool,selected ? mint : muted,18,
                           legend:text,icon:symbol,action:action)
            b.radius = 19.5
            b.weight = .medium
        }
        toolButton(0,"设置","circle.grid.3x3.fill",selected:true) { $0.openSettings() }
        toolButton(1,"英文键盘","",text:"Aa",selected:mode == .english) { $0.switchMode(.english) }
        toolButton(2,"切换键盘","keyboard.fill",selected:full) { $0.show(.layouts) }
        toolButton(3,"表情面板","face.smiling") { $0.show(.faces) }
        toolButton(4,"常用符号","wand.and.stars",selected:mode == .punctuation) { $0.switchMode(.punctuation) }
        toolButton(5,"剪贴板面板","doc.on.clipboard") { $0.show(.shelf) }
        toolButton(6,traditional ? "切回简体" : "切换繁体","",text:traditional ? "简" : "繁",selected:traditional) { p in
            p.traditional.toggle(); p.render()
        }
        toolButton(7,"收起","chevron.down") { $0.hide() }
    }

    private func renderNineKeys() {
        renderRail()
        let letters = [active ? "’词" : "@#","ABC","DEF","GHI","JKL","MNO","PQRS","TUV","WXYZ"]
        for i in 0..<9 {
            let x = 88+CGFloat(i%3)*95, y = gridY+CGFloat(i/3)*68
            let number = String(i+1)
            let legend = mode == .number ? number : letters[i]
            let b = button(number,x,y,89,62,cap,ink,21,legend:legend,
                           corner:mode == .chinese ? number : "",raised:true) { $0.press(number) }
            guard mode == .chinese else { continue }
            let action = i == 0 ? (active ? "分词" : "符号") : legend
            b.toolTip = action
            if !b.tapOnly {
                let capitals = legend.map(String.init)
                b.choices = i == 0 ? ["@","#","_","1","-",".","/"]
                                   : capitals.map { $0.lowercased() } + [number] + capitals
                b.selectCharacter = { [weak self] in self?.output($0) }
                b.toolTip = action + " · 上滑输入 " + number + " · 长按左右滑动选字符"
                b.setAccessibilityHelp(b.toolTip)
            }
        }
    }

    private func tapShift() {
        switch shift {
        case .off: shift = .once
        case .once: shift = mode == .english ? .locked : .off
        case .locked: shift = .off
        }
        render()
    }

    private func renderQwerty() {
        // Keep the same key centres across languages and when candidates appear.
        let pinyin = mode == .chinese
        let y = gridY
        let step:CGFloat = 67
        let rows = [("qwertyuiop","1234567890"),("asdfghjkl","-/:;()~'\""),("zxcvbnm","@_#&?!…")]
        for (row,pair) in rows.enumerated() {
            let start:CGFloat = row == 0 ? 5 : row == 1 ? 27.5 : 72
            for (i,pair) in zip(pair.0,pair.1).enumerated() {
                let value = shift == .off ? String(pair.0) : pair.0.uppercased()
                button(value,start+CGFloat(i)*45.1,y+CGFloat(row)*step,39,59,cap,ink,25,
                       upper:String(pair.1),raised:true) { pad in
                    let compose = pinyin && pad.shift == .off
                    pad.shift.consumeOnce()
                    if compose { pad.typeLetter(value) } else { pad.output(value,englishKey:!pinyin) }
                }
            }
        }
        if pinyin && active {
            button("分词",5,y+step*2,55,59,side,ink,16,raised:true) { $0.separate() }
        } else {
            let key = button("大写",5,y+step*2,55,59,side,shift == .off ? ink : mint,21,
                             icon:shift.symbol,raised:true,enabled:revision == nil) { $0.tapShift() }
            if !pinyin {
                switch shift {
                case .off: key.toolTip = "轻点让下一个字母大写"
                case .once: key.toolTip = "再点一次锁定大写"
                case .locked: key.toolTip = "大写已锁定，轻点解除"
                }
                key.setAccessibilityHelp(key.toolTip)
            }
        }
        mountBackspace(NSRect(x:396,y:y+step*2,width:55,height:59))
        let bottom = y+step*3
        button("123",5,bottom,61,59,side,ink,18,raised:true,enabled:revision == nil) { $0.switchMode(.number) }
        button("表情",72,bottom,39,59,side,ink,21,icon:"face.smiling",raised:true,enabled:revision == nil) { $0.show(.faces) }
        let period = pinyin ? "。" : "."
        button(period,117,bottom,39,59,cap,ink,25,upper:pinyin ? "，" : ",",raised:true,enabled:revision == nil) { pad in
            pad.shift.consumeOnce()
            pad.output(period)
        }
        let space = button("空格",162,bottom,142,59,cap,muted,20,icon:"space",raised:true) { $0.space() }
        if let choice = firstEnglishChoice {
            space.toolTip = "输入首选词 " + choice.title
            space.setAccessibilityHelp(space.toolTip)
        }
        if blocksKeyGestures {
            space.tapOnly = true
            space.enableDirectTouch()
        }
        let lang = button("中英切换",310,bottom,45,59,cap,mint,16,legend:pinyin ? "中" : "英",
                          raised:true,enabled:revision == nil) { $0.switchMode(.english) }
        lang.languageBadge = true
        returnButton(x:361,y:bottom,width:90,height:59)
    }

    private func renderSymbols() {
        if editStatus != .sent {
            renderKeyNotice(editStatus,action:editAction)
        } else {
            let stripValues = symbolRecents + SymbolBook.shortcuts.filter { !symbolRecents.contains($0) }
            _ = strip(NSRect(x:3,y:top+5,width:392,height:48),Array(repeating:49,count:stripValues.count)) { pad,i,x in
                let value = stripValues[i]
                return [pad.button(value,x,0,49,48,.clear,ink,value.count > 1 ? 17 : 23,detached:true) { $0.insertSymbol(value) }]
            }
            button("关闭符号",402,top+6,47,46,.clear,muted,20,icon:"xmark") { $0.switchMode(.punctuation) }
        }
        let keys = symbolGroup == 0 ? symbolSnapshot : SymbolBook.groups[symbolGroup].keys
        for (i,value) in keys.enumerated() {
            let last = i >= 20
            let x = last ? 73+CGFloat(i-20)*52.8 : 5+CGFloat(i%10)*45.1
            let y = top+58+CGFloat(i/10)*70
            button(value,x,y,last ? 46.5 : 39,59,cap,ink,value.count > 1 ? 17 : 24,raised:true) { $0.insertSymbol(value) }
        }
        button("123",5,top+198,55,59,side,ink,18,raised:true) { $0.switchMode(.number) }
        mountBackspace(NSRect(x:396,y:top+198,width:55,height:59))
        button("返回",5,top+278,55,37,color(0x20BD90),.white,20,icon:"arrow.left",raised:true) { $0.switchMode(.punctuation) }
        let groups = SymbolBook.groups
        let bar = strip(NSRect(x:70,y:top+276,width:382,height:40),Array(repeating:40,count:groups.count)) { pad,i,x in
            let group = groups[i]
            let selected = pad.symbolGroup == i
            let key = pad.button(group.title,x+2,2,36,36,selected ? color(0x353535) : .clear,selected ? ink : muted,
                                 group.label.count > 1 ? 14 : 18,legend:group.label,icon:i == 0 ? "clock" : "",detached:true) { p in
                p.symbolGroup = i
                p.symbolOffset = p.symbolTabs?.contentView.bounds.minX ?? 0
                p.render()
            }
            key.radius = 18
            return [key]
        }
        bar.move(to:symbolOffset)
        symbolTabs = bar
    }

    private func insertSymbol(_ value:String) {
        symbolOffset = symbolTabs?.contentView.bounds.minX ?? symbolOffset
        let recent = [value] + symbolRecents.filter { $0 != value }
        defaults.set(Array(recent.prefix(26)),forKey:"RecentSymbols")
        output(value)
    }

    private func mountBackspace(_ frame:NSRect) {
        backspace.frame = frame
        let canClear = pageView == .keys && mode != .punctuation && (active || !suggestions.isEmpty || !englishOptions.isEmpty)
        backspace.clearCandidates = canClear ? { [weak self] in self?.retype() } : nil
        backspace.toolTip = canClear ? "退格 · 左滑清空候选 · 按住连续删除" : "退格 · 按住连续删除"
        backspace.setAccessibilityHelp(backspace.toolTip)
        if backspace.superview == nil {
            backspace.enableDirectTouch()
            backspace.main = "退格"
            backspace.title = ""
            backspace.setAccessibilityLabel("退格")
            backspace.symbol = "delete.left"
            backspace.isBordered = false
            backspace.focusRingType = .none
            backspace.size = 20
            backspace.weight = .medium
            backspace.bg = side
            backspace.raised = true
            backspace.run = { [weak self] in self?.delete() }
            backspace.target = backspace
            backspace.action = #selector(Key.fire)
            addSubview(backspace)
        }
    }
    private func renderControls() {
        mountBackspace(NSRect(x:374,y:gridY,width:77,height:62))
        button(active ? "重输" : "换行",374,gridY+68,77,62,side,ink,18,raised:true) { p in
            if p.active { p.retype() } else { p.enter() }
        }
        button("表情",374,gridY+136,77,62,side,ink,21,icon:"face.smiling",raised:true,enabled:revision == nil) { $0.show(.faces) }
    }

    private func renderBottom() {
        let y = gridY+204
        button("符号",5,y,77,62,side,ink,19,raised:true,enabled:revision == nil) { $0.switchMode(.punctuation) }
        button(mode == .number ? (baseMode == .english ? "ABC" : "拼音") : "123",88,y,60,62,cap,ink,18,raised:true,enabled:revision == nil) { $0.switchMode(.number) }
        let num = mode == .number
        button(num ? "0" : "空格",154,y,148,62,cap,num ? ink : muted,20,
               corner:num ? "" : "0",icon:num ? "" : "space",raised:true) { p in
            if num { p.output("0") } else { p.space() }
        }
        button("中英切换",308,y,60,62,cap,ink,16,legend:mode == .english ? "英/中" : "中/英",raised:true,enabled:revision == nil) {
            $0.switchMode(.english)
        }
        returnButton(x:374,y:y,width:77,height:62)
    }

    private func returnButton(x:CGFloat,y:CGFloat,width:CGFloat,height:CGFloat) {
        if firstEnglishChoice != nil {
            // Bind the action when rendering. Even a second callback from this
            // control can never send Return after the candidate strip closes.
            let literal = button("回车",x,y,width,height,side,mint,18,legend:"原文",raised:true) {
                $0.confirmEnglish()
            }
            literal.confirmsEnglish = true
            literal.toolTip = "仅保留已输入的字母，不发送回车"
            literal.setAccessibilityHelp(literal.toolTip)
            return
        }
        let name = active ? "确定" : "回车"
        let b = button(name,x,y,width,height,side,ink,18,raised:true,enabled:revision == nil || highlighted != nil) { p in
            if p.active { p.space(); return }
            if p.firstEnglishChoice != nil || p.demo || p.draft != nil { p.enter(); return }
            p.previousWord = ""
            if p.mode == .english { p.english.clear() }
            p.composer.breakContext()
            p.editStatus = .sent
            p.returnStatus = p.sendReturn()
            p.update()
        }
        if !active {
            b.toolTip = draft != nil || demo ? "换行" : "相当于按 Return，聊天应用可能直接发送消息"
        }
    }
    private func renderKeyNotice(_ result:ReturnKey.Result,action:String) {
        let needsAccess = result == .needsAccess
        if needsAccess {
            label(action+"需要「辅助功能」权限",12,top+7,287,15,ink)
            label("已开启仍受限？移除旧项，再添加点格九键",12,top+32,287,13,muted)
            button("申请权限",302,top+17,94,39,side,mint,15) { p in
                p.returnStatus = .sent; p.editStatus = .sent
                p.render()
                if !CGRequestPostEventAccess(), let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    NSWorkspace.shared.open(url)
                }
            }
        } else {
            label("请重新点入目标输入框后再"+action,12,top+20,290,14,ink)
        }
        button("关闭提示",403,top+17,43,39,.clear,muted,17,icon:"xmark") { p in
            p.returnStatus = .sent; p.editStatus = .sent; p.render()
        }
    }

    private func renderFooter() {
        let y = top+348
        if revision != nil || draft != nil { renderEditingBar(y); return }
        button("收起键盘",15,y,60,40,.clear,muted,19,icon:"chevron.down") { $0.hide() }
        button("键盘选择",381,y,60,40,.clear,muted,19,icon:"keyboard") { p in
            p.show(p.pageView == .keys ? .layouts : .keys)
        }
        let title = demo ? "点格九键" : "输入到 · " + destination
        let attr:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:12)]
        let w = min(248,ceil((title as NSString).size(withAttributes:attr).width)+6)
        label(title,round((Self.width-w)/2),y+10,w,12,muted,.medium)
    }

    private func renderSizeEditor(_ draft:SizeDraft) {
        let room = availableRoom, minimum = sizing.scaled(0.7)
        let ranges = [min(Int(minimum.width),Int(room.width))...Int(room.width),
                      min(Int(minimum.height),Int(room.height))...Int(room.height)]
        let invalid = ranges.indices.first { !ranges[$0].contains(Int(draft.values[$0]) ?? 0) }
        button("取消",14,8,74,37,side,ink,15) { p in p.sizeDraft = nil; p.render() }
        label("浮窗尺寸",193,15,115,17,ink,.semibold)
        button("应用",368,8,74,37,invalid == nil ? mint : side, paper,15,enabled:invalid == nil) { p in
            guard let value = p.sizeDraft?.size else { return }
            p.sizeDraft = nil
            if value == p.bounds.size { p.zoom = 100 } else { p.sizing.custom = value }
            p.applyAppearance(); p.render()
        }
        for i in 0...1 {
            let active = draft.axis == i
            let name = i == 0 ? "宽度" : "高度"
            let value = draft.values[i].isEmpty ? "—" : draft.values[i]
            let x:CGFloat = i == 0 ? 14 : 232
            let field = button(name,x,55,210,54,active ? color(0x25463D) : side,
                               active ? mint : ink,18,legend:"\(name)   \(value) 点") { p in
                p.sizeDraft?.select(i); p.render()
            }
            field.radius = 10
            field.setAccessibilityValue(value)
            let range = ranges[i]
            label("可设 \(range.lowerBound)–\(range.upperBound) 点",x+12,115,196,13,
                  invalid == i ? color(0xFF9999) : muted)
        }
        let numberPad = ["1","2","3","4","5","6","7","8","9","清空","0","删除一位"]
        for (i,key) in numberPad.enumerated() {
            let x = CGFloat(14 + (i%3)*102), y = CGFloat(143 + (i/3)*57)
            button(key,x,y,94,50,key.count == 1 ? cap : side,ink,key == "清空" ? 16 : 21,
                   icon:key == "删除一位" ? "delete.left" : "",raised:true) { p in
                p.sizeDraft?.enter(key); p.render()
            }
        }
        let presets:[(String,NSSize)] = [
            ("小号",sizing.scaled(0.8)),("标准",bounds.size),("大号",sizing.scaled(1.2)),
            ("宽屏",NSSize(width:round(bounds.width*1.4),height:bounds.height))
        ]
        for (i,preset) in presets.enumerated() {
            let (name,value) = preset
            let fits = value.width <= room.width && value.height <= room.height
            let selected = draft.size == value
            button(name,326,CGFloat(143+i*57),116,50,selected ? color(0x25463D) : side,
                   selected ? mint : ink,16,enabled:fits) { p in
                p.sizeDraft = SizeDraft(value); p.render()
            }
        }
    }

    private func renderSettings() {
        if let draft = sizeDraft { renderSizeEditor(draft); return }
        label("点格  ·  面板设置",18,13,245,17,ink,.semibold)
        button("完成",370,8,70,33,side,mint,15) { p in
            p.settings = false; p.confirming = false; p.composer.reload(); p.update()
        }
        let current = sizing.fitted(to:availableRoom)
        label("浮窗尺寸",28,55,114,15,ink,.medium)
        label("\(Int(current.width)) × \(Int(current.height)) 点",28,78,125,12,muted)
        button("自定义",150,58,80,38,side,mint,14) { p in
            p.confirming = false
            p.sizeDraft = SizeDraft(p.sizing.fitted(to:p.availableRoom))
            p.render()
        }
        let custom = sizing.custom != nil
        label(custom ? "自定" : "\(zoom)%",296,66,82,15,mint,.semibold,trailing:true)
        label("不透明度",28,130,142,15,ink,.medium)
        label("\(opacity)%",302,130,75,15,mint,.semibold,trailing:true)
        for direction in [-1,1] {
            let up = direction > 0
            let x:CGFloat = up ? 385 : 246
            let icon = up ? "plus" : "minus"
            let next = sizing.step(direction,in:availableRoom)
            let enabled = custom ? next != current : (up ? zoom < 140 : zoom > 70)
            button(up ? "放大" : "缩小",x,58,44,38,side,ink,14,icon:icon,enabled:enabled) { p in
                if custom { p.sizing.custom = next } else { p.zoom += 10*direction }
                p.applyAppearance(); p.render()
            }
            button(up ? "提高" : "降低",x,122,44,38,side,ink,14,icon:icon,
                   enabled:up ? opacity < 100 : opacity > 50) { p in
                p.opacity += 10*direction
                p.applyAppearance(); p.render()
            }
        }
        for isEnglish in [false,true] {
            let selected = englishSettings == isEnglish
            button(isEnglish ? "英文词库" : "中文词库",isEnglish ? 232 : 14,176,210,35,
                   selected ? color(0x25463D) : side,selected ? mint : ink,15) { p in
                p.englishSettings = isEnglish; p.confirming = false; p.render()
            }
        }
        let dictionary:ManagedDictionary = englishSettings ? english : composer.lexicon
        let language = englishSettings ? "英文" : "中文"
        let description = englishSettings ? "补全当前单词，推荐下一个词" : "推荐短语后半段和常用搭配"
        let stats = "内置 \(dictionary.wordCount.formatted()) 词 · 已学 \(dictionary.learnedCount.formatted()) 词"
            + (englishSettings ? "" : " · 新词 \(composer.lexicon.phraseCount.formatted())")
        for isLearning in [false,true] {
            let y:CGFloat = isLearning ? 270 : 217
            let flag = isLearning ? dictionary.learning : dictionary.predictions
            let title = isLearning ? "个人词频" : (englishSettings ? "补全与联想" : "联想词")
            label(title,28,y+3,290,15,ink,.medium)
            label(isLearning ? stats : description,28,y+24,310,12,muted)
            button(language + title,347,y+5,82,37,side,flag ? mint : muted,13,legend:flag ? "已开启" : "已关闭") { p in
                if isLearning { dictionary.learning.toggle() } else { dictionary.predictions.toggle() }
                p.confirming = false; p.render()
            }
        }
        let clearTitle = (confirming ? "确认清除" : "清除") + language + "词频"
        button(clearTitle,14,324,210,36,side,color(0xFF9999),14) { p in
            if p.confirming { dictionary.forget() }
            p.confirming.toggle(); p.render()
        }
        button(confirming ? "取消" : "还原大小与透明度",232,324,210,36,side,ink,14) { p in
            if p.confirming { p.confirming = false }
            else { p.zoom = 100; p.opacity = 100; p.applyAppearance() }
            p.render()
        }
        if demo {
            label("跨应用试打   ·   打开后切换到点格九键",18,364,387,13,muted)
            button("文本编辑",14,395,210,48,side,mint,15) { $0.openExample(web:false) }
            button("浏览器",232,395,210,48,side,mint,15) { $0.openExample(web:true) }
        } else {
            label("点格九键  0.4.30",20,367,125,12,muted)
            label("仅清除" + language + "学习记录",309,367,127,12,muted,trailing:true)
        }
    }
    private func openExample(web:Bool) {
        guard demo else { return }
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let file = folder.appendingPathComponent(web ? "点格网页试打.html" : "点格试打.txt")
            let workspace = NSWorkspace.shared
            let app:URL?
            if web {
                guard let page = Bundle.main.url(forResource:"typing",withExtension:"html") else { return }
                try FileManager.default.copyItem(at:page,to:file)
                app = workspace.urlForApplication(toOpen:URL(string:"https://example.com")!)
            } else {
                try Data().write(to:file)
                app = workspace.urlForApplication(withBundleIdentifier:"com.apple.TextEdit")
            }
            guard let app else { NSSound.beep(); return }
            settings = false; confirming = false; composer.reload(); update()
            observeClipboard(false)
            window?.orderOut(nil)
            workspace.open([file],withApplicationAt:app,configuration:NSWorkspace.OpenConfiguration()) { [weak self] result,error in
                if let error {
                    DispatchQueue.main.async {
                        self?.observeClipboard(true)
                        self?.window?.makeKeyAndOrderFront(nil)
                        NSAlert(error:error).runModal()
                    }
                }
            }
        } catch { NSAlert(error:error).runModal() }
    }
    private func renderRail() {
        let filtering = active && mode == .chinese
        let readings = composer.readings
        let values = filtering ? readings.filter { $0 != "ng" } + readings.filter { $0 == "ng" }
                               : ["，","、","。","？","！","…","～"]
        let height:CGFloat = extended ? 265 : 196
        let step:CGFloat = extended ? 53 : 49
        let scroll = NSScrollView(frame:NSRect(x:5,y:gridY+(extended ? 0 : 1),width:77,height:height))
        scroll.drawsBackground = false
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 7
        scroll.layer?.masksToBounds = true
        let list = ReadingList(frame:NSRect(x:0,y:0,width:77,height:max(height,CGFloat(values.count)*step)))
        for (i,value) in values.enumerated() {
            let selected = filtering && composer.filter == value
            let y = CGFloat(i)*step
            let b = button(value,0,y,77,step,selected ? cap : .clear,selected ? mint : ink,
                           value.count > 5 ? 15 : value.count > 4 ? 17 : 20) { p in
                if filtering {
                    let oldStart = p.composer.readingStart
                    p.readingOffset = p.reader?.contentView.bounds.origin.y ?? 0
                    p.composer.selectReading(selected ? nil : value)
                    p.update(retainReadingOffset:oldStart == p.composer.readingStart,keepMenu:true)
                } else { p.output(value) }
            }
            b.radius = 0
            b.removeFromSuperview()
            list.addSubview(b)
            if i > 0 {
                let line = NSView(frame:NSRect(x:0,y:y,width:77,height:0.5))
                line.wantsLayer = true
                line.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
                list.addSubview(line)
            }
        }
        scroll.documentView = list
        addSubview(scroll)
        reader = scroll
        scroll.contentView.scroll(to:NSPoint(x:0,y:min(readingOffset,list.frame.height-height)))
        if filtering {
            let pan = ScrollSurface(scroll,horizontal:false)
            addSubview(pan)
            railPan = pan
        }
    }

    private var highlighted: Term? {
        if extended, let menuRows {
            let terms = menuTerms, i = menuRows.firstVisible
            return terms.indices.contains(i) ? terms[i] : nil
        }
        return composer.terms.indices.contains(start) ? composer.terms[start] : nil
    }
    private func renderCandidates() {
        let words = composer.terms
        let syllables = composer.segments(for:extended ? words.first : highlighted)
        let parts = syllables.enumerated().map { i,segment in
            (i == 0 ? "" : "'") + segment.text + (i+1 == syllables.count && composer.breaks.contains(composer.code.count) ? "'" : "")
        }
        let fixedCount = composer.fixed.count
        let widths = parts.map { max(24,ceil(($0 as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:17)]).width)+2) }
        let line = strip(NSRect(x:6,y:top+2,width:full ? 387 : 444,height:28),widths) { p,i,x in
            let b = p.button("改写"+syllables[i].text,x,0,widths[i],28,.clear,i < fixedCount ? mint : ink,17,legend:parts[i],detached:true) { $0.revise(syllables[i]) }
            b.toolTip = "点按改写这一段"
            b.weight = .regular
            return [b]
        }
        line.move(to:widths.reduce(0,+))
        if full { label("全拼",395,top+9,49,12,muted,trailing:true) }
        if extended { return }
        let emoji = revision == nil && start == 0 ? ["你好":"👋","谢谢":"🙏","好的":"👌","开心":"😄","加油":"💪"][highlighted?.text ?? ""] : nil
        var sizes = words.dropFirst(start).map { min(390,max(45,CGFloat($0.text.count)*22+20))+4 }
        if emoji != nil { sizes.insert(51,at:1) }
        var length:CGFloat = 0
        next = start
        for (index,w) in sizes.enumerated() {
            guard length+w <= 399 else { break }
            length += w
            if index != 1 || emoji == nil { next += 1 }
        }
        let offset = start
        let row = strip(NSRect(x:5,y:top+32,width:395,height:40),sizes) { p,i,x in
            if i == 1, let emoji {
                return [p.button(emoji,x,0,47,40,.clear,ink,22,detached:true) { pad in
                    _ = pad.composer.take(words[0],learning:false)
                    pad.previousWord = ""; pad.commit(emoji); pad.update()
                }]
            }
            let term = words[offset + i - (i > 1 && emoji != nil ? 1 : 0)]
            let text = p.displayWord(term.text), w = sizes[i]-4
            let size = min(22,(w-14)/CGFloat(max(1,text.count)))
            return [p.button(text,x,0,w,40,i == 0 ? cap : .clear,i == 0 ? mint : ink,size,detached:true) { $0.choose(term) }]
        }
        candidateScroll = row
        if !words.isEmpty {
            let pan = ScrollSurface(row,horizontal:true)
            addSubview(pan)
            stripPan = pan
        }
        if words.isEmpty {
            button("原样输入",6,top+32,100,40,side,mint,16,enabled:revision == nil) { $0.enter() }
        }
        button("展开候选",403,top+31,48,42,.clear,muted,18,
               icon:"chevron.down",enabled:!words.isEmpty) { $0.toggleExpanded() }
    }

    private func toggleExpanded() {
        expanded = !extended
        singlesOnly = false
        start = 0; pages = []; mode = .chinese
        render()
    }
    private func renderExpanded() {
        let words = menuTerms
        for (i,title) in ["词频","单字"].enumerated() {
            let selected = singlesOnly == (i == 1)
            let tab = button(title,128+CGFloat(i)*100,top+33,100,35,
                             selected ? side : .clear,selected ? ink : muted,17) { p in
                guard !selected else { return }
                p.readingOffset = p.reader?.contentView.bounds.minY ?? 0
                p.singlesOnly = i == 1
                p.render()
            }
            tab.radius = 8
            tab.setAccessibilityValue(selected ? "已选择" : "")
        }
        button("收起候选",403,top+30,48,42,.clear,muted,18,icon:"chevron.up") { $0.toggleExpanded() }
        renderRail()
        mountBackspace(NSRect(x:378,y:gridY+212,width:73,height:53))
        let scroll = NSScrollView(frame:NSRect(x:86,y:gridY,width:365,height:265))
        scroll.drawsBackground = false
        scroll.verticalScrollElasticity = .none
        let rows = CandidateRows(terms:words,width:365) { [weak self] i,rect in
            guard let self else { return NSView() }
            let term = words[i], text = self.displayWord(term.text)
            let size = min(21,(rect.width-8)/CGFloat(max(1,text.count)))
            let b = self.button(text,rect.minX,rect.minY,rect.width,rect.height,
                                i == 0 ? tool : .clear,i == 0 ? mint : ink,size,
                                detached:true) { $0.choose(term) }
            b.weight = .regular
            return b
        }
        scroll.documentView = rows
        addSubview(scroll,positioned:.below,relativeTo:backspace)
        menuRows = rows
        let pan = ScrollSurface(scroll,horizontal:false)
        addSubview(pan,positioned:.below,relativeTo:backspace)
        menuPan = pan
        if words.isEmpty {
            label(singlesOnly ? "暂无单字，请切换到词频" : "暂无候选，请调整拼音",156,gridY+100,270,16,muted)
        }
    }
    private func page(_ forward:Bool) {
        if extended, let pan = menuPan {
            pan.move(to:pan.offset + (forward ? 212 : -212))
            return
        }
        if forward {
            guard next < composer.terms.count else { return }
            pages.append(start); start = next
        } else {
            guard let prior = pages.popLast() else { return }
            start = prior
        }
        render()
    }
    private func renderEnglish(_ options:[EnglishInput.Choice]) {
        let completions = options.contains { !$0.nextWord }
        let predictions = options.contains { $0.nextWord }
        let title = completions ? (predictions ? "英文补全与联想" : "英文补全") : "英文联想"
        label(title,10,top+6,190,14,muted)
        label("空格选首词 · 原文不发送",205,top+7,238,13,muted,trailing:true)
        let widths = options.map { item in
            let width = (item.title as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:19,weight:.medium)]).width
            return max(55,ceil(width)+28)
        }
        let row = strip(NSRect(x:5,y:top+30,width:395,height:42),widths) { p,i,x in
            let choice = options[i]
            let key = p.button(choice.title,x,0,widths[i]-6,41,i == 0 ? cap : side,i == 0 ? mint : ink,19,detached:true) { pad in
                pad.chooseEnglish(choice)
            }
            key.setAccessibilityHelp(choice.nextWord ? "输入下一词" : "补全当前单词")
            return [key]
        }
        let pan = ScrollSurface(row,horizontal:true)
        addSubview(pan)
        stripPan = pan
        button("关闭联想",403,top+30,48,42,.clear,muted,16,icon:"xmark") { p in
            p.confirmEnglish()
        }.enableDirectTouch()
    }

    private func confirmEnglish() {
        // Each typed letter was already committed. Do not insert it twice.
        guard firstEnglishChoice != nil else { return }
        english.clear()
        update()
    }

    private func chooseEnglish(_ choice:EnglishInput.Choice) {
        english.accept(choice)
        shift.consumeOnce()
        commit(choice.insertion)
        update()
    }

    private func renderPredictions() {
        label("联想",6,top+5,240,15,muted)
        var x:CGFloat = 5
        for value in suggestions {
            let text = displayWord(value)
            let w = max(46,CGFloat(text.count)*21+20)
            guard x+w <= 400 else { break }
            button(text,x,top+30,w,40,side,ink,20) { p in
                p.composer.acceptPrediction(value)
                p.commit(text); p.previousWord = value; p.update()
            }
            x += w+6
        }
        button("关闭联想",403,top+31,48,42,.clear,muted,16,icon:"xmark") { p in
            p.previousWord = ""; p.update()
        }
    }

    func reset() {
        (window as? PadPanel)?.fingerKey?.cancelTouch()
        confirmedReturnCode = nil
        backspace.stop()
        editStatus = .sent
        draft = nil; draftIndex = nil; revision = nil
        pageView = .keys; clearing = false; baseMode = .chinese; returnStatus = .sent
        composer.clear(); mode = .chinese; previousWord = ""
        sizeDraft = nil; settings = false; confirming = false; update()
    }
    private func update(retainReadingOffset:Bool = false, keepMenu:Bool = false) {
        copied = false; start = 0; pages = []
        expanded = keepMenu && extended
        if !expanded { singlesOnly = false }
        if !retainReadingOffset { readingOffset = 0 }
        render()
    }
    private func preview(_ text:String,caret:Int?) -> String {
        var value = text
        if let caret { value.insert("│",at:value.index(value.startIndex,offsetBy:min(caret,value.count))) }
        return value.replacingOccurrences(of:"\n",with:"↵ ")
    }
    private func slideCursor(_ steps:Int, first:Bool) {
        guard !blocksKeyGestures else { return }
        // Retry only on a fresh gesture, never replay a blocked step.
        if first { composer.breakContext(); editStatus = .sent; returnStatus = .sent }
        guard editStatus == .sent else { return }
        if let draft {
            draftCaret = max(0,min(draft.count,(draftCaret ?? draft.count)+steps))
            localPreview?.stringValue = preview(draft,caret:draftCaret)
        } else if demo {
            sampleCaret = max(0,min(sample.count,(sampleCaret ?? sample.count)+steps))
            localPreview?.stringValue = preview(sample,caret:sampleCaret)
        } else {
            editAction = "移动光标"
            editStatus = sendCursor(steps)
        }
    }
    // Local editing counts extended grapheme clusters, including joined emoji.
    private static func edit(_ text:inout String,caret:inout Int?,inserting value:String?) -> Bool {
        let offset = min(caret ?? text.count,text.count)
        let index = text.index(text.startIndex,offsetBy:offset)
        if let value {
            text.insert(contentsOf:value,at:index)
            if caret != nil { caret = min(text.count,offset+value.count) }
        } else {
            guard offset > 0 else { return false }
            text.remove(at:text.index(before:index))
            if caret != nil { caret = offset-1 }
        }
        return true
    }
    private func commit(_ value:String) {
        returnStatus = .sent
        editStatus = .sent
        if draft != nil { _ = Self.edit(&draft!,caret:&draftCaret,inserting:value) }
        else if demo { _ = Self.edit(&sample,caret:&sampleCaret,inserting:value) }
        else {
            isSubmitting = true
            defer { isSubmitting = false }
            submit(value)
        }
    }
    private func finish() {
        if let first = highlighted { commit(displayWord(composer.take(first))) }
        while let first = composer.terms.first { commit(displayWord(composer.take(first))) }
        if !composer.code.isEmpty { commit(composer.segments(for:nil).map(\.text).joined()) }
        composer.clear()
    }
    private func output(_ value:String,englishKey:Bool = false) {
        if revision != nil { return }
        finish(); previousWord = ""
        if mode == .english {
            // Only track letters and spaces tapped on this keyboard, never pasted text.
            if !englishKey { english.clear() }
            else if value == " " { english.space() }
            else { english.type(value) }
        }
        commit(value); update()
    }
    private func choose(_ term:Term) {
        if let revision {
            let replacement = term.reading.replacingOccurrences(of:" ",with:"")
            composer = revision.original
            composer.replace(revision.segment,with:replacement)
            self.revision = nil
            update(); return
        }
        let value = composer.take(term)
        previousWord = value
        commit(displayWord(value)); update()
    }
    private func press(_ key:String) {
        if mode == .number || mode == .english { output(key) }
        else if key == "1" && active { separate() }
        else if key == "1" { switchMode(.punctuation) }
        else { previousWord = ""; mode = .chinese; composer.digit(key); update() }
    }
    private func space() {
        if let choice = firstEnglishChoice { chooseEnglish(choice) }
        else if let first = highlighted { choose(first) }
        else if active { enter() }
        else { output(" ",englishKey:mode == .english) }
    }
    private func enter() {
        if firstEnglishChoice != nil { confirmEnglish(); return }
        if revision != nil { if let term = highlighted { choose(term) }; return }
        if composer.code.isEmpty { output("\n") } else { finish(); update() }
    }
    private func retype() {
        if mode == .english { english.clear() }
        previousWord = ""
        composer.clear()
        update()
    }
    private func delete() {
        composer.breakContext()
        let editingEnglish = mode == .english && english.hasContext
        let hadPredictions = !previousWord.isEmpty || editingEnglish
        previousWord = ""
        if !composer.code.isEmpty { composer.backspace() }
        else if revision != nil { backspace.stop(); cancelRevision(); return }
        else if draft != nil {
            guard Self.edit(&draft!,caret:&draftCaret,inserting:nil) else { backspace.stop(); return }
        } else if demo {
            guard Self.edit(&sample,caret:&sampleCaret,inserting:nil) else { backspace.stop(); return }
        } else {
            let hadNotice = editStatus != .sent || returnStatus != .sent
            editAction = "退格"
            returnStatus = .sent
            editStatus = erase()
            if editStatus != .sent { backspace.stop() }
            // Once the prediction row has been cleared the panel is unchanged.
            if !hadPredictions && !expanded && !hadNotice && editStatus == .sent { return }
        }
        if editingEnglish && editStatus == .sent { english.backspace() }
        update(keepMenu:true)
    }
    func handle(_ event:NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        if event.keyCode == 36 || event.keyCode == 76 {
            if event.isARepeat && confirmedReturnCode == event.keyCode { return true }
            confirmedReturnCode = nil
            if firstEnglishChoice != nil && event.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty {
                confirmedReturnCode = event.keyCode
                confirmEnglish()
                return true
            }
        }
        let editing = draft != nil || revision != nil
        if !event.modifierFlags.intersection([.command,.control]).isEmpty { return false }
        if !event.modifierFlags.intersection([.option,.shift]).isEmpty {
            if draft != nil, revision == nil, let chars = event.characters,
               !chars.isEmpty, !chars.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) {
                output(chars)
            }
            return editing
        }
        if !settings && event.keyCode == 53 {
            if let key = subviews.compactMap({ $0 as? Key }).first(where:{ $0.showingChoices }) {
                key.cancelOperation(nil); return true
            }
            if editStatus != .sent || returnStatus != .sent {
                editStatus = .sent; returnStatus = .sent; render(); return true
            }
            if pageView == .keys && mode == .punctuation { switchMode(.punctuation); return true }
            if pageView != .keys { show(.keys); return true }
            if expanded { toggleExpanded(); return true }
            if revision != nil { cancelRevision(); return true }
            if active { composer.clear(); update(); return true }
            if draft != nil { endDraft(save:false); return true }
        }
        if pageView != .keys {
            if pageView == .faces && event.keyCode == 51 { delete(); return true }
            if editing { show(.keys) } else { return false }
        }
        if settings {
            if sizeDraft != nil && event.keyCode == 53 { sizeDraft = nil; render(); return true }
            if event.keyCode == 53 { settings = false; confirming = false; composer.reload(); update(); return true }
            return false
        }
        let active = !composer.code.isEmpty
        let value = event.charactersIgnoringModifiers ?? ""
        if full && mode == .chinese && value.utf8.count == 1, let c = value.utf8.first, (97...122).contains(c) {
            typeLetter(value); return true
        }
        if active && value == "'" { separate(); return true }
        if value.count == 1, "0123456789".contains(value) {
            if full && mode == .chinese {
                if !active && draft == nil && !demo { return false }
                let choices = extended ? menuTerms : composer.terms
                let first = extended ? (menuRows?.firstVisible ?? 0) : start
                if active, let n = Int(value), n > 0, choices.indices.contains(first+n-1) {
                    choose(choices[first+n-1])
                } else if active && value == "0" { space() }
                else { output(value) }
                return true
            }
            if value == "0" && mode != .number && mode != .english { space() } else { press(value) }
            return true
        }
        switch event.keyCode {
        case 51 where active || demo || draft != nil || revision != nil: delete()
        case 53 where active || demo || draft != nil || revision != nil: reset()
        case 49 where active || firstEnglishChoice != nil || demo || draft != nil || revision != nil: space()
        case 36,76: guard active || demo || draft != nil || revision != nil else { return false }; enter()
        case 123 where active: page(false)
        case 124 where active: page(true)
        default:
            if draft != nil, revision == nil, !value.isEmpty,
               !value.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .privateUse}) {
                output(value)
            }
            return editing
        }
        return true
    }
}

private extension Pad {
    func strip(_ rect:NSRect,_ widths:[CGFloat],make:@escaping(Pad,Int,CGFloat)->[NSView]) -> Strip {
        let scroll = Strip(frame:rect)
        scroll.drawsBackground = false
        scroll.horizontalScrollElasticity = .none
        let columns = Columns(widths:widths,height:rect.height) { [weak self] i,x in
            guard let self else { return [] }
            return make(self,i,x)
        }
        scroll.documentView = columns
        addSubview(scroll)
        columns.refresh()
        return scroll
    }

    func typeLetter(_ value:String) {
        previousWord = ""; composer.letter(value); update()
    }
    func separate() {
        composer.separate(); update()
    }
    func revise(_ segment:Composer.Segment) {
        guard revision == nil else { return }
        revision = (composer,segment)
        composer = Composer(composer.lexicon)
        mode = .chinese; previousWord = ""; update()
    }
    func cancelRevision() {
        guard let revision else { return }
        composer = revision.original; self.revision = nil; mode = .chinese; update()
    }
    func renderEditingBar(_ y:CGFloat) {
        button("取消编辑",6,y,64,37,side,ink,14,legend:"取消") { p in
            if p.revision != nil { p.cancelRevision() } else { p.endDraft(save:false) }
        }
        if let revision {
            label("改写「" + revision.segment.text + "」  输入新拼音后选词",78,y+8,296,13,mint)
            button("替换",382,y,68,37,side,mint,15,enabled:highlighted != nil) { $0.space() }
        } else if let draft {
            localPreview = label(draft.isEmpty ? "输入要保存的常用语" : preview(draft,caret:draftCaret),76,y+7,298,15,ink,trailing:true)
            button("保存",382,y,68,37,side,mint,15,enabled:active || !draft.isEmpty) { $0.endDraft(save:true) }
        }
    }
    private func show(_ page:Page) {
        returnStatus = .sent
        pageView = page
        clearing = false
        if page == .shelf && !phrases { shelf.read(explicit:true) }
        if page == .faces { emojiOffset = 0 }
        render()
    }
    func closePanel() {
        button("返回键盘",14,top+13,38,38,tool,ink,16,icon:"chevron.up") { $0.show(.keys) }.radius = 19
    }
    func renderLayouts() {
        closePanel()
        let options = ["九宫格拼音","全键盘拼音","键盘管理"]
        for i in 0..<3 {
            let x = CGFloat(26+i*104), selected = i == (full ? 1 : 0)
            let b = button(options[i],x,top+102,102,91,.clear,selected ? mint : muted,13) { p in
                if i == 2 { p.openSettings(); return }
                if p.full != (i == 1) { p.composer.clear() }
                p.full = i == 1; p.mode = .chinese; p.previousWord = ""; p.pageView = .keys; p.update()
            }
            b.radius = 16
            b.symbol = ["square.grid.3x3.fill","keyboard.fill","keyboard.badge.ellipsis"][i]
            b.size = 23
            b.legend = options[i]
        }
        if active { label("切换拼音布局会清除未确认的拼音",31,top+260,375,13,muted) }
    }

    func renderFaces() {
        let groups = EmojiBook.items
        let values = emojiGroup == 0 ? recent : (groups.indices.contains(emojiGroup) ? groups[emojiGroup] : [])
        label(EmojiBook.names[emojiGroup],14,top+10,195,15,muted,.medium)
        if emojiGroup == 0 {
            button("清空最近",237,top+5,91,31,.clear,muted,13,enabled:!recent.isEmpty) { p in
                p.recent = []; p.render()
            }
        }
        for i in 0...1 {
            button(i == 0 ? "上一屏" : "下一屏",CGFloat(367+i*39),top+4,34,32,tool,ink,13,icon:i == 0 ? "chevron.left" : "chevron.right") { p in
                guard let scroll = p.emojiScroll else { return }
                scroll.move(to:scroll.contentView.bounds.minX+(i == 0 ? -416 : 416))
            }.radius = 16
        }
        let columns = (values.count+4)/5
        let row = strip(NSRect(x:10,y:top+39,width:436,height:245),Array(repeating:52,count:columns)) { p,col,x in
            var buttons = [Key]()
            for index in (col*5)..<min(col*5+5,values.count) {
                let face = values[index]
                buttons.append(p.button(face,x,CGFloat(index%5)*49,52,49,.clear,ink,29,detached:true) { pad in
                    pad.emojiOffset = pad.emojiScroll?.contentView.bounds.minX ?? 0
                    pad.recent = [face] + pad.recent.filter { $0 != face }
                    pad.output(face)
                })
            }
            return buttons
        }
        row.move(to:emojiOffset); emojiScroll = row
        if values.isEmpty { label("用过的表情会出现在这里",139,top+142,250,15,muted) }
        button("返回键盘",10,top+293,47,40,color(0x20BD90),.white,19,icon:"arrow.left") { $0.show(.keys) }
        for i in EmojiBook.names.indices {
            let active = emojiGroup == i
            button(EmojiBook.names[i],61+CGFloat(i)*33.4,top+296,33,34,active ? side : .clear,active ? ink : muted,16,
                   icon:EmojiBook.icons[i]) { p in
                p.emojiGroup = i; p.emojiOffset = 0; p.render()
            }.radius = 16
        }
        mountBackspace(NSRect(x:399,y:top+292,width:47,height:42))
    }

    func renderShelf() {
        closePanel()
        for i in 0...1 {
            let selected = phrases == (i == 1)
            button(i == 0 ? "剪贴板" : "常用语",147+CGFloat(i)*81,top+15,81,34,
                   selected ? side : .clear,selected ? ink : muted,16) { p in
                p.phrases = i == 1; p.show(.shelf)
            }
        }
        if phrases {
            button("新增常用语",404,top+13,38,38,tool,mint,17,icon:"plus") { $0.beginDraft(nil) }.radius = 19
            label("点按输入，或从剪贴板收藏",15,top+67,325,13,muted)
        } else {
            button(clearing ? "确认清空" : "清空历史",364,top+16,78,32,tool,clearing ? .systemRed : ink,13,enabled:shelf.count > 0) { p in
                if p.clearing { p.shelf.clear() }
                p.clearing.toggle(); p.render()
            }
            button(shelf.enabled ? "历史已开" : "启用历史",14,top+60,76,30,side,shelf.enabled ? mint : ink,13) { p in
                p.shelf.enabled.toggle(); p.clearing = false; p.render()
            }
            let multiple = shelf.enabled && shelf.pages > 1
            let status: String
            if shelf.failed { status = "历史记录读写失败" }
            else if shelf.excluded { status = "已跳过敏感或过长内容" }
            else if multiple { status = "本机 \(shelf.count) 条   ·   \(shelf.page+1) / \(shelf.pages) 页" }
            else if shelf.enabled { status = "本机已存 \(shelf.count) 条，手动清空前保留" }
            else if shelf.count > 0 { status = "记录已暂停，本机保留 \(shelf.count) 条" }
            else { status = "仅显示当前内容，开启后保存到本机" }
            label(status,98,top+66,multiple ? 193 : 294,12,shelf.failed ? .systemRed : muted)
            if multiple {
                for delta in [-1,1] {
                    let next = shelf.page+delta
                    button(delta < 0 ? "历史上一页" : "历史下一页",delta < 0 ? 294 : 348,top+55,46,39,
                           side,ink,15,icon:delta < 0 ? "chevron.left" : "chevron.right",
                           enabled:next >= 0 && next < shelf.pages) { p in
                        p.shelf.loadPage(next); p.clearing = false; p.render()
                    }
                }
            }
            button("刷新剪贴板",402,top+60,39,30,.clear,muted,14,icon:"arrow.clockwise") { $0.show(.shelf) }
        }
        let data = phrases ? shelf.phrases : shelf.entries
        let scroll = NSScrollView(frame:NSRect(x:14,y:top+99,width:428,height:244))
        scroll.drawsBackground = false
        let list = ReadingList(frame:NSRect(x:0,y:0,width:428,height:max(244,CGFloat(data.count)*63)))
        for (index,text) in data.enumerated() {
            let y = CGFloat(index)*63
            let bg = NSView(frame:NSRect(x:0,y:y,width:428,height:55))
            bg.wantsLayer = true; bg.layer?.cornerRadius = 12; bg.layer?.backgroundColor = side.cgColor
            list.addSubview(bg)
            let visible = text.replacingOccurrences(of:"\n",with:" ")
            let b = button(text,0,y,344,55,.clear,ink,17,detached:true) { p in
                p.pageView = .keys; p.output(text)
            }
            b.leftAligned = true; b.legend = visible; b.toolTip = String(text.prefix(300))
            list.addSubview(b)
            let saved = shelf.phrases.contains(text)
            let action = phrases ? "编辑常用语" : "存为常用语"
            list.addSubview(button(action,345,y+8,36,39,.clear,(!phrases && saved) ? mint : muted,15,
                                   icon:phrases ? "pencil" : (saved ? "checkmark" : "plus"),detached:true) { p in
                if p.phrases { p.beginDraft(index) }
                else if !saved { p.shelf.phrases.insert(text,at:0); p.render() }
                else { p.phrases = true; p.show(.shelf) }
            })
            let pinned = shelf.pinned.contains(text)
            let canPin = !phrases && shelf.enabled
            if canPin {
                b.frame.size.width = 307
                list.addSubview(button(pinned ? "取消固定" : "固定",308,y+8,36,39,.clear,pinned ? mint : muted,14,
                                       icon:pinned ? "pin.fill" : "pin",detached:true) { p in
                    p.shelf.togglePin(text); p.render()
                })
            }
            if phrases || shelf.enabled {
                list.addSubview(button("移除条目",383,y+8,38,39,.clear,muted,14,icon:"trash",detached:true) { p in
                    if p.phrases { p.shelf.phrases.remove(at:index) } else { p.shelf.remove(text) }
                    p.clearing = false; p.render()
                })
            }
        }
        scroll.documentView = list; addSubview(scroll)
        addSubview(ScrollSurface(scroll,horizontal:false))
        if data.isEmpty {
            label(phrases ? "点右上角 ＋ 添加常用语" : "暂无可显示的文字",150,top+192,245,15,muted)
        }
    }
    func beginDraft(_ index:Int?) {
        composer.breakContext()
        draftIndex = index
        draftCaret = nil
        draft = index.map { shelf.phrases[$0] } ?? ""
        previousWord = ""; mode = .chinese; pageView = .keys; update()
    }
    func endDraft(save:Bool) {
        if save {
            finish()
            guard let text = draft, !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
            if let draftIndex { shelf.phrases[draftIndex] = text }
            else { shelf.phrases.insert(text,at:0) }
        }
        draft = nil; draftIndex = nil; composer.clear(); previousWord = ""
        mode = .chinese; pageView = .shelf; phrases = true; update()
    }
}

#if CHECK
extension Pad {
    private func click(_ name:String,held:TimeInterval = 0) {
        func find(in view:NSView) -> Key? {
            if let b = view as? Key, b.main == name && b.isEnabled { return b }
            for v in view.subviews { if let match = find(in:v) { return match } }
            return nil
        }
        guard let b = find(in:self)
        else { fatalError("Button missing: " + name) }
        if held > 0 { b.activate(held:held) } else { b.performClick(nil) }
    }
    private func shot(_ name:String) {
        layoutSubtreeIfNeeded()
        displayIfNeeded()
        let rep = bitmapImageRepForCachingDisplay(in:bounds)!
        cacheDisplay(in:bounds,to:rep)
        try! rep.representation(using:.png,properties:[:])!.write(to:Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(name+".png"))
    }
    // Deliver actual mouse events through the panel, including releases that
    // land on another key. No global event injection or external text input.
    private func gesture(_ name:String, rise:CGFloat = 32, drift:CGFloat = 0,
                         duration:TimeInterval = 0.16, retract:Bool = false, screenshot:String? = nil) {
        guard let window, let b = subviews.compactMap({$0 as? Key}).first(where:{$0.main == name && ($0.secondary != nil || $0.tapOnly)})
        else { fatalError("Missing swipe key: " + name) }
        let origin = b.convert(NSPoint(x:b.bounds.midX,y:b.bounds.midY),to:nil)
        let scale = window.frame.height / bounds.height
        let start = ProcessInfo.processInfo.systemUptime
        func send(_ type:NSEvent.EventType,_ distance:CGFloat,_ progress:Double) {
            let point = NSPoint(x:origin.x+drift*scale*CGFloat(progress),y:origin.y+distance*scale)
            let event = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:start+duration*progress,
                       windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            window.sendEvent(event)
        }
        send(.leftMouseDown,0,0)
        send(.leftMouseDragged,rise/2,0.3)
        send(.leftMouseDragged,rise,0.6)
        if let screenshot { shot(screenshot) }
        if retract { send(.leftMouseDragged,0,0.8) }
        send(.leftMouseUp,retract ? 0 : rise,1)
    }
    private func testSwipes(_ client:NSTextView) {
        gesture("2",screenshot:"system-swipe-nine")
        precondition(client.string == "2" && composer.code.isEmpty, "ABC should insert 2")
        gesture("空格")
        precondition(client.string == "20")
        gesture("8",rise:74)
        gesture("1",rise:54,duration:0.6)
        gesture("3",rise:30,retract:true)
        gesture("9",rise:7,drift:64)
        precondition(client.string == "2081" && !active)
        gesture("2",rise:3)
        precondition(composer.code == "2" && client.string == "2081")
        click("重输"); click("中英切换")
        gesture("a",screenshot:"system-swipe-english")
        gesture(".",rise:55)
        gesture("q",rise:0)
        gesture("a",rise:1,duration:0.5)
        click("大写"); gesture("Z")
        precondition(client.string == "2081-,q-@" && shift == .off)
        click("中英切换")
        for scale in [70,140,100] {
            zoom = scale; applyAppearance()
            gesture("5")
        }
        precondition(client.string == "2081-,q-@555")
        precondition(!window!.isKeyWindow && client.window?.firstResponder === client)
        client.string = ""; reset()
        print("Swipe, release across rows, retract, tap, long press and zoom PASS")
    }
    private func testCharacterStrip(_ client:NSTextView) {
        guard let window else { fatalError("Missing window") }
        func waitFor(_ seconds:Double) { RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds)) }
        func hold(_ digit:String,_ target:String,shotName:String? = nil,cancel:Bool = false,escape:Bool = false,
                  earlyDrift:CGFloat = 0) {
            guard let b = subviews.compactMap({$0 as? Key}).first(where:{$0.main == digit && !$0.choices.isEmpty})
            else { fatalError("Missing character key " + digit) }
            let old = client.string
            let y = b.frame.midY
            func send(_ type:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat) {
                let point = convert(NSPoint(x:x,y:y),to:nil)
                let event = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                       windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
                window.sendEvent(event)
            }
            send(.leftMouseDown,b.frame.midX,y)
            if earlyDrift != 0 { send(.leftMouseDragged,b.frame.midX+earlyDrift,y+2) }
            let deadline = Date(timeIntervalSinceNow:1.5)
            guard !b.showingChoices, client.string == old else { fatalError("Unexpected action on mouse down " + digit) }
            while !b.showingChoices && Date() < deadline { waitFor(0.02) }
            guard let overlay = subviews.compactMap({ $0 as? CharacterStrip }).first,
                  let index = overlay.choices.firstIndex(of:target) else { fatalError("Missing choice: "+target) }
            guard bounds.contains(overlay.frame) && client.string == old else { fatalError("Hold test failed on " + digit + " at line \(#line)") }
            if digit == "4" { precondition(overlay.choices == ["g","h","i","4","G","H","I"]) }
            let x = overlay.frame.minX+overlay.centerX(index)
            send(.leftMouseDragged,overlay.frame.maxX-18,y)
            guard overlay.value == overlay.choices.last else { fatalError("Hold test failed on " + digit + " at line \(#line)") }
            send(.leftMouseDragged,overlay.frame.minX+18,y)
            guard overlay.value == overlay.choices.first else { fatalError("Hold test failed on " + digit + " at line \(#line)") }
            send(.leftMouseDragged,x,y)
            guard overlay.value == target && client.string == old else { fatalError("Hold test failed on " + digit + " at line \(#line)") }
            if let shotName { shot(shotName) }
            if escape {
                let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,
                        context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:53)!
                guard handle(event) else { fatalError("Hold test failed on " + digit + " at line \(#line)") }
            }
            send(.leftMouseUp,x,cancel ? b.frame.maxY+28 : y)
            guard !b.showingChoices && overlay.superview == nil else { fatalError("Hold test failed on " + digit + " at line \(#line)") }
            guard client.string == old + (cancel || escape ? "" : target) else { fatalError("Hold test failed on " + digit + " at line \(#line)") }
            guard !active && !window.isKeyWindow && client.window?.firstResponder === client else { fatalError("Hold test failed on " + digit + " at line \(#line)") }
        }
        hold("4","h",shotName:"system-hold-ghi",earlyDrift:-15)
        hold("7","P",shotName:"system-hold-pqrs")
        hold("9","Z",earlyDrift:22)
        hold("1","@")
        hold("2","a",cancel:true)
        hold("3","F",escape:true)
        zoom = 70; applyAppearance(); hold("5","5")
        zoom = 140; applyAppearance(); hold("6","n")
        zoom = 100; applyAppearance()
        precondition(client.string == "hPZ@5n")
        gesture("4",rise:0,drift:-61,duration:0.55)
        precondition(client.string == "hPZ@5nh" && !active)
        for digit in "64426" { click(String(digit)) }
        gesture("4",rise:2)
        precondition(composer.code == "644264")
        click("重输")
        client.string = ""; reset()
        print("Hold menu, sliding selection, edges, cancellation, zoom PASS")
    }
    // Feed the same key methods used by the finger recognizer. Never post
    // touches to another process or rely on a mouse click to arm the timer.
    private func testFingerPath(_ client:NSTextView) {
        let panel = window as! PadPanel
        func key(_ name:String) -> Key {
            let k = subviews.compactMap { $0 as? Key }.first { $0.main == name }!
            precondition(k.allowedTouchTypes.contains(.direct))
            precondition(k.gestureRecognizers.filter { $0 is KeyTouch }.count == 1)
            return k
        }
        let ghi = key("4")
        let middle = NSPoint(x:ghi.bounds.midX,y:ghi.bounds.midY)
        let start = ProcessInfo.processInfo.systemUptime
        ghi.startTouch(at:middle,time:start)
        let deadline = Date(timeIntervalSinceNow:1.2)
        while !ghi.showingChoices && Date() < deadline {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))
        }
        precondition(ghi.showingChoices && client.string.isEmpty)
        let selected = ghi.convert(NSPoint(x:71,y:ghi.frame.midY),from:self)
        ghi.moveTouch(to:selected,time:start+0.42)
        let overlay = subviews.compactMap { $0 as? CharacterStrip }.first!
        precondition(overlay.value == "h")
        let origin = ghi.convert(middle,to:nil)
        ghi.finishTouch(at:selected,time:start+0.5)
        precondition(client.string == "h" && !active && panel.fingerKey == nil)
        precondition(panel.isTouchEcho(origin))
        gesture("4",rise:0)
        precondition(client.string == "h" && !active)
        let abc = key("2")
        abc.startTouch(at:middle,time:start+0.6)
        abc.moveTouch(to:abc.convert(NSPoint(x:abc.frame.midX,y:abc.frame.minY+5),from:self),time:start+0.7)
        abc.finishTouch(at:abc.convert(NSPoint(x:abc.frame.midX,y:abc.frame.minY+5),from:self),time:start+0.8)
        precondition(client.string == "h2" && !active)
        let tap = key("6")
        tap.startTouch(at:middle,time:start+0.9)
        tap.finishTouch(at:middle,time:start+1)
        precondition(composer.code == "6")
        let cancel = key("4")
        cancel.startTouch(at:middle,time:start+1.1)
        cancel.cancelTouch()
        precondition(!cancel.showingChoices && panel.fingerKey == nil && composer.code == "6")
        let delete = key("退格")
        delete.startTouch(at:middle,time:start+1.2)
        precondition(backspace.isHeld && composer.code == "6")
        delete.finishTouch(at:middle,time:start+1.3)
        precondition(!backspace.isHeld && !active && client.string == "h2")
        click("中英切换")
        for swipe in [true, false] {
            let a = key("a")
            let center = NSPoint(x:a.bounds.midX,y:a.bounds.midY)
            let end = swipe ? NSPoint(x:center.x,y:a.bounds.minY+4) : center
            let t = start + (swipe ? 1.4 : 1.7)
            a.startTouch(at:center,time:t)
            if swipe { a.moveTouch(to:end,time:t+0.1) }
            a.finishTouch(at:end,time:t+(swipe ? 0.2 : 0.5))
            precondition(client.string == (swipe ? "h2-" : "h2--") && panel.fingerKey == nil)
        }
        click("中英切换")
        client.string = ""; reset()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.15))
        func finger(_ name:String, rise:CGFloat, held:TimeInterval = 0.14, blocked:Bool = false) {
            let b = key(name)
            let origin = NSPoint(x:b.bounds.midX,y:b.bounds.midY)
            let end = NSPoint(x:origin.x,y:origin.y+(b.isFlipped ? -rise : rise))
            let time = ProcessInfo.processInfo.systemUptime
            if blocked { precondition(b.tapOnly && b.choices.isEmpty && b.secondary == nil) }
            b.startTouch(at:origin,time:time)
            b.moveTouch(to:end,time:time+held*0.8)
            if blocked { precondition(!b.showingChoices) }
            b.finishTouch(at:end,time:time+held)
        }
        click("中英切换")
        func fingerTap(_ name:String) { finger(name,rise:0,held:0.06) }
        fingerTap("大写"); fingerTap("A"); fingerTap("b")
        precondition(client.string == "Ab" && shift == .off)
        fingerTap("大写")
        RunLoop.main.run(until:Date(timeIntervalSinceNow:1.0))
        precondition(shift == .once && key("大写").symbol == "shift.fill")
        fingerTap("大写")
        precondition(shift == .locked && key("大写").symbol == "capslock.fill")
        shot("system-english-locked")
        fingerTap("H"); fingerTap("I"); fingerTap("回车")
        precondition(englishOptions.isEmpty && client.string == "AbHI" && shift == .locked)
        fingerTap("空格"); fingerTap("Q")
        finger("A",rise:32); fingerTap("."); fingerTap("Z")
        precondition(client.string == "AbHI Q-.Z" && shift == .locked)
        fingerTap("123"); fingerTap("0"); fingerTap("ABC"); fingerTap("X")
        click("关闭联想"); click("常用符号"); click("返回"); fingerTap("Y")
        fingerTap("大写"); fingerTap("a")
        precondition(client.string == "AbHI Q-.Z0XYa" && shift == .off)
        fingerTap("回车"); fingerTap("大写"); fingerTap("空格"); fingerTap("大写")
        precondition(shift == .locked)
        fingerTap("大写")
        precondition(shift == .off)
        fingerTap("大写"); fingerTap("大写")
        precondition(shift == .locked)
        fingerTap("中英切换"); click("中英切换")
        precondition(shift == .off && key("大写").symbol == "shift")
        click("中英切换")
        client.string = ""; reset()
        print("English Shift single use, delayed second tap, lock, unlock and language reset PASS")
        click("中英切换")
        for c in "hel" { fingerTap(String(c)) }
        let savedReturn = sendReturn
        var returns = 0
        sendReturn = { returns += 1; return .sent }
        let literal = key("回车")
        precondition(literal.legend == "原文" && literal.confirmsEnglish)
        let point = literal.convert(NSPoint(x:literal.bounds.midX,y:literal.bounds.midY),to:nil)
        fingerTap("回车")
        // Even delayed callbacks on the old button must not send the new key.
        literal.run()
        let now = ProcessInfo.processInfo.systemUptime
        precondition(panel.isTouchEcho(point,now:now+0.25))
        precondition(!panel.isTouchEcho(point,now:now+0.6))
        precondition(client.string == "hel" && firstEnglishChoice == nil && returns == 0)
        precondition(!key("回车").confirmsEnglish)
        fingerTap("回车")
        precondition(returns == 1 && client.string == "hel")
        fingerTap("空格")
        precondition(client.string == "hel ")
        for c in "hel" { fingerTap(String(c)) }
        fingerTap("空格")
        precondition(client.string == "hel hello" && firstEnglishChoice?.title == "world")
        fingerTap("空格")
        precondition(client.string == "hel hello world")
        fingerTap("回车")
        precondition(client.string == "hel hello world" && firstEnglishChoice == nil && returns == 1)
        fingerTap("回车")
        precondition(returns == 2)
        sendReturn = savedReturn
        client.string = ""; reset()
        print("English touch Space accepts first completion and next word, Return keeps literal text PASS")

        // A short upward drift is a tap, even on the smallest layout.
        for scale in [70,100,140] {
            zoom = scale; applyAppearance()
            finger("6",rise:19)
            precondition(composer.code == "6" && client.string.isEmpty)
            click("重输")
            finger("2",rise:32)
            precondition(client.string == "2" && !active)
            client.string = ""
        }
        zoom = 100; applyAppearance()
        finger("6",rise:23)
        finger("4",rise:14,blocked:true)
        for d in "426" { finger(String(d),rise:0,blocked:true) }
        click("ni")
        for name in ["1","2","4","空格"] {
            finger(name,rise:27,blocked:true)
            finger(name,rise:0,held:0.55,blocked:true)
            precondition(composer.code == "64426" && composer.fixed == ["ni"] && client.string.isEmpty)
        }
        finger("空格",rise:1,blocked:true)
        precondition(client.string == "你好" && !suggestions.isEmpty)
        finger("2",rise:26)
        precondition(client.string == "你好2" && !active && suggestions.isEmpty)
        func predictGreeting(_ spelling:String) {
            client.string = ""; reset()
            for c in spelling { click(String(c)) }
            click("你好")
            precondition(!active && client.string == "你好" && !suggestions.isEmpty)
        }
        predictGreeting("64426")
        let letterKey = key("4")
        let t = ProcessInfo.processInfo.systemUptime
        letterKey.startTouch(at:middle,time:t)
        letterKey.moveTouch(to:selected,time:t+0.45)
        precondition(letterKey.showingChoices && client.string == "你好")
        letterKey.finishTouch(at:selected,time:t+0.55)
        precondition(client.string == "你好h" && !active && suggestions.isEmpty)
        predictGreeting("64426")
        finger("空格",rise:32)
        precondition(client.string == "你好0" && suggestions.isEmpty)
        click("键盘选择"); click("全键盘拼音")
        for swipe in [true,false] {
            predictGreeting("nihao")
            finger("a",rise:swipe ? 30 : 0,held:swipe ? 0.14 : 0.55)
            precondition(client.string == "你好-" && !active && suggestions.isEmpty)
        }
        click("键盘选择"); click("九宫格拼音")
        click("中英切换")
        finger("a",rise:19)
        finger("a",rise:26)
        precondition(client.string == "你好-a-")
        client.string = ""; reset()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.15))
        print("Touch drift, composition guards, prediction swipe and hold PASS")
        print("Finger path: hold, slide, lift, suppression, swipe, tap, cancel and backspace PASS")
    }
    private func testRetypeSwipe(_ client:NSTextView) {
        let key = backspace
        let start = NSPoint(x:key.bounds.midX,y:key.bounds.midY)
        let left = NSPoint(x:start.x-54,y:start.y+3)
        let t = ProcessInfo.processInfo.systemUptime
        func begin() { key.startTouch(at:start,time:t) }
        func lift(_ end:NSPoint) { key.finishTouch(at:end,time:t+0.2) }
        var erased = 0
        let oldErase = erase
        erase = { erased += 1; return .sent }
        defer { erase = oldErase }
        for d in "64426" { click(String(d)) }
        click("ni")
        begin()
        key.moveTouch(to:left,time:t+0.1)
        precondition(key.armed && composer.fixed == ["ni"] && composer.code == "64426")
        shot("system-retype-swipe")
        lift(start)
        precondition(!key.isHeld && !key.armed && composer.fixed == ["ni"])
        begin()
        key.moveTouch(to:left,time:t+0.1)
        key.cancelTouch()
        precondition(composer.code == "64426" && composer.fixed == ["ni"])
        begin()
        key.moveTouch(to:left,time:t+0.1)
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.5))
        precondition(key.armed && composer.code == "64426")
        lift(left)
        precondition(!active && composer.fixed.isEmpty && composer.terms.isEmpty && client.string.isEmpty)
        for size in [70,140,100] {
            zoom = size; applyAppearance()
            click("6")
            let edge = NSPoint(x:4,y:start.y)
            key.startTouch(at:edge,time:t)
            lift(NSPoint(x:edge.x-16,y:start.y))
            precondition(composer.code == "6" && !key.isHeld && erased == 0)
            key.startTouch(at:edge,time:t)
            key.moveTouch(to:NSPoint(x:-3,y:start.y),time:t+0.05)
            lift(NSPoint(x:edge.x-40,y:start.y))
            precondition(!active && !key.isHeld && erased == 0)
        }
        for d in "64426" { click(String(d)) }
        begin()
        lift(NSPoint(x:start.x-8,y:start.y))
        precondition(composer.code == "6442")
        click("6"); click("你好")
        precondition(client.string == "你好" && !suggestions.isEmpty)
        begin(); lift(left)
        precondition(suggestions.isEmpty && client.string == "你好" && erased == 0)
        for d in "6442694664486" { click(String(d)) }
        begin()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.65))
        let remaining = composer.code
        lift(start)
        precondition(remaining.count < 11 && !remaining.isEmpty && composer.code == remaining)
        click("重输")
        begin(); lift(start)
        precondition(erased == 1)
        client.string = ""; reset()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.15))
        print("Backspace swipe, retract, cancel, zoom, predictions, tap and repeat PASS")
    }
    private func testSavedHistory() {
        let id = "local.diange.historytest." + UUID().uuidString
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        let file = folder.appendingPathComponent("Clipboard.sqlite")
        let board = NSPasteboard.withUniqueName()
        let prefs = UserDefaults(suiteName:id)!
        defer {
            board.releaseGlobally()
            prefs.removePersistentDomain(forName:id)
            try? FileManager.default.removeItem(at:folder)
        }
        func reopen() -> Shelf { Shelf(board:board,prefs:prefs,file:file) }
        do {
            let clips = reopen()
            clips.enabled = true
            clips.phrases = ["保留这一条常用语"]
            clips.simulateCopy("固定内容")
            clips.togglePin("固定内容")
            for n in 1...85 { clips.simulateCopy("第\(n)条") }
            clips.simulateCopy("第2条")
            clips.simulateCopy("验证码 123456")
            precondition(clips.excluded && !clips.failed && clips.count == 86 && clips.pages == 3)
            clips.enabled = false
        }
        do {
            let clips = reopen()
            precondition(!clips.enabled && clips.count == 86)
            clips.enabled = true
            precondition(clips.entries.prefix(2).elementsEqual(["固定内容","第2条"]) && clips.pinned.contains("固定内容"))
            clips.loadPage(2)
            precondition(clips.entries.count == 6 && clips.entries.last == "第1条")
            clips.remove("第1条")
            clips.simulateCopy("最后的测试内容")
            clips.remove("最后的测试内容")
        }
        do {
            let clips = reopen()
            clips.read(explicit:true)
            precondition(clips.count == 85)
            clips.loadPage(2)
            precondition(!clips.entries.contains("第1条"))
            clips.simulateCopy("只留在系统剪贴板")
            clips.clear()
        }
        let clips = reopen()
        clips.read(explicit:true)
        precondition(clips.count == 0 && clips.entries.isEmpty && clips.pinned.isEmpty && !clips.failed)
        precondition(board.string(forType:.string) == "只留在系统剪贴板" && clips.phrases == ["保留这一条常用语"])
        clips.simulateCopy("只留在系统剪贴板")
        precondition(clips.entries == ["只留在系统剪贴板"])
        print("Persistent clips, pagination, pauses, pins, removal and durable manual clearing PASS")
    }
    private func testPanelSizing() {
        guard let window, let parent = superview else { fatalError("No window") }
        let frame = window.frame
        let size = NSSize(width:560,height:350)
        let start = ProcessInfo.processInfo.systemUptime
        func tap(_ name:String) {
            let key = subviews.compactMap { $0 as? Key }.first { $0.main == name && $0.isEnabled }!
            let pt = NSPoint(x:key.bounds.midX,y:key.bounds.midY)
            precondition(hitTest(key.convert(pt,to:parent)) === key)
            key.startTouch(at:pt,time:start)
            key.finishTouch(at:pt,time:start+0.1)
        }
        click("设置"); shot("system-settings")
        tap("英文词库"); tap("英文补全与联想")
        precondition(!english.predictions && composer.lexicon.predictions)
        tap("英文补全与联想"); tap("清除英文词频"); tap("中文词库")
        precondition(!confirming && english.predictions)
        tap("中文个人词频"); tap("中文个人词频")
        precondition(composer.lexicon.learning)
        print("Direct touch on dictionary tabs, switches and cancellation PASS")
        tap("自定义"); shot("system-size")
        tap("小号"); tap("取消")
        precondition(sizing.custom == nil && window.frame == frame)
        tap("自定义"); tap("5"); tap("6"); tap("1"); tap("删除一位"); tap("0")
        tap("高度"); tap("清空"); tap("0")
        precondition(subviews.compactMap { $0 as? Key }.contains { $0.main == "应用" && !$0.isEnabled })
        tap("3"); tap("5"); tap("0"); tap("应用")
        precondition(window.frame.size == size && sizing.custom == size)
        precondition(sizing.fitted(to:NSSize(width:480,height:320)) == NSSize(width:480,height:320))
        precondition(PanelSizing(base:bounds.size,defaults:.standard).custom == size)
        tap("完成"); shot("system-custom")
        let key = subviews.compactMap { $0 as? Key }.first { $0.main == "5" }!
        let pt = convert(NSPoint(x:key.frame.midX,y:key.frame.midY),to:nil)
        precondition(abs(pt.x-size.width/2)<1)
        precondition(abs(pt.y-size.height*(1-key.frame.midY/bounds.height))<1)
        tap("5"); precondition(composer.code == "5")
        click("展开候选"); click("收起候选"); click("重输")
        click("收起"); Keyboard.shared.expand()
        precondition(window.frame.size == size)
        click("设置"); tap("缩小")
        precondition(window.frame.size == NSSize(width:504,height:315))
        tap("还原大小与透明度"); tap("完成")
        precondition(window.frame.size == bounds.size && sizing.custom == nil)
        window.setFrame(frame,display:true)
        print("Touch size editor, validation, persistence, keyboard hit testing and bubble restore PASS")
    }
    private func testDragHandle() {
        guard let window, let parent = superview else { fatalError("Missing keyboard") }
        let frame = window.frame
        let originalZoom = zoom
        func onBar(_ x:CGFloat,_ y:CGFloat) -> Bool {
            hitTest(convert(NSPoint(x:x,y:top+y),to:parent)) === dragHandle
        }
        precondition(!window.isMovableByWindowBackground && !mouseDownCanMoveWindow)
        precondition(dragHandle.gestureRecognizers.contains { $0 is KeyTouch })
        for scale in [70,140,100] {
            zoom = scale; applyAppearance()
            precondition(onBar(228,384) && onBar(151,384) && onBar(305,384))
            for (x,y) in [(149,384),(307,384),(228,367),(228,395),(180,110),(275,140),(228,52)] {
                precondition(!onBar(CGFloat(x),CGFloat(y)))
            }
            let before = window.frame
            let center = NSPoint(x:dragHandle.bounds.midX,y:dragHandle.bounds.midY)
            let anchor = dragHandle.convert(center,to:nil)
            let area = window.screen!.visibleFrame
            let dx:CGFloat = before.midX > area.midX ? -28 : 28
            let t = ProcessInfo.processInfo.systemUptime
            dragHandle.startTouch(at:center,time:t)
            dragHandle.moveTouch(to:dragHandle.convert(NSPoint(x:anchor.x+dx,y:anchor.y),from:nil),time:t+0.1)
            precondition(abs(window.frame.minX-before.minX-dx) < 1)
            dragHandle.finishTouch(at:center,time:t+0.2)
            precondition(!dragHandle.touching && abs(window.frame.minX-before.minX-dx) < 1)
        }
        zoom = originalZoom; applyAppearance()
        window.setFrame(frame,display:true)
        click("6")
        precondition(onBar(228,384) && !onBar(228,30))
        click("展开候选"); precondition(onBar(228,384))
        click("收起候选"); click("重输")
        click("设置"); precondition(onBar(228,384)); click("完成")
        click("收起")
        window.setFrameOrigin(NSPoint(x:frame.minX+22,y:frame.minY+18))
        Keyboard.shared.expand()
        precondition(abs(window.frame.minX-frame.minX)<1 && abs(window.frame.minY-frame.minY)<1)
        print("Drag handle bounds, zoom, candidates and separate bubble position PASS")
    }
    private func qwertyGeometry() -> [NSRect] {
        let keys = subviews.compactMap { $0 as? Key }
        let letters = "qwertyuiopasdfghjklzxcvbnm".map(String.init)
        let controls = [mode == .chinese && active ? "分词" : "大写","退格","123","表情",
                        mode == .chinese ? "。" : ".","空格","中英切换",active ? "确定" : "回车"]
        return (letters + controls).map { name in
            guard let key = keys.first(where:{ $0.main == name }) else { fatalError("Missing key " + name) }
            return key.frame
        }
    }
    private func horizontal(_ name:String, _ offsets:[CGFloat], dy:CGFloat = 0) {
        let key = subviews.compactMap { $0 as? Key }.first { $0.main == name && $0.moveCursor != nil }!
        let center = NSPoint(x:key.bounds.midX,y:key.bounds.midY)
        let start = ProcessInfo.processInfo.systemUptime
        key.startTouch(at:center,time:start)
        for (i,x) in offsets.enumerated() {
            let point = NSPoint(x:center.x+x,y:center.y+dy)
            if i == offsets.count-1 { key.finishTouch(at:point,time:start+0.21) }
            else { key.moveTouch(to:point,time:start+0.04*Double(i+1)) }
        }
        precondition(!key.touching && !key.showingChoices)
    }
    private func testEnglish(_ client:NSTextView) {
        let originalErase = erase, originalMove = sendCursor
        defer {
            erase = originalErase; sendCursor = originalMove
            client.string = ""; reset()
        }
        func first() {
            let surface = stripPan!
            let pt = NSPoint(x:26,y:20)
            let time = ProcessInfo.processInfo.systemUptime
            surface.startTouch(at:pt,time:time)
            surface.finishTouch(at:pt,time:time+0.1)
        }
        client.string = ""; reset(); click("中英切换")
        click("大写"); click("H"); click("e"); click("l")
        precondition(client.string == "Hel" && !blocksKeyGestures)
        shot("system-english-complete")
        let bar = stripPan!
        let t = ProcessInfo.processInfo.systemUptime
        bar.startTouch(at:NSPoint(x:300,y:20),time:t)
        bar.moveTouch(to:NSPoint(x:120,y:20),time:t+0.4)
        bar.finishTouch(at:NSPoint(x:120,y:20),time:t+0.7)
        precondition(bar.offset > 0 && client.string == "Hel")
        bar.move(to:0)
        first()
        precondition(client.string == "Hello")
        shot("system-english-predict")
        first()
        precondition(client.string == "Hello world")
        erase = { client.deleteBackward(nil); return .sent }
        click("退格")
        precondition(client.string == "Hello worl" && englishOptions.first?.title == "world")
        first(); click(".")
        precondition(client.string == "Hello world." && englishOptions.isEmpty)
        click("大写"); click("大写")
        for c in "GOOD" { click(String(c)) }
        click("空格")
        precondition(client.string == "Hello world.GOOD MORNING" && shift == .locked)
        click("大写"); click(".")
        for c in "hel" { click(String(c)) }
        click("关闭联想")
        precondition(client.string.hasSuffix(".hel") && !english.hasContext)
        click("a")
        sendCursor = { _ in .sent }
        horizontal("b",[-45])
        precondition(englishOptions.isEmpty && !english.hasContext)
        let zh = composer.lexicon
        let zhCount = zh.learnedCount, enCount = english.learnedCount
        precondition(zhCount > 0 && enCount > 0)
        click("设置"); shot("system-settings-english")
        click("英文补全与联想"); click("英文个人词频")
        precondition(zh.predictions && zh.learning && !english.predictions && !english.learning)
        click("完成"); click("h"); click("e")
        precondition(englishOptions.isEmpty && !english.hasContext)
        click("设置"); click("英文补全与联想"); click("英文个人词频")
        click("清除英文词频"); click("中文词库")
        precondition(!confirming && english.learnedCount == enCount)
        click("中文联想词"); click("中文个人词频")
        precondition(!zh.predictions && !zh.learning && english.predictions && english.learning)
        click("完成"); click("h"); click("e"); click("l")
        precondition(!englishOptions.isEmpty && english.hasContext)
        click("中英切换")
        precondition(englishOptions.isEmpty && !english.hasContext)
        click("设置"); click("中文联想词"); click("中文个人词频")
        shot("system-settings-chinese")
        click("英文词库"); click("清除英文词频"); click("确认清除英文词频")
        precondition(english.learnedCount == 0 && zh.learnedCount == zhCount)
        click("中文词库"); click("清除中文词频"); click("取消")
        precondition(zh.learnedCount == zhCount)
        click("清除中文词频"); click("确认清除中文词频"); click("完成")
        precondition(zh.learnedCount == 0 && zh.learning && zh.predictions)
        print("Dictionary tabs, independent toggles, confirmation and scoped clear PASS")
        print("English touch strip, suffix commit, next word, spacing, deletion, caps lock and gestures PASS")
    }
    private func testCursor(_ client:NSTextView) {
        let old = sendCursor
        var steps:[Int] = []
        client.string = "甲乙丙丁戊己庚辛"
        client.setSelectedRange(NSRange(location:4,length:0))
        sendCursor = { count in
            steps.append(count)
            for _ in 0..<abs(count) {
                let (down,up) = ReturnKey.events(count < 0 ? .left : .right)!
                // Direct keyDown bypasses the window server's translation.
                var symbol = UniChar(count < 0 ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey)
                down.keyboardSetUnicodeString(stringLength:1,unicodeString:&symbol)
                let event = NSEvent(cgEvent:down)!
                precondition(event.keyCode == (count < 0 ? 123 : 124) && up.type == .keyUp)
                precondition(!self.handle(event))
                client.keyDown(with:event)
            }
            return .sent
        }
        horizontal("5",[-29])
        precondition(steps.isEmpty && composer.code == "5")
        horizontal("4",[48]); horizontal("空格",[-70])
        precondition(steps.isEmpty && composer.code == "5")
        click("重输")
        horizontal("4",[-31,-49,-67,-47,-47])
        precondition(steps == [-1,-1,-1,1] && !active && client.selectedRange().location == 2)
        horizontal("空格",[50])
        precondition(client.selectedRange().location == 4)
        horizontal("3",[42],dy:39)
        precondition(steps.count == 5)
        click("123"); horizontal("6",[-32]); click("拼音")
        click("符号"); horizontal(symbolSnapshot[0],[32]); click("返回")
        click("中英切换"); horizontal("a",[-30]); click("中英切换")
        click("键盘选择"); click("全键盘拼音"); horizontal("j",[33])
        precondition(client.selectedRange().location == 4 && client.string == "甲乙丙丁戊己庚辛")
        precondition(steps.suffix(4).elementsEqual([-1,1,-1,1]))
        for c in "nihao" { click(String(c)) }
        horizontal("h",[-60]); horizontal("空格",[60])
        precondition(composer.code == "nihao")
        click("改写hao"); horizontal("m",[-60]); click("取消编辑")
        click("你好")
        precondition(steps.count == 9 && !suggestions.isEmpty && !active)
        let before = client.string, caret = client.selectedRange().location
        horizontal("a",[-32,-51,-31,-27])
        precondition(steps.suffix(3).elementsEqual([-1,-1,1]) && steps.count == 12)
        precondition(suggestions.isEmpty && client.string == before && client.selectedRange().location == caret-1)
        click("键盘选择"); click("九宫格拼音")
        for digit in "64426" { click(String(digit)) }
        click("你好")
        precondition(!suggestions.isEmpty)
        let nineText = client.string, nineCaret = client.selectedRange().location
        horizontal("空格",[-32])
        precondition(steps.count == 13 && steps.last == -1 && suggestions.isEmpty)
        precondition(client.string == nineText && client.selectedRange().location == nineCaret-1)
        let beforeZoom = steps.count
        for scale in [70,100,140] {
            zoom = scale; applyAppearance()
            horizontal("5",[-42]); horizontal("5",[42])
        }
        precondition(steps.count == beforeZoom+6 && !active)
        zoom = 100; applyAppearance()
        click("表情")
        horizontal("",[-35])
        precondition(steps.count == beforeZoom+7 && steps.last == -1)
        click("返回键盘")
        var retries:[Int] = []
        sendCursor = { step in retries.append(step); return .needsAccess }
        horizontal("4",[35,58,80])
        precondition(editStatus == .needsAccess && !active && retries == [1])
        shot("cursor-access")
        sendCursor = { step in retries.append(step); return .sent }
        horizontal("4",[-35])
        precondition(editStatus == .sent && retries == [1,-1])
        sendCursor = old
        client.string = ""; reset()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.15))
        print("Cursor safety, reversal, native arrows, layouts, zoom, candidate guards PASS")
    }
    private func testNativeEditing() {
        let savedErase = erase, savedCursor = sendCursor
        defer { erase = savedErase; sendCursor = savedCursor; reset() }
        var events:[CGKeyCode] = []
        func key(_ stroke:ReturnKey.Stroke) -> ReturnKey.Result {
            let (down,up) = ReturnKey.events(stroke)!
            precondition(down.type == .keyDown && up.type == .keyUp)
            for e in [down,up] {
                precondition(e.flags.isEmpty && e.getIntegerValueField(.keyboardEventKeycode) == Int64(stroke.rawValue))
            }
            precondition(!handle(NSEvent(cgEvent:down)!))
            events.append(stroke.rawValue)
            return .sent
        }
        erase = { key(.backspace) }
        sendCursor = { count in
            for _ in 0..<abs(count) { _ = key(count < 0 ? .left : .right) }
            return .sent
        }
        click("3"); horizontal("5",[-55]); click("退格")
        precondition(events.isEmpty && !active)
        click("退格"); click("退格")
        horizontal("5",[-50]); horizontal("5",[31])
        precondition(events == [51,51,123,123,124])
        let center = NSPoint(x:30,y:30), t = ProcessInfo.processInfo.systemUptime
        backspace.startTouch(at:center,time:t)
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.68))
        backspace.finishTouch(at:center,time:t+0.68)
        let n = events.count
        precondition(n >= 8 && events.dropFirst(5).allSatisfy { $0 == 51 })
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.14))
        precondition(events.count == n)
        erase = { .needsAccess }
        backspace.startTouch(at:center,time:t+1)
        precondition(!backspace.isHeld && editStatus == .needsAccess && editAction == "退格")
        backspace.finishTouch(at:center,time:t+1.1)
        erase = { key(.backspace) }
        click("退格")
        precondition(events.count == n+1 && editStatus == .sent)
        print("Unified plain key pairs, touch repeat, cursor, composition and permission retry PASS")
    }
    func testClient(_ client:NSTextView) {
        client.string = ""; reset()
        testPanelSizing()
        testSavedHistory()
        click("3")
        precondition(composer.code == "3" && highlighted?.text == "的")
        shot("system-single-three")
        click("的")
        precondition(client.string == "的" && composer.code.isEmpty)
        client.string = ""; reset()
        print("Tap 3, select 的 and commit PASS")
        testDragHandle()
        testFingerPath(client)
        testRetypeSwipe(client)
        testCharacterStrip(client)
        testSwipes(client)
        testEnglish(client)
        testCursor(client)
        testNativeEditing()
        func physical(_ chars:String,_ keyCode:UInt16 = 0,repeating:Bool = false) {
            let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,
                context:nil,characters:chars,charactersIgnoringModifiers:chars,isARepeat:repeating,keyCode:keyCode)!
            precondition(handle(event))
        }
        shot("system-idle")
        precondition(SymbolBook.groups.allSatisfy { $0.keys.count == 26 })
        var received = 0
        sendReturn = {
            guard let (down,up) = ReturnKey.events() else { fatalError("Missing Return events") }
            precondition(down.type == .keyDown && up.type == .keyUp)
            precondition([down,up].allSatisfy { $0.getIntegerValueField(.keyboardEventKeycode) == 36 && $0.flags.isEmpty })
            let event = NSEvent(cgEvent:down)!
            precondition(!self.handle(event))
            received += 1
            client.keyDown(with:event)
            precondition(event.characters == "\r")
            return .sent
        }
        click("换行")
        precondition(client.string == "\n" && received == 0)
        click("回车")
        precondition(received == 1 && client.string == "\n\n")
        click("中英切换")
        shot("system-english")
        let englishLayout = qwertyGeometry()
        for c in "hel" { click(String(c)) }
        physical(" ",49)
        precondition(client.string.hasSuffix("hello"))
        physical("\r",36)
        physical("\r",36,repeating:true)
        precondition(firstEnglishChoice == nil && received == 1 && client.string.hasSuffix("hello"))
        click("大写"); click("H"); click("i")
        click("q",held:0.5); click("z",held:0.5); click(".",held:0.5); click(".")
        precondition(client.string.hasSuffix("Hi1@,."))
        click("回车"); precondition(received == 2 && client.string.hasSuffix("Hi1@,.\n"))
        click("123"); click("0"); click("ABC")
        precondition(mode == .english)
        click("常用符号"); shot("system-symbols")
        click("数学"); click("π"); click("货币"); click("¥")
        symbolTabs?.move(to:140); click("图形"); click("☆"); click("返回")
        precondition(client.string.hasSuffix("0π¥☆") && mode == .english)
        click("中英切换"); click("符号"); click("中文标点"); click("、"); click("关闭符号")
        precondition(mode == .chinese && client.string.hasSuffix("、"))
        click("6"); click("确定"); precondition(received == 2)
        click("符号"); click("123"); click("拼音"); precondition(mode == .chinese)
        click("中英切换"); click("表情"); click("返回键盘")
        precondition(backspace.frame.minX == 396 && mode == .english)
        click("中英切换"); precondition(backspace.frame.minX == 374)
        reset()
        sendReturn = { .needsAccess }
        click("回车"); precondition(returnStatus == .needsAccess)
        shot("system-access")
        var sent = 0
        sendReturn = { sent += 1; return .sent }
        click("回车"); precondition(returnStatus == .sent && sent == 1)
        precondition(ReturnKey.send(to:"") == .unavailable)
        client.string = ""
        print("English secondary keys, symbols, Return vs line break PASS")

        click("切换键盘"); shot("system-layouts"); click("全键盘拼音")
        precondition(qwertyGeometry() == englishLayout)
        shot("system-full-idle")
        click("中英切换"); precondition(qwertyGeometry() == englishLayout)
        click("中英切换"); click("123"); click("拼音")
        click("大写"); click("大写")
        precondition(shift == .off)
        click("大写"); click("A"); click("。"); click("。",held:0.5)
        gesture("a",rise:32)
        precondition(client.string == "A。，-" && !active)
        client.string = ""
        click("x"); click("i"); click("分词"); click("a"); click("n")
        precondition(composer.terms.contains { $0.text == "西安" })
        let t = ProcessInfo.processInfo.systemUptime
        backspace.startTouch(at:NSPoint(x:27,y:29),time:t)
        backspace.finishTouch(at:NSPoint(x:-20,y:29),time:t+0.15)
        precondition(!active && client.string.isEmpty)
        for letter in "nihao" { click(String(letter)) }
        precondition(qwertyGeometry() == englishLayout && highlighted?.text == "你好")
        click("a",held:0.55); click("空格",held:0.55)
        precondition(composer.code == "nihao" && client.string.isEmpty)
        print("Matching QWERTY geometry and full pinyin controls PASS")
        shot("system-full")
        click("改写hao")
        for letter in "men" { click(String(letter)) }
        shot("system-change"); click("替换")
        precondition(composer.terms.first?.text == "你们")
        click("确定")
        precondition(client.string == "你们")
        client.string = ""
        reset()
        for letter in "xi'an" { physical(String(letter)) }
        precondition(composer.terms.contains { $0.text == "西安" })
        physical("",53)
        for letter in "zhongguo" { physical(String(letter)) }
        physical(" ",49)
        precondition(client.string == "中国")
        client.string = ""; reset()
        click("键盘选择"); click("九宫格拼音")
        for digit in "644269" { click(String(digit)) }
        precondition(!subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("644269") })
        shot("system-unfinished")
        click("改写w"); click("取消编辑")
        click("退格"); precondition(highlighted?.text == "你好")
        click("重输")
        for _ in 0..<5 { click("9") }
        precondition(composer.terms.isEmpty)
        let spelling = composer.segments(for:nil).map(\.text).joined()
        click("原样输入")
        precondition(client.string == spelling && client.string.allSatisfy(\.isLetter))
        client.string = ""; reset()
        print("No numeric code in pinyin header, revision or unmatched output PASS")
        for digit in "64426" { click(String(digit)) }
        click("ni")
        precondition(client.string.isEmpty && composer.code == "64426")
        precondition(composer.readings.prefix(4).elementsEqual(["hao","gao","gan","han"]))
        precondition(reader?.contentView.bounds.minY == 0)
        shot("system-after-ni")
        click("gao"); precondition(highlighted?.reading == "ni gao")
        click("gan"); precondition(highlighted?.reading == "ni gan")
        click("退格"); click("退格")
        precondition(composer.code == "64426" && composer.fixed.isEmpty)
        click("ni"); click("hao")
        precondition(client.string.isEmpty && highlighted?.text == "你好")
        shot("system-after-hao")
        click("确定")
        precondition(client.string == "你好" && composer.code.isEmpty)
        client.string = ""; reset()
        print("Touch reading rail and greeting commit PASS")
        precondition(EmojiBook.items.count == EmojiBook.names.count)
        precondition(EmojiBook.items.flatMap { $0 }.count == 3781)
        click("表情"); shot("system-emoji")
        click("下一屏")
        precondition((emojiScroll?.contentView.bounds.minX ?? 0)>0)
        click("动物与自然"); shot("system-nature"); click("返回键盘")
        precondition(!shelf.enabled)
        shelf.simulateCopy("会议改到下午三点。")
        precondition(shelf.entries.isEmpty)
        click("剪贴板面板"); click("启用历史")
        shelf.simulateCopy("明天见！")
        click("固定")
        shelf.simulateCopy("请帮我确认一下这个版本，谢谢。")
        shelf.simulateCopy("你好，附件已收到。")
        shelf.simulateCopy("验证码 123456")
        precondition(shelf.entries.count == 4 && shelf.excluded)
        shelf.simulateCopy("请帮我确认一下这个版本，谢谢。")
        precondition(shelf.entries.first == "明天见！")
        shot("system-shelf")
        click("存为常用语"); click("常用语"); shot("system-phrases")
        click("新增常用语")
        for letter in "Hello" { physical(String(letter)) }
        precondition(draft == "Hello" && client.string.isEmpty)
        horizontal("5",[-49])
        physical("x")
        precondition(draft == "Helxlo" && client.string.isEmpty)
        click("退格"); precondition(draft == "Hello")
        click("全清")
        for d in "64426" { click(String(d)) }
        click("确定"); click("保存")
        precondition(shelf.phrases.first == "你好" && client.string.isEmpty)
        click("编辑常用语"); click("退格"); click("保存")
        precondition(shelf.phrases.first == "你")
        click("你"); precondition(client.string == "你"); client.string = ""
        click("剪贴板面板"); click("剪贴板")
        click("移除条目"); precondition(shelf.history.count == 3)
        for n in 1...40 { shelf.simulateCopy("剪贴板测试第\(n)条") }
        shot("system-shelf-pages")
        click("历史下一页")
        precondition(shelf.page == 1 && shelf.entries.count == 3)
        click("历史上一页"); precondition(shelf.page == 0)
        click("清空历史"); click("确认清空"); precondition(shelf.entries.isEmpty)
        click("刷新剪贴板"); precondition(shelf.history.isEmpty)
        click("历史已开"); click("返回键盘")
        precondition(Shelf.sensitive("password: example") && !Shelf.sensitive("正常文字"))
        precondition(shelf.current == nil && shelf.history.isEmpty)
        precondition(!shelf.enabled && !window!.isKeyWindow)
        print("Layouts, full pinyin, emoji, clipboard, phrases PASS")
        for d in "9633744543" { click(String(d)) }
        click("我的世界")
        precondition(client.string == "我的世界")
        client.string = ""; reset()
        for d in "9633" { click(String(d)) }
        click("确定")
        precondition(client.string == "我的" && suggestions.first == "世界")
        shot("system-learned-tail")
        click("世界")
        precondition(client.string == "我的世界")
        client.string = ""; reset()
        for d in "96" { click(String(d)) }
        click("我")
        for d in "33" { click(String(d)) }
        click("的")
        precondition(client.string == "我的" && suggestions.first == "世界")
        click("世界")
        precondition(client.string == "我的世界")
        client.string = ""; reset()
        print("IMK learned tail after whole and separate prefix selections PASS")
        for key in ["6","4","4","2","6","你好","，","9","4","6","6","4","4","8","6","确定"] {
            if key == "你好" {
                shot("system-active")
                click("展开候选"); shot("system-expanded"); click("收起候选")
            }
            click(key)
            precondition(window?.isKeyWindow == false)
        }
        precondition(client.string == "你好，中国")
        print("IMK text view PASS",client.string)
    }
    private func testScrollingMenu() {
        func stroke(_ surface:ScrollSurface,_ from:NSPoint,_ to:NSPoint) {
            let time = ProcessInfo.processInfo.systemUptime
            surface.startTouch(at:from,time:time)
            precondition(surface.touching)
            surface.moveTouch(to:to,time:time+0.22)
            surface.finishTouch(at:to,time:time+0.35)
            precondition(!surface.touching)
        }
        func tap(_ surface:ScrollSurface,_ point:NSPoint) { stroke(surface,point,point) }
        for scale in [70,100,140] {
            zoom = scale; applyAppearance()
            click("3")
            let row = stripPan!
            stroke(row,NSPoint(x:300,y:20),NSPoint(x:40,y:19))
            precondition(row.offset > 200 && composer.code == "3" && sample.isEmpty)
            click("展开候选")
            let grid = menuPan!, rail = railPan!
            precondition(extended && menuRows!.subviews.count < 50)
            let ref = window!.frame.origin
            let a = NSPoint(x:120,y:173), b = NSPoint(x:120,y:32)
            stroke(grid,a,b)
            precondition(grid.offset > 120 && rail.offset == 0 && window!.frame.origin == ref)
            stroke(rail,NSPoint(x:35,y:177),NSPoint(x:35,y:110))
            precondition(rail.offset > 0 && grid.offset > 120 && composer.code == "3" && sample.isEmpty)
            stroke(grid,b,a)
            precondition(grid.offset < 1 && sample.isEmpty)
            let time = ProcessInfo.processInfo.systemUptime
            grid.startTouch(at:a,time:time)
            grid.moveTouch(to:b,time:time+0.09)
            grid.finishTouch(at:b,time:time+0.1)
            let released = grid.offset
            let deadline = Date(timeIntervalSinceNow:1)
            while grid.offset < released+5 && Date() < deadline {
                RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))
            }
            precondition(grid.offset >= released+5)
            tap(grid,a)
            let stopped = grid.offset
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.04))
            precondition(extended && abs(grid.offset-stopped) < 1 && sample.isEmpty)
            click("单字")
            precondition(extended && singlesOnly && menuTerms.allSatisfy { $0.text.count == 1 })
            let pan = menuPan!
            pan.move(to:99999)
            let last = menuTerms.last!
            let cell = menuRows!.subviews.compactMap { $0 as? Key }.first { $0.main == last.text }!
            let target = pan.convert(NSPoint(x:cell.bounds.midX,y:cell.bounds.midY),from:cell)
            precondition(pan.bounds.contains(target) && target.y < 212)
            tap(pan,target)
            precondition(sample == last.text && !extended && !active)
            click("清空")
        }
        zoom = 100; applyAppearance()
        for digit in "64426" { click(String(digit)) }
        click("展开候选")
        let rail = railPan!
        let ni = reader!.documentView!.subviews.compactMap { $0 as? Key }.first { $0.main == "ni" }!
        tap(rail,rail.convert(NSPoint(x:30,y:25),from:ni))
        precondition(extended && composer.fixed == ["ni"] && menuPan!.offset == 0)
        click("单字")
        precondition(!menuTerms.isEmpty && menuTerms.allSatisfy { $0.text.count == 1 })
        click("词频")
        precondition(!singlesOnly && highlighted?.text == "你好")
        let back = NSPoint(x:backspace.frame.midX,y:backspace.frame.midY)
        precondition(hitTest(convert(back,to:superview)) === backspace)
        click("退格"); precondition(extended && composer.fixed.isEmpty)
        click("退格"); precondition(extended && composer.code == "6442")
        click("收起候选"); click("重输")
        click("键盘选择"); click("全键盘拼音")
        for c in "nihao" { click(String(c)) }
        click("展开候选")
        let first = NSPoint(x:31,y:26)
        tap(menuPan!,first)
        precondition(!extended && sample == "你好" && !active)
        click("清空"); click("键盘选择"); click("九宫格拼音")
        print("Touch scrolling, rail, single characters, final row, deletion and full pinyin PASS")
    }
    func testClicks() {
        testScrollingMenu()
        testDragHandle()
        commit("甲👩‍💻乙")
        horizontal("空格",[-32])
        commit("丙")
        precondition(sample == "甲👩‍💻丙乙")
        click("退格"); click("退格")
        precondition(sample == "甲乙")
        horizontal("4",[36])
        commit("末"); precondition(sample == "甲乙末")
        update(); click("清空")
        shot("idle")
        click("中英切换"); click("a"); click("回车")
        precondition(sample == "a" && firstEnglishChoice == nil)
        click("回车"); click("b")
        precondition(sample == "a\nb" && !Keyboard.shared.collapsed)
        click("退格"); click("退格"); click("退格"); click("中英切换")
        precondition(sample.isEmpty)
        click("符号"); click("数学"); click("π"); click("退格"); click("返回")
        precondition(sample.isEmpty)
        for d in "64426" { click(String(d)) }
        shot("active")
        click("展开候选"); shot("expanded")
        click("收起候选"); click("你好")
        precondition(sample == "你好")
        click("，")
        for d in "94664486" { click(String(d)) }
        click("空格"); click("符号"); click("！"); click("返回")
        precondition(sample == "你好，中国！")
        shot("done")
        click("退格"); click("123"); click("0"); click("拼音")
        precondition(sample == "你好，中国0")
        click("6"); click("4"); click("mi")
        precondition(composer.filter == "mi")
        click("mi"); precondition(composer.filter == nil)
        click("重输")
        precondition(composer.code.isEmpty)
        for d in "64426" { click(String(d)) }
        click("你好"); shot("prediction"); click("吗")
        precondition(sample.hasSuffix("你好吗"))
        click("键盘选择"); click("键盘管理"); shot("settings"); click("缩小"); click("降低")
        precondition(zoom == 90 && opacity == 90)
        precondition(abs((window?.frame.width ?? 0) - 410) <= 1)
        click("还原大小与透明度"); click("完成")
        click("收起")
        precondition(Keyboard.shared.panel.frame.width == 54)
        Keyboard.shared.expand()
        precondition(window?.frame.width == 456)
        click("中英切换"); click("大写"); click("A"); click("b"); click("中英切换")
        click("表情"); click("😀"); click("最近使用"); precondition(recent.first == "😀"); click("返回键盘")
        precondition(sample.hasSuffix("Ab😀"))
        click("切换繁体")
        precondition(displayWord("中国") == "中國")
        click("切回简体")
        for d in "64426" { click(String(d)) }
        click("1"); precondition(composer.breaks.contains(5)); click("退格")
        candidateScroll?.move(to:500)
        precondition((candidateScroll?.contentView.bounds.minX ?? 0) > 0)
        click("展开候选"); precondition(extended)
        menuPan!.move(to:212)
        let visible = highlighted!.text
        space()
        precondition(sample.hasSuffix(visible))
        reset()
        for digit in "64426" { click(String(digit)) }
        // The previous page selection may have promoted a different reading.
        click("ni"); click("hao")
        precondition(highlighted?.reading == "ni hao")
        click("改写hao"); click("6"); click("取消编辑")
        precondition(composer.code == "64426")
        click("改写hao")
        for digit in "636" { click(String(digit)) }
        click("们")
        precondition(composer.terms.first?.text == "你们")
        reset()
        let prior = sample
        click("退格"); click("退格")
        precondition(sample == String(prior.dropLast(2)))
        let beforeHold = sample
        backspace.beginHold()
        precondition(backspace.isHeld && backspace.window === window)
        backspace.stop()
        precondition(!backspace.isHeld && sample == String(beforeHold.dropLast()))
        click("6"); click("4")
        backspace.beginHold()
        precondition(composer.code == "6" && backspace.isHeld)
        reset()
        precondition(!backspace.isHeld)
        for d in "6442694664486" { composer.digit(String(d)) }
        update()
        let priorCode = composer.code
        backspace.beginHold()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.65))
        backspace.stop()
        let remaining = composer.code
        precondition(!remaining.isEmpty && remaining.count < priorCode.count - 1)
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.25))
        precondition(composer.code == remaining)
        print("Backspace PASS",priorCode,"->",remaining)
        print("UI PASS")
    }
}
#endif

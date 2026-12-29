import AppKit

// IMK can keep a client active across an entire window. A zero-length
// selection is a caret, while NSNotFound means the client has no target.
// Inspect only the range, never the text around the insertion point.
final class EditorFocus {
    private let isFrontmost:()->Bool
    private let selection:()->NSRange?
    private let update:(Bool)->Void
    private var timer:Timer?
    private var running = false
    private var visible = false
    private var checking = false
    private var missing = false

    init(isFrontmost:@escaping ()->Bool, selection:@escaping ()->NSRange?, update:@escaping (Bool)->Void) {
        self.isFrontmost = isFrontmost
        self.selection = selection
        self.update = update
    }
    func start() {
        running = true
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(activated(_:)),
            name:NSWorkspace.didActivateApplicationNotification,object:nil)
        // Let activateServer return before asking the client for its range.
        schedule(0.01)
    }
    func stop() {
        running = false
        timer?.invalidate()
        timer = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
    @objc private func activated(_ notification:Notification) { schedule(0.01) }
    private func schedule(_ delay:TimeInterval) {
        guard running else { return }
        timer?.invalidate()
        let next = Timer(timeInterval:delay,repeats:false) { [weak self] _ in self?.refresh() }
        next.tolerance = min(0.02,delay/5)
        timer = next
        RunLoop.main.add(next,forMode:.common)
    }
    private func refresh() {
        guard running, !checking else { return }
        checking = true
        defer { checking = false }
        let front = isFrontmost()
        let range = front ? selection() : nil
        // The client call above can re-enter IMK and end this session.
        guard running else { return }
        let hasCaret = range.map { $0.location != NSNotFound && $0.location >= 0 } ?? false
        // A selection may vanish for one frame during a committed edit.
        if front && visible && !hasCaret && !missing {
            missing = true
            schedule(0.055)
            return
        }
        missing = false
        if visible != hasCaret {
            visible = hasCaret
            update(visible)
        }
        schedule(front ? 0.125 : 0.6)
    }
}

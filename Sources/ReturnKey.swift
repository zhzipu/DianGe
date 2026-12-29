import AppKit

enum ReturnKey {
    enum Result { case sent, needsAccess, unavailable }
    enum Stroke:CGKeyCode { case enter = 36, backspace = 51, left = 123, right = 124 }

    // All editors receive the same physical key pair. The window server
    // translates navigation and deletion for the focused text control.
    static func events(_ stroke:Stroke = .enter) -> (CGEvent,CGEvent)? {
        guard let down = CGEvent(keyboardEventSource:nil,virtualKey:stroke.rawValue,keyDown:true),
              let up = CGEvent(keyboardEventSource:nil,virtualKey:stroke.rawValue,keyDown:false) else { return nil }
        if stroke == .enter {
            var character:UniChar = 13
            down.keyboardSetUnicodeString(stringLength:1,unicodeString:&character)
            up.keyboardSetUnicodeString(stringLength:1,unicodeString:&character)
        }
        down.flags = []
        up.flags = []
        return (down,up)
    }

    // Never replay a press after permission or focus changes.
    static func send(to bundle:String, stroke:Stroke = .enter, count:Int = 1) -> Result {
        guard !bundle.isEmpty, count > 0,
              let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == bundle, app.processIdentifier != getpid() else { return .unavailable }
        guard CGPreflightPostEventAccess() else { return .needsAccess }
        for _ in 0..<count {
            guard let (down,up) = events(stroke), app.isActive, !app.isTerminated else { return .unavailable }
            down.postToPid(app.processIdentifier)
            up.postToPid(app.processIdentifier)
        }
        return .sent
    }
}

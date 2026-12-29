import AppKit

// Horizontal trackpad gestures stay native. A plain wheel pans the same row.
final class Strip: NSScrollView {
    override func scrollWheel(with event:NSEvent) {
        if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 24)
            move(to:contentView.bounds.minX-delta)
        } else { super.scrollWheel(with:event) }
    }
    func move(to x:CGFloat) {
        let end = max(0,(documentView?.frame.width ?? 0)-contentSize.width)
        contentView.scroll(to:NSPoint(x:max(0,min(end,x)),y:0))
        reflectScrolledClipView(contentView)
    }
}

// Create only the keys close to the viewport, even for thousands of emoji.
final class Columns:NSView {
    override var isFlipped: Bool { true }
    private let edges:[CGFloat]
    private let make:(Int,CGFloat)->[NSView]
    private var mounted = [Int:[NSView]]()
    init(widths:[CGFloat],height:CGFloat,make:@escaping(Int,CGFloat)->[NSView]) {
        var offsets:[CGFloat] = [0]
        for width in widths { offsets.append(offsets.last!+width) }
        self.edges = offsets; self.make = make
        super.init(frame:NSRect(x:0,y:0,width:offsets.last!,height:height))
    }
    required init?(coder:NSCoder) { fatalError() }
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        NotificationCenter.default.removeObserver(self)
        guard let clip = superview as? NSClipView else { return }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self,selector:#selector(refresh),name:NSView.boundsDidChangeNotification,object:clip)
        refresh()
    }
    @objc func refresh() {
        guard let rect = superview?.bounds else { return }
        let area = rect.insetBy(dx:-90,dy:0)
        for i in mounted.keys where edges[i+1] < area.minX || edges[i] > area.maxX {
            mounted.removeValue(forKey:i)?.forEach { $0.removeFromSuperview() }
        }
        for i in 0..<(edges.count-1) where edges[i+1] >= area.minX && edges[i] <= area.maxX && mounted[i] == nil {
            let views = make(i,edges[i])
            mounted[i] = views
            views.forEach { addSubview($0) }
        }
    }
}

// The menu keeps row geometry for the full list and mounts only visible keys.
final class CandidateRows:NSView {
    override var isFlipped:Bool { true }
    static let height:CGFloat = 53
    private var rows = [[(index:Int,span:Int)]]()
    private var mounted = [Int:[NSView]]()
    private let make:(Int,NSRect)->NSView

    init(terms:[Term],width:CGFloat,make:@escaping(Int,NSRect)->NSView) {
        self.make = make
        var used = 5
        for (i,term) in terms.enumerated() {
            let span = min(5,(term.text.count+1)/2)
            if used+span > 5 { rows.append([]); used = 0 }
            rows[rows.count-1].append((i,span))
            used += span
        }
        // Let the last row scroll completely above the floating backspace.
        let h = CGFloat(max(5,rows.count+1))*Self.height
        super.init(frame:NSRect(x:0,y:0,width:width,height:h))
    }
    required init?(coder:NSCoder) { fatalError() }
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        NotificationCenter.default.removeObserver(self)
        guard let clip = superview as? NSClipView else { return }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self,selector:#selector(refresh),name:NSView.boundsDidChangeNotification,object:clip)
        refresh()
    }
    var firstVisible:Int {
        let index = Int(ceil((superview?.bounds.minY ?? 0)/Self.height))
        return rows.indices.contains(index) ? rows[index][0].index : 0
    }
    @objc func refresh() {
        guard let clip = superview else { return }
        let first = max(0,Int(clip.bounds.minY/Self.height)-1)
        let end = min(rows.count,Int(ceil(clip.bounds.maxY/Self.height))+1)
        for i in mounted.keys where i < first || i >= end {
            mounted.removeValue(forKey:i)?.forEach { $0.removeFromSuperview() }
        }
        guard first < end else { return }
        for i in first..<end where mounted[i] == nil {
            let slots = i == rows.count-1 ? 5 : rows[i].reduce(0) { $0+$1.span }
            let unit = bounds.width/CGFloat(slots)
            var x:CGFloat = 0
            let views = rows[i].map { item -> NSView in
                let w = unit*CGFloat(item.span)
                let rect = NSRect(x:x,y:CGFloat(i)*Self.height,width:w,height:Self.height)
                x += w
                return make(item.index,rect.insetBy(dx:2,dy:3))
            }
            mounted[i] = views
            views.forEach { addSubview($0) }
        }
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.white.withAlphaComponent(0.11).setFill()
        for i in 0...rows.count {
            let y = CGFloat(i)*Self.height
            if y >= dirtyRect.minY && y <= dirtyRect.maxY {
                NSRect(x:0,y:y,width:bounds.width,height:0.5).fill()
            }
        }
    }
}

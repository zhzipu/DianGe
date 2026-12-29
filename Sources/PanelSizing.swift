import AppKit

// Store a custom size in macOS points. Fitting to a smaller display must
// never overwrite the user's preference for their larger display.
struct PanelSizing {
    let base: NSSize
    let defaults: UserDefaults

    var zoom: Int {
        get { min(140, max(70, defaults.object(forKey:"Zoom") as? Int ?? 100)) }
        nonmutating set {
            defaults.set(min(140,max(70,newValue)),forKey:"Zoom")
            defaults.removeObject(forKey:"PanelDimensions")
        }
    }

    var custom: NSSize? {
        get {
            guard let values = defaults.array(forKey:"PanelDimensions") as? [Int],
                  values.count == 2, values.allSatisfy({ $0 > 0 }) else { return nil }
            return NSSize(width:values[0],height:values[1])
        }
        nonmutating set {
            guard let size = newValue else { defaults.removeObject(forKey:"PanelDimensions"); return }
            defaults.set([Int(size.width),Int(size.height)],forKey:"PanelDimensions")
        }
    }

    func scaled(_ factor:CGFloat) -> NSSize {
        NSSize(width:round(base.width*factor),height:round(base.height*factor))
    }

    func fitted(to room:NSSize) -> NSSize {
        if let custom {
            let minimum = scaled(0.7)
            return NSSize(width:min(floor(room.width),max(minimum.width,custom.width)),
                          height:min(floor(room.height),max(minimum.height,custom.height)))
        }
        return scaled(min(CGFloat(zoom)/100,room.width/base.width,room.height/base.height))
    }

    func step(_ direction:Int, in room:NSSize) -> NSSize {
        let size = fitted(to:room)
        let minimum = scaled(0.7)
        let k = direction > 0 ? min(1.1,room.width/size.width,room.height/size.height)
                              : max(0.9,minimum.width/size.width,minimum.height/size.height)
        return NSSize(width:round(size.width*k),height:round(size.height*k))
    }
}

// Keep incomplete input out of the user's defaults and the client app.
struct SizeDraft {
    var values:[String]
    var axis = 0
    var replacing = true

    init(_ size:NSSize) { values = [String(Int(size.width)),String(Int(size.height))] }

    mutating func select(_ i:Int) { axis = i; replacing = true }
    mutating func enter(_ key:String) {
        switch key {
        case "清空": values[axis] = ""
        case "删除一位": values[axis] = String(values[axis].dropLast())
        default:
            if replacing || values[axis] == "0" { values[axis] = "" }
            if values[axis].count < 5 { values[axis] += key }
        }
        replacing = false
    }
    var size:NSSize { NSSize(width:Int(values[0]) ?? 0,height:Int(values[1]) ?? 0) }
}

// SPDX-FileCopyrightText: 2026 zhzipu
// SPDX-License-Identifier: MIT OR Apache-2.0
import Carbon
import Foundation

let id = "local.inputmethod.DianGe"
func property(_ s:TISInputSource, _ key:CFString) -> AnyObject? {
    guard let p = TISGetInputSourceProperty(s,key) else { return nil }
    return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
}
func identifier(_ s:TISInputSource) -> String { property(s,kTISPropertyInputSourceID) as? String ?? "" }
func source(_ name:String) -> TISInputSource? {
    let filter = [kTISPropertyInputSourceID as String:name] as CFDictionary
    return (TISCreateInputSourceList(filter,true)?.takeRetainedValue() as? [TISInputSource])?.first
}
func report(_ action:String,_ status:OSStatus) {
    print(action,status)
    if status != noErr { exit(1) }
}
let args = CommandLine.arguments
let cmd = args.dropFirst().first ?? "status"
if cmd == "enable" {
    let path = NSHomeDirectory() + "/Library/Input Methods/点格九键.app"
    guard Bundle(path:path)?.bundleIdentifier == id else { exit(2) }
    report("注册点格九键", TISRegisterInputSource(URL(fileURLWithPath:path) as CFURL))
    guard let s = source(id) else { exit(3) }
    if property(s,kTISPropertyInputSourceIsEnabled) as? Bool != true {
        report("请求启用点格九键", TISEnableInputSource(s))
        for _ in 0..<25 {
            RunLoop.current.run(until:Date().addingTimeInterval(0.2))
            if let fresh = source(id),property(fresh,kTISPropertyInputSourceIsEnabled) as? Bool == true { break }
        }
    }
}
if cmd == "current" { print(identifier(TISCopyCurrentKeyboardInputSource().takeRetainedValue())); exit(0) }
if cmd == "select" {
    guard args.count == 3, let s = source(args[2]) else { exit(4) }
    report("切换输入法", TISSelectInputSource(s))
}
let current = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
print("当前输入法",identifier(current))
if let s = source(id) {
    for key in [kTISPropertyLocalizedName,kTISPropertyInputSourceIsEnabled,kTISPropertyInputSourceIsSelectCapable,kTISPropertyInputSourceIsSelected] {
        print(key!,property(s,key!) ?? "?" as NSString)
    }
    if cmd == "enable", property(s,kTISPropertyInputSourceIsEnabled) as? Bool != true { exit(5) }
} else { print("尚未注册") }

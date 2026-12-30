// SPDX-FileCopyrightText: 2026 zhzipu
// SPDX-License-Identifier: MIT OR Apache-2.0
import AppKit
let output = URL(fileURLWithPath:".build/Pad.iconset")
try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = size * scale
        let pixels = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:pixels)
        let a = CGAffineTransform(scaleX:CGFloat(n)/100,y:CGFloat(n)/100)
        NSGraphicsContext.current!.cgContext.concatenate(a)
        let shape = NSBezierPath(roundedRect:NSRect(x:8,y:8,width:84,height:84),xRadius:20,yRadius:20)
        NSGradient(starting:NSColor(srgbRed:0.27,green:0.18,blue:0.79,alpha:1),ending:NSColor(srgbRed:0.51,green:0.43,blue:1,alpha:1))!.draw(in:shape,angle:80)
        for i in 0..<9 {
            (i == 4 ? NSColor(srgbRed:0.65,green:1,blue:0.79,alpha:1) : .white).setFill()
            NSBezierPath(roundedRect:NSRect(x:24+(i%3)*19,y:24+(i/3)*19,width:14,height:14),xRadius:5,yRadius:5).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let path = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try pixels.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(path))
    }
}

// The input menu lays out icons in points. Keep a 16 pt vector canvas
// independent of the app's full-colour 32 px Finder representation.
let menuURL = URL(fileURLWithPath:".build/DianGeMenuTemplate.pdf")
var box = CGRect(x:0,y:0,width:16,height:16)
let menu = CGContext(menuURL as CFURL,mediaBox:&box,nil)!
menu.beginPDFPage(nil)
menu.setFillColor(gray:0,alpha:1)
for row in 0..<3 {
    for column in 0..<3 {
        let rect = CGRect(x:column*5+1,y:row*5+1,width:4,height:4)
        menu.addPath(CGPath(roundedRect:rect,cornerWidth:1.15,cornerHeight:1.15,transform:nil))
        menu.fillPath()
    }
}
menu.endPDFPage()
menu.closePDF()
precondition(NSImage(contentsOf:menuURL)?.size == NSSize(width:16,height:16))

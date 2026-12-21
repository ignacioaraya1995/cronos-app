import AppKit
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let t = NSAffineTransform()
        t.scale(by:CGFloat(n)/1024); t.concat()
        let base = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:185,yRadius:185)
        NSGradient(starting:NSColor(red:0.12,green:0.22,blue:0.40,alpha:1),ending:NSColor(red:0.025,green:0.05,blue:0.14,alpha:1))!.draw(in:base,angle:-65)
        let ring = NSBezierPath()
        ring.appendArc(withCenter:NSPoint(x:512,y:512),radius:252,startAngle:44,endAngle:316)
        ring.lineWidth=78; ring.lineCapStyle = .round
        NSColor(red:0.25,green:0.91,blue:0.85,alpha:1).setStroke()
        ring.stroke()
        let hand = NSBezierPath()
        hand.move(to:NSPoint(x:512,y:652));hand.line(to:NSPoint(x:512,y:512));hand.line(to:NSPoint(x:648,y:450))
        hand.lineWidth=56; hand.lineJoinStyle = .round; hand.lineCapStyle = .round
        NSColor.white.setStroke();hand.stroke()
        NSColor.systemOrange.setFill()
        NSBezierPath(ovalIn:NSRect(x:718,y:466,width:92,height:92)).fill()
        let suffix = scale == 2 ? "@2x" : ""
        try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/Cronos.iconset/icon_\(size)x\(size)\(suffix).png"))
    }
}

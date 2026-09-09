import Cocoa
let icon = NSImage(size: NSSize(width:1024,height:1024))
icon.lockFocus()
let tile=NSBezierPath(roundedRect:NSRect(x:72,y:72,width:880,height:880),xRadius:195,yRadius:195)
NSGradient(colors:[NSColor(calibratedRed:0.02,green:0.12,blue:0.2,alpha:1),NSColor(calibratedRed:0.02,green:0.3,blue:0.4,alpha:1)])!.draw(in:tile,angle:65)
let line=NSBezierPath(); line.move(to:NSPoint(x:220,y:470)); line.line(to:NSPoint(x:350,y:470));line.line(to:NSPoint(x:430,y:670));line.line(to:NSPoint(x:540,y:330));line.line(to:NSPoint(x:635,y:550));line.line(to:NSPoint(x:690,y:470));line.line(to:NSPoint(x:805,y:470));line.lineWidth=52;line.lineCapStyle = .round;line.lineJoinStyle = .round
NSColor(calibratedRed:0.38,green:1,blue:0.88,alpha:1).setStroke();line.stroke();icon.unlockFocus()
let bitmap=NSBitmapImageRep(data:icon.tiffRepresentation!)!;try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))

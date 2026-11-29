import Cocoa
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let size = 1024
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(red:r/255,green:g/255,blue:b/255,alpha:1) }
let gradient = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[color(255,244,248),color(245,200,220)] as CFArray,locations:nil)!
ctx.drawLinearGradient(gradient,start:CGPoint(x:0,y:1024),end:CGPoint(x:1024,y:0),options:[])
ctx.setFillColor(CGColor(red:1,green:1,blue:1,alpha:0.60))
ctx.fillEllipse(in:CGRect(x:160,y:160,width:704,height:704))
ctx.setStrokeColor(color(224,157,183));ctx.setLineWidth(3)
ctx.strokeEllipse(in:CGRect(x:125,y:125,width:774,height:774))
func flower(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ rotation:CGFloat) {
 ctx.saveGState();ctx.translateBy(x:x,y:y);ctx.rotate(by:rotation)
 for i in 0..<5 {
  ctx.saveGState();ctx.rotate(by:CGFloat(i)*CGFloat.pi*2/5)
  let p=CGMutablePath();p.move(to:.zero)
  p.addCurve(to:CGPoint(x:-r*0.15,y:r),control1:CGPoint(x:-r*0.72,y:r*0.42),control2:CGPoint(x:-r*0.52,y:r*1.12))
  p.addLine(to:CGPoint(x:0,y:r*0.83));p.addLine(to:CGPoint(x:r*0.15,y:r))
  p.addCurve(to:.zero,control1:CGPoint(x:r*0.52,y:r*1.12),control2:CGPoint(x:r*0.72,y:r*0.42))
  ctx.addPath(p);ctx.setFillColor(color(239,139+CGFloat(i)*5,177+CGFloat(i)*4));ctx.fillPath()
  ctx.restoreGState()
 }
 ctx.setFillColor(color(255,244,225));ctx.fillEllipse(in:CGRect(x:-r*0.14,y:-r*0.14,width:r*0.28,height:r*0.28))
 ctx.setFillColor(color(183,65,114))
 for i in 0..<5 {let a=CGFloat(i)*CGFloat.pi*2/5;ctx.fillEllipse(in:CGRect(x:cos(a)*r*0.2-6,y:sin(a)*r*0.2-6,width:12,height:12))}
 ctx.restoreGState()
}
flower(512,512,254,0.15);flower(790,795,64,0.4)
let image=NSBitmapImageRep(cgImage:ctx.makeImage()!)
try image.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("Sakura-1024.png"))

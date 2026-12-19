import SwiftUI

/// Native board drawing. Proportions follow Android BoardMaterials.kt so both apps share one look:
/// textured wooden frame, sand cells, three-layer roads, striped rails with feet, fence with six
/// openings and raised letter signs with a green start and checkered finish.
func ink(_ hex:String)->Color {let c=RGB(hex:hex);return Color(red:c.r,green:c.g,blue:c.b)}
let forest=ink(Design.forest),paper=ink(Design.paper),saddle=ink(Design.saddle)
func numberFill(_ id:Int)->Color {ink(Design.numberFace(id))}
func numberInk(_ id:Int)->Color {Design.numberInkIsDark(id) ? .black:.white}

/// Textures resolved once per Canvas pass from the shared, downsampled cache.
struct BoardTextures {
 let wood:GraphicsContext.ResolvedImage?;let sand:GraphicsContext.ResolvedImage?
 init(_ c:GraphicsContext){
  wood=ArtLibrary.shared.image(ArtLibrary.wood).map{c.resolve(Image(decorative:$0,scale:1))}
  sand=ArtLibrary.shared.image(ArtLibrary.sand).map{c.resolve(Image(decorative:$0,scale:1))}
 }
}
private func rounded(_ r:CGRect,_ radius:CGFloat)->Path {Path(roundedRect:r,cornerRadius:radius)}
private func texture(_ c:GraphicsContext,_ image:GraphicsContext.ResolvedImage?,_ rect:CGRect,_ radius:CGFloat){
 guard let image else{return};var g=c;g.clip(to:rounded(rect,radius));g.draw(image,in:rect)
}
private func vertical(_ colors:[Color],_ r:CGRect)->GraphicsContext.Shading {.linearGradient(Gradient(colors:colors),startPoint:CGPoint(x:r.midX,y:r.minY),endPoint:CGPoint(x:r.midX,y:r.maxY))}
private func line(_ c:GraphicsContext,_ a:CGPoint,_ b:CGPoint,_ color:Color,_ width:CGFloat,_ cap:CGLineCap = .butt){var p=Path();p.move(to:a);p.addLine(to:b);c.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:cap))}

func drawTile(_ c:GraphicsContext,_ data:GameData,_ p:Placement,_ u:CGFloat,_ origin:CGPoint,_ tex:BoardTextures,selected:Bool=false,number:Bool=false,numberAvoid:[CGRect]=[],minimumNumberFont:Double=0,numberBounds:CGRect?=nil,flatRail:Bool=true){
 guard u>0 && u.isFinite else{return}
 let(w,h)=data.dimensions(p.r),top=CGPoint(x:origin.x+CGFloat(p.x)*u,y:origin.y+CGFloat(p.y)*u)
 let face=CGRect(x:top.x+u*0.025,y:top.y+u*0.025,width:CGFloat(w)*u-u*0.05,height:CGFloat(h)*u-u*0.055),radius=u*0.07
 c.fill(rounded(face.offsetBy(dx:0,dy:u*0.045),radius),with:.color(ink("#80603f").opacity(0.26)))
 c.fill(rounded(face,radius),with:.color(ink("#a87943")))
 texture(c,tex.wood,face,radius)
 c.fill(rounded(face,radius),with:vertical([.white.opacity(0.25),.clear,ink("#95633e").opacity(0.12)],face))
 let piece=data.pieces.first{$0.id==p.id}!
 let roads=piece.paths.map{road in var path=Path();for(i,pt)in road.samples.enumerated(){let q=data.rotate(pt,p.r),point=CGPoint(x:top.x+q[0]*u,y:top.y+q[1]*u);if i==0{path.move(to:point)}else{path.addLine(to:point)}};return path}
 var clipped=c;clipped.clip(to:rounded(face,radius))
 for r in roads{clipped.stroke(r,with:.color(ink("#b99261").opacity(0.45)),lineWidth:u*0.64)}
 for r in roads{clipped.stroke(r,with:.color(ink("#f8e5be")),lineWidth:u*0.59)}
 for r in roads{clipped.stroke(r,with:.linearGradient(Gradient(colors:[ink("#fff3d8"),ink("#f5dfb6"),ink("#ffefd0")]),startPoint:top,endPoint:CGPoint(x:top.x+CGFloat(w)*u,y:top.y+CGFloat(h)*u)),lineWidth:u*0.55)}
 c.stroke(rounded(face,radius),with:.color(ink("#b07e48")),lineWidth:u*0.014)
 c.stroke(rounded(face.insetBy(dx:u*0.025,dy:u*0.025),radius*0.85),with:.color(ink("#fff1ce").opacity(0.76)),lineWidth:u*0.017)
 // Striped rail with two feet, rotated with the tile.
 if flatRail {
 let g=piece.gate,q=data.rotate([g[0]/100,g[1]/100],p.r)
 var rail=c;rail.translateBy(x:top.x+q[0]*u,y:top.y+q[1]*u);rail.rotate(by:.degrees(g[2]+Double(p.r*90)))
 rail.fill(rounded(CGRect(x:-u*0.035,y:-u*0.31,width:u*0.13,height:u*0.69),u*0.02),with:.color(ink("#765135").opacity(0.24)))
 line(rail,CGPoint(x:0,y:-u*0.29),CGPoint(x:0,y:u*0.29),ink(piece.color),u*0.075)
 for i in stride(from:1,through:5,by:2){let y = -0.29+0.58*Double(i)/7;line(rail,CGPoint(x:0,y:y*u),CGPoint(x:0,y:(y+0.58/7)*u),ink("#fffaf0"),u*0.076)}
 line(rail,CGPoint(x:-u*0.018,y:-u*0.27),CGPoint(x:-u*0.018,y:u*0.27),.white.opacity(0.38),u*0.013)
 for sign in [-1.0,1.0]{
  let foot=CGPoint(x:-u*0.095,y:sign*u*0.3-u*0.045)
  rail.fill(rounded(CGRect(x:foot.x+u*0.025,y:foot.y+u*0.035,width:u*0.19,height:u*0.10),u*0.025),with:.color(ink("#5b3a27").opacity(0.18)))
  rail.fill(rounded(CGRect(x:foot.x,y:foot.y,width:u*0.19,height:u*0.10),u*0.025),with:.color(ink(piece.color)))
  rail.fill(rounded(CGRect(x:foot.x+u*0.018,y:foot.y+u*0.009,width:u*0.15,height:u*0.022),u*0.01),with:.color(.white.opacity(0.25)))
 }
 }
 if selected{
  let ring=face.insetBy(dx:-u*0.012,dy:-u*0.012)
  c.stroke(rounded(ring,radius),with:.color(ink("#ffefbd")),lineWidth:u*0.05)
  c.stroke(rounded(ring,radius),with:.color(forest),lineWidth:u*0.027)
 }
 if number{
  let label=roadNumberLayout(data,p,avoiding:numberAvoid,minimumFont:minimumNumberFont/Double(u),available:numberBounds)
  let center=CGPoint(x:top.x+label.center[0]*u,y:top.y+label.center[1]*u)
  let rect=CGRect(x:center.x-label.width*u/2,y:center.y-label.height*u/2,width:label.width*u,height:label.height*u)
  c.fill(rounded(rect,label.height*u*0.20),with:.color(ink(Design.roadNumberFace)))
  c.stroke(rounded(rect,label.height*u*0.20),with:.color(ink("#b89665").opacity(0.48)),lineWidth:max(0.6,u*0.006))
  let accentY=center.y+label.height*u*0.35
  line(c,CGPoint(x:center.x-label.width*u*0.24,y:accentY),CGPoint(x:center.x+label.width*u*0.24,y:accentY),ink(piece.color),label.height*u*0.065,.round)
  c.draw(Text("\(p.id)").font(.system(size:label.font*u,weight:.bold)).foregroundColor(ink(Design.roadNumberInk)),at:CGPoint(x:center.x,y:center.y-label.height*u*0.08))
 }
}

/// Static board layer; the drag preview and horse are separate layers so moving a finger
/// does not redraw textures.
func drawBoard(_ c:GraphicsContext,_ size:CGSize,_ data:GameData,placed:[Placement],selected:Int?,start:String,finish:String,running:Bool){
 let u=size.width/5.7,origin=CGPoint(x:u*0.35,y:u*0.35),tex=BoardTextures(c)
 let outer=CGRect(x:u*0.025,y:u*0.025,width:size.width-u*0.05,height:size.height-u*0.065),rad=u*0.28
 c.fill(rounded(outer.offsetBy(dx:0,dy:u*0.17),rad),with:.color(ink("#76512e")))
 c.fill(rounded(outer.offsetBy(dx:0,dy:u*0.10),rad),with:.color(ink("#bc8850")))
 c.fill(rounded(outer,rad),with:.color(ink("#b98a55")))
 texture(c,tex.wood,outer,rad)
 c.fill(rounded(outer,rad),with:vertical([ink("#ffe1ad").opacity(0.35),.clear,ink("#a16c35").opacity(0.16)],outer))
 c.stroke(rounded(outer,rad),with:.color(ink("#c08d52")),lineWidth:u*0.025)
 c.stroke(rounded(outer.insetBy(dx:u*0.04,dy:u*0.04),rad*0.88),with:.color(ink("#fff0cc")),lineWidth:u*0.035)
 c.stroke(rounded(outer.insetBy(dx:u*0.10,dy:u*0.10),rad*0.74),with:.color(ink("#b57e41")),lineWidth:u*0.018)
 let inset=CGRect(x:origin.x-u*0.025,y:origin.y-u*0.025,width:5.05*u,height:4.05*u)
 c.fill(rounded(inset,u*0.14),with:.color(ink("#a37845")))
 for y in 0..<4{for x in 0..<5{
  let cell=CGRect(x:origin.x+CGFloat(x)*u+u*0.018,y:origin.y+CGFloat(y)*u+u*0.018,width:u*0.964,height:u*0.964)
  c.fill(rounded(cell,u*0.13),with:.color(ink("#d8b27c")))
  texture(c,tex.sand,cell,u*0.13)
  c.stroke(rounded(cell,u*0.13),with:.color(ink("#8f693d").opacity(0.20)),lineWidth:u*0.02)
  c.fill(rounded(cell,u*0.13),with:vertical([.white.opacity(0.14),.clear,ink("#8c5d31").opacity(0.10)],cell))
 }}
 c.stroke(rounded(inset,u*0.14),with:.color(ink("#f9e2b2")),lineWidth:u*0.028)
 for p in placed{
  var avoid=data.coveredBy(p,placed).map{o in let(w,h)=data.dimensions(o.r);return CGRect(x:o.x-p.x,y:o.y-p.y,width:w,height:h)}
  if !data.beneath(p,placed).isEmpty,let q=data.stackMarker(p,placed){avoid.append(CGRect(x:q[0]-Double(p.x)-0.80,y:q[1]-Double(p.y)-0.16,width:0.80,height:0.31))}
  // Keep the number clear of the projected crossbar as well as its footprint.
  if let g=data.pieces.first(where:{$0.id==p.id})?.gate{
   let q=data.rotate([g[0]/100,g[1]/100],p.r)
   let angle=(g[2]+Double(p.r*90))*Double.pi/180
   let dx=abs(sin(angle))*0.30+0.035,dy=abs(cos(angle))*0.30+0.035
   avoid.append(CGRect(x:q[0]-dx,y:q[1]-dy-0.32,width:2*dx,height:2*dy+0.32))
  }
  drawTile(c,data,p,u,origin,tex,selected:selected==p.id,number:!running,numberAvoid:avoid,flatRail:false)
 }
 // Only exposed top faces get a stack badge. Fully covered pieces stay reachable in the rack.
 for p in placed{
  let below=data.beneath(p,placed).count
  guard below>0,let pt=data.stackMarker(p,placed) else{continue}
  let right=CGPoint(x:origin.x+pt[0]*u,y:origin.y+pt[1]*u),rect=CGRect(x:right.x-u*0.80,y:right.y-u*0.16,width:u*0.80,height:u*0.31)
  c.fill(rounded(rect,u*0.08),with:.color(ink("#fff3d8")));c.stroke(rounded(rect,u*0.08),with:.color(ink("#b47a2d")),lineWidth:u*0.012)
  for i in 0..<2{c.stroke(rounded(CGRect(x:rect.minX+u*0.09+CGFloat(i)*u*0.025,y:rect.minY+u*0.09-CGFloat(i)*u*0.035,width:u*0.14,height:u*0.10),u*0.02),with:.color(ink("#a96b1e")),lineWidth:u*0.016)}
  c.draw(Text("叠 \(below+1)").font(.system(size:u*0.17,weight:.bold)).foregroundColor(ink("#925b1c")),at:CGPoint(x:rect.minX+u*0.49,y:rect.midY))
 }
 for(name,p)in data.gates where name==start {drawEntryArrow(c,p,u)}
}

private func drawEntryArrow(_ c:GraphicsContext,_ p:[Double],_ u:CGFloat){
 let pt=entryCenter(p),v=entryOutward(p),center=CGPoint(x:pt[0]*u,y:pt[1]*u)
 func point(_ along:Double,_ across:Double)->CGPoint {CGPoint(x:center.x+v[0]*u*along-v[1]*u*across,y:center.y+v[1]*u*along+v[0]*u*across)}
 var arrow=Path();arrow.addLines([point(0.20,0),point(0.34,0.105),point(0.34,0.045),point(0.46,0.045),point(0.46,-0.045),point(0.34,-0.045),point(0.34,-0.105)]);arrow.closeSubpath()
 c.stroke(arrow,with:.color(paper),style:StrokeStyle(lineWidth:u*0.045,lineJoin:.round));c.fill(arrow,with:.color(forest))
}

/// Shadow plus the trimmed eight-direction sprite, fitted to the Android 0.72×0.68 cell box.
func drawHorse(_ c:GraphicsContext,_ body:CGPoint,_ heading:HorseHeading,_ u:CGFloat,jump:CGFloat){
 c.fill(Path(ellipseIn:CGRect(x:body.x-u*0.20,y:body.y+u*0.11,width:u*0.40,height:u*0.10)),with:.color(saddle.opacity(jump>0 ? 0.12:0.23)))
 guard let sprite=ArtLibrary.shared.horse(heading) else{return}
 let box=CGRect(x:body.x-u*0.36,y:body.y-u*0.34-jump,width:u*0.72,height:u*0.68)
 let scale=min(box.width/CGFloat(sprite.width),box.height/CGFloat(sprite.height)),size=CGSize(width:CGFloat(sprite.width)*scale,height:CGFloat(sprite.height)*scale)
 c.draw(Image(decorative:sprite,scale:1),in:CGRect(x:box.midX-size.width/2,y:box.midY-size.height/2,width:size.width,height:size.height))
}

func boardProjection(_ size:CGSize)->ProjectionTransform {
 let centerX=size.width/2,centerY=size.height/2
 let perspective = -0.16/max(size.height,1)
 var transform=ProjectionTransform()
 transform.m21=centerX*perspective
 transform.m22=0.82+centerY*perspective
 transform.m23=perspective
 transform.m31 = -centerX*centerY*perspective
 transform.m32=centerY*(1-transform.m22)
 transform.m33=1-centerY*perspective
 return transform
}

func boardProject(_ point:CGPoint,_ size:CGSize,height:CGFloat=0)->CGPoint {
 let transform=boardProjection(size)
 var projected=point.applying(transform)
 projected.y-=height/(transform.m33+transform.m23*point.y)
 return projected
}

func gateCenter(_ gate:[Double],_ size:CGSize)->CGPoint {
 let center=entryCenter(gate),unit=size.width/5.7
 let ground=boardProject(CGPoint(x:center[0]*unit,y:center[1]*unit),size)
 return CGPoint(x:ground.x,y:ground.y-unit*0.24)
}
func drawRaisedDetails(_ c:GraphicsContext,_ size:CGSize,_ data:GameData,_ placed:[Placement],start:String,finish:String,horseY:CGFloat?=nil,horse:@escaping ()->Void = {}){
 let u=size.width/5.7
 func project(_ x:CGFloat,_ y:CGFloat,_ height:CGFloat=0)->CGPoint {
  boardProject(CGPoint(x:x,y:y),size,height:height)
 }
 let edges:[(CGPoint,CGPoint)]=[(CGPoint(x:0.46*u,y:0.18*u),CGPoint(x:5.22*u,y:0.18*u)),(CGPoint(x:0.46*u,y:4.50*u),CGPoint(x:5.22*u,y:4.50*u)),(CGPoint(x:0.18*u,y:0.46*u),CGPoint(x:0.18*u,y:4.24*u)),(CGPoint(x:5.50*u,y:0.46*u),CGPoint(x:5.50*u,y:4.24*u))]
 var items:[(CGFloat,()->Void)]=[]
 for (a,b) in edges {
  let horizontal=a.y==b.y,lo=horizontal ? a.x:a.y,hi=horizontal ? b.x:b.y
  let openings=data.gates.values.filter{gate in horizontal ? gate[1]==(a.y<u ? 0:4):gate[0]==(a.x<u ? 0:5)}.map{gate in (0.35+CGFloat(horizontal ? gate[0]:gate[1]))*u}.sorted()
  func point(_ value:CGFloat,_ height:CGFloat)->CGPoint {horizontal ? project(value,a.y,height):project(a.x,value,height)}
  func rail(_ from:CGFloat,_ to:CGFloat) {
   guard to>from else{return}
   items.append((horizontal ? a.y:(from+to)/2,{
   for height in [CGFloat(0.10),CGFloat(0.23)] {line(c,point(from,height*u),point(to,height*u),ink("#fff4d7"),max(1,u*0.035),.round)}
   for value in [from,to] {line(c,point(value,0),point(value,0.26*u),ink("#f6e0b9"),max(2,u*0.055),.round)}
   }))
  }
  var cursor=lo
  for opening in openings {rail(cursor,max(lo,opening-u*0.40));cursor=min(hi,opening+u*0.40)}
  rail(cursor,hi)
 }
 for p in placed {
  guard let piece=data.pieces.first(where:{$0.id==p.id}) else{continue}
  let g=piece.gate,q=data.rotate([g[0]/100,g[1]/100],p.r),angle=(g[2]+Double(p.r*90))*Double.pi/180
  let center=CGPoint(x:CGFloat(p.x)+q[0],y:CGFloat(p.y)+q[1])
  if data.coveredBy(p,placed).contains(where:{other in
   let(w,h)=data.dimensions(other.r)
   return CGRect(x:other.x,y:other.y,width:w,height:h).insetBy(dx:-0.01,dy:-0.01).contains(center)
  }){continue}
  let x=(CGFloat(p.x)+0.35+q[0])*u,y=(CGFloat(p.y)+0.35+q[1])*u
  let dx = -sin(angle)*u*0.29,dy=cos(angle)*u*0.29
  items.append((y,{
  let a=project(x-dx,y-dy),b=project(x+dx,y+dy),topA=project(x-dx,y-dy,u*0.22),topB=project(x+dx,y+dy,u*0.22)
  line(c,CGPoint(x:a.x+u*0.04,y:a.y+u*0.035),CGPoint(x:b.x+u*0.04,y:b.y+u*0.035),saddle.opacity(0.2),u*0.10,.round)
  line(c,a,topA,ink(piece.color),max(2,u*0.045),.round);line(c,b,topB,ink(piece.color),max(2,u*0.045),.round)
  line(c,topA,topB,ink(piece.color),max(2,u*0.055),.round)
  for i in stride(from:1,through:5,by:2) {
   let t=CGFloat(i)/7,s=CGFloat(i+1)/7
   line(c,CGPoint(x:topA.x+(topB.x-topA.x)*t,y:topA.y+(topB.y-topA.y)*t),CGPoint(x:topA.x+(topB.x-topA.x)*s,y:topA.y+(topB.y-topA.y)*s),paper,max(2,u*0.056),.round)
  }
  }))
 }
 for (name,gate) in data.gates {
  items.append((CGFloat(entryCenter(gate)[1])*u,{
  let pt=entryCenter(gate),base=project(CGFloat(pt[0])*u,CGFloat(pt[1])*u)
  let center=gateCenter(gate,size),isStart=name==start,isFinish=name==finish
  let plaque=CGRect(x:center.x-u*0.22,y:center.y-u*0.17,width:u*0.44,height:u*0.34)
  line(c,base,CGPoint(x:base.x,y:plaque.maxY),ink("#8c633a"),max(1,u*0.035))
  c.fill(Path(roundedRect:plaque,cornerRadius:u*0.04),with:.color(isStart ? forest:ink("#fff0ce")))
  if isFinish {
   for index in 0..<8 {
    c.fill(Path(CGRect(x:plaque.minX+CGFloat(index)*plaque.width/8,y:plaque.maxY-u*0.045,width:plaque.width/8,height:u*0.045)),with:.color(index.isMultiple(of:2) ? ink("#a9442b"):.white))
   }
  }
  c.stroke(Path(roundedRect:plaque,cornerRadius:u*0.04),with:.color(ink("#a6753d")),lineWidth:max(1,u*0.012))
  c.draw(Text(name).font(.system(size:u*0.22,weight:.bold)).foregroundColor(isStart ? .white:forest),at:CGPoint(x:plaque.midX,y:plaque.midY))
  }))
 }
 if let horseY {items.append((horseY,horse))}
 for item in items.sorted(by:{$0.0<$1.0}) {item.1()}
}

/// Full-bleed or cropped bitmap from the shared cache; falls back to paper if missing.
struct ArtImage:View {
 let name:String;var fill=true
 var body:some View {
  if let image=ArtLibrary.shared.image(name){
   if fill{Image(decorative:image,scale:1).resizable().scaledToFill()}else{Image(decorative:image,scale:1).resizable()}
  }else{paper}
 }
}

import SwiftUI

/// The shared HRS1 file contains indexed triangles and pre-skinned animation frames.
private struct HorseClip {
 let duration:Float
 let frames:[[Float]]
}

private struct HorseMesh {
 let indices:[Int]
 let materials:[Int]
 let colors:[UInt32]
 let clips:[String:HorseClip]
 let length:Float

 static let shared:HorseMesh? = {
  guard let url=Bundle.main.url(forResource:"horse",withExtension:"bin"),
        let data=try? Data(contentsOf:url) else{return nil}
  var offset=0
  func byte()->UInt8 {guard offset<data.count else{return 0};defer{offset+=1};return data[offset]}
  func word()->UInt16 {let a=UInt16(byte()),b=UInt16(byte());return a | b<<8}
  func float()->Float {let a=UInt32(word()),b=UInt32(word());return Float(bitPattern:a | b<<16)}
  guard String(bytes:(0..<4).map{_ in byte()},encoding:.utf8)=="HRS1" else{return nil}
  let vertices=Int(word()),triangles=Int(word()),colors=Int(byte()),clipCount=Int(byte())
  guard vertices>0,vertices<10000,triangles>0,triangles<20000,colors<64,clipCount<16 else{return nil}
  var palette=[UInt32]();for _ in 0..<colors {let a=UInt32(word()),b=UInt32(word());palette.append((a | b<<16) & 0xffffff)}
  var indices=[Int](),materials=[Int]()
  for _ in 0..<triangles {indices.append(Int(word()));indices.append(Int(word()));indices.append(Int(word()));materials.append(Int(byte()))}
  guard indices.allSatisfy({$0<vertices}) else{return nil}
  var clips=[String:HorseClip]()
  for _ in 0..<clipCount {
   let count=Int(byte()),name=String(bytes:(0..<count).map{_ in byte()},encoding:.utf8) ?? ""
   let frameCount=Int(word()),duration=float(),origin=(0..<3).map{_ in float()},step=float()
   guard frameCount>0,frameCount<1000,step.isFinite,offset+frameCount*vertices*6<=data.count else{return nil}
   var frames=[[Float]]()
   for _ in 0..<frameCount {
    var frame=[Float]();frame.reserveCapacity(vertices*3)
    for i in 0..<(vertices*3) {frame.append(origin[i%3]+Float(Int(Int16(bitPattern:word()))+32500)*step)}
    frames.append(frame)
   }
   clips[name]=HorseClip(duration:duration,frames:frames)
  }
  guard let first=clips["Gallop"]?.frames.first else{return nil}
  let z=stride(from:2,to:first.count,by:3).map{first[$0]}
  guard let lo=z.min(),let hi=z.max(),hi>lo else{return nil}
  return HorseMesh(indices:indices,materials:materials,colors:palette,clips:clips,length:hi-lo)
 }()
}

@discardableResult func preloadHorseMesh()->Bool {
 guard let mesh=HorseMesh.shared else{return false}
 return mesh.clips["Gallop"] != nil && mesh.clips["Gallop_Jump"] != nil
}

/// Draw the animated mesh with the same projection as the board and upright rails.
func drawHorseMesh(_ context:GraphicsContext,_ body:CGPoint,_ direction:[Double],_ unit:CGFloat,size:CGSize,phase:Double,jump:CGFloat,jumpPhase:Double?) -> Bool {
 guard let mesh=HorseMesh.shared,let gallop=mesh.clips["Gallop"] else{return false}
 func sample(_ clip:HorseClip,_ phase:Double)->[Float] {
  let n=clip.frames.count,t=(phase-floor(phase))*Double(n),i=Int(t)%n,k=Float(t-floor(t))
  return zip(clip.frames[i],clip.frames[(i+1)%n]).map{$0+($1-$0)*k}
 }
 var vertices=sample(gallop,phase)
 if let phase=jumpPhase,let clip=mesh.clips["Gallop_Jump"],clip.duration>0 {
  let other=sample(clip,(0.27+phase*1.03)/Double(clip.duration))
  func smooth(_ x:Double)->Double {let t=min(1,max(0,x));return t*t*(3-2*t)}
  let blend=Float(smooth(phase/0.14)*smooth((1-phase)/0.14))
  for i in vertices.indices {vertices[i]+=(other[i]-vertices[i])*blend}
 }
 let fx=direction[0],fy=direction[1],scale=Double(unit)/Double(mesh.length)
 var points=[CGPoint](),depth=[Double](),world=[SIMD3<Double>]()
 let count=vertices.count/3
 points.reserveCapacity(count);depth.reserveCapacity(count);world.reserveCapacity(count)
 for i in stride(from:0,to:vertices.count,by:3) {
  let x=Double(vertices[i])*scale,y=Double(vertices[i+1])*scale,z=Double(vertices[i+2])*scale
  let bx=fx*z+fy*x,by=fy*z-fx*x
  world.append(SIMD3(bx,y,by));points.append(boardProject(CGPoint(x:body.x+bx,y:body.y+by),size,height:CGFloat(y)+jump))
  depth.append(by+y*0.55)
 }
 let palette:[UInt32]=[0xb8662f,0x8c4622,0xd38c50,0x3a2a20,0x3f2317,0x5c3524,0xf4eee2,0x1a1410]
 // Project each triangle's depth once per frame, outside the sort comparator.
 let triangleDepth=mesh.materials.indices.map { triangle in
  let i=triangle*3
  return depth[mesh.indices[i]]+depth[mesh.indices[i+1]]+depth[mesh.indices[i+2]]
 }
 let order=triangleDepth.indices.sorted { triangleDepth[$0] < triangleDepth[$1] }
 let shadow=boardProject(body,size)
 context.fill(Path(ellipseIn:CGRect(x:shadow.x-unit*0.27,y:shadow.y-unit*0.07,width:unit*0.54,height:unit*0.14)),with:.color(saddle.opacity(jump>0 ? 0.16:0.26)))
 for triangle in order {
  let i=triangle*3,a=points[mesh.indices[i]],b=points[mesh.indices[i+1]],c=points[mesh.indices[i+2]]
  var path=Path();path.move(to:a);path.addLine(to:b);path.addLine(to:c);path.closeSubpath()
  let ia=mesh.indices[i],ib=mesh.indices[i+1],ic=mesh.indices[i+2],v=world[ib]-world[ia],w=world[ic]-world[ia]
  let n=SIMD3(v.y*w.z-v.z*w.y,v.z*w.x-v.x*w.z,v.x*w.y-v.y*w.x),length=max(0.00001,sqrt(n.x*n.x+n.y*n.y+n.z*n.z))
  let light=max(0.48,min(1.12,0.75+(n.y*0.7-n.x*0.35-n.z*0.3)/length*0.35))
  let material=mesh.materials[triangle],color=material<palette.count ? palette[material]:(material<mesh.colors.count ? mesh.colors[material]:0xb8662f)
  context.fill(path,with:.color(Color(red:min(1,Double((color>>16)&255)/255*light),green:min(1,Double((color>>8)&255)/255*light),blue:min(1,Double(color&255)/255*light))))
 }
 return true
}

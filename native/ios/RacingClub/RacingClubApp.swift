import SwiftUI

private func timeString(_ seconds:Double)->String {let ms=Int((seconds*1000).rounded());return String(format:"%02d:%02d.%02d",ms/60000,ms/1000%60,ms%1000/10)}
private func millisString(_ ms:Int)->String {String(format:"%02d:%02d.%02d",ms/60000,ms/1000%60,ms%1000/10)}
private func labelInk(_ d:Difficulty,on backgrounds:[String]=Design.plaqueFaces)->Color {ink(Design.legibleInk(d.color,on:backgrounds))}
#if os(iOS)
@main struct RacingClubApp:App {
 @StateObject private var game=Game()
 @Environment(\.scenePhase) private var phase
 init(){Task.detached(priority:.userInitiated){ArtLibrary.shared.preload();preloadHorseMesh()}}
 var body:some Scene{WindowGroup{ClubView(game:game).preferredColorScheme(.light).onChange(of:phase){_,p in if p == .active{game.appDidBecomeActive()}else{game.appDidEnterBackground()}}}}
}

#endif

/// One touch owns the board at a time. Commits use the dragged piece, never the global selection,
/// and a second finger can neither change nor cancel the first gesture.
@MainActor final class NativeDrag:ObservableObject {
 @Published var board=CGRect.zero
 @Published private(set) var piece:Placement?
 @Published private(set) var pointer=CGPoint.zero
 @Published private(set) var owner:UUID?
 private var grab=CGPoint.zero
 var liftOrigin:CGPoint {CGPoint(x:pointer.x-grab.x*unit,y:pointer.y-grab.y*unit)}
 var unit:CGFloat {board.width/5.7}
 func boardPoint(_ screen:CGPoint)->CGPoint {
  let local=CGPoint(x:screen.x-board.minX,y:screen.y-board.minY)
  let flat=local.applying(boardProjection(board.size).inverted())
  return CGPoint(x:flat.x+board.minX,y:flat.y+board.minY)
 }
 func claim(_ token:UUID,_ game:Game)->Bool {
  if owner==token{return true}
  guard owner==nil,!game.running,game.screen=="game" else{return false}
  owner=token;game.beginDrag();return true
 }
 func owns(_ token:UUID)->Bool {owner==token}
 func begin(_ token:UUID,_ game:Game,_ p:Placement,_ at:CGPoint,_ anchor:CGPoint?=nil){
  guard owner==token,piece==nil,!game.running,unit>0 else{return}
  game.select(p.id);piece=p;pointer=at
  let(w,h)=game.data.dimensions(p.r);grab=anchor ?? CGPoint(x:Double(w)/2,y:Double(h)/2)
 }
 func move(_ token:UUID,_ at:CGPoint){if owner==token,piece != nil{pointer=at}}
 var candidate:Placement? {guard let p=piece,unit>0 else{return nil};let point=boardPoint(pointer);return Placement(id:p.id,x:Int(((point.x-board.minX)/unit-0.35-grab.x).rounded()),y:Int(((point.y-board.minY)/unit-0.35-grab.y).rounded()),r:p.r)}
 func problem(_ game:Game)->String {guard let p=candidate else{return ""};if !board.contains(boardPoint(pointer)){return "拖入棋盘内放置"};return game.data.fits(p) ? "":"超出棋盘边界"}
 func feedback(_ game:Game)->String {let error=problem(game);if !error.isEmpty{return error};guard let p=candidate else{return ""};let ids=game.placed.filter{game.data.overlaps(p,$0)}.map(\.id).sorted();return ids.isEmpty ? "":"将叠放在 \(ids.map(String.init).joined(separator:"、")) 号上方"}
 func finish(_ token:UUID,_ game:Game){
  guard owner==token else{return}
  if let p=candidate{let error=problem(game);if error.isEmpty{game.drop(p)}else{game.message=error=="拖入棋盘内放置" ? "未放入棋盘，已保留原位":"\(error)，已保留原位"}}
  release(token,game)
 }
 func release(_ token:UUID,_ game:Game){guard owner==token else{return};piece=nil;owner=nil;game.endDrag()}
 /// Screen change or backgrounding: drop the gesture without committing.
 func reset(_ game:Game){guard owner != nil else{return};piece=nil;owner=nil;game.endDrag()}
}
private struct BoardFrameKey:PreferenceKey {static var defaultValue=CGRect.zero;static func reduce(value:inout CGRect,nextValue:()->CGRect){value=nextValue()}}
private struct SwallowtailShape:Shape {
 func path(in rect:CGRect)->Path {
  var p=Path()
  p.move(to:CGPoint(x:rect.minX,y:rect.minY))
  p.addLine(to:CGPoint(x:rect.maxX,y:rect.minY))
  p.addLine(to:CGPoint(x:rect.maxX,y:rect.maxY))
  p.addLine(to:CGPoint(x:rect.midX,y:rect.minY+rect.height*0.80))
  p.addLine(to:CGPoint(x:rect.minX,y:rect.maxY))
  p.closeSubpath()
  return p
 }
}
private struct DiamondShape:Shape {
 func path(in rect:CGRect)->Path {
  var p=Path()
  p.move(to:CGPoint(x:rect.midX,y:rect.minY))
  p.addLine(to:CGPoint(x:rect.maxX,y:rect.midY))
  p.addLine(to:CGPoint(x:rect.midX,y:rect.maxY))
  p.addLine(to:CGPoint(x:rect.minX,y:rect.midY))
  p.closeSubpath()
  return p
 }
}
struct ClubView:View {
 @ObservedObject var game:Game
 @StateObject private var drag=NativeDrag()
 @Environment(\.scenePhase) private var phase
 @Environment(\.accessibilityReduceMotion) private var reduceMotion
 @AppStorage("tutorial-seen-v1") private var tutorialSeen=false
 @State private var tutorialStep=0
 var body:some View {
  GeometryReader{geo in
   let inset:CGFloat=geo.size.height>=560 ? 18:8
   let available=geo.size.width-3*inset
   let boardWidth=min(available*0.65,max(available*0.55,available-(geo.size.height>=560 ? 360:282)))
   Group {
    if game.screen=="home"{home}
    else if game.screen=="win"{win}
    else{
     HStack(spacing:inset){
      VStack(spacing:4){
       ZStack{
        Ellipse()
         .fill(RadialGradient(colors:[ink("#ddc294").opacity(0.46),ink("#e9d5b1").opacity(0.22),.clear],center:.center,startRadius:10,endRadius:max(160,boardWidth*0.52)))
         .padding(.horizontal,boardWidth*0.04).padding(.top,22).padding(.bottom,6)
         .allowsHitTesting(false)
        NativeBoard(game:game,drag:drag)
       }
       boardControls
      }.frame(width:boardWidth)
      workbench
     }
    }
   }.padding(inset)
  }.coordinateSpace(name:"game").background{
   ZStack{
    paper
    ArtImage(name:ArtLibrary.backdrop,fill:false).opacity(0.32)
    LinearGradient(colors:[paper.opacity(0.55),paper.opacity(0.2),paper.opacity(0.55)],startPoint:.leading,endPoint:.trailing)
   }.ignoresSafeArea()
  }
   .overlay(alignment:.topLeading){if let p=drag.piece{Canvas{context,_ in
    var c=context;c.opacity=0.86;let(w,h)=game.data.dimensions(p.r),u=drag.unit
    let origin=CGPoint(x:drag.liftOrigin.x,y:drag.liftOrigin.y-18)
    drawTile(c,game.data,Placement(id:p.id,x:0,y:0,r:p.r),u,origin,BoardTextures(c),selected:true,number:true)
    if !drag.problem(game).isEmpty{c.stroke(Path(roundedRect:CGRect(origin:origin,size:CGSize(width:CGFloat(w)*u,height:CGFloat(h)*u)),cornerRadius:6),with:.color(ink("#c04835")),lineWidth:2)}
   }.allowsHitTesting(false)}}
   .sheet(isPresented:Binding(get:{!game.dialog.isEmpty},set:{if !$0{game.close()}})){dialog}
   .onChange(of:game.screen){_,screen in
    drag.reset(game)
    if screen=="game",game.level.id==1,!tutorialSeen,!game.solved(1),!game.inProgress(1) {
     tutorialStep=0;tutorialSeen=true;game.show("tutorial")
    }
   }
   .onChange(of:game.running){_,running in if running && reduceMotion{game.finishRun()}}
   .onChange(of:phase){_,p in if p != .active{drag.reset(game)}}
   .onChange(of:game.dialog){_,value in if !value.isEmpty{drag.reset(game)}}
 }
 private var home:some View {
  let difficulty=game.data.difficulties.first{$0.id==game.selectedDifficultyId}!
  let levels=game.data.levels.filter{$0.difficultyId==difficulty.id}
  let next=game.recommendedLevel(difficulty.id)
  return GeometryReader{layout in
   let large=layout.size.height>=560
   let panelPad:CGFloat=large ? 20:10
   let innerHeight=max(200,layout.size.height-panelPad*2)
   let gap:CGFloat=large ? 11:6
   let head:CGFloat=large ? 46:34
   let tabs:CGFloat=large ? 62:40
   let progressHeight:CGFloat=large ? 28:22
   let rowHeight=max(38,(innerHeight-head-tabs-progressHeight-6*gap)/4)
   HStack(spacing:large ? 20:10){
    homeHero(next,large:large)
     .frame(width:layout.size.width*0.335,height:layout.size.height)
    VStack(spacing:gap){
     HStack(spacing:8){
      Text("选择关卡").font(.system(size:large ? 27:18,weight:.bold,design:.serif))
      if layout.size.width>=680 {
       HStack(spacing:0){
        DiamondShape().fill(ink("#c89643")).frame(width:6,height:6)
        Rectangle().fill(LinearGradient(colors:[ink("#d3b686"),ink("#d3b686").opacity(0.16)],startPoint:.leading,endPoint:.trailing)).frame(height:1)
       }.padding(.horizontal,4)
      }else{
       Spacer(minLength:0)
      }
      HStack(spacing:3){
       Image(systemName:"trophy.fill").font(.system(size:large ? 14:12)).foregroundStyle(ink("#c2882c"))
       Text("\(game.solvedLevels.count)").font(.system(size:large ? 14:12,weight:.heavy)).foregroundStyle(forest).monospacedDigit()
       Text("/ \(game.data.levels.count)").font(.system(size:large ? 14:12,weight:.semibold)).foregroundStyle(ink("#756044")).monospacedDigit()
      }.padding(.horizontal,large ? 13:9).frame(height:large ? 36:29)
       .background(LinearGradient(colors:[ink("#fffdf8"),ink("#f3e6cd")],startPoint:.top,endPoint:.bottom),in:Capsule())
       .overlay{Capsule().stroke(ink("#d5bc92"),lineWidth:1)}
       .accessibilityElement(children:.ignore).accessibilityLabel("已完成 \(game.solvedLevels.count) 关")
      tool("book","玩法"){game.show("help")}
      tool("gearshape","设置"){game.show("settings")}
     }.frame(height:head)
     HStack(spacing:gap){ForEach(Array(game.data.difficulties.enumerated()),id:\.element.id){index,item in
      let active=game.selectedDifficultyId==item.id
      let hue=ink(item.color)
      Button{game.selectedDifficultyId=item.id}label:{
       HStack(spacing:large ? 7:4){
        if layout.size.width>=620 {
         Text(["I","II","III","IV","V"][index]).font(.system(size:large ? 15:11,weight:.bold,design:.serif))
          .padding(.bottom,3)
          .frame(width:large ? 26:18,height:large ? 32:22)
          .foregroundStyle(active ? labelInk(item):ink("#fff7e0"))
          .background(LinearGradient(colors:active ? [ink("#ffeaa9"),ink("#eaba63")]:[hue,hue],startPoint:.top,endPoint:.bottom),in:SwallowtailShape())
        }
        VStack(alignment:.leading,spacing:1){
         Text(item.label).font(.system(size:large ? 17:12.5,weight:.bold))
         Text(String(format:"%02d–%02d",item.firstLevel,item.lastLevel)).font(.system(size:large ? 12.5:9.5,weight:.semibold)).monospacedDigit()
          .foregroundStyle(active ? ink("#fff4d4"):ink("#766246"))
        }.lineLimit(1).minimumScaleFactor(0.8)
       }.frame(maxWidth:.infinity,minHeight:tabs).foregroundStyle(active ? ink("#fffbed"):labelInk(item))
        .background{
         RoundedRectangle(cornerRadius:large ? 13:10)
          .fill(LinearGradient(colors:active ? [hue.opacity(0.95),hue]:[ink("#fffef9"),ink("#f7edda")],startPoint:.top,endPoint:.bottom))
          .shadow(color:saddle.opacity(active ? 0.16:0.08),radius:active ? 3:1,y:active ? 2:1)
        }
        .overlay(alignment:active ? .bottom:.top){
         UnevenRoundedRectangle(
          topLeadingRadius:active ? 0:(large ? 13:10),
          bottomLeadingRadius:active ? (large ? 13:10):0,
          bottomTrailingRadius:active ? (large ? 13:10):0,
          topTrailingRadius:active ? 0:(large ? 13:10)
         ).fill(active ? ink("#f2c36b"):hue).frame(height:2.5)
        }
        .overlay{
         RoundedRectangle(cornerRadius:large ? 13:10)
          .stroke(active ? ink("#ffe8b0").opacity(0.45):ink("#d4be98"),lineWidth:1)
        }
      }.buttonStyle(HomePlaquePress()).accessibilityLabel("难度 \(item.label) \(item.originalLabel)").accessibilityValue(active ? "已选择":"未选择")
     }}
     HStack(spacing:10){
      Text("\(difficulty.label)进度").fontWeight(.bold)
      HStack(spacing:3.5){ForEach(levels){level in
       Capsule().fill(game.solved(level.id) ? LinearGradient(colors:[ink(difficulty.color),ink("#e5b55c")],startPoint:.leading,endPoint:.trailing):LinearGradient(colors:[ink("#e2d3b7"),ink("#e2d3b7")],startPoint:.leading,endPoint:.trailing)).frame(height:large ? 6.5:5)
      }}
      Text("\(levels.filter{game.solved($0.id)}.count) / \(levels.count)").fontWeight(.bold).monospacedDigit()
     }.font(.system(size:large ? 13:11)).foregroundStyle(labelInk(difficulty))
      .padding(.horizontal,large ? 13:9).frame(height:progressHeight)
      .background(ink("#f3e7d1"),in:Capsule())
      .overlay{Capsule().stroke(ink("#e1cea8"),lineWidth:1)}
     let cards=Grid(horizontalSpacing:gap,verticalSpacing:gap){
      ForEach(0..<4,id:\.self){row in
       GridRow{ForEach(levels.dropFirst(row*4).prefix(4)){level in
        levelButton(level,featured:level.id==next.id,large:large).frame(height:rowHeight)
       }}
      }
     }
     if 4*rowHeight+6*gap+head+tabs+progressHeight>innerHeight+1 {ScrollView{cards}}else{cards}
    }.foregroundStyle(forest).padding(panelPad).frame(maxWidth:.infinity,maxHeight:.infinity)
     .background(LinearGradient(colors:[ink("#fffef9"),ink("#faf1df"),ink("#f3e6cc")],startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:large ? 22:15))
     .overlay{RoundedRectangle(cornerRadius:large ? 22:15).inset(by:3.5).stroke(ink("#e7d5b4"),lineWidth:1)}
     .overlay{RoundedRectangle(cornerRadius:large ? 22:15).stroke(ink("#cbb188"),lineWidth:1.5)}
     .shadow(color:saddle.opacity(0.12),radius:8,y:4)
   }
  }
 }
 private func homeHero(_ next:Level,large:Bool)->some View {
  let action=game.inProgress(next.id) ? "继续挑战":game.solved(next.id) ? "再次挑战":"开始挑战"
  let radius:CGFloat=large ? 22:15
  return VStack(alignment:.leading,spacing:large ? 10:6){
   VStack(alignment:.leading,spacing:2){
    Text("♞ RacingClub").font(.system(size:large ? 27:19,weight:.bold,design:.serif)).shadow(color:.black.opacity(0.35),radius:3,y:1)
    if large {
     Text("EQUESTRIAN ROUTE PUZZLE").font(.system(size:9.5,weight:.bold)).tracking(1.6).foregroundStyle(ink("#f2cf88"))
    }
   }
   Spacer(minLength:0)
   Text("马术训练场").font(.system(size:large ? 36:23,weight:.bold,design:.serif)).shadow(color:.black.opacity(0.35),radius:4,y:1)
   if large {
    Text("转动拼板，连通道路，让马儿依次跃过障碍。").font(.system(size:13.5)).foregroundStyle(ink("#fff6e2")).lineLimit(2)
   }
   Button{game.start(next)}label:{
    HStack(spacing:large ? 8:5){
     Image(systemName:"play.fill").font(.system(size:large ? 13:11,weight:.bold))
     Text(action)
     Spacer(minLength:0)
     Rectangle().fill(ink("#6e4a1a").opacity(0.35)).frame(width:1,height:large ? 16:13)
     Text("第 \(next.number) 关")
    }
     .font(.system(size:large ? 16:13,weight:.bold)).padding(.horizontal,large ? 16:11)
     .frame(maxWidth:.infinity,minHeight:large ? 52:40)
     .background{
      RoundedRectangle(cornerRadius:large ? 13:10)
       .fill(LinearGradient(colors:[ink("#ffe5a1"),ink("#f0bb5c"),ink("#e0a33f")],startPoint:.top,endPoint:.bottom))
       .shadow(color:ink("#a36c22"),radius:0,y:2)
       .shadow(color:.black.opacity(0.28),radius:6,y:4)
     }
     .overlay{RoundedRectangle(cornerRadius:large ? 13:10).stroke(ink("#ffecb9"),lineWidth:1)}
     .foregroundStyle(ink("#2d2210"))
   }.buttonStyle(HomePlaquePress()).padding(.top,large ? 4:2)
  }.lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(ink("#fff8e3"))
   .padding(large ? 24:14).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
   .background{
    ArtImage(name:ArtLibrary.arena)
     .overlay{LinearGradient(colors:[ink("#13352f").opacity(0.74),.clear,.clear,ink("#0f2d26").opacity(0.95)],startPoint:.top,endPoint:.bottom)}
   }
   .clipShape(RoundedRectangle(cornerRadius:radius))
   .overlay{RoundedRectangle(cornerRadius:radius).inset(by:large ? 7:4.5).stroke(ink("#f4d28a").opacity(0.48),lineWidth:1)}
   .overlay{RoundedRectangle(cornerRadius:radius).stroke(ink("#1b4737"),lineWidth:1.5)}
   .shadow(color:ink("#132e23").opacity(0.22),radius:8,y:4)
 }
 private func levelButton(_ level:Level,featured:Bool,large:Bool)->some View {
  let ongoing=game.inProgress(level.id),done=game.solved(level.id)
  let highlight=featured && (ongoing || !done)
  let best=game.bestMillis[level.id].map(millisString)
  let detail=ongoing ? "进行中":done ? (best ?? "已完成"):best.map{"最佳 "+$0} ?? "\(level.requiredPieces.count) 块 · \(level.sequence.count) 跨"
  let radius:CGFloat=large ? 14:10
  let fill:LinearGradient=highlight
   ? LinearGradient(colors:[ink("#2b634d"),ink("#163e30")],startPoint:.topLeading,endPoint:.bottomTrailing)
   : ongoing ? LinearGradient(colors:[ink("#fffaf0"),ink("#fceac6")],startPoint:.top,endPoint:.bottom)
   : done ? LinearGradient(colors:[ink("#f7faf2"),ink("#e8f1e1")],startPoint:.top,endPoint:.bottom)
   : LinearGradient(colors:[ink("#fffef9"),ink("#f8eedb")],startPoint:.top,endPoint:.bottom)
  let border=highlight ? ink("#13392c"):ongoing ? ink("#d3963a"):done ? ink("#8eb088"):ink("#c5a77b")
  let lip=highlight ? ink("#0e2a20"):ongoing ? ink("#be832b"):done ? ink("#82a37c"):ink("#b5966a")
  let metaFill=highlight ? ink("#ffe8af").opacity(0.16):ongoing ? ink("#d28d2c").opacity(0.18):done ? ink("#275c44").opacity(0.11):ink("#e0cba7").opacity(0.42)
  let metaInk=highlight ? ink("#ffe3a4"):ongoing ? ink(Design.inProgressAmber):done ? forest:ink("#6d563a")
  return Button{game.start(level)}label:{
   VStack(spacing:large ? 6:2){
    Text(level.number).font(.system(size:large ? 34:20,weight:.bold,design:.serif))
    Text(detail).font(.system(size:large ? 12.5:9.5,weight:.semibold)).monospacedDigit()
     .foregroundStyle(metaInk)
     .padding(.horizontal,large ? 9:5).padding(.vertical,large ? 2.5:1)
     .background(metaFill,in:Capsule())
   }.lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth:.infinity,maxHeight:.infinity)
    .foregroundStyle(highlight ? ink("#fff8dd"):forest)
    .background{
     RoundedRectangle(cornerRadius:radius)
      .fill(fill)
      .shadow(color:lip,radius:0,y:large ? 2.5:1.5)
    }
    .overlay{
     RoundedRectangle(cornerRadius:max(4,radius-3.5))
      .inset(by:3.5)
      .stroke(highlight ? ink("#f4d088").opacity(0.62):ink("#fffdf8").opacity(0.9),lineWidth:1)
    }
    .overlay{RoundedRectangle(cornerRadius:radius).stroke(border,lineWidth:large ? 1.5:1)}
    .overlay(alignment:.topTrailing){
     if highlight {
      Image(systemName:"play.fill").font(.system(size:large ? 10:7.5,weight:.bold))
       .foregroundStyle(ink("#1f4937")).padding(.bottom,3)
       .frame(width:large ? 21:14,height:large ? 27:18)
       .background(LinearGradient(colors:[ink("#ffe39b"),ink("#eab65b")],startPoint:.top,endPoint:.bottom),in:SwallowtailShape())
       .padding(.trailing,large ? 10:6)
     }else if done || ongoing {
      Image(systemName:ongoing ? "clock.fill":"checkmark")
       .font(.system(size:large ? 9.5:7.5,weight:.bold))
       .foregroundStyle(ongoing ? ink("#fffaf0"):ink("#ffe6a6"))
       .frame(width:large ? 19:14,height:large ? 19:14)
       .background(ongoing ? ink("#cf8a29"):ink("#235741"),in:Circle())
       .padding(large ? 7:4)
     }
    }
  }.buttonStyle(HomePlaquePress()).accessibilityLabel("进入挑战 \(level.number)").accessibilityValue(done && !ongoing ? "已完成，\(detail)":detail)
 }
 private var workbench:some View {
  GeometryReader{bounds in
   let large=bounds.size.height>=520
   let gap:CGFloat=large ? 10:5
   VStack(spacing:gap){
    HStack(spacing:4){
     toolbarIcon("chevron.left","返回"){game.home()}
     Text("第 \(game.level.number) 关").font(.system(size:large ? 22:16,weight:.bold,design:.serif)).lineLimit(1)
     if bounds.size.width>275,let difficulty=game.data.difficulties.first(where:{$0.id==game.level.difficultyId}){
      Text(difficulty.label).font(.system(size:11,weight:.heavy)).foregroundStyle(labelInk(difficulty))
       .padding(.horizontal,8).padding(.vertical,2.5)
       .background(LinearGradient(colors:[ink("#fff7e2"),ink("#eed8ad")],startPoint:.top,endPoint:.bottom),in:Capsule())
       .overlay{Capsule().stroke(ink("#d4a150").opacity(0.6),lineWidth:1)}
     }
     Spacer(minLength:0)
     toolbarIcon("trophy","本关排行榜"){game.show("rank")}.disabled(game.running)
     toolbarIcon("book","玩法"){game.show("help")}.disabled(game.running)
     toolbarIcon("gearshape","设置"){game.show("settings")}.disabled(game.running)
    }.padding(.horizontal,7).frame(height:large ? 54:43).foregroundStyle(ink("#fffae9"))
     .background(LinearGradient(colors:[ink("#214f3d"),ink("#133629")],startPoint:.topLeading,endPoint:.bottomTrailing))
     .overlay(alignment:.bottom){Rectangle().fill(ink("#d4a150")).frame(height:2.5)}
    VStack(spacing:gap){
     HStack(spacing:6){
      Image(systemName:"timer").foregroundStyle(ink("#b98229"))
      ClockText(game:game).fontWeight(.bold).foregroundStyle(forest)
      Spacer(minLength:0)
      Text("\(game.moves) 步").fontWeight(.semibold)
      Divider().frame(height:12)
      Text("\(game.level.sequence.count) 次跨越")
     }.font(.system(size:large ? 13.5:11.5,weight:.medium)).foregroundStyle(saddle).lineLimit(1).minimumScaleFactor(0.8)
      .padding(.horizontal,10).padding(.vertical,large ? 5:3)
      .background(LinearGradient(colors:[ink("#fffef9"),ink("#f5e9d2")],startPoint:.top,endPoint:.bottom),in:Capsule())
      .overlay{Capsule().stroke(ink("#d7c098"),lineWidth:1)}
     NativeCourseSequence(game:game,level:game.level,diameter:large ? 26:21)
     HStack(spacing:4){
      Label("本关拼板",systemImage:"square.stack.3d.up").foregroundStyle(forest)
      Spacer(minLength:0)
      Text("已放置 \(game.placed.count) / \(game.level.requiredPieces.count)").foregroundStyle(saddle).monospacedDigit()
     }.font(.system(size:large ? 15:12,weight:.bold))
     NativeTileRack(game:game,drag:drag)
     let isError = !game.message.isEmpty || (drag.piece != nil && !drag.problem(game).isEmpty)
     Label(placementFeedback,systemImage:"info.circle")
      .font(.system(size:large ? 13:11,weight:isError ? .bold:.medium)).lineLimit(2).minimumScaleFactor(0.8)
      .foregroundStyle(isError ? ink("#a9442b"):ink("#674c31"))
      .padding(.horizontal,large ? 10:7).padding(.vertical,large ? 6:3.5)
      .frame(maxWidth:.infinity,alignment:.leading)
      .background(LinearGradient(colors:isError ? [ink("#fdf1ed"),ink("#f9e3dc")]:[ink("#f5ecd8"),ink("#eee1c5")],startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:9))
      .overlay{RoundedRectangle(cornerRadius:9).stroke(isError ? ink("#dfa595"):ink("#dec9a3"),lineWidth:1)}
      .accessibilityLabel("放置提示").accessibilityValue(placementFeedback)
    }.padding(.horizontal,large ? 14:7).padding(.bottom,large ? 12:6)
   }.foregroundStyle(forest)
    .background(LinearGradient(colors:[ink("#fffef9"),ink("#f7edda")],startPoint:.top,endPoint:.bottom))
    .clipShape(RoundedRectangle(cornerRadius:16))
    .overlay{RoundedRectangle(cornerRadius:16).inset(by:2).stroke(ink("#fffdf8").opacity(0.85),lineWidth:1)}
    .overlay{RoundedRectangle(cornerRadius:16).stroke(ink("#c6aa7e"),lineWidth:1.5)}
    .shadow(color:saddle.opacity(0.16),radius:6,y:3)
  }
 }
 private var placementFeedback:String {
  if game.running{return "路线已连通，马儿出发了！"}
  if drag.piece != nil {let text=drag.feedback(game);return text.isEmpty ? "松开放置拼板":text}
  if !game.message.isEmpty{return game.message}
  if game.data.hasOverlap(game.placed){return "有拼板重叠，点右侧编号置顶"}
  if game.placed.count==game.level.requiredPieces.count{
   if game.isRunPending{return "路线已连通！"}
   if game.matchingRoutes().count>1{return "有多种走法，点木牌选择起终点"}
   if game.level.solveEndpoints,game.data.trace(game.level,game.placed) != nil{return "起终点与路线不符，点木牌重新选择"}
   return "请检查道路连接和跨栏顺序"
  }
  return game.selected == nil ? "点选拼板，或拖入棋盘":"点空格放置，再点拼板旋转"
 }
 private func toolbarIcon(_ symbol:String,_ label:String,_ action:@escaping()->Void)->some View {
  Button(action:action){
   Image(systemName:symbol).font(.system(size:15.5,weight:.semibold)).frame(width:35,height:35)
    .foregroundStyle(symbol=="trophy" ? ink("#f6ce81"):ink("#fff8e6"))
    .background(.white.opacity(0.10),in:Circle())
    .overlay{Circle().stroke(ink("#f6da9e").opacity(0.38),lineWidth:1)}
  }.buttonStyle(.plain).accessibilityLabel(label)
 }
 private var boardControls:some View {
  HStack(spacing:6){
   if game.running {
    Button{game.finishRun()}label:{
     Label("跳过动画",systemImage:"forward.end.fill").font(.system(size:13.5,weight:.bold)).foregroundStyle(ink("#1a4636"))
      .frame(minHeight:44).padding(.horizontal,12)
      .background{
       RoundedRectangle(cornerRadius:10)
        .fill(LinearGradient(colors:[ink("#fffefb"),ink("#f4e8d2")],startPoint:.top,endPoint:.bottom))
        .shadow(color:ink("#967142"),radius:0,y:1.5)
      }
      .overlay{RoundedRectangle(cornerRadius:10).stroke(ink("#b59160"),lineWidth:1)}
    }.buttonStyle(.plain)
    TimelineView(.animation(minimumInterval:0.1)){_ in
     let progress=game.runProgress()
     let crossed=game.data.crossingFeedback(game.route,progress).crossed
     VStack(alignment:.leading,spacing:4){
      HStack(spacing:5){
       Image(systemName:"trophy.fill").font(.system(size:11)).foregroundStyle(ink("#d29a3c"))
       Text("已跨越 \(crossed) / \(game.level.sequence.count)").font(.caption.bold())
      }
      GeometryReader{geo in
       Capsule().fill(ink("#e8dac0")).overlay(alignment:.leading){
        Capsule().fill(LinearGradient(colors:[ink("#dca032"),ink("#f2c25c")],startPoint:.leading,endPoint:.trailing)).frame(width:geo.size.width*progress)
       }
      }.frame(height:7)
     }.padding(.horizontal,10).frame(maxWidth:.infinity,minHeight:44)
      .background(ink("#fffbf1").opacity(0.88),in:RoundedRectangle(cornerRadius:10))
      .overlay{RoundedRectangle(cornerRadius:10).stroke(ink("#946b38").opacity(0.35),lineWidth:1)}
      .accessibilityElement(children:.combine)
    }
   }else{
    if let id=game.selected{
     Text("\(id)").font(.system(size:14,weight:.heavy)).frame(width:27,height:27)
      .foregroundStyle(numberInk(id)).background(numberFill(id),in:Circle())
      .overlay{Circle().stroke(ink("#fff3d9"),lineWidth:1.2)}
      .frame(width:38,height:44)
      .background(LinearGradient(colors:[ink("#b88e57"),ink("#9e7440")],startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:10))
      .overlay{RoundedRectangle(cornerRadius:10).stroke(ink("#886030"),lineWidth:1)}
    }
    if game.turnMode != .cw{dockButton("arrow.counterclockwise","逆时针旋转",game.selected != nil){game.rotate(-1)}}
    if game.turnMode != .ccw{dockButton("arrow.clockwise","顺时针旋转",game.selected != nil){game.rotate(1)}}
    if game.placed.contains(where:{$0.id==game.selected}){dockButton("arrow.uturn.up","移回"){game.remove()}}
    Rectangle().fill(ink("#6c481c").opacity(0.35)).frame(width:1,height:30)
    dockButton("arrow.uturn.backward","撤销",game.canUndo){game.undo()}
    dockButton("lightbulb.fill","提示"){game.hint()}
    dockButton("arrow.triangle.2.circlepath","重置"){game.show("confirm-reset")}
   }
  }.font(.system(size:14,weight:.semibold)).foregroundStyle(forest).padding(6)
   .frame(maxWidth:680)
   .background{
    RoundedRectangle(cornerRadius:15)
     .fill(LinearGradient(colors:[ink("#dfc193"),ink("#c49a62")],startPoint:.top,endPoint:.bottom))
     .shadow(color:ink("#8c6434"),radius:0,y:3)
     .shadow(color:ink("#442b10").opacity(0.18),radius:8,y:4)
   }
   .overlay{RoundedRectangle(cornerRadius:15).inset(by:1.5).stroke(ink("#fff5de").opacity(0.35),lineWidth:1)}
   .overlay{RoundedRectangle(cornerRadius:15).stroke(ink("#9e7440"),lineWidth:1.5)}
   .disabled(drag.owner != nil).accessibilityElement(children:.contain).accessibilityLabel("棋盘操作")
 }
 private func dockButton(_ symbol:String,_ label:String,_ enabled:Bool=true,_ action:@escaping()->Void)->some View {
  let isHint=label=="提示"
  return Button(action:action) {
   Image(systemName:symbol).font(.system(size:17.5,weight:.semibold))
    .foregroundStyle(isHint ? ink("#5a380a"):ink("#1a4636"))
    .frame(maxWidth:.infinity,minHeight:44)
    .background{
     RoundedRectangle(cornerRadius:10)
      .fill(LinearGradient(colors:isHint ? [ink("#fff4d2"),ink("#f2c772")]:enabled ? [ink("#fffefb"),ink("#f4e8d2")]:[ink("#efe3cc"),ink("#efe3cc")],startPoint:.top,endPoint:.bottom))
      .shadow(color:enabled ? (isHint ? ink("#a3721f"):ink("#967142")):.clear,radius:0,y:enabled ? 1.5:0)
    }
    .overlay{RoundedRectangle(cornerRadius:10).stroke(isHint ? ink("#c28e35"):ink("#b59160"),lineWidth:1)}
  }.buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1:0.46).accessibilityLabel(label)
 }
 private func tutorial(_ step:Int)->some View {
  let instructions=["选一块拼板，看看右侧的障碍顺序。","再次点选拼板或使用棋盘下方按钮旋转。","拖入棋盘，或点棋盘空格放置。","连接起点和终点，按顺序跨过所有障碍。"]
  return VStack(alignment:.leading,spacing:16){
   Text("新手引导　\(step+1) / \(instructions.count)").font(.title2.bold())
   Text(instructions[step]).font(.body)
   Button(step==instructions.count-1 ? "开始挑战":"下一步"){
    if step+1<instructions.count{tutorialStep=step+1}else{game.close()}
   }.buttonStyle(.borderedProminent).tint(forest)
  }
 }
 private var win:some View {
  GeometryReader{geo in
   let large=geo.size.height>=520
   let next=game.data.levels.first{$0.id>game.level.id}
   let best=game.bestMillis[game.level.id]
   HStack(spacing:large ? 22:10){
    VStack(spacing:8){
     Image(systemName:"rosette").font(.system(size:large ? 82:52)).foregroundStyle(ink("#ffdc91"))
     Text("第 \(game.level.number) 关").font(.system(size:large ? 32:21,weight:.bold,design:.serif))
    }.foregroundStyle(.white).shadow(radius:3).padding(.bottom,large ? 42:18)
     .frame(width:geo.size.width*0.39,height:geo.size.height,alignment:.bottom)
     .background{ArtImage(name:ArtLibrary.arena).overlay{LinearGradient(colors:[.clear,forest.opacity(0.9)],startPoint:.center,endPoint:.bottom)}}
     .clipShape(RoundedRectangle(cornerRadius:18))
    VStack(spacing:large ? 20:9){
     Text("挑战成功！").font(.system(size:large ? 34:23,weight:.bold,design:.serif))
     HStack{ForEach(0..<3,id:\.self){index in Image(systemName:index<game.stars ? "star.fill":"star")}}
      .font(.system(size:large ? 36:25)).foregroundStyle(ink("#c18a35")).accessibilityLabel("\(game.stars) 星")
     Text(timeString(game.elapsed)).font(.system(size:large ? 36:26,weight:.bold,design:.monospaced))
     HStack(spacing:14){
      Text("\(game.moves) 步")
      Text(game.hints==0 ? "独立完成":"\(game.hints) 次提示")
      if let best{Text("最佳 \(millisString(best))")}
     }.font(.system(size:large ? 15:12)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(saddle)
     HStack{
      Button("再来一次"){game.start(game.level)}.buttonStyle(.bordered)
      Button(next == nil ? "返回训练场":"挑战下一关"){
       if let next{game.start(next)}else{game.home()}
      }.buttonStyle(.borderedProminent)
     }.controlSize(.large).tint(forest)
     HStack(spacing:20){
      Button("本机排行榜"){game.show("rank")}
      Button("返回关卡列表"){game.home()}
     }.font(.callout.bold()).buttonStyle(.plain)
    }.foregroundStyle(forest).padding(large ? 22:10).frame(maxWidth:.infinity,maxHeight:.infinity)
     .background(paper,in:RoundedRectangle(cornerRadius:18)).shadow(color:saddle.opacity(0.16),radius:6,y:3)
   }
  }
 }
 private var dialog:some View {
  NavigationStack {
   ScrollView{
    VStack(alignment:.leading,spacing:16){
     switch game.dialog {
     case "tutorial": tutorial(tutorialStep)
     case "rank":
      Text("挑战 \(game.level.number) · 本机排行榜").font(.title2.bold())
      let records=game.repository.list(level:game.level.id)
      if records.isEmpty{Text("还没有成绩，完成一次训练就会记录。")}
      ForEach(Array(records.enumerated()),id:\.element.id){i,r in
       HStack{
        Text("\(i+1)");Text(millisString(r.millis)).monospacedDigit()
        Spacer();Text("\(r.moves) 步")
        Text(r.hints==0 ? "独立完成":"使用提示").font(.caption)
       }
      }
     case "start","finish":
      Text(game.dialog=="start" ? "选择起点":"选择终点").font(.title2.bold())
      Text("选择棋盘边缘的字母。起点和终点可以相同。")
      LazyVGrid(columns:[GridItem(.adaptive(minimum:48))]){
       ForEach(game.data.gates.keys.sorted(),id:\.self){letter in
        Button(letter){game.choose(letter)}.buttonStyle(.bordered)
       }
      }
     case "settings":
      Text("设置").font(.title2.bold())
      Text("旋转按钮").font(.headline)
      Text("再点拼板按所选方向旋转。双向时默认顺时针。").font(.callout)
      Picker("旋转方向",selection:Binding(get:{game.turnMode},set:{game.setTurnMode($0)})){
       ForEach([TurnMode.both,.cw,.ccw],id:\.self){mode in Text(turnModeLabel(mode)).tag(mode)}
      }.pickerStyle(.segmented)
      Divider()
      Button("清除所有进度"){game.show("confirm-clear")}.buttonStyle(.bordered).tint(ink("#a9442b"))
     case "confirm-clear","confirm-reset":
      let all=game.dialog=="confirm-clear"
      Text(all ? "清除所有进度？":"重置本关？").font(.title2.bold())
      Text(all ? "清除全部关卡的摆放和完成标记，保留本机成绩和设置。此操作无法撤销。":"清空本关拼板和起终点。保留本机成绩，也可以用撤销恢复。")
      HStack{
       Button("取消"){if all{game.show("settings")}else{game.close()}}.buttonStyle(.bordered)
       Button(all ? "清除":"重置"){
        if all{game.clearAllProgress()}else{game.reset()}
        game.close()
       }.buttonStyle(.borderedProminent).tint(ink("#a9442b"))
      }
     default:
      if game.dialog.hasPrefix("gate:"){
       let letter=String(game.dialog.dropFirst(5))
       Text("入口 \(letter)").font(.title2.bold())
       Text("起点和终点可以使用同一入口。")
       HStack{
        Button("设为起点"){game.choose(letter,finish:false)}.buttonStyle(.borderedProminent)
        Button("设为终点"){game.choose(letter,finish:true)}.buttonStyle(.bordered)
       }
      }else{
       Text("按顺序跨过障碍").font(.title2.bold())
       Button("重看分步引导"){tutorialStep=0;game.show("tutorial")}.buttonStyle(.borderedProminent)
       Text("选中拼板，点空格放置，或直接拖入棋盘。再点一次拼板即可旋转，也可使用棋盘下的按钮旋转或移回。")
       Text("拼板可临时叠放，点右侧拼板可以置顶。消除重叠后才能通关。")
       Text("岔路要平顺转弯，无障碍支路不计跨栏。同一障碍可以多次跨越。")
       Text("第 65 关起，路线唯一时会自动识别起终点。有多组可行路线时，点入口木牌或路线两端的问号选择。两端可以相同。")
      }
     }
    }.frame(maxWidth:.infinity,alignment:.leading).padding(24)
   }.id(game.dialog).foregroundStyle(forest).background(paper).tint(forest)
    .toolbar{ToolbarItem(placement:.confirmationAction){Button(game.dialog=="tutorial" ? "关闭引导":"完成"){game.close()}}}
  }
 }
 private func tool(_ icon:String,_ label:String,_ action:@escaping()->Void)->some View {
  Button(action:action){
   Image(systemName:icon).font(.system(size:16,weight:.semibold)).foregroundStyle(forest)
    .frame(width:34,height:34)
    .background{
     Circle()
      .fill(LinearGradient(colors:[ink("#fffefb"),ink("#f3e6cd")],startPoint:.top,endPoint:.bottom))
      .shadow(color:saddle.opacity(0.1),radius:2,y:1)
    }
    .overlay{Circle().stroke(ink("#d3b98e"),lineWidth:1)}
  }.buttonStyle(HomePlaquePress()).accessibilityLabel(label)
 }
}
/// Only this text refreshes while the clock runs; the rest of the page is state driven.
private struct ClockText:View {
 @ObservedObject var game:Game
 var body:some View {TimelineView(.animation(minimumInterval:0.1,paused:!game.clockRunning)){_ in Text(timeString(game.time)).monospacedDigit()}.accessibilityLabel("用时")}
}
private struct GameControlStyle:ButtonStyle {
 func makeBody(configuration:Configuration)->some View {configuration.label.background{GameControlFace(pressed:configuration.isPressed)}.offset(y:configuration.isPressed ? 1:0)}
}
private struct GameControlFace:View {
 var pressed=false
 var body:some View {Canvas{c,size in
  let rect=CGRect(x:1,y:1,width:size.width-2,height:size.height-3),face=rect.insetBy(dx:1.2,dy:1.2)
  c.fill(Path(roundedRect:rect.offsetBy(dx:0,dy:2),cornerRadius:7),with:.color(ink("#8d5b31").opacity(0.22)))
  c.fill(Path(roundedRect:rect,cornerRadius:7),with:.linearGradient(Gradient(colors:[ink("#c28d51"),ink("#936032")]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
  c.fill(Path(roundedRect:face,cornerRadius:6),with:.linearGradient(Gradient(colors:pressed ? [ink("#f0dfbd"),ink("#fff7e5")]:[ink("#fffdf4"),ink("#f6e7ca")]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
  c.stroke(Path(roundedRect:face.insetBy(dx:1,dy:1),cornerRadius:5),with:.color(.white.opacity(0.85)),lineWidth:0.6)
 }}
}
private func turnModeLabel(_ mode:TurnMode)->String {
 switch mode {
 case .both: return "双向"
 case .cw: return "仅顺时针"
 case .ccw: return "仅逆时针"
 }
}
struct RackLayout {
 let columns:Int
 let width:CGFloat
 let height:CGFloat
 let fits:Bool
 static let gap:CGFloat=5
 init(count:Int,size:CGSize){
  var best=(columns:1,width:size.width,height:CGFloat(44),fits:false,unit:-CGFloat.infinity)
  let minCols=count>=2 && size.width>=220 ? 2:1
  for n in minCols...min(4,max(1,count)){
   let rows=max(1,(count+n-1)/n)
   let width=max(1,(size.width-CGFloat(n-1)*Self.gap)/CGFloat(n))
   let available=(size.height-CGFloat(rows-1)*Self.gap)/CGFloat(rows)
   let unit=min(width/2,available)
   let fits=available>=44
   if (fits && !best.fits) || (fits==best.fits && unit>best.unit){
    best=(n,width,max(44,min(available,width*0.68).rounded(.down)),fits,unit)
   }
  }
  columns=best.columns;width=best.width;height=best.height;fits=best.fits
 }
}
private struct NativeTileRack:View {
 @ObservedObject var game:Game
 let drag:NativeDrag
 var body:some View {
  GeometryReader{geo in
   let ids=game.level.requiredPieces
   let layout=RackLayout(count:ids.count,size:geo.size)
   let rows=Array(stride(from:0,to:ids.count,by:layout.columns))
   let cards=VStack(spacing:RackLayout.gap){
    ForEach(rows,id:\.self){start in
     HStack(spacing:RackLayout.gap){
      ForEach(ids.dropFirst(start).prefix(layout.columns),id:\.self){id in
       RackCard(game:game,drag:drag,id:id).frame(width:layout.width,height:layout.height)
      }
     }
    }
   }.frame(maxWidth:.infinity)
   if layout.fits{cards.frame(maxHeight:.infinity)}else{ScrollView{cards}}
  }
 }
}
private struct RackCard:View {
 @GestureState private var touching=false
 @State private var token=UUID()
 @State private var pressing=false
 @State private var ignored=false
 @State private var wasSelected=false
 @ObservedObject var game:Game
 let drag:NativeDrag
 let id:Int
 var body:some View {
  let placed=game.placed.first{$0.id==id},covered=placed.map{!game.data.coveredBy($0,game.placed).isEmpty} ?? false,active=game.selected==id
  GeometryReader{cardGeo in
   ZStack(alignment:.topTrailing){
    TilePreview(data:game.data,id:id,selected:active,rotation:placed?.r ?? (active ? game.rotation:0)).equatable()
     .opacity(placed != nil && !active ? 0.50:1.0)
     .padding(.vertical,1)
    if placed != nil{
     HStack(spacing:3){
      Image(systemName:covered ? "square.3.layers.3d":"checkmark")
       .font(.system(size:9.5,weight:.bold))
      if cardGeo.size.width>132 {
       Text(covered ? "被遮挡":"已放置").font(.system(size:10,weight:.bold))
      }
     }.foregroundStyle(ink("#fff8e4"))
      .padding(.horizontal,cardGeo.size.width>132 ? 6:4).frame(minWidth:18,minHeight:18)
      .background(covered ? ink("#965919"):ink("#21523e"),in:Capsule())
      .overlay{Capsule().stroke(ink("#ffecbc").opacity(0.55),lineWidth:0.8)}
      .padding(2)
    }
   }.padding(3)
    .background(
     LinearGradient(
      colors:active ? [ink("#e3ede0"),ink("#eef4ea")]:placed != nil ? [ink("#e7d9bc"),ink("#efe4cd")]:[ink("#ede0c5"),ink("#f7efe0")],
      startPoint:.top,endPoint:.bottom
     ),
     in:RoundedRectangle(cornerRadius:10)
    )
    .overlay{
     if active {
      RoundedRectangle(cornerRadius:10).stroke(ink("#d4a04c").opacity(0.55),lineWidth:3.5)
     }
    }
    .overlay{
     RoundedRectangle(cornerRadius:10)
      .stroke(
       active ? forest:covered ? ink(Design.coveredAmber).opacity(0.65):placed != nil ? ink("#cbb187"):ink("#d5be97"),
       style:StrokeStyle(lineWidth:active ? 1.8:1.2,dash:placed != nil && !active && !covered ? [4,3]:[])
      )
    }
  }
  .contentShape(Rectangle())
  .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("game")).updating($touching){_,state,_ in state=true}.onChanged{value in
   if !pressing{pressing=true;wasSelected=game.selected==id && !covered;ignored = !drag.claim(token,game);if !ignored{game.select(id)}}
   guard !ignored else{return}
   if drag.piece==nil,hypot(value.translation.width,value.translation.height)>12{drag.begin(token,game,game.placed.first{$0.id==id} ?? Placement(id:id,x:0,y:0,r:game.rotation),value.startLocation)}
   drag.move(token,value.location)
  }.onEnded{value in if !ignored,drag.owns(token){if drag.piece != nil{drag.move(token,value.location);drag.finish(token,game)}else{if wasSelected{game.rotate(game.turnMode == .ccw ? -1:1)};drag.release(token,game)}};pressing=false;ignored=false})
  .onChange(of:touching){_,active in if !active,pressing{drag.release(token,game);pressing=false;ignored=false}}
  .accessibilityElement(children:.ignore).accessibilityLabel("拼板 \(id)").accessibilityValue("\(active ? "已选中，":"")\(placed == nil ? "待放置":covered ? "下层被遮挡，点按置顶":"已放置，\(placed!.r*90)度")").accessibilityAddTraits(active ? [.isButton,.isSelected]:.isButton).accessibilityAction{
   if active && !covered{game.rotate(game.turnMode == .ccw ? -1:1)}else{game.select(id)}
  }.disabled(game.running)
 }
}
private struct HomePlaquePress:ButtonStyle {
 func makeBody(configuration:Configuration)->some View {configuration.label.scaleEffect(configuration.isPressed ? 0.98:1).offset(y:configuration.isPressed ? 1:0).animation(.easeOut(duration:0.12),value:configuration.isPressed)}
}
struct TilePreview:View,Equatable {
 let data:GameData;let id:Int;var selected=false;var rotation=0
 static func ==(a:TilePreview,b:TilePreview)->Bool {a.id==b.id && a.selected==b.selected && a.rotation==b.rotation}
 var body:some View{Canvas{c,size in
  let r=rotation;let(w,h)=data.dimensions(r);let u=min(size.width/CGFloat(w),size.height/CGFloat(h))
  guard u>0 else{return}
  let origin=CGPoint(x:(size.width-CGFloat(w)*u)/2,y:(size.height-CGFloat(h)*u)/2)
  let bounds=CGRect(x:-origin.x/u+0.04,y:-origin.y/u+0.04,width:size.width/u-0.08,height:size.height/u-0.08)
  drawTile(c,data,Placement(id:id,x:0,y:0,r:r),u,origin,BoardTextures(c),selected:selected,number:true,minimumNumberFont:11,numberBounds:bounds)
 }.accessibilityHidden(true)}
}
private struct NativeCourseSequence:View {
 @ObservedObject var game:Game
 let level:Level
 let diameter:CGFloat
 var body:some View {
  TimelineView(.animation(minimumInterval:1/30,paused:!game.running)){_ in
   let feedback=game.data.crossingFeedback(game.route,game.runProgress())
   ViewThatFits(in:.horizontal){
    goalRows(level.sequence.count>8 ? 2:1,feedback)
    goalRows(level.sequence.count>8 ? 3:2,feedback)
    goalRows(4,feedback)
    goalRows(5,feedback)
   }
  }.frame(maxWidth:.infinity).padding(.vertical,8).padding(.horizontal,9)
   .background(LinearGradient(colors:[ink("#f3e7cf"),ink("#ece0c4")],startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:11))
   .overlay{RoundedRectangle(cornerRadius:11).stroke(ink("#dcc59d"),lineWidth:1)}
   .accessibilityElement(children:.contain).accessibilityLabel("障碍顺序")
 }
 private func rows(_ count:Int)->[[Int]] {
  let n=level.sequence.count+2,r=min(count,n)
  var next=0
  return(0..<r).map{row in let size=n/r+(row<n%r ? 1:0);defer{next+=size};return Array(next..<next+size)}
 }
 private func goalRows(_ count:Int,_ feedback:(crossed:Int,pulse:Double))->some View {
  let groups=rows(count),columns=groups.map(\.count).max() ?? 1
  let width=CGFloat(columns)*diameter+CGFloat(columns-1)*8
  return VStack(spacing:0){
   ForEach(groups.indices,id:\.self){row in
    let reverse=row%2==1,indices=reverse ? Array(groups[row].reversed()):groups[row]
    HStack(spacing:0){ForEach(Array(indices.enumerated()),id:\.element){column,index in
     if column>0{Image(systemName:reverse ? "arrow.left":"arrow.right").font(.system(size:9,weight:.semibold)).foregroundStyle(saddle).frame(width:8)}
     goal(index,feedback)
    }}.frame(width:width,alignment:reverse ? .trailing:.leading)
    if row<groups.count-1{HStack{if !reverse{Spacer(minLength:0)};Image(systemName:"arrow.down").font(.system(size:8,weight:.semibold)).foregroundStyle(saddle);if reverse{Spacer(minLength:0)}}.padding(.horizontal,max(0,diameter/2-4)).frame(width:width,height:8)}
   }
  }
 }
 private func goal(_ index:Int,_ feedback:(crossed:Int,pulse:Double))->some View {
  Group{
   if index==0 || index==level.sequence.count+1 {
    let finish=index>0
    let value=game.screen != "home" && level.id==game.level.id ? (finish ? game.finishGate:game.startGate):(finish ? level.finish:level.start)
    let color=finish ? ink("#a95837"):forest
    let badge=Text(value.isEmpty ? "?":value).font(.system(size:diameter*0.56,weight:.bold))
     .foregroundStyle(color).frame(width:diameter,height:diameter).background(color.opacity(0.1),in:Circle())
     .overlay{Circle().stroke(color,lineWidth:1)}
    if level.solveEndpoints && !game.running {
     Button{game.show(finish ? "finish":"start")}label:{badge}.buttonStyle(.plain)
      .accessibilityLabel(finish ? "选择终点":"选择起点").accessibilityValue(value.isEmpty ? "未指定":value)
    }else{
     badge.accessibilityLabel(finish ? "目标终点":"目标起点").accessibilityValue(value)
    }
   }else{
    let id=level.sequence[index-1]
    let passed=game.running && index<=feedback.crossed,pulse=game.running && index==feedback.crossed ? feedback.pulse:0
    // Progress decoration sits outside the number face; the digit is always on top.
    Text("\(id)").font(.system(size:diameter*0.57,weight:.bold)).foregroundStyle(numberInk(id)).frame(width:diameter,height:diameter).background(numberFill(id),in:Circle()).overlay{Circle().stroke(ink("#f9e8c8"),lineWidth:1)}
     .background{ZStack{if pulse>0.001{Circle().fill(ink("#efbc54").opacity(0.45*pulse)).padding(-3)};if passed || game.running && index==feedback.crossed+1{Circle().stroke(passed ? ink("#d9a442"):forest,lineWidth:2).padding(-2)}}}
     .zIndex(game.running && (index==feedback.crossed || index==feedback.crossed+1) ? 2:0).scaleEffect(1+pulse*0.14).accessibilityLabel("目标 \(index)：\(id)号").accessibilityValue(passed ? "已跨越":"等待跨越")
   }
  }
 }
}

/// Static board picture; equality skips redraws while a finger moves a drag preview.
private struct BoardSurface:View,Equatable {
 let data:GameData;let placed:[Placement];let selected:Int?;let start:String;let finish:String;let running:Bool
 static func ==(a:BoardSurface,b:BoardSurface)->Bool {a.placed==b.placed && a.selected==b.selected && a.start==b.start && a.finish==b.finish && a.running==b.running}
 var body:some View {Canvas{c,size in drawBoard(c,size,data,placed:placed,selected:selected,start:start,finish:finish,running:running)}}
}
private struct DragPreviewLayer:View {
 @ObservedObject var game:Game;@ObservedObject var drag:NativeDrag;let u:CGFloat
 var body:some View {Canvas{c,_ in
  guard let p=drag.candidate else{return}
  let(tw,th)=game.data.dimensions(p.r),pad=u*0.35,rect=CGRect(x:pad+CGFloat(p.x)*u,y:pad+CGFloat(p.y)*u,width:CGFloat(tw)*u,height:CGFloat(th)*u)
  let color = !drag.problem(game).isEmpty ? ink("#c04835"):game.placed.contains{game.data.overlaps(p,$0)} ? ink(Design.coveredAmber):forest
  var g=c;g.clip(to:Path(CGRect(x:pad,y:pad,width:5*u,height:4*u)))
  g.fill(Path(roundedRect:rect,cornerRadius:u*0.06),with:.color(color.opacity(0.28)));g.stroke(Path(roundedRect:rect,cornerRadius:u*0.06),with:.color(color),lineWidth:3)
 }.allowsHitTesting(false)}
}
/// Draw the animated horse in depth order with the raised obstacles.
private struct HorseLayer:View {
 @ObservedObject var game:Game;let u:CGFloat
 @Environment(\.accessibilityReduceMotion) private var reduceMotion
 var body:some View {TimelineView(.animation(minimumInterval:reduceMotion ? 0.2:1/60,paused:!game.running)){_ in
  let pose=pose()
  Canvas{c,size in
   let body=CGPoint(x:u*0.35+pose.body[0]*u,y:u*0.35+pose.body[1]*u)
   if game.running && !reduceMotion {drawRoute(c,size)}
   let context=c
   drawRaisedDetails(c,size,game.data,game.placed,start:game.startGate,finish:game.finishGate,horseY:game.running ? body.y:nil){
    if !drawHorseMesh(context,body,pose.direction,u,size:size,phase:reduceMotion ? 0:pose.stride,jump:reduceMotion ? 0:pose.jump,jumpPhase:reduceMotion ? nil:pose.jumpPhase){drawHorse(context,boardProject(body,size),pose.heading,u,jump:reduceMotion ? 0:pose.jump)}
   }
  }
    .accessibilityHidden(!game.running).accessibilityLabel("马儿").accessibilityValue("朝向\(pose.heading.label)\(game.running ? "，跑动中":"")")
 }.allowsHitTesting(false)}
 private func drawRoute(_ c:GraphicsContext,_ size:CGSize){
  let route=game.route,cursor=min(game.runProgress()*Double(route.count),Double(route.count))
  guard !route.isEmpty else{return}
  func trace(_ from:Double,_ to:Double)->Path {
   var path=Path();guard to>from else{return path};var t=from,first=true
   while true {let at=min(t,Double(route.count)-0.00001),p=game.data.position(route[Int(at)],at.truncatingRemainder(dividingBy:1)),q=boardProject(CGPoint(x:(p[0]+0.35)*u,y:(p[1]+0.35)*u),size,height:u*0.03)
    if first{path.move(to:q);first=false}else{path.addLine(to:q)}
    if t>=to{break};t=min(to,t+0.04)
   };return path
  }
  let completed=trace(0,cursor),ahead=trace(cursor,Double(route.count))
  c.stroke(completed,with:.color(ink("#efbc54").opacity(0.4)),style:StrokeStyle(lineWidth:u*0.18,lineCap:.round,lineJoin:.round))
  c.stroke(completed,with:.color(ink("#e2a434")),style:StrokeStyle(lineWidth:u*0.055,lineCap:.round,lineJoin:.round))
  c.stroke(ahead,with:.color(paper.opacity(0.85)),style:StrokeStyle(lineWidth:u*0.035,lineCap:.round,lineJoin:.round,dash:[u*0.06,u*0.09]))
  for (i,step) in route.enumerated() where step.jump != nil {
   let road=game.data.road(step),at=road.jumpAt ?? 0.5,crossing=Double(i)+(step.from==road.from ? at:1-at),t=(cursor-crossing)/0.5
   guard t>=0 && t<=1 else{continue};let p=game.data.position(step,step.from==road.from ? at:1-at),q=boardProject(CGPoint(x:(p[0]+0.35)*u,y:(p[1]+0.35)*u),size,height:u*0.22),radius=u*(0.12+0.42*t)
   let color=game.data.pieces.first(where:{$0.id==step.piece.id}).map{ink($0.color)} ?? forest
   c.stroke(Path(ellipseIn:CGRect(x:q.x-radius,y:q.y-radius,width:radius*2,height:radius*2)),with:.color(color.opacity((1-t)*0.75)),lineWidth:u*0.035)
  }
 }
 private func pose()->(body:[Double],heading:HorseHeading,jump:CGFloat,direction:[Double],stride:Double,jumpPhase:Double?) {
  let route=game.route,running=game.running && !route.isEmpty
  let cursor=running ? min(game.runProgress()*Double(route.count),Double(route.count)-0.00001):0
  func onRoute(_ t:Double)->[Double] {let c=max(0,min(t,Double(route.count)-0.00001));return game.data.position(route[Int(c)],c.truncatingRemainder(dividingBy:1))}
  let raw=running ? onRoute(cursor):game.data.gates[game.startGate] ?? [-1,-1]
  var dir:[Double]=[1,0]
  if running{let a=onRoute(cursor-0.025),b=onRoute(cursor+0.025),length=max(0.0001,hypot(b[0]-a[0],b[1]-a[1]));dir=[(b[0]-a[0])/length,(b[1]-a[1])/length]}
  else if let p=game.data.gates[game.startGate]{let v=entryOutward(p);dir=[-v[0],-v[1]]}
  var jump:CGFloat=0,phase:Double?=nil
  if running{let step=route[Int(cursor)];if step.jump != nil{let road=game.data.road(step),local=cursor.truncatingRemainder(dividingBy:1),crossing=step.from==road.from ? (road.jumpAt ?? 0.5):1-(road.jumpAt ?? 0.5),distance=local-crossing;jump=CGFloat(cos(Double.pi/2*min(1,abs(distance)*8)))*u*0.14;if abs(distance)<0.2{phase=(distance+0.2)/0.4}}}
  return(raw,HorseHeading(dx:dir[0],dy:dir[1]),jump,dir,(cursor*3).truncatingRemainder(dividingBy:1),phase)
 }
}
private struct BoardPress {var piece:Placement?;var wasSelected=false;var moved=false;var ignored=false}
struct NativeBoard:View {
 @GestureState private var touching=false
 @State private var token=UUID()
 @State private var press:BoardPress?
 @ObservedObject var game:Game
 @ObservedObject var drag:NativeDrag
 var body:some View {
  GeometryReader{geo in
   let u=min(geo.size.width/6.3,geo.size.height/5.3),w=u*5.7,h=u*4.7
   VStack(spacing:0){
    ZStack{
     ZStack(alignment:.topLeading){
      BoardSurface(data:game.data,placed:game.placed,selected:game.running ? nil:game.selected,start:game.startGate,finish:game.finishGate,running:game.running).equatable()
       .contentShape(Rectangle()).gesture(boardGesture(u))
       .onChange(of:touching){_,active in if !active,press != nil{drag.release(token,game);press=nil}}
       .accessibilityElement(children:.contain).accessibilityLabel("棋盘").accessibilityChildren{pieceElements(u,w,h)}
      DragPreviewLayer(game:game,drag:drag,u:u)
     }.frame(width:w,height:h).projectionEffect(boardProjection(CGSize(width:w,height:h)))
      .overlay{HorseLayer(game:game,u:u).allowsHitTesting(false)}
      .overlay{ZStack{ForEach(game.data.gates.keys.sorted(),id:\.self){letter in gateButton(letter,u)}}}.background{GeometryReader{frame in Color.clear.preference(key:BoardFrameKey.self,value:frame.frame(in:.named("game")))}}.onPreferenceChange(BoardFrameKey.self){drag.board=$0}
    }.frame(width:u*6.3,height:u*5.3)
   }.frame(maxWidth:.infinity,maxHeight:.infinity)
  }
 }
 private func gateButton(_ letter:String,_ unit:CGFloat)->some View {
  let center=gateCenter(game.data.gates[letter]!,CGSize(width:5.7*unit,height:4.7*unit))
  let roles=[letter==game.startGate ? "起点":nil,letter==game.finishGate ? "终点":nil].compactMap{$0}.joined(separator:"、")
  let side=max(28,unit*0.45)
  return Button{if drag.owner==nil{game.show("gate:\(letter)")}}label:{Color.clear.frame(width:side,height:side).contentShape(Rectangle())}
   .buttonStyle(.plain).allowsHitTesting(game.level.solveEndpoints && !game.running)
   .accessibilityHidden(!game.level.solveEndpoints || game.running)
   .accessibilityLabel("入口 \(letter)").accessibilityValue(roles.isEmpty ? "未指定":roles)
   .position(center)
 }
 private func cell(_ location:CGPoint,_ u:CGFloat)->(x:Int,y:Int) {let point=drag.boardPoint(location);return(Int(floor((point.x-drag.board.minX)/u-0.35)),Int(floor((point.y-drag.board.minY)/u-0.35)))}
 private func boardGesture(_ u:CGFloat)->some Gesture {
  DragGesture(minimumDistance:0,coordinateSpace:.named("game")).updating($touching){_,state,_ in state=true}.onChanged{value in
   if press==nil{
    guard drag.claim(token,game) else{press=BoardPress(ignored:true);return}
    let(x,y)=cell(value.startLocation,u),hit=game.data.hit(game.placed,x,y)
    press=BoardPress(piece:hit,wasSelected:hit != nil && game.selected==hit?.id)
    if let hit{game.select(hit.id)}
   }
   guard var current=press,!current.ignored else{return}
   if !current.moved,hypot(value.translation.width,value.translation.height)>12{current.moved=true;press=current}
   if current.moved,drag.piece==nil,let p=current.piece{
    let point=drag.boardPoint(value.startLocation),at=CGPoint(x:point.x-drag.board.minX,y:point.y-drag.board.minY)
    drag.begin(token,game,p,value.startLocation,CGPoint(x:at.x/u-0.35-CGFloat(p.x),y:at.y/u-0.35-CGFloat(p.y)))
   }
   drag.move(token,value.location)
  }.onEnded{value in
   defer{press=nil}
   guard let current=press,!current.ignored,drag.owns(token) else{return}
   if drag.piece != nil{drag.move(token,value.location);drag.finish(token,game);return}
   if !current.moved{
    let(x,y)=cell(value.startLocation,u),onCell=(0..<5).contains(x) && (0..<4).contains(y)
    let selectedIsPlaced=game.placed.contains{$0.id==game.selected}
    if current.piece != nil{if current.wasSelected{game.rotate(game.turnMode == .ccw ? -1:1)}}
    // An empty cell places a rack piece; with a board piece selected, it only clears the selection.
    else if onCell && game.selected != nil && !selectedIsPlaced{game.place(x,y)}
    else if selectedIsPlaced{game.deselect()}
   }
   drag.release(token,game)
  }
 }
 /// VoiceOver elements per board piece, layered for accessibility only; touch still goes to the board.
 private func pieceElements(_ u:CGFloat,_ w:CGFloat,_ h:CGFloat)->some View {
  ZStack(alignment:.topLeading){
   Color.clear.frame(width:w,height:h)
   if !game.running {
    ForEach(game.placed,id:\.id){p in
     if game.data.stackMarker(p,game.placed) != nil{pieceElement(p,u)}
    }
    if let id=game.selected,!game.placed.contains(where:{$0.id==id}){
     ForEach(0..<20,id:\.self){cell in
      let x=cell%5,y=cell/5
      if game.data.hit(game.placed,x,y)==nil{
       Color.clear.frame(width:u,height:u).offset(x:(CGFloat(x)+0.35)*u,y:(CGFloat(y)+0.35)*u)
        .accessibilityLabel("第 \(y+1) 行第 \(x+1) 列，放入 \(id) 号拼板")
        .accessibilityAddTraits(.isButton).accessibilityAction{game.place(x,y)}
      }
     }
    }
   }
  }.frame(width:w,height:h,alignment:.topLeading)
 }
 private func pieceElement(_ p:Placement,_ u:CGFloat)->some View {
  let(tw,th)=game.data.dimensions(p.r)
  let covered = !game.data.coveredBy(p,game.placed).isEmpty
  let active:Bool=game.selected==p.id
  let value:String="第\(p.y+1)行第\(p.x+1)列，\(p.r*90)度"+(covered ? "，下层被遮挡":"")+(active ? "，已选中":"")
  let traits:AccessibilityTraits=active ? [.isButton,.isSelected]:.isButton
  let frame=CGRect(x:(CGFloat(p.x)+0.35)*u,y:(CGFloat(p.y)+0.35)*u,width:CGFloat(tw)*u,height:CGFloat(th)*u)
  return Color.clear.frame(width:frame.width,height:frame.height).offset(x:frame.minX,y:frame.minY)
   .accessibilityLabel("棋盘拼板 \(p.id) 号").accessibilityValue(value).accessibilityAddTraits(traits)
   .accessibilityAction{if active{game.rotate(game.turnMode == .ccw ? -1:1)}else{game.select(p.id)}}
   .accessibilityAction(named:"顺时针旋转90度"){guard game.turnMode != .ccw else{return};game.select(p.id);game.rotate(1)}
   .accessibilityAction(named:"逆时针旋转90度"){guard game.turnMode != .cw else{return};game.select(p.id);game.rotate(-1)}
   .accessibilityAction(named:"移回拼板区"){game.select(p.id);game.remove()}
 }
}

import Foundation
import ImageIO

// Headless iOS session tests on macOS: real game-data.json, shared JSON scenarios,
// a manual monotonic clock and in-memory storage. Arguments: game-data, scenarios, Resources dir.
@MainActor final class ManualClock {
 var now=0.0
 private var jobs:[(id:Int,at:Double,action:@MainActor ()->Void)]=[]
 private var nextId=0
 var scheduler:SessionScheduler {{[unowned self] seconds,action in
  nextId+=1;let id=nextId;jobs.append((id,now+seconds,action))
  return{[weak self] in self?.jobs.removeAll{$0.id==id}}
 }}
 func advance(ms:Int){
  let target=now+Double(ms)/1000
  while let job=jobs.filter({$0.at<=target+1e-9}).min(by:{$0.at<$1.at}){jobs.removeAll{$0.id==job.id};now=max(now,job.at);job.action()}
  now=target
 }
}
final class MemoryStore:ProgressStore {
 var records:[Int:ProgressRecord]=[:]
 var inProgressLevels:Set<Int> {Set(records.filter{$0.value.hasProgress}.keys)}
 func load(level:Int)->ProgressRecord? {records[level]}
 func save(_ record:ProgressRecord,level:Int){records[level]=record}
 func clearAll(){records.removeAll()}
}
final class MemoryLeaderboard:LeaderboardRepository {
 var scores:[Score]=[]
 func list(level:Int)->[Score] {scores.filter{$0.level==level}.sorted{$0.millis<$1.millis}}
 func save(_ score:Score){scores.append(score)}
}
struct ScenarioFile:Decodable {let schemaVersion:Int;let scenarios:[Scenario]}
struct Scenario:Decodable {let id:String;let level:Int;let fixture:String?;let openEndpoints:Bool?;let actions:[Action];let expect:Expect}
struct Action:Decodable {let op:String;let ms:Int?;let letter:String?;let id:Int?;let turns:Int?;let x:Int?;let y:Int?}
struct Expect:Decodable {let millis:Int?;let moves:Int?;let hints:Int?;let start:String?;let finish:String?;let rotation:Int?;let placed:Int?;let running:Bool?;let solved:Bool?;let scores:Int?;let inProgress:Bool?;let board:[Placement]?;let endpointPairs:Int?}

func check(_ ok:Bool,_ message:@autoclosure ()->String,line:Int=#line){if !ok{FileHandle.standardError.write("FAIL line \(line): \(message())\n".data(using:.utf8)!);exit(1)}}

@MainActor struct Harness {
 let clock=ManualClock(),store=MemoryStore(),scores=MemoryLeaderboard();let game:Game
 init(_ data:GameData){game=Game(data:data,repository:scores,store:store,now:{[clock] in clock.now},schedule:clock.scheduler)}
 /// "solution-pieces": every correct piece placed, no moves, hints or endpoints — via the real restore path.
 func start(_ id:Int,fixture:String?=nil,start:String?=nil,finish:String?=nil){
  let level=game.data.levels.first{$0.id==id}!
  if let fixture{check(fixture=="solution-pieces","unknown fixture \(fixture)");store.records[id]=ProgressRecord(placed:level.solution,moves:0,hints:0,elapsed:0,finished:false,start:start,finish:finish)}
  game.start(level)
 }
}

@main struct SessionTests {
 @MainActor static func main() throws {
  let args=CommandLine.arguments
  let data=try JSONDecoder().decode(GameData.self,from:Data(contentsOf:URL(fileURLWithPath:args[1])))
  let file=try JSONDecoder().decode(ScenarioFile.self,from:Data(contentsOf:URL(fileURLWithPath:args[2])))
  check(file.schemaVersion==1,"scenario schemaVersion \(file.schemaVersion)")
  check(!file.scenarios.isEmpty,"no shared scenarios")
  for s in file.scenarios{
   var scenarioData=data
   if s.openEndpoints==true{
    let raw=try Data(contentsOf:URL(fileURLWithPath:args[1]))
    var json=try JSONSerialization.jsonObject(with:raw) as! [String:Any]
    var levels=json["levels"] as! [[String:Any]]
    levels[s.level-1]["start"]=NSNull();levels[s.level-1]["finish"]=NSNull()
    json["levels"]=levels
    scenarioData=try JSONDecoder().decode(GameData.self,from:JSONSerialization.data(withJSONObject:json))
   }
   let h=Harness(scenarioData);h.start(s.level,fixture:s.fixture)
   for a in s.actions{
    switch a.op{
    case "advance":h.clock.advance(ms:a.ms ?? 0)
    case "pause":h.game.appDidEnterBackground()
    case "resume":h.game.appDidBecomeActive()
    case "hint":h.game.hint()
    case "undo":h.game.undo()
    case "choose-start":h.game.choose(a.letter ?? "",finish:false)
    case "choose-finish":h.game.choose(a.letter ?? "",finish:true)
    case "select":h.game.select(a.id ?? 0)
    case "rotate":h.game.rotate(a.turns ?? 1)
    case "place":h.game.place(a.x ?? 0,a.y ?? 0)
    case "check-run":h.game.checkRoute();h.clock.advance(ms:250)
    case "finish-run":h.game.finishRun()
    case "clear-progress":h.game.clearAllProgress()
    default:check(false,"\(s.id): unknown op \(a.op)")
    }
   }
   let g=h.game,e=s.expect
   if let v=e.board{check(g.placed==v,"\(s.id): board and stack order")}
   if let v=e.endpointPairs{check(g.matchingRoutes().count==v,"\(s.id): endpoint pairs")}
   if let v=e.millis{check(g.millis==v,"\(s.id): millis \(g.millis) != \(v)")}
   if let v=e.moves{check(g.moves==v,"\(s.id): moves \(g.moves) != \(v)")}
   if let v=e.hints{check(g.hints==v,"\(s.id): hints \(g.hints) != \(v)")}
   if let v=e.start{check(g.chosenStart==v,"\(s.id): start '\(g.chosenStart)' != '\(v)'")}
   if let v=e.finish{check(g.chosenFinish==v,"\(s.id): finish '\(g.chosenFinish)' != '\(v)'")}
   if let v=e.rotation{check(g.rotation==v,"\(s.id): rotation")}
   if let v=e.placed{check(g.placed.count==v,"\(s.id): placed")}
   if let v=e.running{check(g.running==v,"\(s.id): running")}
   if let v=e.solved{check(g.solved(s.level)==v,"\(s.id): solved")}
   if let v=e.scores{check(h.scores.scores.count==v,"\(s.id): scores")}
   if let v=e.inProgress{check(g.inProgress(s.level)==v,"\(s.id): in progress")}
  }
  try iosSpecific(data,resources:URL(fileURLWithPath:args[3]))
  print("Swift session: \(file.scenarios.count) shared scenarios plus run timing, dialogs, restore, orientation, cache and art checks passed.")
 }

 @MainActor static func iosSpecific(_ data:GameData,resources:URL) throws {
  do {
   let h=Harness(data),g=h.game;h.start(3,fixture:"solution-pieces");h.clock.advance(ms:250)
   h.clock.advance(ms:1000);let progress=g.runProgress();g.appDidEnterBackground();h.clock.advance(ms:60000)
   check(g.running && abs(g.runProgress()-progress)<0.00001 && h.scores.scores.count==1,"background freezes the run")
   g.appDidBecomeActive();h.clock.advance(ms:500);check(g.running && g.runProgress()>progress,"run resumes from paused position")
  }
  do {
   let suite="racingclub-migration-\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
   defer{defaults.removePersistentDomain(forName:suite)}
   let legacy="{\"placed\":[],\"moves\":1,\"hints\":0,\"elapsed\":2,\"finished\":false,\"start\":\"A\",\"finish\":\"\"}".data(using:.utf8)!
   defaults.set(legacy,forKey:"level-65");defaults.set(Data("broken".utf8),forKey:"level-66")
   let bad=ProgressRecord(placed:[Placement(id:1,x:Int.max,y:0,r:0)],moves:Int.max,hints:Int.max,elapsed:1e100,finished:false,start:"Z",finish:nil,updatedAt:100)
   defaults.set(try JSONEncoder().encode(bad),forKey:"level-76")
   let oldFinished=ProgressRecord(placed:[],moves:0,hints:0,elapsed:0,finished:true,start:nil,finish:nil)
   defaults.set(try JSONEncoder().encode(oldFinished),forKey:"level-3")
   let ids=data.levels.map(\.id),store=UserDefaultsProgressStore(defaults:defaults,levels:ids),board=LocalLeaderboard(defaults:defaults)
   board.save(Score(level:4,millis:900,moves:2,hints:0,timestamp:Date()))
   let clock=ManualClock(),g=Game(data:data,repository:board,store:store,now:{clock.now},schedule:clock.scheduler)
   check(g.solved(3) && !g.solved(4) && g.inProgress(65),"only explicit legacy completion migrates; endpoint-only game resumes")
   check(g.selectedDifficultyId==data.levels[64].difficultyId && g.recommendedLevel(g.selectedDifficultyId).id == 65,"most recent unfinished endpoint progress is recommended")
   check(!g.inProgress(76) && !data.fits(bad.placed[0]),"invalid coordinates do not create a resumable game")
   g.start(data.levels[75]);check(g.millis==0 && g.moves==0 && g.hints==0,"invalid counters ignored")
   check(defaults.data(forKey:"level-65")==legacy && defaults.data(forKey:"level-v2-65") != nil,"migration retains the legacy record")
   g.clearAllProgress()
   let reopened=UserDefaultsProgressStore(defaults:defaults,levels:ids)
   let restarted=Game(data:data,repository:board,store:reopened,now:{clock.now},schedule:clock.scheduler)
   check(restarted.solvedLevels.isEmpty && board.list(level:4).count==1,"clear survives restart while scores remain")
  }
  // A dialog opened inside the 250 ms window cancels the run; nothing is scored while it is open.
  do{
   let h=Harness(data),g=h.game;h.start(3,fixture:"solution-pieces")
   check(g.isRunPending && !g.running,"restored solution should wait 250 ms")
   h.clock.advance(ms:100);g.show("help")
   check(!g.isRunPending && !g.clockRunning,"dialog must cancel the pending run and stop the clock")
   h.clock.advance(ms:5000)
   check(!g.running && h.scores.scores.isEmpty && g.millis==100,"no score while dialog open")
   g.close();check(g.isRunPending,"closing re-checks the route")
   h.clock.advance(ms:249);check(!g.running,"still waiting")
   h.clock.advance(ms:1);check(g.running && h.scores.scores.count==1 && h.scores.scores[0].millis==350,"run starts and scores once at 350 ms, got \(h.scores.scores.map(\.millis))")
   check(!g.clockRunning && h.store.records[3]!.finished,"running stops the clock and saves finished")
   g.show("rank");check(g.dialog.isEmpty,"no dialogs during the run")
   h.clock.advance(ms:Int(g.runDuration*1000)+10)
   check(g.screen=="win" && g.runState == .finished && h.scores.scores.count==1,"natural finish, single score")
   g.finishRun();check(h.scores.scores.count==1 && g.solved(3),"skip after finish does nothing")
  }
  // Skip during the run, backgrounding and navigation.
  do{
   let h=Harness(data),g=h.game;h.start(3,fixture:"solution-pieces")
   g.appDidEnterBackground();check(!g.isRunPending,"background cancels pending run")
   h.clock.advance(ms:1000);check(!g.running && h.scores.scores.isEmpty,"no run in background")
   g.appDidBecomeActive();h.clock.advance(ms:250);check(g.running,"run after returning")
   g.finishRun();check(g.screen=="win" && h.scores.scores.count==1,"skip records nothing new")
   h.clock.advance(ms:60_000);check(h.scores.scores.count==1 && g.screen=="win","finish timer cancelled by skip")
   h.start(4,fixture:"solution-pieces");g.home();h.clock.advance(ms:1000)
   check(g.screen=="home" && h.scores.scores.count==1,"leaving the level cancels its pending run")
   h.start(4,fixture:"solution-pieces");g.beginDrag();h.clock.advance(ms:1000)
   check(!g.running,"no run while a finger is down");g.endDrag();h.clock.advance(ms:250);check(g.running,"run after the drag ends")
  }
  // Endpoint choice validation and restore validation.
  do{
   let h=Harness(data),g=h.game;h.start(65)
   g.show("finish");g.choose("B");check(g.chosenFinish=="B" && g.dialog.isEmpty && g.moves==1,"dialog choose sets finish")
   g.choose("A",finish:false);g.choose("A",finish:true);check(g.chosenStart=="A" && g.chosenFinish=="A","both ends may be the same")
   h.start(3);g.choose("A",finish:false);check(g.chosenStart=="" && g.moves==0,"fixed-endpoint level ignores choices")
   h.store.records[65]=ProgressRecord(placed:[],moves:2,hints:0,elapsed:1,finished:false,start:"Z",finish:"B")
   h.start(65);check(g.chosenStart=="" && g.chosenFinish=="B" && g.moves==2,"restore drops unknown letters")
   h.store.records[3]=ProgressRecord(placed:[],moves:0,hints:0,elapsed:0,finished:false,start:"A",finish:"B")
   h.start(3);check(g.chosenStart=="" && g.startGate=="E","fixed endpoints are never overridden")
   let l65=data.levels.first{$0.id==65}!
   h.start(65,fixture:"solution-pieces",start:l65.solutionStart,finish:l65.solutionFinish)
   g.show("help");g.hint();check(g.hints==0,"already-correct endpoints cost nothing")
  }
  // Placement hint is undoable, hint marker stays.
  do{
   let h=Harness(data),g=h.game;h.start(3)
   g.hint();check(g.placed.count==1 && g.hints==1 && g.moves==1,"piece hint")
   g.undo();check(g.placed.isEmpty && g.hints==1 && g.moves==0,"undo keeps hint marker")
  }
  // Four quarter-turns about the center return home; clearing progress is not one undo.
  do{
   let h=Harness(data),g=h.game;h.start(3)
   g.select(1);g.place(1,1);let home=g.placed.last!
   for _ in 0..<4{g.rotate(1)};check(g.placed.last!==home,"four clockwise turns return")
   for _ in 0..<4{g.rotate(-1)};check(g.placed.last!==home,"four counterclockwise turns return")
   g.setTurnMode(.cw);check(g.turnMode.actions==[1,0],"clockwise only")
   g.setTurnMode(.ccw);check(g.turnMode.actions==[-1,0],"counterclockwise only")
   g.hint();h.store.records[4]=ProgressRecord(placed:[Placement(id:1,x:0,y:0,r:0)],moves:1,hints:0,elapsed:1,finished:false,start:nil,finish:nil)
   g.clearAllProgress();check(g.placed.isEmpty && g.moves==0 && !g.inProgress(3) && !g.inProgress(4),"progress cleared")
   g.undo();check(g.placed.isEmpty,"clear is not one undo step")
  }
  // Orientation: rack pieces enter at 0°, placed pieces keep their own rotation; drop ignores selection.
  do{
   let h=Harness(data),g=h.game;h.start(3)
   g.select(5);g.place(0,0);g.rotate(1);check(g.placed.last!.r==1,"rotated")
   g.remove();check(g.rotation==0,"returned piece re-enters at 0°")
   g.place(0,0);check(g.placed.last!.r==0,"tap after return places at 0°")
   g.rotate(1);g.select(1);g.drop(Placement(id:5,x:3,y:0,r:1))
   check(g.placed.first{$0.id==5}==Placement(id:5,x:3,y:0,r:1) && g.selected==5,"drop commits its own piece")
   check(!g.placed.contains{$0.id==1},"selected rack piece untouched")
   let moves=g.moves;g.drop(Placement(id:5,x:3,y:0,r:1));check(g.moves==moves,"dropping in place is not a move")
   g.drop(Placement(id:5,x:4,y:0,r:0));check(g.message.contains("超出") && g.moves==moves,"out-of-bounds drop kept")
   g.deselect();check(g.selected==nil,"deselect")
  }
  // Leaderboard reads come from memory; progress summary follows writes.
  do{
   let h=Harness(data),g=h.game;h.start(3)
   g.select(1);g.place(4,1)
   check(g.placed==[Placement(id:1,x:4,y:1,r:1)] && g.moves==1 && g.message.isEmpty,"right-column tap auto-turns as one move")
   g.undo();check(g.placed.isEmpty && g.moves==0,"auto-turn and placement undo together")
   g.select(1);g.place(4,3)
   check(g.placed==[Placement(id:1,x:4,y:1,r:1)] && g.moves==1,"bottom-right tap turns and nudges upward")
   for r in 0...3{for x in 0...4{for y in 0...3{
    let p=Placement(id:7,x:x,y:y,r:r),first=data.initialPlacement(p)
    check(data.fits(first) && first.r==(data.fits(p) ? r:(r+1)%4),"first-tap fit across board")
    if data.fits(p){check(first==p,"valid taps preserve location and orientation")}
   }}}
  }
  do{
   let suite="racingclub-session-tests-\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
   defer{defaults.removePersistentDomain(forName:suite)}
   let board=LocalLeaderboard(defaults:defaults)
   board.save(Score(level:7,millis:900,moves:5,hints:0,timestamp:Date()))
   check(LocalLeaderboard(defaults:defaults).list(level:7).count==1,"scores persisted")
   defaults.removeObject(forKey:"scores-v1")
   check(board.list(level:7).count==1,"list served from memory, not UserDefaults")
   for i in 0..<12{board.save(Score(level:7,millis:1000+i,moves:1,hints:0,timestamp:Date()))}
   check(board.list(level:7).count==10 && board.list(level:7)[0].millis==900,"ten best per level")
   let store=UserDefaultsProgressStore(defaults:defaults,levels:data.levels.map(\.id))
   check(store.inProgressLevels.isEmpty,"fresh summary")
   store.save(ProgressRecord(placed:[Placement(id:1,x:0,y:0,r:0)],moves:1,hints:0,elapsed:1,finished:false,start:nil,finish:nil),level:2)
   check(store.inProgressLevels==[2] && UserDefaultsProgressStore(defaults:defaults,levels:data.levels.map(\.id)).inProgressLevels==[2],"summary updated on write and rebuilt on launch")
   store.save(ProgressRecord(placed:[Placement(id:1,x:0,y:0,r:0)],moves:1,hints:0,elapsed:1,finished:true,start:nil,finish:nil),level:2)
   check(store.inProgressLevels.isEmpty,"finished level leaves summary")
  }
  // Design tokens: contrast and number ink parity with Android.
  check(contrastRatio(Design.coveredAmber,"#ffffff")>=4.5,"covered tag contrast")
  check(contrastRatio(Design.inProgressAmber,Design.plaqueFaces[1])>=4.5,"in-progress text contrast")
  for d in data.difficulties{for bg in Design.plaqueFaces+[Design.paper]{check(contrastRatio(Design.legibleInk(d.color,on:Design.plaqueFaces+[Design.paper]),bg)>=4.5,"\(d.id) label on \(bg)")}}
  check(Design.legibleInk("#426b35")=="#426b35","already legible colors are unchanged")
  check((1...10).filter(Design.numberInkIsDark)==[2,3,7],"dark number ink set")
  check(contrastRatio(Design.roadNumberInk,Design.roadNumberFace)>=7,"road numeral contrast exceeds 7:1")
  for id in 1...10{for r in 0...3{
   let p=Placement(id:id,x:0,y:0,r:r),label=roadNumberLayout(data,p),size=data.dimensions(r)
   check(label.font>=0.22,"road numerals never shrink")
   check(label.bounds.minX>=0.04 && label.bounds.minY>=0.04 && label.bounds.maxX<=Double(size.0)-0.04 && label.bounds.maxY<=Double(size.1)-0.04,"\(id)/\(r) numeral stays on its own tile")
   let piece=data.pieces.first{$0.id==id}!,rail=data.rotate([piece.gate[0]/100,piece.gate[1]/100],r)
   let points=piece.paths.filter{$0.jump==id}.flatMap{$0.samples}.map{data.rotate($0,r)}
   check(hypot(rail[0]-label.center[0],rail[1]-label.center[1])<0.36,"\(id)/\(r) numeral stays next to its own rail")
   check(points.map{hypot($0[0]-label.center[0],$0[1]-label.center[1])}.min()!<0.20,"\(id)/\(r) numeral stays on its obstacle road")
   for unit in [20.0,24,32,48]{
    let card=CGRect(x:-0.65,y:0.04,width:Double(size.0)+1.3,height:Double(size.1)-0.08)
    let preview=roadNumberLayout(data,p,minimumFont:11/unit,available:card)
    check(preview.font*unit>=10.99,"rack numerals retain their physical font size")
    check(preview.bounds.minX>=card.minX-0.0001 && preview.bounds.minY>=card.minY-0.0001 && preview.bounds.maxX<=card.maxX+0.0001 && preview.bounds.maxY<=card.maxY+0.0001,"rack numeral stays in its own card")
    check(hypot(rail[0]-preview.center[0],rail[1]-preview.center[1])<0.75,"rack numeral stays beside its rail")
   }
   for unit in [52.0,56,74,100]{
    let button=max(24,min(44,(2*unit-8)/3,0.64*unit-5)),vertical=r%2==1
    let width=vertical ? button:button*3+8,height=vertical ? button*3+8:button
    let x=vertical ? unit-3-button:(2*unit-width)/2,y=vertical ? (2*unit-height)/2:unit-3-button
    let blocked=CGRect(x:x/unit,y:y/unit,width:width/unit,height:height/unit)
    check(!roadNumberLayout(data,p,avoiding:[blocked]).bounds.intersects(blocked),"\(id)/\(r) numeral clears dense-board controls at \(unit)")
   }
  }}
  check([HorseHeading(dx:1,dy:0),HorseHeading(dx:1,dy:1),HorseHeading(dx:0,dy:1),HorseHeading(dx:-1,dy:1),HorseHeading(dx:-1,dy:0),HorseHeading(dx:-1,dy:-1),HorseHeading(dx:0,dy:-1),HorseHeading(dx:1,dy:-1)]==HorseHeading.allCases,"eight headings")
  // Art: every bundled bitmap loads from the Resources folder, downsampled; horses are trimmed.
  let art=ArtLibrary(directory:resources)
  for name in ArtLibrary.allNames{
   guard let image=art.image(name) else{check(false,"missing art \(name)");return}
   let limit=name.hasPrefix("horse_") ? ArtLibrary.horseSize:ArtLibrary.sizes[name]!
   check(max(image.width,image.height)<=limit,"\(name) not downsampled")
  }
  for heading in HorseHeading.allCases{
   let trimmed=art.horse(heading)!,full=CGImageSourceCreateWithURL(resources.appendingPathComponent("\(heading.asset).png") as CFURL,nil)!
   let props=CGImageSourceCopyPropertiesAtIndex(full,0,nil) as! [CFString:Any],w=props[kCGImagePropertyPixelWidth] as! Int,h=props[kCGImagePropertyPixelHeight] as! Int
   let scale=Double(ArtLibrary.horseSize)/Double(max(w,h))
   check(Double(trimmed.width)<Double(w)*scale-1 || Double(trimmed.height)<Double(h)*scale-1,"\(heading.asset) transparent margin trimmed")
  }
 }
}

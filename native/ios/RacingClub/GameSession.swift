import Foundation
import Combine

/// Runs `action` after a delay and returns a cancel closure. Tests inject a manual clock.
typealias SessionScheduler = (_ seconds:Double,_ action:@escaping @MainActor ()->Void)->(()->Void)

/// One level in play: placement, endpoints, clock, automatic route run and score.
/// Pure Foundation/Combine so the whole state machine runs in macOS command-line tests.
@MainActor final class Game:ObservableObject {
 enum RunState:Equatable {case idle,pending,running,finished}
 static let runDelay=0.25
 static let secondsPerStep=1.35
 let data:GameData;let repository:any LeaderboardRepository;let store:any ProgressStore
 private let now:()->Double;private let schedule:SessionScheduler
 @Published var screen="home"
 @Published private(set) var level:Level
 @Published private(set) var placed:[Placement]=[]
 @Published private(set) var selected:Int?
 @Published private(set) var moves=0
 @Published private(set) var hints=0
 @Published var message=""
 @Published private(set) var runState=RunState.idle
 @Published private(set) var dialog=""
 @Published private(set) var elapsed=0.0
 @Published var selectedDifficultyId="starter"
 @Published private(set) var turnMode=TurnMode.both
 @Published private(set) var chosenStart=""
 @Published private(set) var chosenFinish=""
 @Published private(set) var route:[RouteStep]=[]
 @Published private(set) var runStartedAt:Double?
 @Published private(set) var solvedLevels:Set<Int>=[]
 @Published private(set) var inProgressLevels:Set<Int>=[]
 @Published private(set) var bestMillis:[Int:Int]=[:]
 private(set) var foreground=true
 private(set) var dragging=false
 /// Published so the clock label can pause its own timeline; changes only on start/stop.
 @Published private var started:Double?
 var clockRunning:Bool {started != nil}
 private var history:[(placed:[Placement],moves:Int,hints:Int,start:String,finish:String)]=[]
 private var generation=0,nextToken=0,pendingToken:Int?,runToken:Int?
 private var cancelPending:(()->Void)?,cancelFinish:(()->Void)?
 @Published private var trayRotation=0
 private var pausedRunProgress=0.0
 private(set) var previousBest:Score?

 init(data:GameData,repository:any LeaderboardRepository,store:any ProgressStore,now:@escaping ()->Double,schedule:@escaping SessionScheduler){
  self.data=data;self.repository=repository;self.store=store;self.now=now;self.schedule=schedule;level=data.levels[0]
  for l in data.levels{if let best=repository.list(level:l.id).first{bestMillis[l.id]=best.millis};if store.load(level:l.id)?.finished == true{solvedLevels.insert(l.id)}}
  if let completion=store as? any CompletionStore {solvedLevels.formUnion(completion.completedLevels)}
  for l in data.levels where store.inProgressLevels.contains(l.id) {
   guard let record=store.load(level:l.id),!record.finished else{continue}
   let hasEndpoint=l.solveEndpoints && [record.start,record.finish].contains{data.gates[$0 ?? ""] != nil}
   if hasEndpoint || record.placed.contains(where:{l.sequence.contains($0.id) && data.fits($0)}) {inProgressLevels.insert(l.id)}
  }
  selectedDifficultyId=recommendedLevel().difficultyId
 }
 /// App default: bundled data, UserDefaults storage and the monotonic uptime clock.
 convenience init(){
  let url=Bundle.main.url(forResource:"game-data",withExtension:"json")!
  let data=try!JSONDecoder().decode(GameData.self,from:Data(contentsOf:url))
  self.init(data:data,repository:LocalLeaderboard(),store:UserDefaultsProgressStore(levels:data.levels.map(\.id)),now:{ProcessInfo.processInfo.systemUptime},schedule:Game.taskScheduler)
  if let saved=UserDefaults.standard.string(forKey:"turn-mode"),let mode=TurnMode(rawValue:saved){turnMode=mode}
 }
 static let taskScheduler:SessionScheduler={seconds,action in
  let task=Task{@MainActor in try? await Task.sleep(for:.milliseconds(Int(seconds*1000)));if !Task.isCancelled{action()}}
  return{task.cancel()}
 }

 var running:Bool {runState == .running}
 var startGate:String {level.start.isEmpty ? chosenStart:level.start}
 var finishGate:String {level.finish.isEmpty ? chosenFinish:level.finish}
 var rotation:Int {placed.first{$0.id==selected}?.r ?? trayRotation}
 var stars:Int {hints==0 ? 3 : (hints*2<=level.requiredPieces.count ? 2:1)}
 func recommendedLevel(_ difficultyId:String? = nil)->Level {
  let candidates=data.levels.filter{difficultyId == nil || $0.difficultyId == difficultyId}
  let levels=candidates.isEmpty ? data.levels:candidates
  return levels.filter{inProgress($0.id)}.max{(store.load(level:$0.id)?.updatedAt ?? 0)<(store.load(level:$1.id)?.updatedAt ?? 0)} ?? levels.first{!solved($0.id)} ?? levels[0]
 }
 var time:Double {elapsed+(started.map{now()-$0} ?? 0)}
 var millis:Int {Int((time*1000).rounded())}
 var isRunPending:Bool {runState == .pending}
 var runDuration:Double {Double(route.count)*Game.secondsPerStep}
 func runProgress()->Double {guard running,runDuration>0 else{return runState == .finished ? 1:0};guard let s=runStartedAt else{return pausedRunProgress};return min(1,max(0,(now()-s)/runDuration))}
 func solved(_ id:Int)->Bool {solvedLevels.contains(id)}
 func inProgress(_ id:Int)->Bool {inProgressLevels.contains(id)}
 var canUndo:Bool {!history.isEmpty}
 private var canEdit:Bool {screen=="game" && !running}

 // MARK: clock
 private func suspendClock(){if let s=started{elapsed+=now()-s};started=nil}
 private func resumeClock(){if started==nil && screen=="game" && runState != .running && runState != .finished && dialog.isEmpty && foreground{started=now()}}
 func appDidEnterBackground(){if running{pausedRunProgress=runProgress();runStartedAt=nil;cancelFinish?();cancelFinish=nil;runToken=nil};foreground=false;dragging=false;cancelPendingRun();suspendClock();save()}
 func appDidBecomeActive(){
  foreground=true
  if running && runStartedAt == nil {runStartedAt=now()-pausedRunProgress*runDuration;scheduleFinish()}
  resumeClock();checkRoute()
 }

 // MARK: persistence
 func save(){
  guard screen != "home" else{return}
  store.save(ProgressRecord(placed:placed,moves:moves,hints:hints,elapsed:time,finished:running || screen=="win",start:chosenStart,finish:chosenFinish,updatedAt:Date().timeIntervalSince1970),level:level.id)
  if store.inProgressLevels.contains(level.id){inProgressLevels.insert(level.id)}else{inProgressLevels.remove(level.id)}
 }
 private func leave(){suspendClock();cancelPendingRun();cancelFinish?();cancelFinish=nil;runToken=nil;save();generation+=1}
 func start(_ l:Level){
  leave()
  level=l;selectedDifficultyId=l.difficultyId;screen="game";runState = .idle;dialog="";placed=[];moves=0;hints=0;elapsed=0;history=[];route=[];runStartedAt=nil;chosenStart="";chosenFinish="";message="";trayRotation=0;previousBest=repository.list(level:l.id).first;dragging=false
  if let p=store.load(level:l.id),!p.finished{
   for tile in p.placed where l.sequence.contains(tile.id) && data.fits(tile){placed.removeAll{$0.id==tile.id};placed.append(tile)}
   moves=(0...Int(Int32.max)).contains(p.moves) ? p.moves:0
   hints=(0...Int(Int32.max)).contains(p.hints) ? p.hints:0
   elapsed=(0...Double(Int.max/2000)).contains(p.elapsed) ? p.elapsed:0
   if l.solveEndpoints{chosenStart=validGate(p.start);chosenFinish=validGate(p.finish)}
  }
  selected=l.requiredPieces.first{n in !placed.contains{$0.id==n}}
  resumeClock();checkRoute()
 }
 private func validGate(_ letter:String?)->String {letter.flatMap{data.gates[$0] != nil ? $0:nil} ?? ""}
 func home(){leave();runState = .idle;dialog="";screen="home"}

 // MARK: editing
 func select(_ id:Int){
  guard canEdit,level.requiredPieces.contains(id) else{return};if selected != id{trayRotation=0};selected=id;message=""
  if let p=placed.first(where:{$0.id==id}),placed.last?.id != id{placed.removeAll{$0.id==id};placed.append(p);save()}
 }
 func deselect(){selected=nil}
 private func remember(){history.append((placed,moves,hints,chosenStart,chosenFinish))}
 /// Places the selected piece; used only for rack pieces that are not on the board yet.
 func place(_ x:Int,_ y:Int){guard let id=selected else{return};let p=Placement(id:id,x:x,y:y,r:rotation);drop(placed.contains{$0.id==id} ? p:data.initialPlacement(p))}
 /// Commits a specific piece, independent of any selection changed by another touch.
 func drop(_ p:Placement){
  guard canEdit,level.requiredPieces.contains(p.id) else{return}
  guard data.fits(p) else{message="超出棋盘边界，已保留原位";return}
  selected=p.id
  guard placed.first(where:{$0.id==p.id}) != p else{return}
  remember();placed.removeAll{$0.id==p.id};placed.append(p);moves+=1;changed()
 }
 func rotate(_ quarterTurns:Int=1){
  guard canEdit,let id=selected else{return}
  guard let i=placed.firstIndex(where:{$0.id==id}) else{trayRotation=((trayRotation+quarterTurns%4)%4+4)%4;return}
  let p=data.turnedInside(placed[i],quarterTurns);remember();placed.remove(at:i);placed.append(p);moves+=1;changed()
 }
 func remove(){guard canEdit,let id=selected,placed.contains(where:{$0.id==id}) else{return};remember();placed.removeAll{$0.id==id};trayRotation=0;moves+=1;changed()}
 func undo(){guard canEdit,let last=history.popLast() else{return};placed=last.placed;trayRotation=0;moves=last.moves;hints=max(hints,last.hints);chosenStart=last.start;chosenFinish=last.finish;changed()}
 func reset(){guard canEdit else{return};remember();placed=[];chosenStart="";chosenFinish="";trayRotation=0;selected=level.requiredPieces.first;moves+=1;changed()}
 func setTurnMode(_ mode:TurnMode){guard turnMode != mode else{return};turnMode=mode;UserDefaults.standard.set(mode.rawValue,forKey:"turn-mode")}
 /// Clears every level's layout and completion. Best scores stay. The open board starts over.
 func clearAllProgress(){
  guard !running else{return}
  cancelPendingRun()
  store.clearAll();inProgressLevels=[]
  solvedLevels=[]
  guard screen != "home" else{return}
  screen="game";runState = .idle;route=[];runStartedAt=nil;trayRotation=0;history=[];placed=[];chosenStart="";chosenFinish="";selected=level.requiredPieces.first;moves=0;hints=0;elapsed=0;started=nil;message=""
  save();resumeClock()
 }
 func hint(){
  guard canEdit else{return}
  if let p=level.solution.first(where:{!placed.contains($0)}){
   remember();placed=placed.filter{$0.id != p.id && !data.overlaps(p,$0)}+[p];selected=p.id;moves+=1;hints+=1;changed();return
  }
  // From level 65 the last hint reveals both endpoints, once; an already correct answer costs nothing.
  guard level.solveEndpoints,chosenStart != level.solutionStart || chosenFinish != level.solutionFinish else{return}
  remember();chosenStart=level.solutionStart;chosenFinish=level.solutionFinish;moves+=1;hints+=1;changed()
 }
 func choose(_ letter:String,finish:Bool?=nil){
  guard canEdit,level.solveEndpoints,data.gates[letter] != nil else{return}
  let isFinish=finish ?? (dialog=="finish")
  remember();if isFinish{chosenFinish=letter}else{chosenStart=letter};moves+=1
  dialog="";resumeClock();changed()
 }
 private func changed(){message="";save();checkRoute()}

 // MARK: dialogs and gestures
 func show(_ type:String){guard !running else{return};cancelPendingRun();suspendClock();save();dialog=type}
 func close(){guard !dialog.isEmpty else{return};dialog="";resumeClock();checkRoute()}
 func beginDrag(){dragging=true;cancelPendingRun()}
 func endDrag(){guard dragging else{return};dragging=false;checkRoute()}

 // MARK: automatic run
 private var mayRun:Bool {screen=="game" && runState == .idle && dialog.isEmpty && foreground && !dragging}
 func matchingRoutes()->[[RouteStep]] {
  guard placed.count==level.requiredPieces.count,!data.hasOverlap(placed) else{return []}
  let starts=startGate.isEmpty ? data.gates.keys.sorted():[startGate]
  let finishes=finishGate.isEmpty ? data.gates.keys.sorted():[finishGate]
  return starts.flatMap{start in finishes.compactMap{finish in data.trace(level,placed,start:start,finish:finish)}}
 }
 private func currentRoute()->[RouteStep]? {
  let routes=matchingRoutes()
  return routes.count==1 ? routes.first:nil
 }
 private func cancelPendingRun(){cancelPending?();cancelPending=nil;pendingToken=nil;if runState == .pending{runState = .idle}}
 /// A solved board waits briefly, then re-checks every condition before the clock stops.
 func checkRoute(){
  cancelPendingRun()
  guard mayRun,currentRoute() != nil else{return}
  nextToken+=1;let token=nextToken,gen=generation
  pendingToken=token;runState = .pending
  cancelPending=schedule(Game.runDelay){[weak self] in self?.firePendingRun(token,gen)}
 }
 private func firePendingRun(_ token:Int,_ gen:Int){
  guard pendingToken==token else{return}
  cancelPending=nil;pendingToken=nil;runState = .idle
  guard gen==generation,mayRun,let valid=currentRoute() else{return}
  if level.solveEndpoints {
   let first=valid.first!,last=valid.last!
   if chosenStart.isEmpty{chosenStart=data.gates.first{$0.value==data.ports(first.piece)[first.from]}?.key ?? ""}
   if chosenFinish.isEmpty{chosenFinish=data.gates.first{$0.value==data.ports(last.piece)[last.to]}?.key ?? ""}
  }
  beginRun(valid)
 }
 private func beginRun(_ valid:[RouteStep]){
  suspendClock();runState = .running;route=valid;runStartedAt=now();message=""
  let score=Score(level:level.id,millis:Int((elapsed*1000).rounded()),moves:moves,hints:hints,timestamp:Date())
  previousBest=repository.list(level:level.id).first;repository.save(score);solvedLevels.insert(level.id);(store as? any CompletionStore)?.markCompleted(level.id);bestMillis[level.id]=repository.list(level:level.id).first?.millis ?? score.millis
  save()
  scheduleFinish()
 }
 private func scheduleFinish(){nextToken+=1;let token=nextToken;runToken=token;cancelFinish=schedule(max(0,runDuration*(1-runProgress()))){[weak self] in if self?.runToken==token{self?.finishRun()}}}
 /// Natural end or "skip": the score was recorded once when the run began.
 func finishRun(){guard running else{return};cancelFinish?();cancelFinish=nil;runToken=nil;runState = .finished;screen="win";save()}
}

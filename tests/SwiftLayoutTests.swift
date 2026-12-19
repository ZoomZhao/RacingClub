import SwiftUI
import ImageIO

@main struct LayoutTests {
 @MainActor static func main() async throws {
  let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
  let suite = "RacingClubLayout-" + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  let url = Bundle.main.url(forResource: "game-data", withExtension: "json")!
  let data = try JSONDecoder().decode(GameData.self, from: Data(contentsOf: url))
  final class Clock { var now=0.0 }
  let clock=Clock()
  let game = Game(data: data, repository: LocalLeaderboard(defaults: defaults),
                  store: UserDefaultsProgressStore(defaults: defaults, levels: data.levels.map(\.id)),
                  now: { clock.now }, schedule: Game.taskScheduler)
  precondition(preloadHorseMesh())
  let drag = NativeDrag()
  drag.board = CGRect(x: 12, y: 20, width: 342, height: 282)
  for x in 0..<5 {
   for y in 0..<4 {
    for offset in [0.001, 0.5, 0.999] {
     let local = CGPoint(x:(Double(x)+0.35+offset)*drag.unit, y:(Double(y)+0.35+offset)*drag.unit)
     let projected = boardProject(local, drag.board.size)
     let restored = drag.boardPoint(CGPoint(x: projected.x+drag.board.minX, y: projected.y+drag.board.minY))
     precondition(abs(restored.x-drag.board.minX-local.x) < 0.001 && abs(restored.y-drag.board.minY-local.y) < 0.001)
    }
   }
  }
  for count in 1...10 {
   let rack = RackLayout(count: count, size: CGSize(width: 268, height: 156))
   let rows = (count+rack.columns-1)/rack.columns
   precondition(rack.fits && rack.height >= 44 && rack.width >= 44)
   precondition(rack.height*CGFloat(rows)+RackLayout.gap*CGFloat(rows-1)<=156)
  }
  let levels = [1, 65, 76, 80]
  for (width, height) in [(667, 375), (750, 369), (1024, 768)] {
   @MainActor func snapshot(_ screen: String) throws {
    let view = ClubView(game: game).frame(width: CGFloat(width), height: CGFloat(height))
     .environment(\.locale, Locale(identifier: "zh_CN")).buttonStyle(.plain)
    let renderer = ImageRenderer(content: view)
    guard let image = renderer.cgImage, image.width == width, image.height == height else {
     throw CocoaError(.fileWriteUnknown)
    }
    let url = output.appendingPathComponent("\(width)x\(height)-\(screen).png")
    guard let file = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
     throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(file, image, nil)
    guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
   }
   game.home()
   try snapshot("home")
   for id in levels {
    game.start(game.data.levels[id - 1])
    game.clearAllProgress()
    try snapshot("level-\(id)")
   }
   game.start(game.data.levels[64])
   game.clearAllProgress()
   let previousCount=game.repository.list(level:65).count
   game.select(4)
   game.rotate()
   let tile=Placement(id:4,x:0,y:0,r:game.rotation)
   let token=UUID()
   precondition(drag.claim(token,game) && !drag.claim(UUID(),game))
   let target=boardProject(CGPoint(x:0.85*drag.unit,y:1.35*drag.unit),drag.board.size)
   drag.begin(token,game,tile,CGPoint(x:target.x+drag.board.minX,y:target.y+drag.board.minY))
   precondition(drag.candidate==tile && drag.problem(game).isEmpty)
   drag.finish(token,game)
   game.home()
   let resume=game.recommendedLevel(game.selectedDifficultyId)
   precondition(resume.id==65)
   game.start(resume)
   precondition(game.placed==[tile] && game.moves==1 && game.hints==0)
   for piece in game.level.solution where piece.id != 4{game.drop(piece)}
   clock.now += 38.24
   try snapshot("route")
   try await Task.sleep(for: .milliseconds(350))
   precondition(game.running && game.startGate=="A" && game.finishGate=="A")
   let firstJump = game.route.firstIndex { $0.jump != nil }!
   let step = game.route[firstJump], road = data.road(step)
   let t = road.jumpAt!
   clock.now += (Double(firstJump)+(step.from==road.from ? t:1-t))*Game.secondsPerStep
   try snapshot("run")
   game.finishRun()
   try snapshot("win")
   game.finishRun()
   precondition(game.repository.list(level:65).count==previousCount+1)
   game.start(game.data.levels[game.level.id])
   precondition(game.level.id==66 && !game.running)
  }
  print("Rendered SwiftUI landscape snapshots at three sizes.")
 }
}

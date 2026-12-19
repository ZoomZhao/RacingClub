package com.zoomzhao.racingclub

import android.content.Context
import android.os.SystemClock

internal fun loadRules(context:Context)=parseRules(context.assets.open("game-data.json").bufferedReader().use {it.readText()})

class LocalLeaderboard(context:Context):LeaderboardRepository {
 private val prefs=context.applicationContext.getSharedPreferences("leaderboard-v1",Context.MODE_PRIVATE)
 private val order=compareBy<Score>{it.hints>0}.thenBy{it.millis}.thenBy{it.moves}
 private var records:List<Score> = decodeScores(prefs.getString("scores","[]")?:"[]")
 override fun list(level:Int)=records.filter{it.level==level}.sortedWith(order).take(10)
 override fun save(score:Score) {
  // Keep ten best records PER LEVEL; finishing later levels cannot erase early bests.
  records=records.filter{it.level!=score.level}+(list(score.level)+score).sortedWith(order).take(10)
  prefs.edit().putString("scores",encodeScores(records)).apply()
 }
}

/** Copy legacy entries before activating v2. The old preferences remain a rollback source. */
class SharedPreferencesProgressStore(context:Context):ProgressStore {
 private val legacy=context.applicationContext.getSharedPreferences("progress-v1",Context.MODE_PRIVATE)
 private val target=context.applicationContext.getSharedPreferences("progress-v2",Context.MODE_PRIVATE)
 private val prefs=if(target.getBoolean("migration-complete",false)) target else {
  val edit=target.edit().clear()
  val copied=mutableMapOf<String,Any>()
  legacy.all.forEach{(key,value)->
   when {
    key.startsWith("level-") && value is String -> decodeProgress(value)?.let{p->val encoded=encodeProgress(p);edit.putString(key,encoded);copied[key]=encoded}
    key.startsWith("completed-") && value is Boolean -> {edit.putBoolean(key,value);copied[key]=value}
   }
  }
  val finished = copied.filter { (key,value) ->
   key.startsWith("level-") && value is String && decodeProgress(value)?.finished == true
  }.keys
  for (key in finished) {
   val flag = "completed-" + key.removePrefix("level-")
   edit.putBoolean(flag,true)
   copied[flag]=true
  }
  val written=edit.commit() && target.all == copied
  if(written && target.edit().putBoolean("migration-complete",true).commit()) target else legacy
 }
 private val cache=mutableMapOf<Int,SavedProgress?>()
 override fun load(level:Int)=cache.getOrPut(level){prefs.getString("level-$level",null)?.let{decodeProgress(it)}}
 override fun save(level:Int,progress:SavedProgress){cache[level]=progress;prefs.edit().putString("level-$level",encodeProgress(progress)).apply()}
 override fun completed(level:Int)=prefs.getBoolean("completed-$level",false)
 override fun markCompleted(level:Int){prefs.edit().putBoolean("completed-$level",true).apply()}
 override fun clearAll(){cache.clear();if(target.edit().clear().putBoolean("migration-complete",true).commit())legacy.edit().clear().commit()}
}

private const val TURN_MODE_KEY="turn-mode"

internal fun loadTurnMode(context:Context):TurnMode=
 when(context.applicationContext.getSharedPreferences("settings-v1",Context.MODE_PRIVATE).getString(TURN_MODE_KEY,"both")){
  "cw"->TurnMode.CLOCKWISE;"ccw"->TurnMode.COUNTERCLOCKWISE;else->TurnMode.BOTH
 }

internal fun saveTurnMode(context:Context,mode:TurnMode){
 context.applicationContext.getSharedPreferences("settings-v1",Context.MODE_PRIVATE).edit().putString(TURN_MODE_KEY,when(mode){TurnMode.CLOCKWISE->"cw";TurnMode.COUNTERCLOCKWISE->"ccw";TurnMode.BOTH->"both"}).apply()
}

/** Convenience for the app and instrumented tests: real storage and the monotonic clock. */
fun GameState(context:Context,rules:Rules,repository:LeaderboardRepository)=
 GameState(rules,repository,SharedPreferencesProgressStore(context),loadTurnMode(context),{saveTurnMode(context,it)},
  tutorialSeen={context.applicationContext.getSharedPreferences("settings-v1",Context.MODE_PRIVATE).getBoolean("tutorial-seen",false)},
  persistTutorialSeen={context.applicationContext.getSharedPreferences("settings-v1",Context.MODE_PRIVATE).edit().putBoolean("tutorial-seen",true).apply()},
  initialReduceMotion=context.applicationContext.getSharedPreferences("settings-v1",Context.MODE_PRIVATE).getBoolean("reduce-motion",false),
  persistReduceMotion={context.applicationContext.getSharedPreferences("settings-v1",Context.MODE_PRIVATE).edit().putBoolean("reduce-motion",it).apply()},nowMillis=SystemClock::elapsedRealtime)

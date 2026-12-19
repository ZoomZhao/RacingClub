package com.zoomzhao.racingclub

import android.graphics.Rect
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Configurator
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** Uses the app's real preferences; restores their contents after each isolated test. */
@RunWith(AndroidJUnit4::class)
class LandscapeUpgradeTest {
    private val ins = InstrumentationRegistry.getInstrumentation()
    private val context = ins.targetContext
    private val device = UiDevice.getInstance(ins)
    private val names = listOf("progress-v1", "progress-v2", "leaderboard-v1", "settings-v1")
    private lateinit var backup: Map<String, Map<String, *>>

    @Before fun prepare() {
        Configurator.getInstance().waitForIdleTimeout = 100
        backup = names.associateWith { context.getSharedPreferences(it, 0).all.toMap() }
        names.forEach { assertTrue(context.getSharedPreferences(it, 0).edit().clear().commit()) }
        assertTrue(context.getSharedPreferences("settings-v1", 0).edit()
            .putBoolean("tutorial-seen", true).putBoolean("reduce-motion", true).commit())
    }

    @After fun restore() {
        names.forEach { name ->
            val edit = context.getSharedPreferences(name, 0).edit().clear()
            backup.getValue(name).forEach { (key, value) ->
                when (value) {
                    is String -> edit.putString(key, value)
                    is Boolean -> edit.putBoolean(key, value)
                    is Int -> edit.putInt(key, value)
                    is Long -> edit.putLong(key, value)
                    is Float -> edit.putFloat(key, value)
                    is Set<*> -> edit.putStringSet(key, value.filterIsInstance<String>().toSet())
                    else -> error("Unsupported preference type for $key")
                }
            }
            assertTrue(edit.commit())
        }
    }

    private fun find(selector: BySelector): UiObject2 {
        val deadline = SystemClock.uptimeMillis() + 7000
        while (SystemClock.uptimeMillis() < deadline) {
            if (android.os.Build.VERSION.SDK_INT >= 33) ins.uiAutomation.clearCache()
            device.findObject(selector)?.let { return it }
            SystemClock.sleep(50)
        }
        throw AssertionError("Missing $selector")
    }

    @Test fun legacyPreferencesMigrateAndClearKeepsScoresAcrossReopen() {
        val legacy = context.getSharedPreferences("progress-v1", 0)
        val old = """{"placed":[{"id":5,"x":0,"y":0,"r":0}],"moves":3,"hints":1,"elapsed":1200,"start":"","finish":"","finished":false}"""
        assertTrue(legacy.edit().putString("level-3", old).putBoolean("completed-4", true)
            .putString("level-5", "{broken").commit())
        val board = LocalLeaderboard(context)
        board.save(Score(4, 1234, 5, 0))
        val store = SharedPreferencesProgressStore(context)
        assertEquals(decodeProgress(old), store.load(3))
        assertTrue(store.completed(4))
        assertNull(store.load(5))
        val v2 = context.getSharedPreferences("progress-v2", 0)
        assertTrue(v2.getBoolean("migration-complete", false))
        assertEquals(decodeProgress(old), decodeProgress(v2.getString("level-3", "")!!))
        assertEquals(old, legacy.getString("level-3", null))
        store.clearAll()
        val reopened = SharedPreferencesProgressStore(context)
        assertNull(reopened.load(3))
        assertFalse(reopened.completed(4))
        assertEquals(1, LocalLeaderboard(context).list(4).size)
        assertTrue(v2.getBoolean("migration-complete", false))
    }

    @Test fun level65ResumesRotatedPieceAndContinuesTo66() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            val chapter=loadRules(context).difficulties.last()
            find(By.desc("难度 ${chapter.label} ${chapter.originalLabel}")).click()
            find(By.desc("进入挑战 65")).click()
            find(By.desc("拼板 4")).click()
            find(By.desc("顺时针旋转90度")).click()
            find(By.desc("棋盘"))
            val cell=requireNotNull(BoardProbe.frameToRoot)(.85f,.85f)
            device.click(cell.x.toInt(),cell.y.toInt())
            find(By.desc("移回"))
            find(By.desc("返回")).click()
            find(By.desc("继续挑战 65")).click()
            find(By.desc("棋盘上 4号拼板"))
            scenario.onActivity {
                assertEquals(listOf(Placement(4,0,0,1)),it.game.placed)
                assertEquals(1,it.game.moves)
                assertEquals(0,it.game.hints)
            }
            repeat(4){find(By.desc("提示")).click()}
            find(By.text("漂亮，顺利通关！"))
            scenario.onActivity {
                assertEquals("A",it.game.startGate)
                assertEquals("A",it.game.finishGate)
                assertEquals(1,it.game.repository.list(65).size)
            }
            find(By.text("挑战下一关")).click()
            find(By.text("挑战 66"))
            scenario.onActivity { assertEquals(66,it.game.level.id) }
        }
    }

    @Test fun landscapeHomeReachesLateLevelsAndAutoScoresOnce() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            assertTrue("Activity must use landscape", device.displayWidth > device.displayHeight)
            find(By.text("马术训练场"))
            val rules = loadRules(context)
            val difficulty = rules.difficulties.last()
            find(By.desc("难度 ${difficulty.label} ${difficulty.originalLabel}")).click()
            for (id in listOf(65, 76, 80)) {
                val level = rules.levels[id - 1]
                find(By.desc("进入挑战 ${level.number}")).click()
                val board = find(By.desc("棋盘")).visibleBounds
                val directory = java.io.File(context.getExternalFilesDir(null), "validation")
                directory.mkdirs()
                val goals = find(By.desc("障碍顺序")).visibleBounds
                val screen = Rect(0, 0, device.displayWidth, device.displayHeight)
                assertTrue("Board fits the screen", screen.contains(board))
                assertTrue("Goals fit the screen", screen.contains(goals))
                assertFalse("Goals do not cover the board", Rect.intersects(board, goals))
                val boundsByLabel = device.findObjects(By.descStartsWith("目标 ")).plus(device.findObjects(By.descStartsWith("拼板 ")))
                    .associate { it.contentDescription to it.visibleBounds }
                level.sequence.forEachIndexed { index, piece ->
                    val bounds = boundsByLabel.getValue("目标 ${index + 1}：${piece}号")
                    assertTrue("Goal ${index + 1} is visible", bounds.width() > 0 && bounds.height() > 0 && goals.contains(bounds))
                }
                level.requiredPieces.forEach { piece ->
                    val bounds = boundsByLabel.getValue("拼板 $piece")
                    assertTrue("Tray tile $piece is visible", bounds.width() > 0 && bounds.height() > 0 && screen.contains(bounds))
                    assertFalse("Tray does not cover board", Rect.intersects(board, bounds))
                }
                // Semantics can be available while the compositor is still showing the last screen.
                find(By.text("挑战 ${level.number}"))
                device.waitForIdle(500)
                assertTrue(device.takeScreenshot(java.io.File(directory, "landscape-$id.png")))
                if (id == 80) {
                    scenario.onActivity { activity ->
                        val state = activity.game
                        state.placed = level.solution
                        assertNotNull("Solution resolves unknown endpoints", state.trace())
                    }
                    find(By.text("漂亮，顺利通关！"))
                    scenario.onActivity { activity ->
                        assertEquals(level.solutionStart, activity.game.chosenStart)
                        assertEquals(level.solutionFinish, activity.game.chosenFinish)
                        assertEquals(1, activity.game.repository.list(id).size)
                    }
                    scenario.recreate()
                    find(By.text("漂亮，顺利通关！"))
                    scenario.onActivity { assertEquals(1, it.game.repository.list(id).size) }
                    find(By.text("返回训练场")).click()
                    find(By.desc("设置")).click()
                    find(By.desc("清除所有进度")).click()
                    find(By.text("清除所有进度？"))
                    find(By.text("清除")).click()
                    scenario.onActivity {
                        assertFalse(it.game.solved(id))
                        assertEquals(1, it.game.repository.list(id).size)
                    }
                    assertFalse(SharedPreferencesProgressStore(context).completed(id))
                    assertEquals(1, LocalLeaderboard(context).list(id).size)
                } else find(By.desc("返回")).click()
            }
        }
    }
}

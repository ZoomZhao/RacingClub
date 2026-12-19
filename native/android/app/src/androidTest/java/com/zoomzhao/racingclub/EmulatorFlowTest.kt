package com.zoomzhao.racingclub

import android.graphics.Rect
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsOwner
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.core.view.allViews
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.*
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Real device input and wall-clock animations; no Compose test-clock fast forwarding. */
@RunWith(AndroidJUnit4::class)
class EmulatorFlowTest {
    private val instrumentation=InstrumentationRegistry.getInstrumentation()
    private val context=instrumentation.targetContext
    private val device=UiDevice.getInstance(instrumentation)
    private val dir=File(context.getExternalFilesDir(null),"validation")
    private val events=JSONArray()
    private var recording:Thread?=null
    private var recordingFile:File?=null
    private lateinit var semantics:SemanticsOwner
    private val timePattern=Regex("""[0-9]{2}:[0-9]{2}\.[0-9]{2}""")

    @Before fun prepare() {
        Configurator.getInstance().waitForIdleTimeout=100
        dir.mkdirs()
        cleanTestProgress(context)
        context.getSharedPreferences("leaderboard-v1",0).edit().clear().commit()
    }
    private fun capture(name:String) {
        assertTrue("Screenshot $name",device.takeScreenshot(File(dir,"$name.png")))
        freshAccessibility()
        device.dumpWindowHierarchy(File(dir,"$name.xml"))
    }
    private fun freshAccessibility() {
        // API 35 may retain old Compose text nodes even after the rendered frame changes.
        if(android.os.Build.VERSION.SDK_INT>=33)instrumentation.uiAutomation.clearCache()
    }
    private fun find(selector:BySelector,timeoutMillis:Long=7000):UiObject2 {
        val deadline=SystemClock.uptimeMillis()+timeoutMillis
        while(SystemClock.uptimeMillis()<deadline) {
            freshAccessibility()
            device.findObject(selector)?.let{return it}
            SystemClock.sleep(100)
        }
        capture("failure");throw AssertionError("Missing UI: $selector")
    }
    private fun text(value:String)=find(By.textContains(value))
    private fun tap(label:String) { find(By.desc(label)).click() }
    private fun nodeState(description:String):String {
        fun search(node:AccessibilityNodeInfo?):String? {
            if(node==null)return null
            if(node.contentDescription?.toString()==description)return node.stateDescription?.toString()
            for(i in 0 until node.childCount)search(node.getChild(i))?.let{return it}
            return null
        }
        freshAccessibility()
        return search(instrumentation.uiAutomation.rootInActiveWindow).orEmpty()
    }
    private fun boardState()=nodeState("棋盘")
    private fun cell(x:Int,y:Int) {
        find(By.desc("棋盘"))
        val p=requireNotNull(BoardProbe.frameToRoot)(x+.85f,y+.85f)
        device.click(p.x.toInt(),p.y.toInt())
        SystemClock.sleep(180)
    }
    private fun expectBoard(fragment:String) {
        val deadline=SystemClock.uptimeMillis()+3000
        while(SystemClock.uptimeMillis()<deadline) {
            if(boardState().contains(fragment))return
            SystemClock.sleep(80)
        }
        capture("failure-board")
        fail("Expected '$fragment', actual '${boardState()}'")
    }
    private fun expectGone(label:String) {
        val deadline=SystemClock.uptimeMillis()+3000
        while(SystemClock.uptimeMillis()<deadline){freshAccessibility();if(!device.hasObject(By.desc(label)))return;SystemClock.sleep(80)}
        capture("failure-visible");fail("$label should be hidden")
    }
    private fun note(name:String,value:Any) {events.put(JSONObject().put("name",name).put("value",value))}
    private fun start03() {
        // Wait for Activity launch, orientation and first-frame input readiness.
        instrumentation.waitForIdleSync()
        device.waitForIdle(2000)
        SystemClock.sleep(500)
        find(By.desc("进入挑战 03")).click()
        find(By.desc("棋盘"))
        assertTrue("Native activity must be landscape",device.displayWidth>device.displayHeight)
    }
    @Test fun landscapeLayoutAndRequiredTray() {
        ActivityScenario.launch(MainActivity::class.java).use {
            text("马术训练场");capture("01-native-home")
            start03()
            val b=find(By.desc("棋盘")).visibleBounds
            assertTrue("Board must fit screen",b.left>=0&&b.top>=0&&b.right<=device.displayWidth&&b.bottom<=device.displayHeight)
            val labels=listOf("撤销","提示","重置")
            val bounds=labels.map {find(By.desc(it)).visibleBounds}
            bounds.forEach {r->assertTrue("Tool must sit in the dock under the board: $r vs $b",r.top>=b.bottom-2&&r.right<=b.right+b.width()/10);assertTrue(r.width()>0&&r.bottom<=device.displayHeight)}
            assertTrue("All tools must share a row",bounds.maxOf{it.centerY()}-bounds.minOf{it.centerY()}<8)
            val goals=find(By.desc("障碍顺序")).visibleBounds
            assertTrue("Goals belong at upper right",goals.left>b.right&&goals.bottom<device.displayHeight/2)
            assertTrue("Operations belong at bottom",bounds.first().bottom>device.displayHeight*0.85)
            assertTrue("Board uses the height above the dock",b.height()>device.displayHeight*0.66)
            assertFalse("No piece actions before placement",device.hasObject(By.desc("移回")))
            assertFalse("No inventory entry",device.hasObject(By.desc("全部 10 块")))
            val rack=listOf(5,1,6).map{find(By.desc("拼板 $it")).visibleBounds}
            val reading=compareBy<Rect>({it.top/40},{it.centerX()})
            assertEquals("Tray reads in first-appearance order, row by row",rack.sortedWith(reading),rack)
            assertFalse("No trial-run button",device.hasObject(By.textContains("出发试跑")))
            capture("02-native-landscape")
            note("landscape",JSONObject().put("width",device.displayWidth).put("height",device.displayHeight).put("board",b.flattenToString()).put("toolbar",JSONArray(bounds.map{it.flattenToString()})))
            File(dir,"layout-report.json").writeText(events.toString(2))
        }
    }
    @Test fun manualSelectionRotationAndBothAutoCompletions() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            start03()
            scenario.onActivity { activity ->
                semantics=activity.window.decorView.allViews.filterIsInstance<ViewRootForTest>().first().semanticsOwner
            }
            tap("拼板 5");tap("拼板 1")
            cell(1,1);tap("逆时针旋转90度")
            expectBoard("1号，第2行第2列，270度")
            tap("顺时针旋转90度");expectBoard("1号，第2行第2列，0度")
            tap("顺时针旋转90度")
            expectBoard("1号，第2行第2列，90度")
            val board=find(By.desc("棋盘")).visibleBounds
            val left=find(By.desc("逆时针旋转90度")).visibleBounds;val right=find(By.desc("顺时针旋转90度")).visibleBounds
            val actions=find(By.desc("拼板操作")).visibleBounds
            assertFalse("Piece actions never cover the board",Rect.intersects(actions,board))
            assertTrue("Piece actions sit in the dock under the board",actions.top>=board.bottom-2&&actions.left<board.centerX())
            val removal=find(By.desc("移回")).visibleBounds
            assertTrue("Removal follows same board action group: $actions, $removal",actions.contains(removal.centerX(),removal.centerY()))
            val minTarget=36*context.resources.displayMetrics.density
            for(r in listOf(left,right)){assertTrue("Comfortable rotation target",r.width()>=minTarget&&r.height()>=minTarget);assertTrue(r.right<=device.displayWidth)}
            capture("04-native-selected-90")

            // Tapping the selected tile again turns it a quarter, like the dock's clockwise button.
            cell(1,1);expectBoard("1号，第2行第2列，180度")
            tap("逆时针旋转90度");expectBoard("1号，第2行第2列，90度")
            tap("顺时针旋转90度");expectBoard("1号，第2行第2列，180度")
            capture("05-native-rotated-placed")
            tap("撤销");expectBoard("1号，第2行第2列，90度")

            tap("拼板 5");cell(0,3);expectBoard("5号，第4行第1列，0度")
            // The just-placed tile stays selected; the dock turns it without a second tap.
            tap("顺时针旋转90度");expectBoard("5号，第2行第1列，90度")
            tap("逆时针旋转90度");expectBoard("5号，第2行第1列，0度");capture("06-native-edge-rotation")
            // An empty cell only dismisses a placed tile; it never relocates it.
            cell(3,3);expectGone("拼板操作");expectBoard("5号，第2行第1列，0度")
            cell(0,1);tap("移回");assertFalse(boardState().contains("5号"))
            // A moved-back tile stays selected at 0°, so the next board tap places it; tapping its card again would turn it.
            cell(0,3);expectBoard("5号，第4行第1列，0度");tap("拼板 6")
            capture("07-native-ready")
            beginRecording("challenge-03")
            cell(0,0);observeRun("08-course03",3)
            text("漂亮，顺利通关！");capture("09-native-win03")
            text("查看本关排行榜").click();text("独立完成");capture("10-native-ranking03");text("知道了").click()

            text("挑战下一关").click();text("挑战 04")
            val rack=listOf(2,1,5,3).map{find(By.desc("拼板 $it")).visibleBounds}
            assertEquals(rack.sortedWith(compareBy({it.top},{it.left})),rack)
            repeat(3){tap("提示")}
            beginRecording("challenge-04")
            tap("提示");observeRun("11-course04",4)
            text("漂亮，顺利通关！");capture("12-native-win04")
            text("查看本关排行榜").click();text("使用提示");capture("13-native-ranking04")
            File(dir,"flow-report.json").writeText(JSONObject().put("passed",true).put("events",events).toString(2))
        }
    }
    private data class Frame(val timer:String,val horse:Rect?,val heading:String) {
        val running get()=horse!=null&&heading.contains("跑动中")
    }
    // Read the two rendered Compose semantics nodes in a single UI-thread snapshot.
    // A cross-process accessibility walk can span several frames while screenrecord runs.
    private fun sample():Frame {
        var timer=""
        var horse:Rect?=null
        var heading=""
        fun read(node:SemanticsNode) {
            if(horse!=null&&timer.isNotEmpty())return
            val config=node.config
            if(config.getOrNull(SemanticsProperties.ContentDescription)?.contains("马儿")==true) {
                val b=node.boundsInWindow
                horse=Rect(b.left.toInt(),b.top.toInt(),b.right.toInt(),b.bottom.toInt())
                heading=config.getOrNull(SemanticsProperties.StateDescription).orEmpty()
            }
            config.getOrNull(SemanticsProperties.Text)?.firstOrNull{timePattern.matches(it.text)}?.let{timer=it.text}
            node.children.forEach(::read)
        }
        instrumentation.runOnMainSync { read(semantics.unmergedRootSemanticsNode) }
        return Frame(timer,horse,heading)
    }
    private fun beginRecording(name:String) {
        val editing=sample()
        assertNull("The horse is hidden while editing",editing.horse)
        assertTrue("The timer is visible while editing",editing.timer.isNotEmpty())
        val file=File(dir,"$name.mp4")
        recordingFile=file
        recording=Thread({device.executeShellCommand("screenrecord --time-limit 14 --size 1280x720 --bit-rate 4000000 ${file.absolutePath}")},"native-screenrecord").apply{isDaemon=true;start()}
        SystemClock.sleep(250)
    }
    private fun observeRun(prefix:String,count:Int) {
        var first=sample();val deadline=SystemClock.uptimeMillis()+5000
        while(!first.running&&SystemClock.uptimeMillis()<deadline){SystemClock.sleep(50);first=sample()}
        assertTrue("Automatic route animation must start: $first",first.running)
        val frozen=first.timer
        assertTrue("Timer must be visible",frozen.isNotEmpty())
        val positions=mutableListOf<Rect>()
        val headings=mutableListOf<String>()
        val images=mutableListOf<android.graphics.Bitmap>()
        val sampleEnd=SystemClock.uptimeMillis()+7000
        var frame=first
        while(SystemClock.uptimeMillis()<sampleEnd){
            val bounds=frame.horse
            if(frame.running && bounds!=null && bounds!=positions.lastOrNull()){
                assertEquals("Timer must stop during animation",frozen,frame.timer)
                positions+=bounds
                headings+=frame.heading
                if(images.size<3)images+=requireNotNull(instrumentation.uiAutomation.takeScreenshot())
                if(images.size==3 && (count!=3 || headings.distinct().size>=2))break
            }
            SystemClock.sleep(65)
            frame=sample()
        }
        assertTrue("Horse must move along board: $positions",positions.map{it.centerX() to it.centerY()}.distinct().size>=3)
        assertTrue("Directional view must be exposed",headings.all{it.startsWith("朝向")})
        if(count==3)assertTrue("Horse must change its view while turning: $headings",headings.distinct().size>=2)
        // Software rendering with screenrecord can take longer than the usual
        // selector timeout because a single frame advances at most 100 ms.
        find(By.text("漂亮，顺利通关！"),timeoutMillis=20000)
        device.executeShellCommand("pkill -2 screenrecord")
        recording?.join(2000)
        assertTrue("Native screen recording must be saved",recordingFile?.let{it.isFile&&it.length()>1000}==true)
        images.forEachIndexed{i,bitmap->
            File(dir,"$prefix-frame-$i.png").outputStream().use{bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG,100,it)}
            bitmap.recycle()
        }
        note("challenge-$count-animation",JSONObject().put("timer",frozen).put("horseBounds",JSONArray(positions.map{it.flattenToString()})).put("headings",JSONArray(headings)))
    }
}

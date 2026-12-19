package com.zoomzhao.racingclub

import org.junit.Assert.*
import org.junit.Test

class UpgradeTest {
    @Test fun recommendationUsesRecentUnfinishedWithinSelectedDifficulty() {
        val h=Harness(); val s=h.s
        s.selectedDifficultyId=h.level(65).difficultyId
        h.progress.save(65,SavedProgress(emptyList(),1,0,0,"A","",false,10))
        h.progress.save(66,SavedProgress(listOf(h.level(66).solution.first()),1,0,0,"","",false,20))
        assertEquals(66,s.recommendedLevel().id)
        assertEquals(66,h.reopen().s.recommendedLevel().id)
        h.progress.markCompleted(66)
        assertEquals(66,s.recommendedLevel().id)
        h.progress.save(66,h.progress.load(66)!!.copy(finished=true))
        assertEquals(65,s.recommendedLevel().id)
        s.selectedDifficultyId=h.level(1).difficultyId
        assertEquals(1,s.recommendedLevel().id)
    }

    @Test fun legacyCompletionIsExplicitAndClearNeverImportsScores() {
        val h=Harness();h.board.save(Score(1,1000,2,0))
        assertFalse(h.s.solved(1))
        h.progress.save(1,SavedProgress(emptyList(),0,0,0,"","",true))
        assertTrue(h.s.solved(1))
        h.s.clearAllProgress()
        assertFalse(h.reopen().s.solved(1))
        assertEquals(1,h.board.list(1).size)
    }

    @Test fun oldRecordsDecodeAndNewRecordsCarryVersionAndTimestamp() {
        val old=decodeProgress("""{"placed":[],"moves":2,"finished":true}""")!!
        assertTrue(old.finished);assertEquals(0L,old.updatedAt)
        val newer=old.copy(updatedAt=1234)
        val json=org.json.JSONObject(encodeProgress(newer))
        assertEquals(2,json.getInt("version"));assertEquals(1234L,json.getLong("updatedAt"))
        assertEquals(newer,decodeProgress(json.toString()))
        assertNull(decodeProgress("{broken"))
    }

    @Test fun clearingFromResultsDoesNotRecreateFinishedProgressOnExit() {
        val h=Harness();val s=h.s
        s.start(h.level(65));s.placed=s.level.solution
        assertTrue(s.beginRunIfSolved());s.finishRun()
        s.clearAllProgress();s.home()
        assertFalse(h.reopen().s.solved(65));assertEquals(1,h.board.list(65).size)
    }

    @Test fun tutorialCanCloseAndReplayWithoutChangingBoard() {
        val h=Harness();var seen=false
        val s=GameState(h.rules,h.board,h.progress,tutorialSeen={seen},persistTutorialSeen={seen=true}){h.clock.now}
        s.start(h.level(1));assertEquals("tutorial",s.dialog)
        repeat(3){s.nextTutorial()};s.closeDialog()
        assertTrue(seen);assertEquals(0,s.moves);assertEquals(0,s.hints)
        s.showTutorial();assertEquals(0,s.tutorialStep);s.closeDialog()
        s.start(h.level(1));assertEquals("",s.dialog)
    }
}

package wtf.mahdi.agentloungecompanion.ui.lounge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import wtf.mahdi.agentloungecompanion.data.CardGrouping
import wtf.mahdi.agentloungecompanion.protocol.AgentKind
import wtf.mahdi.agentloungecompanion.protocol.RemoteCard
import wtf.mahdi.agentloungecompanion.protocol.SessionState
import wtf.mahdi.agentloungecompanion.protocol.TaskStatus

class CardFormatTest {

    @Test
    fun durations() {
        assertEquals("0s", CardFormat.duration(-5))
        assertEquals("45s", CardFormat.duration(45_000))
        assertEquals("12m", CardFormat.duration(12 * 60_000L + 5_000))
        assertEquals("1h 05m", CardFormat.duration(65 * 60_000L))
        assertEquals("2d 3h", CardFormat.duration((2 * 24 + 3) * 3_600_000L))
    }

    @Test
    fun tokens() {
        assertEquals("850", CardFormat.tokens(850))
        assertEquals("24k", CardFormat.tokens(24_000))
        assertEquals("101k", CardFormat.tokens(101_461))
        assertEquals("1M", CardFormat.tokens(1_000_000))
        assertEquals("1.5M", CardFormat.tokens(1_500_000))
    }

    /** Mac `ProjectPalette.fnv1a` gives the same values (64-bit FNV-1a over UTF-8). */
    @Test
    fun fnvMatchesReference() {
        assertEquals(0xcbf29ce484222325uL, CardFormat.fnv1a(""))
        assertEquals(0xaf63dc4c8601ec8cuL, CardFormat.fnv1a("a"))
        assertEquals(0x85944171f73967e8uL, CardFormat.fnv1a("foobar"))
    }

    @Test
    fun sortByUrgency() {
        val cards = listOf(
            RemoteCard(id = "idle", state = SessionState.IDLE),
            RemoteCard(id = "run", state = SessionState.RUNNING),
            RemoteCard(id = "ask", state = SessionState.NEEDS_INPUT),
            RemoteCard(id = "err", state = SessionState.ERROR),
        )
        assertEquals(listOf("ask", "err", "run", "idle"), CardFormat.sorted(cards).map { it.id })
    }

    @Test
    fun toUi() {
        val card = RemoteCard(
            id = "claude:x",
            title = "",
            project = "app",
            model = "opus",
            effort = "high",
            startedAt = "1970-01-01T00:00:01Z",
            lastEventAt = "1970-01-01T00:01:01Z",
            context = RemoteCard.Context(usedTokens = 50_000, limitTokens = 200_000),
            tasks = listOf(
                RemoteCard.TaskItem("Write", "Writing", TaskStatus.COMPLETED),
                RemoteCard.TaskItem("Test", "Testing", TaskStatus.IN_PROGRESS),
            ),
            lastMessage = "  ",
        )
        val ui = CardFormat.toUi(card, nowMillis = 3_601_000)
        assertEquals("app", ui.title)
        assertEquals("1h 00m", ui.elapsed)
        assertEquals("59m", ui.lastEventAgo)
        assertEquals("opus · high", ui.modelLine)
        assertEquals(CardUi.ContextUi("50k / 200k", 0.25f), ui.context)
        assertEquals(listOf("Write", "Testing"), ui.tasks.map { it.text })
        assertNull(ui.lastMessage)
        assertEquals((CardFormat.fnv1a("app") % 9uL).toInt(), ui.colorIndex)
    }

    @Test
    fun promptFieldOnlyForPromptableCards() {
        val ghostty = RemoteCard(id = "a", canPrompt = true)
        val other = RemoteCard(id = "b")
        assertEquals(CardUi.PromptUi("hi", isSending = true), CardFormat.toUi(ghostty, 0, drafts = mapOf("a" to "hi"), sendingPrompts = setOf("a")).prompt)
        assertNull(CardFormat.toUi(other, 0, drafts = mapOf("b" to "hi")).prompt)
        assertEquals(false, CardUi.PromptUi(" ", isSending = false).canSend)
    }

    @Test
    fun mapsSubagentsAndGroupsCards() {
        val cards = listOf(
            RemoteCard(
                id = "1", agent = AgentKind.CODEX, state = SessionState.IDLE, cwd = "/Users/u/code/zeta",
                model = "gpt-5-codex",
            ),
            RemoteCard(
                id = "2", agent = AgentKind.CLAUDE, state = SessionState.NEEDS_INPUT, cwd = "/Users/u/code/alpha",
                model = "claude-opus-5-5",
                subagents = listOf(
                    RemoteCard.Subagent(
                        id = "s1", name = "Audit", type = "Explore", state = SessionState.RUNNING,
                        activity = "Searching code", startedAt = "1970-01-01T00:00:10Z",
                    ),
                ),
            ),
            RemoteCard(
                id = "3", agent = AgentKind.ANTIGRAVITY, state = SessionState.RUNNING,
                cwd = "/Users/u/worktrees/alpha-feat/",
                projectRoot = "/Users/u/code/alpha",
                model = null,
            ),
        ).map { CardFormat.toUi(it, nowMillis = 70_000) }

        assertEquals(1, cards[1].subagents.size)
        assertEquals("Audit", cards[1].subagents[0].name)
        assertEquals("Searching code", cards[1].subagents[0].subtitle)
        assertEquals("1m", cards[1].subagents[0].elapsed)

        val byProject = CardFormat.grouped(cards, CardGrouping.PROJECT)
        assertEquals(listOf("alpha", "zeta"), byProject.map { it.title })
        assertEquals("~/code/alpha", byProject[0].subtitle)
        assertEquals(listOf("2", "3"), byProject[0].cards.map { it.id })
        assertEquals(CardGrouping.PROJECT, CardGrouping.from("path"))

        val byAgent = CardFormat.grouped(cards, CardGrouping.AGENT)
        assertEquals(listOf(AgentKind.CLAUDE, AgentKind.CODEX, AgentKind.ANTIGRAVITY), byAgent.map { it.agent })

        val byModel = CardFormat.grouped(cards, CardGrouping.MODEL)
        assertEquals(listOf("claude-opus-5-5", "gpt-5-codex", "Unknown model"), byModel.map { it.title })

        val byStatus = CardFormat.grouped(cards, CardGrouping.STATUS)
        assertEquals(listOf(SessionState.NEEDS_INPUT, SessionState.RUNNING, SessionState.IDLE), byStatus.map { it.state })
    }
}

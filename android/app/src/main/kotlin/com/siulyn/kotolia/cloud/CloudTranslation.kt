package com.siulyn.kotolia.cloud

import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.models.translationContext
import com.siulyn.kotolia.core.CoreFailure
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.subtitles.TranslationIntent
import com.siulyn.kotolia.subtitles.TranslationMode
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel

internal data class CloudProgress(val translated: Int, val required: Int, val retrying: Int = 0)

internal suspend fun LibraryStore.translateRegenerated(media: String, style: String, result: RowData) {
    cloud.whileEnabled { config ->
        for (entry in result.list("regenerated")) {
            val view = refreshSubtitles(media, confirmed = true) ?: break
            if (view.s("run") != result.s("run")) break
            val intent = TranslationIntent(TranslationMode.Line, entry.getLong("id"))
            if (!CloudTranslation(this, config, media, style, false, intent).process(view)) break
        }
    }
}

internal fun LibraryStore.translateCloud(style: String, automatic: Boolean, intent: TranslationIntent) {
    val media = id
    val source = studio
    beginCaptions(bilingual = true, follow = true)
    perform(message(R.string.translating)) {
        markInference(media)
        cloud.whileEnabled { config ->
            CloudTranslation(this, config, media, style, automatic, intent).process(source)
        }
    }
}

/** Conflate notifications, never overlapping plans: each new plan supersedes the previous session token. */
internal suspend fun LibraryStore.followCloud(
    useCloud: Boolean, media: String, style: String, automatic: Boolean,
    generate: suspend (publish: () -> Unit) -> Unit,
) {
    if (!useCloud) {
        generate {}
        return
    }
    val originalRun = studio.s("run")
    coroutineScope {
        val changes = Channel<Unit>(Channel.CONFLATED)
        var revision = 0L
        fun publish() { revision++; changes.trySend(Unit) }
        val worker = this.launch {
            cloud.whileEnabled { config ->
                val translation = CloudTranslation(
                    this@followCloud, config, media, style, automatic, TranslationIntent(),
                )
                for (change in changes) {
                    if (id != media) break
                    val plannedRevision = revision
                    val view = refreshSubtitles(media, confirmed = true) ?: continue
                    if (captions.sequential && view.s("run") == originalRun) continue
                    if (!translation.process(view) { revision != plannedRevision }) break
                }
            }
        }
        var previousCount = 0
        val initialCount = studio.optJSONArray("rows")?.length() ?: 0
        captions.onTimeline = { view ->
            val count = view.optJSONArray("rows")?.length() ?: 0
            if (count > previousCount && (view.s("run") != originalRun || (!captions.sequential && count > initialCount))) {
                previousCount = count
                publish()
            }
        }
        try {
            generate(::publish)
            captions.sourceComplete = true
        } finally {
            captions.onTimeline = null
            changes.close()
            if (!currentCoroutineContext().isActive) worker.cancel()
        }
    }
}

private class CloudTranslation(
    private val store: LibraryStore,
    private val config: CloudProfile,
    private val media: String,
    private val style: String,
    private val automatic: Boolean,
    private val intent: TranslationIntent,
) {
    private val language = store.target
    private val instructions = intent.instructions.trim().ifEmpty { store.translationPrompt }
    private val contextLines = store.translationContext
    private val attempted = hashSetOf<Long>()
    private var sourceRun: String? = null
    private var sourceGeneration: Long? = null
    private val replies = mutableMapOf<Long, String>()
    private class Superseded(val version: String) : Exception()
    private var key: Credential? = null

    private suspend fun verify() {
        currentCoroutineContext().ensureActive()
        if (store.id != media || !store.cloud.enabled || store.cloud.profile !== config || store.target != language)
            throw CancellationException()
    }

    /** Returns false after a terminal failure. New ASR windows can continue without billing failed text again. */
    suspend fun process(view: RowData, refreshRequested: () -> Boolean = { false }): Boolean {
        var latest = view
        var retries = 0
        while (true) {
            try {
                return execute(latest, refreshRequested)
            } catch (stale: Superseded) {
                verify()
                if (intent.mode != TranslationMode.Continue) return false
                latest = store.refreshSubtitles(media, confirmed = true) ?: return false
                if (latest.s("run") != sourceRun || latest.optLong("selectionGeneration") != sourceGeneration ||
                    latest.optBoolean("translationPaused") || latest.s("translation") != stale.version) return false
                if (retries >= 2) {
                    store.note = store.cloudMessage(CloudFailure(CloudIssue.Interrupted))
                    return false
                }
                // Clear only our provisional marker after confirming the same selection.
                store.cloud.pause(latest.s("run"), null)
                delay(150L * ++retries)
            }
        }
    }

    private suspend fun execute(view: RowData, refreshRequested: () -> Boolean): Boolean {
        verify()
        val run = view.s("run")
        if (run.isEmpty() || view.optJSONArray("rows")?.length() == 0) return true
        if (sourceRun != null && (sourceRun != run || sourceGeneration != view.optLong("selectionGeneration"))) return false
        val previousFailure = store.cloud.paused(view, language)
        if (automatic && (view.optBoolean("translationPaused") || previousFailure != null)) return false
        sourceRun = run
        sourceGeneration = view.optLong("selectionGeneration")
        val selected = view.s("translation")
        val generation = view.optLong("selectionGeneration")
        var version = selected
        val replacing = intent.cue?.let { cue ->
            view.list("rows").any { it.optLong("id") == cue && it.s("translation").isNotBlank() }
        } ?: false
        var outstanding = 0
        var session: Array<Pair<String, String>>? = null
        fun pause(issue: CloudIssue, failed: Int) {
            store.cloud.pause(run, CloudPause(
                issue, failed, (outstanding - failed).coerceAtLeast(0), intent.cue,
                !intent.foreignOnly, version, language, replacing,
            ))
        }
        try {
            val credential = key ?: store.cloud.credential(config.address).also { key = it }
            verify()
            // Always obtain and close a token, even if cancellation arrives during the short planning call.
            val plan = withContext(NonCancellable) {
                store.request(
                    "cloudPlan", "id" to media, "run" to run, "translation" to selected, "seed" to selected,
                    "selectionGeneration" to generation,
                    "style" to style, "target" to language, "model" to config.model, "revision" to config.revision,
                    "translationPrompt" to instructions, "contextLines" to contextLines, "deepseek" to config.deepSeek, *intent.parameters(),
                )
            }
            val binding = arrayOf(
                "id" to media, "run" to run, "translation" to plan.getString("translation"),
                "session" to plan.getString("session"),
            )
            session = binding
            if (intent.mode != TranslationMode.Line) version = plan.s("translation")
            verify()
            val cues = plan.list("items").mapNotNull { item ->
                val cue = item.getLong("cue")
                if (cue !in attempted || cue in replies) CloudCue(
                    cue, item.getLong("start"), item.getLong("end"), item.s("text"), item.s("previous"),
                ) else null
            }
            outstanding = cues.size
            var translated = plan.optInt("translated")
            var retrying = 0
            val required = plan.optInt("required")
            store.captions.cloud = CloudProgress(translated, required)
            if (outstanding > 0) {
                pause(CloudIssue.Interrupted, 0)
                val acceptedBatch = CloudQueue(config.concurrency, config.retries).run(
                    cues, position = { store.captionPosition },
                    send = { cue ->
                        verify()
                        attempted += cue.id
                        store.translateCloudText(config, credential, cue.text, cue.previous, language, style, instructions)
                    },
                    onWaiting = { delta ->
                        retrying += delta
                        store.captions.cloud = CloudProgress(translated, required, retrying)
                    },
                    refreshRequested = refreshRequested, savedReplies = replies.toMap(),
                    commit = { cue, text ->
                        verify()
                        val result = store.request("cloudWrite", *binding, "cue" to cue.id, "text" to text)
                        val accepted = result.optBoolean("accepted")
                        if (accepted) {
                            replies.remove(cue.id)
                            outstanding--
                            store.captions.cloud = CloudProgress(++translated, required, retrying)
                            if (result.optBoolean("unchanged") && intent.mode == TranslationMode.Line)
                                store.note = store.message(R.string.translation_unchanged)
                        } else replies[cue.id] = text
                        accepted
                    },
                )
                if (!acceptedBatch) throw Superseded(version)
            }
            val finished = withContext(NonCancellable) { store.request("cloudFinish", *binding) }
            session = null
            verify()
            if (!finished.optBoolean("accepted")) throw Superseded(version)
            val otherFailure = previousFailure?.takeIf {
                intent.mode == TranslationMode.Line && it.cue != intent.cue
            }
            store.cloud.pause(run, otherFailure)
            return true
        } catch (cancel: CancellationException) {
            if (outstanding > 0 && store.cloud.profile === config)
                pause(CloudIssue.Interrupted, 0)
            throw cancel
        } catch (error: Exception) {
            if (error is Superseded) throw error
            if (error is CoreFailure && error.code == "stale_translation") throw Superseded(selected)
            val failure = when (error) {
                is CloudFailure -> error
                is CoreFailure -> CloudFailure(CloudIssue.Configuration)
                else -> CloudFailure(CloudIssue.InvalidReply)
            }
            pause(failure.issue, 1)
            if (store.id == media) store.note = store.cloudMessage(failure)
            return false
        } finally {
            session?.let { binding ->
                withContext(NonCancellable) { store.request("cloudFinish", *binding) }
            }
            store.captions.cloud = null
        }
    }
}

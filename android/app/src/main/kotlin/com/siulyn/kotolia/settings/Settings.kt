package com.siulyn.kotolia.settings

import androidx.activity.compose.BackHandler
import androidx.annotation.StringRes
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected as isSelected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.downloads.Downloads
import com.siulyn.kotolia.library.ServerList
import com.siulyn.kotolia.library.scope
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.LocalDockInset
import com.siulyn.kotolia.shared.PageHeader
import com.siulyn.kotolia.shared.PageSlide

internal enum class SettingsPage(
    @param:StringRes val title: Int,
    val icon: ImageVector,
    val parent: SettingsPage? = null,
) {
    Appearance(R.string.appearance_language, Icons.Rounded.Palette),
    Playback(R.string.playback, Icons.Rounded.PlayCircle),
    Subtitles(R.string.subtitles_and_translation, Icons.Rounded.Subtitles),
    Models(R.string.models_and_services, Icons.Rounded.Memory),
    Transfers(R.string.downloads, Icons.Rounded.DownloadForOffline),
    About(R.string.app_about, Icons.Rounded.Info),
    Browser(R.string.browser, Icons.Rounded.Language),
    Servers(R.string.nas_saved, Icons.Rounded.Dns),
    Display(R.string.subtitle_display, Icons.Rounded.FormatSize, Subtitles),
    Translation(R.string.translation_options, Icons.Rounded.Translate, Subtitles),
    Translators(R.string.translation_models, Icons.Rounded.Translate, Models),
    Provider(R.string.translation_provider, Icons.Rounded.Cloud, Translators),
    TransferOptions(R.string.download_settings, Icons.Rounded.Tune, Transfers),
    Installed(R.string.manage_downloaded, Icons.Rounded.Storage, Models),
    Advanced(R.string.advanced_settings, Icons.Rounded.Tune, Models),
    ModelLicenses(R.string.third_party_licenses, Icons.Rounded.Description, Models),
    Userscripts(R.string.user_scripts, Icons.Rounded.Code, Browser),
    Adapters(R.string.web_video_scripts, Icons.Rounded.Code, Browser),
}

@Composable
internal fun Settings(store: LibraryStore) {
    var page by rememberSaveable { mutableStateOf<SettingsPage?>(null) }
    var editingService by rememberSaveable { mutableStateOf<String?>(null) }
    var fromSubtitles by rememberSaveable { mutableStateOf(false) }
    val pages = rememberSaveableStateHolder()
    BoxWithConstraints(Modifier.fillMaxSize().semantics { testTagsAsResourceId = true }) {
        val split = maxWidth >= 800.dp
        val current = page ?: SettingsPage.Subtitles.takeIf { split }
        val parent = if (current == SettingsPage.Models && fromSubtitles) SettingsPage.Subtitles else current?.parent
        val nested = parent != null
        fun back() { page = parent }
        BackHandler(enabled = current != null && (!split || nested)) { back() }
        val home: @Composable () -> Unit = {
            val selected = generateSequence(current) { it.parent }.lastOrNull()
            pages.SaveableStateProvider("home") {
                SettingsHome(store, selected) {
                    fromSubtitles = false
                    page = it
                }
            }
        }
        Row(Modifier.fillMaxSize()) {
            if (split) {
                Box(Modifier.width(320.dp)) { home() }
                VerticalDivider()
            }
            key(split) {
                Box(Modifier.weight(1f)) {
                    PageSlide(current, forward = { from, to ->
                        to != null && (from == null || from.parent != to &&
                            !(from == SettingsPage.Models && fromSubtitles && to == SettingsPage.Subtitles))
                    }) { shown ->
                        if (shown == null) home()
                        else Column(Modifier.fillMaxSize().padding(bottom = LocalDockInset.current)) {
                            Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically) {
                                if (!split || shown.parent != null || shown == SettingsPage.Models && fromSubtitles) {
                                    IconButton(::back, Modifier.background(MaterialTheme.colorScheme.surface, CircleShape)) {
                                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back))
                                    }
                                }
                                Text(stringResource(shown.title),
                                    Modifier.weight(1f).padding(start = 10.dp).heightIn(min = 48.dp).wrapContentHeight().semantics { heading() },
                                    style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
                                if (shown == SettingsPage.Transfers) IconButton({ page = SettingsPage.TransferOptions },
                                    Modifier.background(MaterialTheme.colorScheme.surface, CircleShape).testTag("downloads.settings")) {
                                    Icon(Icons.Rounded.Tune, stringResource(R.string.download_settings))
                                }
                            }
                            pages.SaveableStateProvider(shown.name) {
                                SettingsDetail(store, shown, editingService, { editingService = it }) {
                                    if (it == SettingsPage.Models) fromSubtitles = shown == SettingsPage.Subtitles
                                    page = it
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SettingsDetail(
    store: LibraryStore, page: SettingsPage, editingService: String?,
    editService: (String?) -> Unit, open: (SettingsPage) -> Unit,
) {
    when (page) {
        SettingsPage.Transfers -> Downloads(store)
        SettingsPage.TransferOptions -> DownloadSettings(store)
        SettingsPage.About -> AboutSettings(store)
        SettingsPage.Servers -> ServerList(store) {
            store.libraryFolder = it.scope
            store.tab = 1
        }
        SettingsPage.Appearance -> AppearanceSettings(store)
        SettingsPage.Playback -> PlaybackSettings(store)
        SettingsPage.Subtitles -> SubtitleSettings(store, open)
        SettingsPage.Display -> DisplaySettings(store)
        SettingsPage.Translation -> TranslationSettings(store)
        SettingsPage.Provider -> CloudSettings(store, editingService, editService)
        SettingsPage.Models -> ModelSettings(store, open)
        SettingsPage.Translators -> TranslationModels(store) { id -> editService(id); open(SettingsPage.Provider) }
        SettingsPage.Installed -> InstalledModels(store)
        SettingsPage.Advanced -> AdvancedModels(store)
        SettingsPage.ModelLicenses -> ModelLicenses(store)
        SettingsPage.Adapters -> WebAdapters(store)
        SettingsPage.Userscripts -> UserScripts(store)
        SettingsPage.Browser -> BrowsingSettings(store, { open(SettingsPage.Userscripts) }) { open(SettingsPage.Adapters) }
    }
}

@Composable
private fun SettingsHome(store: LibraryStore, selected: SettingsPage?, open: (SettingsPage) -> Unit) {
    LaunchedEffect(Unit) { store.remote.refresh() }
    SettingsColumn(bottom = LocalDockInset.current) {
        PageHeader(stringResource(R.string.settings))
        ActiveTasks(store)
        Group {
            SettingsLink(SettingsPage.Appearance, stringResource(R.string.appearance_summary), selected, open)
            SettingsDivider()
            SettingsLink(SettingsPage.Playback, stringResource(R.string.playback_summary), selected, open)
            SettingsDivider()
            SettingsLink(SettingsPage.Subtitles, subtitleSummary(store), selected, open)
            SettingsDivider()
            SettingsLink(SettingsPage.Models, resourcesSummary(store), selected, open)
        }
        // Where films come from and where they are kept.
        Group {
            val servers = store.remote.shelves.joinToString { it.server.name }
            SettingsLink(SettingsPage.Servers, servers.ifEmpty { stringResource(R.string.welcome_server_hint) }, selected, open)
            SettingsDivider()
            val saved = store.media.count { it.s("kind") == "downloaded" }
            val transferSummary = when {
                store.transfers.any { !it.completed } ->
                    stringResource(R.string.download_speed_prefix) + store.transfers.first { !it.completed }.percent + "%"
                saved > 0 -> stringResource(R.string.downloaded_prefix) + saved
                else -> stringResource(R.string.downloads_summary)
            }
            SettingsLink(SettingsPage.Transfers, transferSummary, selected, open)
            SettingsDivider()
            SettingsLink(SettingsPage.Browser, stringResource(R.string.browser_summary), selected, open)
        }
        Group {
            SettingsLink(SettingsPage.About, selected = selected, open = open)
        }
        DiagnosticExport(store)
    }
}

@Composable
private fun SettingsDivider() {
    HorizontalDivider(Modifier.padding(start = 52.dp, end = 16.dp), thickness = .5.dp,
        color = MaterialTheme.colorScheme.outlineVariant.copy(.55f))
}

@Composable
internal fun SettingsLink(
    page: SettingsPage, detail: String? = null, selected: SettingsPage? = null,
    open: (SettingsPage) -> Unit, @StringRes title: Int = page.title,
) {
    val colors = MaterialTheme.colorScheme
    val highlight = page == selected
    val foreground = if (highlight) colors.onSecondaryContainer else colors.onSurface
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp)
            .then(if (highlight) Modifier.background(colors.secondaryContainer) else Modifier)
            .semantics { if (selected != null) isSelected = highlight }
            .clickable { open(page) }.testTag("settings.${page.name}").padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(page.icon, null, Modifier.size(22.dp), tint = foreground)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(stringResource(title), style = MaterialTheme.typography.titleMedium, color = foreground)
            if (!detail.isNullOrBlank())
                Text(detail, color = if (highlight) foreground else colors.onSurfaceVariant,
                    style = MaterialTheme.typography.bodySmall)
        }
        Icon(Icons.Rounded.ChevronRight, null, Modifier.size(20.dp), tint = colors.onSurfaceVariant)
    }
}

@Composable
internal fun SettingsColumn(bottom: Dp = 0.dp, content: @Composable ColumnScope.() -> Unit) {
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState())
            .padding(start = 18.dp, end = 18.dp, top = 12.dp, bottom = bottom + 14.dp).imePadding(),
        verticalArrangement = Arrangement.spacedBy(16.dp),
        content = content,
    )
}

@Composable
internal fun SettingsFootnote(text: String) {
    Text(
        text,
        Modifier.padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 14.dp),
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        style = MaterialTheme.typography.bodySmall,
    )
}

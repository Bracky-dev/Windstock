package com.windstock.launcher.ui

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.unit.Dp
import com.windstock.launcher.R
import com.windstock.launcher.WindstockProfile
import com.windstock.launcher.WindstockNews
import kotlinx.coroutines.delay
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.windstock.launcher.CertHelper
import com.windstock.launcher.Launcher
import com.windstock.launcher.Nav
import com.windstock.launcher.Route
import com.windstock.launcher.ServerMode
import com.windstock.launcher.onlineEndpoint
import com.windstock.launcher.game.GameInstaller
import com.windstock.launcher.mods.ModsCatalog
import com.windstock.launcher.server.PythonServer
import com.windstock.launcher.server.ServerAssets
import com.windstock.launcher.server.ServerState
import java.util.Locale

private val HeroTop = Color(0xFF013082)
private val HeroBottom = Color(0xFF105CC8)
private val OnAccent = Color(0xFF00241A)
private val ContentWidth = 520.dp

/** Greeting for the phone's local hour (0-23): 5:00-11:59 morning, 12:00-16:59 afternoon, else evening. */
fun timeGreeting(hour: Int): String = when (hour) {
    in 5..11 -> "Good morning"
    in 12..16 -> "Good afternoon"
    else -> "Good evening"
}

/** The funny headlines allowed at a local hour (0-23). */
fun funnyLines(hour: Int): List<String> = buildList {
    add("Ready to play?"); add("Hows it going?")
    if (hour in 5..8) { add("Early bird gets the worm!"); add("Early!"); add("First") }
    if (hour in 5..11) add("Coffee and Windstock?")
    if (hour >= 17 || hour < 5) add("Better late than never!")
    if (hour >= 22 || hour < 5) add("Nightowl, huh?")
}

/** About half the time null (the normal time-of-day greeting), else a funny line allowed at [hour], never [previous]. */
fun pickGreeting(hour: Int, previous: String?): String? {
    if (kotlin.random.Random.nextBoolean()) return null
    return funnyLines(hour).filter { it != previous }.randomOrNull()
}

/** True when the user turned animations off (animator duration scale 0). */
@Composable
internal fun animationsOff(): Boolean {
    val resolver = LocalContext.current.contentResolver
    return remember { Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
}

private fun currentHour() = java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY)

/** (ok, detail) for the server, shared by the hero status line and the ready row. */
private fun serverStatus(prefs: com.windstock.launcher.LauncherPrefs, serverState: ServerState, serverError: String?): Pair<Boolean, String> =
    when (prefs.serverMode) {
        ServerMode.EMBEDDED -> when (serverState) {
            ServerState.RUNNING -> true to "running on 127.0.0.1:${prefs.serverPort}"
            ServerState.STARTING -> false to "starting…"
            ServerState.FAILED -> false to (serverError ?: "failed")
            ServerState.STOPPED -> false to "stopped"
        }
        ServerMode.REMOTE -> prefs.remoteHost.isNotBlank() to prefs.remoteHost.ifBlank { "no host set" }
        ServerMode.ONLINE -> prefs.onlineEndpoint.let { e ->
            when {
                e == null -> false to "no server address set"
                serverState == ServerState.RUNNING -> true to "Windstock, encrypted"
                serverState == ServerState.STARTING -> false to "connecting to Windstock…"
                serverState == ServerState.FAILED -> false to (serverError ?: "failed")
                else -> false to "Windstock (not started)"
            }
        }
        ServerMode.OFF -> true to "not managed by the launcher"
    }

/**
 * The screen the app opens on, and usually the only one anyone sees: it counts
 * down and then hands over to the game (PlayView.swift).
 * The hero runs under the status bar, so MainActivity gives this route no top bar and
 * no top padding; the status-bar inset is applied here.
 */
@Composable
fun PlayScreen(nav: Nav) {
    val context = LocalContext.current
    val prefs by Launcher.prefs.collectAsState()
    val mods by Launcher.mods.collectAsState()
    val countdown by Launcher.countdown.collectAsState()
    val launchError by Launcher.launchError.collectAsState()
    val updateUrl by Launcher.updateUrl.collectAsState()
    val serverState by PythonServer.state.collectAsState()
    val serverError by PythonServer.error.collectAsState()
    val unpacking by ServerAssets.progress.collectAsState()
    val installPhase by GameInstaller.phase.collectAsState()
    val trainer by WindstockProfile.trainer.collectAsState()
    val rank by WindstockProfile.rank.collectAsState()

    // Installed-ness and the CA store change behind our back (the system
    // installer, Settings); re-read them whenever we come to the front.
    var refresh by remember { mutableIntStateOf(0) }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { refresh++ }
    LaunchedEffect(installPhase) { if (installPhase is GameInstaller.InstallPhase.Done) refresh++ }
    val installed = remember(refresh) { GameInstaller.installedInfo(context) }
    val bundled = remember(refresh) { GameInstaller.bundledInfo(context) }
    val hasApk = remember { GameInstaller.hasBundledApk(context) }
    val caTrusted = remember(refresh) { CertHelper.isTrusted() }
    var reporting by remember { mutableStateOf(false) }

    // Greeting: picked when the screen appears and on each return to the foreground;
    // the once-a-minute tick only moves the hour and re-picks if the line is no longer allowed.
    var hour by remember { mutableIntStateOf(currentHour()) }
    // The last funny line shown, kept across launches so it isn't repeated.
    val greetings = remember { context.getSharedPreferences("greeting", android.content.Context.MODE_PRIVATE) }
    val pick = {
        pickGreeting(hour, greetings.getString("last", null)).also {
            if (it != null) greetings.edit().putString("last", it).apply()
        }
    }
    var funny by remember { mutableStateOf(pick()) }
    var wasStopped by remember { mutableStateOf(false) }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { wasStopped = true }
    LifecycleEventEffect(Lifecycle.Event.ON_START) {
        if (wasStopped) { wasStopped = false; hour = currentHour(); funny = pick() }
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(lifecycle) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (true) {
                delay(60_000L - System.currentTimeMillis() % 60_000L)
                hour = currentHour()
                funny?.let { if (it !in funnyLines(hour)) funny = pick() }
            }
        }
    }

    val (serverOk, serverDetail) = serverStatus(prefs, serverState, serverError)
    val modsOn = ModsCatalog.all.count { mods.isEffectivelyOn(it.key) }
    val outdated = installed != null && bundled != null && installed.stamp != bundled.stamp
    val installFirst = !GameInstaller.BUILT_IN && (installed == null || outdated || installPhase != null)

    Hero(
        trainer = trainer, rank = rank, hour = hour, funny = funny?.takeIf { it in funnyLines(hour) },
        baseSubtitle = if (prefs.serverMode == ServerMode.ONLINE) "Windstock server" else "Private server on this phone",
        serverOk = serverOk, serverDetail = serverDetail, serverFailed = serverState == ServerState.FAILED,
        modsText = if (!prefs.injectMods) "mods off" else "$modsOn mods on",
    ) {
        val c = countdown
        if (c != null) {
            Text(String.format(Locale.US, "Starting in %.1fs", maxOf(0.0, c)),
                style = MaterialTheme.typography.titleMedium, color = Color.White)
            Spacer(Modifier.height(12.dp))
            LinearProgressIndicator(
                progress = { (c / maxOf(0.1, prefs.autoLaunchDelay)).toFloat().coerceIn(0f, 1f) },
                modifier = Modifier.fillMaxWidth(), color = WSColors.accent, trackColor = Color.White.copy(alpha = 0.25f))
            Spacer(Modifier.height(12.dp))
            HeroOutlinedButton("Stay in the launcher", true) { Launcher.cancelCountdown() }
        } else {
            if (updateUrl != null) {
                Text("A new Windstock is out. Update to keep playing on the Windstock server.",
                    fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, color = Color.White)
                Spacer(Modifier.height(10.dp))
            }
            HeroFilledButton(if (updateUrl != null) "Update Windstock" else "Play",
                installed != null || updateUrl != null, shadow = true) { Launcher.launchGame(context) }
            if (updateUrl == null) {
                Spacer(Modifier.height(10.dp))
                HeroOutlinedButton("Vanilla", installed != null) { Launcher.launchGame(context, vanilla = true) }
                Spacer(Modifier.height(6.dp))
                Text("Play Pokémon GO like 2016.", style = MaterialTheme.typography.bodySmall,
                    color = Color.White.copy(alpha = 0.85f), textAlign = TextAlign.Center)
            }
            if (installed == null && updateUrl == null) {
                Spacer(Modifier.height(8.dp))
                Text("Install the game below first.", style = MaterialTheme.typography.bodySmall,
                    color = Color.White.copy(alpha = 0.85f), textAlign = TextAlign.Center)
            }
        }
    }

    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
    Column(Modifier.widthIn(max = ContentWidth).fillMaxWidth().padding(horizontal = 16.dp, vertical = 16.dp)) {
        unpacking?.let {
            Section {
                Column(Modifier.padding(16.dp)) {
                    Text(it.label)
                    Spacer(Modifier.height(8.dp))
                    LinearProgressIndicator(progress = { it.fraction }, modifier = Modifier.fillMaxWidth(), color = WSColors.accent)
                }
            }
        }

        if (installFirst) GameSection(installed, bundled, hasApk, installPhase) { refresh++ }

        launchError?.let {
            Section("Launch failed") {
                Note(it)
                Row(Modifier.padding(horizontal = 8.dp)) {
                    TextButton(onClick = { nav.push(Route.Log) }) { Text("Open the log") }
                    TextButton(onClick = { reporting = true }) { Text("Report this problem") }
                }
            }
        }
        if (reporting) ReportProblemDialog("The game didn't start: ${launchError ?: ""}") { reporting = false }

        val checks = listOf(
            Triple(installed != null, "Game",
                installed?.let { "Pokémon GO ${it.versionName}" + if (GameInstaller.BUILT_IN) ", built in (64-bit)" else if (it.agent) ", Windstock build" else ", not the Windstock build (no mods, no redirect)" }
                    ?: "not installed"),
            Triple(caTrusted || prefs.serverMode == ServerMode.OFF || prefs.serverMode == ServerMode.ONLINE,
                "Server certificate",
                if (caTrusted) "trusted"
                else if (prefs.serverMode == ServerMode.ONLINE) "not needed for Windstock"
                else "not installed yet — the login fails without it (Settings › Server certificate)"),
            Triple(true, "Mods",
                if (!prefs.injectMods) "switched off in Settings" else "$modsOn of ${ModsCatalog.all.size} mods on"),
            Triple(serverOk, "Server", serverDetail),
        )
        ReadyRow(checks)

        NewsSection()
        InviteSection()

        if (!GameInstaller.BUILT_IN && !installFirst) GameSection(installed, bundled, hasApk, installPhase) { refresh++ }
    }
    }
}

@Composable
private fun ReadyRow(checks: List<Triple<Boolean, String, String>>) {
    val problems = checks.count { !it.first }
    var override by remember { mutableStateOf<Boolean?>(null) }
    val expanded = override ?: (problems > 0)
    val summary = if (problems == 0) "Ready to play" else if (problems == 1) "1 thing to check" else "$problems things to check"
    val still = animationsOff()
    Section {
      Column(if (still) Modifier else Modifier.animateContentSize(spring(dampingRatio = Spring.DampingRatioLowBouncy, stiffness = Spring.StiffnessMediumLow))) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 48.dp)
                .semantics(mergeDescendants = true) {
                    contentDescription = "$summary, ${checks.size} checks"
                    stateDescription = if (expanded) "Expanded" else "Collapsed"
                }
                .clickable(role = Role.Button, onClickLabel = if (expanded) "Hide the checks" else "Show the checks") { override = !expanded }
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(if (problems == 0) Icons.Filled.CheckCircle else Icons.Filled.Warning, null,
                tint = if (problems == 0) WSColors.accent else WSColors.warn, modifier = Modifier.size(20.dp))
            Text(summary, Modifier.weight(1f), fontWeight = FontWeight.SemiBold,
                color = if (problems == 0) MaterialTheme.colorScheme.onSurface else WSColors.warn)
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.rotate(if (expanded) 90f else 0f))
        }
        if (expanded) checks.forEach { (ok, title, detail) -> Readiness(ok, title, detail) }
      }
    }
}

@Composable
private fun Hero(
    trainer: String?, rank: Int?, hour: Int, funny: String?, baseSubtitle: String,
    serverOk: Boolean, serverDetail: String, serverFailed: Boolean, modsText: String,
    actions: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit,
) {
    val name = trainer?.trim().orEmpty()
    val headline = funny ?: "${timeGreeting(hour)}, ${name.ifEmpty { "Trainer" }}"
    val rankText = rank?.let { "Rank $it" }
    val subtitle = if (funny != null) listOfNotNull(name.ifEmpty { null }, rankText).joinToString(" · ").ifEmpty { baseSubtitle }
        else rankText ?: baseSubtitle
    val dot = if (serverOk) WSColors.accent else if (serverFailed) WSColors.bad else WSColors.warn
    Box(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(HeroTop, HeroBottom)))) {
        // Faint windsock-style stripes behind the text (decorative).
        Canvas(Modifier.matchParentSize()) {
            val band = 26.dp.toPx(); val gap = 26.dp.toPx(); val lean = size.height * 0.6f
            var x = -size.height
            while (x < size.width) {
                val p = Path().apply {
                    moveTo(x, size.height); lineTo(x + band, size.height)
                    lineTo(x + band + lean, 0f); lineTo(x + lean, 0f); close()
                }
                drawPath(p, Color.White.copy(alpha = 0.06f))
                x += band + gap
            }
        }
        Column(
            Modifier.widthIn(max = ContentWidth).fillMaxWidth().align(Alignment.TopCenter)
                .windowInsetsPadding(WindowInsets.statusBars)
                .padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Image(painterResource(R.drawable.splash_logo), "Project Windstock", Modifier.size(130.dp),
                contentScale = androidx.compose.ui.layout.ContentScale.Fit)
            Spacer(Modifier.height(12.dp))
            Crossfade(headline, animationSpec = if (animationsOff()) tween(0) else tween(300), label = "greeting") { h ->
                Text(h, style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.SansSerif, color = Color.White, textAlign = TextAlign.Center)
            }
            Spacer(Modifier.height(4.dp))
            Text("Windstock, 2016 Pokémon GO", style = MaterialTheme.typography.bodySmall,
                fontWeight = FontWeight.Medium, color = Color.White.copy(alpha = 0.9f), textAlign = TextAlign.Center)
            Text(subtitle, style = MaterialTheme.typography.bodySmall,
                color = Color.White.copy(alpha = 0.8f), textAlign = TextAlign.Center)
            Spacer(Modifier.height(16.dp))
            actions()
            Spacer(Modifier.height(14.dp))
            Row(
                Modifier.semantics(mergeDescendants = true) {},
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Box(Modifier.size(8.dp).background(dot, CircleShape))
                Text("${if (serverOk) "Server ready" else serverDetail} · $modsText",
                    style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.Medium,
                    color = Color.White.copy(alpha = 0.9f), textAlign = TextAlign.Center)
            }
        }
    }
}

@Composable
private fun HeroFilledButton(label: String, enabled: Boolean, shadow: Boolean = false, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.97f else 1f, label = "press")
    val shape = androidx.compose.foundation.shape.RoundedCornerShape(14.dp)
    Button(
        onClick = onClick, enabled = enabled, interactionSource = source, shape = shape,
        colors = ButtonDefaults.buttonColors(
            containerColor = WSColors.accent, contentColor = OnAccent,
            disabledContainerColor = Color.White.copy(alpha = 0.22f), disabledContentColor = Color.White.copy(alpha = 0.9f)),
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)
            .graphicsLayer { scaleX = scale; scaleY = scale; alpha = if (pressed) 0.85f else 1f }
            .then(if (shadow && enabled) Modifier.shadow(8.dp, shape) else Modifier),
    ) { Text(label, fontSize = 18.sp, fontWeight = FontWeight.SemiBold) }
}

@Composable
private fun HeroOutlinedButton(label: String, enabled: Boolean, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.97f else 1f, label = "press")
    OutlinedButton(
        onClick = onClick, enabled = enabled, interactionSource = source,
        shape = androidx.compose.foundation.shape.RoundedCornerShape(14.dp),
        border = BorderStroke(1.5.dp, Color.White.copy(alpha = if (enabled) 0.9f else 0.5f)),
        colors = ButtonDefaults.outlinedButtonColors(contentColor = Color.White, disabledContentColor = Color.White.copy(alpha = 0.8f)),
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
            .graphicsLayer { scaleX = scale; scaleY = scale; alpha = if (pressed) 0.85f else 1f },
    ) { Text(label, fontSize = 16.sp, fontWeight = FontWeight.SemiBold) }
}

@Composable
private fun GameSection(
    installed: GameInstaller.GameInfo?,
    bundled: GameInstaller.GameInfo?,
    hasApk: Boolean,
    phase: GameInstaller.InstallPhase?,
    onChanged: () -> Unit,
) {
    val context = LocalContext.current
    val canInstall = GameInstaller.canRequestInstalls(context)
    val outdated = installed != null && bundled != null && installed.stamp != bundled.stamp
    Section("Game", footer = when {
        !hasApk -> "This launcher was built without the game (tools/build_game_apk.sh). Install the Windstock 0.35 APK yourself."
        installed == null -> "Installs the Windstock build of Pokémon GO 0.35 that ships inside this app, as \"Windstock GO\" — separate from the Play Store's Pokémon GO, which can stay installed. The launcher starts it for you."
        outdated -> "This launcher carries a newer Windstock build of the game. Updating keeps your trainers — they live on the server."
        else -> null
    }) {
        when (phase) {
            is GameInstaller.InstallPhase.Copying -> Column(Modifier.padding(16.dp)) {
                Text("Preparing the install… ${(phase.fraction * 100).toInt()}%")
                Spacer(Modifier.height(8.dp))
                LinearProgressIndicator(progress = { phase.fraction }, modifier = Modifier.fillMaxWidth(), color = WSColors.accent)
            }
            GameInstaller.InstallPhase.Waiting -> Note("Waiting for Android's install prompt…")
            is GameInstaller.InstallPhase.Failed -> {
                Note(phase.message, WSColors.bad)
                Row(Modifier.padding(horizontal = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (phase.conflict) {
                        TextButton(onClick = { context.startActivity(GameInstaller.uninstallIntent()) }) { Text("Uninstall it") }
                    }
                    TextButton(onClick = { GameInstaller.clearPhase(); onChanged() }) { Text("Dismiss") }
                }
            }
            else -> {}
        }
        ItemRow(
            "Windstock GO",
            when {
                installed == null -> "Not installed"
                outdated -> "Installed ${installed.versionName} · update available"
                else -> "Installed ${installed.versionName}" + (installed.stamp?.let { " · build $it" } ?: "")
            },
        ) {
            if (hasApk && (installed == null || outdated)) {
                Button(
                    onClick = {
                        if (!canInstall) {
                            context.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:${context.packageName}")))
                        } else GameInstaller.install(context)
                    },
                    enabled = phase !is GameInstaller.InstallPhase.Copying && phase != GameInstaller.InstallPhase.Waiting,
                    colors = ButtonDefaults.buttonColors(containerColor = WSColors.accent),
                ) { Text(if (installed == null) "Install" else "Update") }
            }
        }
        if (hasApk && !canInstall && (installed == null || outdated)) {
            Note("Android asks you to allow installs from Windstock once. Tapping Install opens that switch.", WSColors.warn)
        }
    }
}

@Composable
private fun Readiness(ok: Boolean, title: String, detail: String) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(if (ok) Icons.Filled.CheckCircle else Icons.Filled.Warning, null,
            tint = if (ok) WSColors.accent else WSColors.warn, modifier = Modifier.size(20.dp))
        Column {
            Text(title, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
            Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

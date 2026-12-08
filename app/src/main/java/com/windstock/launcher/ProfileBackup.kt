package com.windstock.launcher

import android.content.Context
import android.net.Uri
import android.util.Base64
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Trainer backup: this phone's trainers on the built-in server (saves, research
 * progress, friends) in one `.wsbackup` JSON file -- the same format as the iOS
 * launcher, so a backup moves between the two.
 *
 * A restore is staged and applied at the next start, before the server runs: the
 * server keeps trainers in memory and would write them back over restored files.
 */
object ProfileBackup {
    private const val FORMAT = "windstock-backup"
    private val DIRS = listOf("saves", "research_progress")
    private val FILES = listOf("friends.json", "trades.json", "trade_chats.json")

    private val pending get() = File(Paths.root, "pending-restore.wsbackup")

    fun fileName(): String =
        "Windstock-backup-" + SimpleDateFormat("yyyyMMdd-HHmm", Locale.US).format(Date()) + ".wsbackup"

    /** Writes a backup to [uri]; returns the number of trainers in it. */
    fun export(context: Context, uri: Uri): Int {
        val files = JSONObject()
        for (d in DIRS) {
            File(Paths.dataDir, d).listFiles { f -> f.name.endsWith(".json") }?.forEach {
                files.put("$d/${it.name}", Base64.encodeToString(it.readBytes(), Base64.NO_WRAP))
            }
        }
        for (f in FILES) {
            val file = File(Paths.dataDir, f)
            if (file.exists()) files.put(f, Base64.encodeToString(file.readBytes(), Base64.NO_WRAP))
        }
        val trainers = files.keys().asSequence().count { it.startsWith("saves/") }
        if (trainers == 0) throw IllegalStateException("No trainers on this phone's server yet — play once first.")
        val body = JSONObject().put("format", FORMAT).put("version", 1).put("game", "035")
            .put("created", SimpleDateFormat("yyyyMMdd-HHmm", Locale.US).format(Date())).put("files", files)
        context.contentResolver.openOutputStream(uri)?.use { it.write(body.toString().toByteArray()) }
            ?: throw IllegalStateException("Could not write the backup.")
        WSLog("backup", "exported $trainers trainer(s)")
        return trainers
    }

    private fun check(text: String): JSONObject {
        val obj = try { JSONObject(text) } catch (_: Exception) { null }
        val files = obj?.optJSONObject("files")
        if (obj?.optString("format") != FORMAT || files == null) throw IllegalArgumentException("That isn't a Windstock backup.")
        for (path in files.keys()) {
            val ok = (DIRS.any { path.startsWith("$it/") } || path in FILES) &&
                !path.contains("..") && path.split('/').size <= 2
            if (!ok) throw IllegalArgumentException("The backup has an unexpected file: $path")
        }
        if (files.keys().asSequence().none { it.startsWith("saves/") }) throw IllegalArgumentException("The backup has no trainers in it.")
        return files
    }

    /** Checks a picked backup and stages it for the next start; returns the trainer names. */
    fun stage(context: Context, uri: Uri): List<String> {
        val text = context.contentResolver.openInputStream(uri)?.use { it.readBytes().toString(Charsets.UTF_8) }
            ?: throw IllegalArgumentException("Could not read that file.")
        val files = check(text)
        AtomicFile.write(pending, text)
        val names = files.keys().asSequence().filter { it.startsWith("saves/") }
            .map { it.removePrefix("saves/").removeSuffix(".json") }.sorted().toList()
        WSLog("backup", "staged a restore of ${names.size} trainer(s); applies at next start")
        return names
    }

    /** At start, before the server: restore a staged backup (old saves kept in data/saves-before-restore-<time>/). */
    fun applyPending() {
        val p = pending
        if (!p.exists()) return
        try {
            val files = check(p.readText())
            val keep = File(Paths.dataDir, "saves-before-restore-${System.currentTimeMillis() / 1000}")
            var restored = 0
            for (path in files.keys()) {
                val bytes = Base64.decode(files.getString(path), Base64.NO_WRAP)
                val dest = File(Paths.dataDir, path)
                dest.parentFile?.mkdirs()
                if (dest.exists()) File(keep, path).also { it.parentFile?.mkdirs(); dest.copyTo(it, overwrite = true) }
                val tmp = File(dest.path + ".restore")
                tmp.writeBytes(bytes)
                if (tmp.renameTo(dest) && path.startsWith("saves/")) restored++
            }
            WSLog("backup", "restored $restored trainer(s) from a backup")
        } catch (e: Exception) {
            WSLog("backup", "staged restore skipped: ${e.message}")
        } finally {
            p.delete()
        }
    }
}

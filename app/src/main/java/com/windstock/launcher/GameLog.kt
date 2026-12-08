package com.windstock.launcher

import android.content.Context
import java.io.File

/**
 * Windstock 64's ":game" process logs only to logcat (translator, Unity, agent, wst64), so a
 * game that dies after asking for its config left nothing in the exported log. This copies
 * the process's own logcat (no READ_LOGS needed for our own pid) into logs/game.log, keeping
 * the previous run as game.previous.log; LogExport appends both.
 */
object GameLog {
    const val MAX_BYTES = 3L * 1024 * 1024

    fun start(context: Context) {
        val dir = File(File(context.filesDir, "Windstock"), "logs").apply { mkdirs() }
        val cur = File(dir, "game.log")
        val prev = File(dir, "game.previous.log")
        if (cur.exists()) { prev.delete(); cur.renameTo(prev) }
        val pid = android.os.Process.myPid()
        Thread({
            try {
                val p = ProcessBuilder("logcat", "-v", "time", "--pid=$pid")
                    .redirectErrorStream(true).start()
                cur.outputStream().use { out ->
                    out.write("--- game process $pid started, ${android.os.Build.MODEL}, API ${android.os.Build.VERSION.SDK_INT}\n".toByteArray())
                    var written = 0L
                    p.inputStream.bufferedReader().forEachLine { line ->
                        if (written < MAX_BYTES) {
                            val b = (line + "\n").toByteArray()
                            out.write(b); out.flush()
                            written += b.size
                        }
                    }
                }
            } catch (_: Exception) {}
        }, "game-logcat").apply { isDaemon = true }.start()
        val prior = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            try {
                File(dir, "game.crash.txt").writeText("${java.util.Date()} thread ${t.name}\n${e.stackTraceToString()}")
            } catch (_: Exception) {}
            prior?.uncaughtException(t, e)
        }
    }

    /** The game-process logs for the export, newest run last. */
    fun forExport(logsDir: File, tailLines: Int = 1500): String {
        val sb = StringBuilder()
        for (name in listOf("game.crash.txt", "game.previous.log", "game.log")) {
            val f = File(logsDir, name)
            if (!f.exists() || f.length() == 0L) continue
            val lines = try { f.readLines() } catch (_: Exception) { continue }
            sb.append("\n================ $name (${java.util.Date(f.lastModified())}) ================\n")
            lines.takeLast(tailLines).forEach { sb.append(it).append('\n') }
        }
        return sb.toString()
    }
}

package com.bostrot.labelfink

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Lets a print job go on when somebody leaves the app. Shows a quiet
 * notification meanwhile and does nothing else: Dart prints, see
 * lib/features/printer/job_notice.dart, and tells [PrintJob] how far it is.
 */
class PrintJobService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private val tooLong = Runnable { finish() }
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    // Never sticky: Android must not bring it back without a job.
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) PrintJob.stop()
        val notification = PrintJob.notification
        if (notification == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (PrintJob.service === this) return START_NOT_STICKY
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    PrintJob.RUNNING,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                )
            } else {
                startForeground(PrintJob.RUNNING, notification)
            }
            PrintJob.service = this
            stillGoing()
        } catch (error: RuntimeException) {
            // Not allowed: the job prints without it, as long as it can.
            Log.w("Labelfink", "No print service: $error")
            stopSelf()
        }
        return START_NOT_STICKY
    }

    /**
     * The processor would sleep between two labels once the screen is off.
     * Without a word from the job for [LIMIT], both end: nothing stays behind.
     */
    fun stillGoing() {
        main.removeCallbacks(tooLong)
        main.postDelayed(tooLong, LIMIT)
        val lock = awake ?: getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "labelfink:print")
            .apply { setReferenceCounted(false) }
            .also { awake = it }
        lock.acquire(LIMIT)
    }

    fun finish() {
        if (PrintJob.service === this) PrintJob.service = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        main.removeCallbacks(tooLong)
        awake?.release()
        if (PrintJob.service === this) PrintJob.service = null
        super.onDestroy()
    }

    companion object {
        const val STOP = "com.bostrot.labelfink.STOP_PRINTING"

        /** Longer than the longest label may take. */
        private const val LIMIT = 10 * 60 * 1000L
    }
}

/** The print job as Android sees it. Everything here runs on the main thread. */
object PrintJob {
    const val RUNNING = 1
    private const val ENDED = 2
    private const val CHANNEL = "print"
    private const val OPEN = "com.bostrot.labelfink.OPEN_JOB"
    private const val QUESTION = 2103

    /** What the service shows; null when no job runs. */
    var notification: Notification? = null
        private set

    /** Null as well when Android refused it; the job prints all the same. */
    var service: PrintJobService? = null

    /**
     * The app without its window. Android may take the window away, or somebody
     * swipes it away or presses Back, while a job runs in here.
     */
    var engine: FlutterEngine? = null
        private set
    private var activity: MainActivity? = null
    private var channel: MethodChannel? = null

    /** Dart waits here for the answer to [ask]. */
    private var question: MethodChannel.Result? = null

    private val isRunning get() = notification != null

    /** For a new window: the app that lost its own, not one that still has it. */
    fun engineWithoutWindow() = engine.takeIf { activity == null || isRunning }

    /** Whether [engine] has to outlive its window. */
    fun needs(engine: FlutterEngine?) = isRunning && this.engine === engine

    fun attach(activity: MainActivity, engine: FlutterEngine) {
        this.activity = activity
        this.engine = engine
        val app = activity.applicationContext
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "labelfink/job").also {
            it.setMethodCallHandler { call, result -> answer(app, call, result) }
        }
    }

    /** The window is gone. A running job keeps the [engine]. */
    fun detach(activity: MainActivity) {
        if (this.activity !== activity) return
        this.activity = null
        answered(false)
        if (!isRunning) forgetEngine()
    }

    fun stop() = tell("stop")

    /** Whether [intent] came from one of the notifications. */
    fun opened(intent: Intent?): Boolean {
        if (intent?.action != OPEN) return false
        tell("open")
        return true
    }

    private fun tell(what: String) {
        channel?.invokeMethod(what, null)
    }

    private fun forgetEngine() {
        channel = null
        engine = null
    }

    private fun answer(app: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "show" -> {
                show(app, call)
                result.success(null)
            }
            "end" -> {
                end(app, call)
                result.success(null)
            }
            "clear" -> {
                manager(app).cancel(ENDED)
                result.success(null)
            }
            "ask" -> ask(result)
            else -> result.notImplemented()
        }
    }

    /** Only the first call of a job starts the service, with the app in sight. */
    private fun show(app: Context, call: MethodCall) {
        val first = notification == null
        val shown = progress(app, call)
        notification = shown
        val service = service
        if (service != null) {
            manager(app).notify(RUNNING, shown)
            service.stillGoing()
        } else if (first && activity != null) {
            manager(app).cancel(ENDED)
            try {
                // Not startForegroundService: this one is refused out of sight
                // instead of ending the app later.
                app.startService(Intent(app, PrintJobService::class.java))
            } catch (error: RuntimeException) {
                Log.w("Labelfink", "No print service: $error")
            }
        }
    }

    private fun end(app: Context, call: MethodCall) {
        notification = null
        service?.finish()
        call.argument<String>("title")?.let { title ->
            manager(app).notify(
                ENDED,
                builder(app, call)
                    .setContentTitle(title)
                    .setAutoCancel(true)
                    .build(),
            )
        }
        // Nobody sees this app any more, and the job was its last reason.
        val old = engine
        if (activity == null && old != null) {
            // A moment later: the label may still be on its way to the disk.
            Handler(Looper.getMainLooper()).postDelayed({
                if (activity == null && !isRunning && engine === old) {
                    forgetEngine()
                    old.destroy()
                }
            }, 3000)
        }
    }

    private fun progress(app: Context, call: MethodCall): Notification {
        val builder = builder(app, call)
            .setContentTitle(call.argument<String>("title"))
            .setProgress(call.argument<Int>("total")!!, call.argument<Int>("done")!!, false)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_PROGRESS)
        call.argument<String>("stop")?.let { stop ->
            val tap = PendingIntent.getService(
                app,
                0,
                Intent(app, PrintJobService::class.java).setAction(PrintJobService.STOP),
                PendingIntent.FLAG_IMMUTABLE,
            )
            val icon = Icon.createWithResource(app, R.drawable.ic_notice)
            builder.addAction(Notification.Action.Builder(icon, stop, tap).build())
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Else Android waits ten seconds with it.
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder.build()
    }

    /** Never says what is on the label: a locked screen shows it too. */
    private fun builder(app: Context, call: MethodCall): Notification.Builder {
        manager(app).createNotificationChannel(
            NotificationChannel(
                CHANNEL,
                call.argument<String>("channel"),
                // No sound, no buzzing, nothing that pops up.
                NotificationManager.IMPORTANCE_LOW,
            ).apply { setShowBadge(false) }
        )
        val tap = PendingIntent.getActivity(
            app,
            0,
            Intent(app, MainActivity::class.java)
                .setAction(OPEN)
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                ),
            PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(app, CHANNEL)
            .setSmallIcon(R.drawable.ic_notice)
            .setColor(app.getColor(R.color.icon_background))
            .setContentText(call.argument<String>("text"))
            .setContentIntent(tap)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
    }

    /** Tells whether somebody answered. Printing goes on, also after a no. */
    private fun ask(result: MethodChannel.Result) {
        val activity = activity ?: return result.success(false)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return result.success(false)
        val name = android.Manifest.permission.POST_NOTIFICATIONS
        val allowed = activity.checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED
        // One question at a time.
        if (allowed || question != null) return result.success(false)
        question = result
        activity.requestPermissions(arrayOf(name), QUESTION)
    }

    private fun answered(really: Boolean) {
        question?.success(really)
        question = null
    }

    /** Whether this answer was for [ask]. */
    fun onAnswer(app: Context, requestCode: Int, answers: IntArray): Boolean {
        if (requestCode != QUESTION) return false
        // Empty when the question was closed without an answer, as by a tap on
        // the icon of the app. The next job asks again then.
        answered(answers.isNotEmpty())
        // Android dropped the one from before the yes.
        notification?.takeIf { service != null }?.let { manager(app).notify(RUNNING, it) }
        return true
    }

    private fun manager(app: Context) = app.getSystemService(NotificationManager::class.java)
}

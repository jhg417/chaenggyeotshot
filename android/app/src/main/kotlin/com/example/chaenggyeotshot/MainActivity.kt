package com.example.chaenggyeotshot

import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.TransactionTooLargeException
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var assistantIme: AssistantIme? = null
    private var imeChannel: EventChannel? = null
    private var inviteChannel: MethodChannel? = null
    private var pendingInvite: String? = null
    private var readInitialInvite = false

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        checklistLink(intent)?.let {
            pendingInvite = it
            inviteChannel?.invokeMethod("inviteAvailable", null)
        }
    }

    private fun checklistLink(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_VIEW) return null
        val data = intent.data ?: return null
        val link = data.toString()
        return when {
            link.length <= 2048 && data.scheme == "https" && data.path == "/invite/" -> link
            link.length <= 32768 && copyLink.matches(link) -> link
            else -> null
        }
    }

    private val copyLink = Regex("chaenggyeotshot://copy/#[A-Za-z0-9_-]+")

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        assistantIme = AssistantIme(this)
        imeChannel = EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "stowloop/assistant_ime",
        ).apply { setStreamHandler(assistantIme) }
        if (!readInitialInvite) {
            readInitialInvite = true
            if (pendingInvite == null) pendingInvite = checklistLink(intent)
        }
        inviteChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "chaenggyeotshot/shared_invite",
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method != "takeInvite") {
                    result.notImplemented()
                } else {
                    val link = pendingInvite
                    pendingInvite = null
                    result.success(link)
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "chaenggyeotshot/checklist_share",
        ).setMethodCallHandler { call, result ->
            if (call.method != "shareText") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val text = call.arguments as? String
            if (text.isNullOrBlank() || text.toByteArray().size > 256 * 1024) {
                result.error("invalid_share_text", "공유할 내용을 확인해주세요.", null)
                return@setMethodCallHandler
            }
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
            }
            try {
                startActivity(Intent.createChooser(send, null))
                result.success(null)
            } catch (_: ActivityNotFoundException) {
                result.error("share_unavailable", "공유할 앱을 찾지 못했어요.", null)
            } catch (_: SecurityException) {
                result.error("share_unavailable", "공유 화면을 열 수 없어요.", null)
            } catch (_: TransactionTooLargeException) {
                result.error("invalid_share_text", "공유할 내용이 너무 길어요.", null)
            } catch (error: RuntimeException) {
                if (error.cause !is TransactionTooLargeException) throw error
                result.error("invalid_share_text", "공유할 내용이 너무 길어요.", null)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        imeChannel?.setStreamHandler(null)
        imeChannel = null
        assistantIme?.detach()
        assistantIme = null
        inviteChannel?.setMethodCallHandler(null)
        inviteChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

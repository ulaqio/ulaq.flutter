package io.ulaq.flutter

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.plugin.common.PluginRegistry
import io.ulaq.sdk.UlaqClient
import io.ulaq.sdk.UlaqForegroundOptions

/// Flutter MethodChannel bridge to the official `io.ulaq:ulaq-android` SDK.
///
/// Implements [ActivityAware] and [PluginRegistry.NewIntentListener] to inspect
/// launch and warm-start intents non-destructively (never mutating the intent
/// or consuming `getInitialMessage()`).
class UlaqPlugin :
  FlutterPlugin,
  MethodCallHandler,
  ActivityAware,
  PluginRegistry.NewIntentListener {
  private lateinit var channel: MethodChannel
  private var context: Context? = null
  private var activityBinding: ActivityPluginBinding? = null

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    context = binding.applicationContext
    channel = MethodChannel(binding.binaryMessenger, "ulaq")
    channel.setMethodCallHandler(this)
    UlaqClient.syncLogging(binding.applicationContext)
    UlaqClient.attachLifecycle(binding.applicationContext)
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    channel.setMethodCallHandler(null)
    context = null
  }

  override fun onAttachedToActivity(binding: ActivityPluginBinding) {
    activityBinding = binding
    binding.addOnNewIntentListener(this)
    context?.let { UlaqClient.handleNotificationIntent(it, binding.activity.intent) }
  }

  override fun onDetachedFromActivityForConfigChanges() {
    activityBinding?.removeOnNewIntentListener(this)
    activityBinding = null
  }

  override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
    activityBinding = binding
    binding.addOnNewIntentListener(this)
  }

  override fun onDetachedFromActivity() {
    activityBinding?.removeOnNewIntentListener(this)
    activityBinding = null
  }

  override fun onNewIntent(intent: Intent): Boolean {
    context?.let { UlaqClient.handleNotificationIntent(it, intent) }
    // Never consume the intent so firebase_messaging, local notifications,
    // and host deep-link handlers continue receiving it untouched.
    return false
  }

  override fun onMethodCall(call: MethodCall, result: Result) {
    val ctx = context
    if (ctx == null) {
      result.error("no_context", "Plugin not attached", null)
      return
    }

    when (call.method) {
      "init" -> {
        val projectId = call.argument<String>("projectId")?.trim().orEmpty()
        val statsKey = call.argument<String>("statsKey")?.trim().orEmpty()

        if (projectId.isEmpty() || statsKey.isEmpty()) {
          result.error("invalid_args", "projectId and statsKey required", null)
          return
        }

        val fgMap = call.argument<Map<String, Any?>>("foregroundOptions")
        val fgOptions = fgMap?.let { parseForegroundOptions(it) }
        val clientId = UlaqClient.init(
          context = ctx,
          projectId = projectId,
          statsKey = statsKey,
          isTestDevice = call.argument<Boolean>("isTestDevice") ?: false,
          userId = call.argument("userId"),
          enableLogs = call.argument<Boolean>("enableLogs") ?: false,
          token = call.argument("token"),
          locale = call.argument("locale"),
          debugMode = call.argument("debugMode"),
          showForegroundNotifications = call.argument("showForegroundNotifications"),
          foregroundOptions = fgOptions,
        )
        result.success(clientId)
      }

      "hello" -> {
        UlaqClient.hello(
          context = ctx,
          token = call.argument("token"),
          locale = call.argument("locale"),
          debugMode = call.argument("debugMode"),
          isTestDevice = call.argument("isTestDevice"),
          userId = call.argument("userId"),
        )
        result.success(null)
      }

      "setTestDevice" -> {
        val enabled = call.argument<Boolean>("isTestDevice") ?: false
        UlaqClient.setTestDevice(ctx, enabled)
        result.success(null)
      }

      "setShowForegroundNotifications" -> {
        val enabled = call.argument<Boolean>("enabled") ?: true
        UlaqClient.setShowForegroundNotifications(ctx, enabled)
        result.success(null)
      }

      "setForegroundOptions" -> {
        @Suppress("UNCHECKED_CAST")
        val fgMap = call.arguments as? Map<String, Any?> ?: emptyMap()
        UlaqClient.setForegroundOptions(ctx, parseForegroundOptions(fgMap))
        result.success(null)
      }

      "isShowForegroundNotifications" -> {
        result.success(UlaqClient.isShowForegroundNotifications(ctx))
      }

      "cancelNotification" -> {
        val tag = call.argument<String>("tag")
        val nid = call.argument<String>("nid")
        UlaqClient.cancelNotification(ctx, tag = tag, nid = nid)
        result.success(null)
      }

      "identify" -> {
        val uid = call.argument<String>("userId")?.trim().orEmpty()
        if (uid.isEmpty() || uid.length > 128) {
          result.error("invalid_args", "userId must be 1..128 chars", null)
          return
        }
        UlaqClient.identify(ctx, uid)
        result.success(null)
      }

      "logout" -> {
        UlaqClient.logout(ctx)
        result.success(null)
      }

      "userId" -> {
        result.success(UlaqClient.getUserId(ctx))
      }

      "receipt" -> {
        val nid = call.argument<String>("nid")?.trim().orEmpty()
        val status = call.argument<Int>("status") ?: -1
        UlaqClient.receipt(ctx, nid, status)
        result.success(null)
      }

      "clientId" -> {
        result.success(UlaqClient.getClientId(ctx))
      }

      "isInitialized" -> {
        result.success(UlaqClient.isInitialized(ctx))
      }

      "isFidEnabled" -> {
        result.success(isFidRegistrationEnabled(ctx))
      }

      else -> result.notImplemented()
    }
  }

  private fun parseForegroundOptions(map: Map<String, Any?>): UlaqForegroundOptions {
    return UlaqForegroundOptions(
      enabled = map["enabled"] as? Boolean ?: true,
      sound = map["sound"] as? Boolean ?: true,
      channelId = (map["channelId"] as? String)?.trim()?.takeIf { it.isNotEmpty() },
      channelName = (map["channelName"] as? String)?.trim()?.takeIf { it.isNotEmpty() },
    )
  }

  private fun isFidRegistrationEnabled(context: Context): Boolean {
    return try {
      val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        context.packageManager.getApplicationInfo(
          context.packageName,
          PackageManager.ApplicationInfoFlags.of(PackageManager.GET_META_DATA.toLong()),
        )
      } else {
        @Suppress("DEPRECATION")
        context.packageManager.getApplicationInfo(
          context.packageName,
          PackageManager.GET_META_DATA,
        )
      }
      appInfo.metaData?.getBoolean("firebase_messaging_installation_id_enabled", false) ?: false
    } catch (_: Throwable) {
      false
    }
  }
}

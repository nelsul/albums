package com.nelsul.albums.full

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.material3.MaterialTheme
import com.nelsul.albums.core.TokenStore
import com.nelsul.albums.full.ui.appColorScheme

class MainActivity : ComponentActivity() {
	override fun onCreate(savedInstanceState: Bundle?) {
		// Photos go under the bars; the screens keep their controls clear of them.
		enableEdgeToEdge(SystemBarStyle.dark(android.graphics.Color.TRANSPARENT), SystemBarStyle.dark(android.graphics.Color.TRANSPARENT))
		super.onCreate(savedInstanceState)
		// A phone stays upright; the photo view turns sideways (PhotoScreen). Tablets turn freely.
		Upright.apply(this)
		// Debug builds only: start logged in as a local test person, e.g.
		// adb shell am start -n com.nelsul.albums.debug/com.nelsul.albums.full.MainActivity --es devToken tok-ana
		if (BuildConfig.DEBUG) intent.getStringExtra("devToken")?.takeIf { it != TokenStore.token }?.let { com.nelsul.albums.core.Repo.clear(); TokenStore.save(it) }
		// adb ... --ez checkNow true: the background notification check, now.
		if (BuildConfig.DEBUG && intent.getBooleanExtra("checkNow", false)) com.nelsul.albums.core.NotificationCheck.runNow(this)
		entry.value = entryOf(intent)
		setContent {
			// Only the system pieces (dialogs, pickers) read Material's colors: dark, like the app.
			MaterialTheme(appColorScheme) { AlbumsApp(entry.value) { entry.value = null } }
		}
	}

	private val entry = androidx.compose.runtime.mutableStateOf<Entry?>(null)

	override fun onNewIntent(intent: android.content.Intent) {
		super.onNewIntent(intent)
		entry.value = entryOf(intent)
	}

	/** A notification, the widget or a shortcut: albums://album/<id>[?pick=1], or the extras of a notification. */
	private fun entryOf(i: android.content.Intent): Entry? {
		val album = i.getStringExtra("album") ?: i.data?.takeIf { it.scheme == "albums" && it.host == "album" }?.lastPathSegment
		val media = i.getStringExtra("media")
		return when {
			album != null && media != null -> Entry.Photo(album, media)
			album != null -> Entry.Album(album, pick = i.getBooleanExtra("pick", false) || i.data?.getQueryParameter("pick") == "1")
			i.getStringExtra("open") == "notifications" -> Entry.Activity
			else -> null
		}
	}
}

/**
 * A phone stays upright except while a photo view is open (sideways for the photos and videos); tablets
 * turn freely. Counted, so two photo views (one opened from a notification over another) don't hand each
 * other the wrong orientation as they come and go.
 */
object Upright {
	private var photos = 0

	fun apply(a: android.app.Activity) {
		a.requestedOrientation = when {
			photos > 0 -> android.content.pm.ActivityInfo.SCREEN_ORIENTATION_FULL_USER
			a.resources.configuration.smallestScreenWidthDp < 600 -> android.content.pm.ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
			else -> android.content.pm.ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
		}
	}

	fun photoShown(a: android.app.Activity) { photos++; apply(a) }
	fun photoHidden(a: android.app.Activity) { photos = (photos - 1).coerceAtLeast(0); apply(a) }
}

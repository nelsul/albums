package com.nelsul.albums.lite

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.material3.MaterialTheme
import com.nelsul.albums.core.TokenStore
import com.nelsul.albums.lite.ui.appColorScheme

class MainActivity : ComponentActivity() {
	override fun onCreate(savedInstanceState: Bundle?) {
		// Photos go under the bars; the screens keep their controls clear of them.
		enableEdgeToEdge(SystemBarStyle.dark(android.graphics.Color.TRANSPARENT), SystemBarStyle.dark(android.graphics.Color.TRANSPARENT))
		super.onCreate(savedInstanceState)
		// Debug builds only: start logged in as a local test person, e.g.
		// adb shell am start -n com.nelsul.albums.lite.debug/com.nelsul.albums.lite.MainActivity --es devToken tok-ana
		if (BuildConfig.DEBUG) intent.getStringExtra("devToken")?.takeIf { it != TokenStore.token }?.let { com.nelsul.albums.core.Repo.clear(); TokenStore.save(it) }
		// adb ... --ez checkNow true: the background notification check, now.
		if (BuildConfig.DEBUG && intent.getBooleanExtra("checkNow", false)) com.nelsul.albums.core.NotificationCheck.runNow(this)
		setContent {
			// Only the system pieces (dialogs, pickers) read Material's colors: dark, like the app.
			MaterialTheme(appColorScheme) { AlbumsApp(openNotifications = intent.getStringExtra("open") == "notifications") }
		}
	}
}

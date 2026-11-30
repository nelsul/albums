package com.nelsul.albums.lite

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import com.nelsul.albums.core.TokenStore

class MainActivity : ComponentActivity() {
	override fun onCreate(savedInstanceState: Bundle?) {
		// Photos go under the bars; the screens keep their controls clear of them.
		enableEdgeToEdge(SystemBarStyle.dark(android.graphics.Color.TRANSPARENT), SystemBarStyle.dark(android.graphics.Color.TRANSPARENT))
		super.onCreate(savedInstanceState)
		// Debug builds only: start logged in as a local test person, e.g.
		// adb shell am start -n com.nelsul.albums.lite.debug/com.nelsul.albums.lite.MainActivity --es devToken tok-ana
		if (BuildConfig.DEBUG) intent.getStringExtra("devToken")?.let { TokenStore.save(it) }
		setContent { AlbumsApp() }
	}
}

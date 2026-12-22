package com.nelsul.albums.full

import android.app.Application
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import com.nelsul.albums.core.TokenStore
import com.nelsul.albums.core.upload.Uploads
import com.nelsul.albums.core.Repo
import com.nelsul.albums.full.system.LiveUpload
import com.nelsul.albums.full.system.Shortcuts
import com.nelsul.albums.full.system.TripWidget
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.launch

@OptIn(kotlinx.coroutines.FlowPreview::class)
class FullApp : Application(), SingletonImageLoader.Factory {
	override fun onCreate() {
		super.onCreate()
		TokenStore.init(this)
		Tuning.init(this)
		Repo.restore(this)
		Uploads.init(this)
		com.nelsul.albums.core.NotificationCheck.launcher = MainActivity::class.java
		com.nelsul.albums.core.NotificationCheck.init(this)
		org.maplibre.android.MapLibre.getInstance(this)
		LiveUpload.start(this, scope)
		// When the albums load: the widget's trip and the launcher's shortcuts follow.
		scope.launch {
			Repo.albums.debounce(1500).collect { loaded ->
				// Signed out: the last person's trip leaves the widget and the shortcuts too. (Without a list yet but
				// signed in, they stay as they are until it loads.)
				if (loaded == null && TokenStore.token != null) return@collect
				val list = loaded.orEmpty()
				val now = list.firstOrNull(Repo::happeningNow)
				Shortcuts.update(this@FullApp, list, now)
				runCatching { TripWidget.update(this@FullApp, list, Repo.covers.value) }
			}
		}
	}

	private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

	/** The picture loader, sized for this phone and what the person chose (Perfil › Desempenho). */
	override fun newImageLoader(context: PlatformContext): ImageLoader = Tuning.imageLoader(context)
}

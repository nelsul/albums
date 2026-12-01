package com.nelsul.albums.full

import android.app.Application
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.disk.DiskCache
import coil3.disk.directory
import coil3.memory.MemoryCache
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade
import com.nelsul.albums.core.Http
import com.nelsul.albums.core.TokenStore
import com.nelsul.albums.core.mediaKey
import com.nelsul.albums.core.upload.Uploads
import com.nelsul.albums.core.Repo
import com.nelsul.albums.full.system.LiveUpload
import com.nelsul.albums.full.system.Shortcuts
import com.nelsul.albums.full.system.TripWidget
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch

@OptIn(kotlinx.coroutines.FlowPreview::class)
class FullApp : Application(), SingletonImageLoader.Factory {
	override fun onCreate() {
		super.onCreate()
		TokenStore.init(this)
		Repo.restore(this)
		Uploads.init(this)
		com.nelsul.albums.core.NotificationCheck.launcher = MainActivity::class.java
		com.nelsul.albums.core.NotificationCheck.init(this)
		org.maplibre.android.MapLibre.getInstance(this)
		LiveUpload.start(this, scope)
		// When the albums load: the widget's trip and the launcher's shortcuts follow.
		scope.launch {
			Repo.albums.filterNotNull().debounce(1500).collect { list ->
				val now = list.firstOrNull(Repo::happeningNow)
				Shortcuts.update(this@FullApp, list, now)
				runCatching { TripWidget.update(this@FullApp, list, Repo.covers.value) }
			}
		}
	}

	private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

	/**
	 * Photos come from presigned URLs that change once a day while the file's path never does, so the
	 * caches are keyed by the path (see [mediaKey]). The full app keeps more of them than Lite.
	 */
	override fun newImageLoader(context: PlatformContext): ImageLoader = ImageLoader.Builder(context)
		.components { add(OkHttpNetworkFetcherFactory(callFactory = { Http.client })) }
		.memoryCache { MemoryCache.Builder().maxSizePercent(context, 0.25).build() }
		.diskCache { DiskCache.Builder().directory(context.cacheDir.resolve("images")).maxSizeBytes(600L * 1024 * 1024).build() }
		.crossfade(true)
		.build()
}


package com.nelsul.albums.lite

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
import com.nelsul.albums.core.upload.Uploads

class LiteApp : Application(), SingletonImageLoader.Factory {
	override fun onCreate() {
		super.onCreate()
		TokenStore.init(this)
		Uploads.init(this)
		com.nelsul.albums.core.NotificationCheck.launcher = MainActivity::class.java
		com.nelsul.albums.core.NotificationCheck.init(this)
	}

	/**
	 * Photos come from presigned URLs that change once a day while the file's path never does, so the
	 * caches are keyed by the path (see [mediaKey]). The disk cache is small on purpose: Lite phones have
	 * little storage.
	 */
	override fun newImageLoader(context: PlatformContext): ImageLoader = ImageLoader.Builder(context)
		.components { add(OkHttpNetworkFetcherFactory(callFactory = { Http.client })) }
		.memoryCache { MemoryCache.Builder().maxSizePercent(context, 0.15).build() }
		.diskCache { DiskCache.Builder().directory(context.cacheDir.resolve("images")).maxSizeBytes(250L * 1024 * 1024).build() }
		.crossfade(true)
		.build()
}

/** A presigned URL without its signature: the same file all day and every day after. */
fun mediaKey(url: String) = url.substringBefore('?')

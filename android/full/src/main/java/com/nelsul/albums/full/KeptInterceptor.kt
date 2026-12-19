package com.nelsul.albums.full

import coil3.SingletonImageLoader
import coil3.intercept.Interceptor
import coil3.request.ErrorResult
import coil3.request.ImageResult
import coil3.request.SuccessResult
import com.nelsul.albums.core.KeptPhotos
import java.io.File

/**
 * Where the picture loader meets [KeptPhotos]: a picture kept on this phone is read from its file,
 * with no request and no cache; one that isn't, in an album that keeps its photos, moves from the
 * cache into the album's folder once it has loaded (so it's on disk once, not twice). Everything else
 * (covers, avatars, posters, albums that don't keep theirs) goes on to the cache as before.
 */
class KeptInterceptor : Interceptor {
	override suspend fun intercept(chain: Interceptor.Chain): ImageResult {
		val request = chain.request
		val url = request.data as? String ?: return chain.proceed()
		val spot = KeptPhotos.spot(url) ?: return chain.proceed()
		if (!KeptPhotos.keeps(spot.album)) return chain.proceed()
		KeptPhotos.kept(spot)?.let { file ->
			val kept = chain.withRequest(request.newBuilder().data(file).build()).proceed()
			if (kept !is ErrorResult) return kept
			// Unreadable: the network's copy, and the file is made again from it.
			KeptPhotos.broken(spot)
		}
		val result = chain.proceed()
		if (result is SuccessResult) {
			val key = result.diskCacheKey ?: request.diskCacheKey ?: url
			val context = request.context
			KeptPhotos.adopt(spot) { to -> moveFromCache(context, key, to) }
		}
		return result
	}

	/** The downloaded file out of the cache into [to]; false when the cache doesn't have it. */
	private fun moveFromCache(context: android.content.Context, key: String, to: File): Boolean {
		val cache = SingletonImageLoader.get(context).diskCache ?: return false
		val found = cache.openSnapshot(key)?.use { snapshot ->
			cache.fileSystem.read(snapshot.data) { to.outputStream().use { out -> out.write(readByteArray()) } }
			true
		} ?: false
		if (found) cache.remove(key)
		return found
	}
}

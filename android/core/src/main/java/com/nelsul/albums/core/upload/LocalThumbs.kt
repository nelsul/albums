package com.nelsul.albums.core.upload

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.util.Log
import android.util.LruCache
import android.util.Size

/**
 * Small pictures of files still on this phone: the tiles of uploads in progress and the low-res preview
 * sent before the original. Photos go through ImageDecoder, which decodes straight at the small size
 * (fast, even for a 12 MP HEIC) and applies the EXIF rotation (the system thumbnailer sometimes doesn't).
 * Videos use the system's thumbnailer (a frame).
 */
object LocalThumbs {
	private val cache = object : LruCache<String, Bitmap>(24 * 1024 * 1024) {
		override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
	}

	fun load(context: Context, uri: Uri, isVideo: Boolean, maxSide: Int): Bitmap? {
		val key = "$uri@$maxSide"
		cache.get(key)?.let { return it }
		val bitmap = runCatching {
			// The thumbnailer refuses the "requireOriginal" URIs we upload from (they keep the GPS):
			// ask it with the plain one, else take a frame ourselves.
			if (isVideo) runCatching { context.contentResolver.loadThumbnail(uri.buildUpon().clearQuery().build(), Size(maxSide, maxSide), null) }
				.getOrElse { videoFrame(context, uri, maxSide) }
			else ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
				val w = info.size.width
				val h = info.size.height
				val scale = maxSide.toFloat() / maxOf(w, h)
				if (scale < 1f) decoder.setTargetSize((w * scale).toInt().coerceAtLeast(1), (h * scale).toInt().coerceAtLeast(1))
				// Software bitmaps can be compressed to JPEG; hardware ones can't.
				decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
			}
		}.onFailure { Log.w("LocalThumbs", "no thumbnail for $uri: ${it.message}") }.getOrNull() ?: return null
		cache.put(key, bitmap)
		return bitmap
	}

	private fun videoFrame(context: Context, uri: Uri, maxSide: Int): Bitmap =
		android.media.MediaMetadataRetriever().apply { setDataSource(context, uri) }.use { r ->
			r.getScaledFrameAtTime(0, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC, maxSide, maxSide) ?: error("no frame")
		}
}

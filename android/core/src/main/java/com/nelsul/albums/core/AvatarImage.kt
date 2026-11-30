package com.nelsul.albums.core

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import java.io.ByteArrayOutputStream

/** A profile photo from the gallery, ready to send: the centered square, 512 px, as JPEG (EXIF rotation applied). */
object AvatarImage {
	private const val SIDE = 512

	/** Runs on a background thread. */
	fun jpeg(context: Context, uri: Uri): ByteArray {
		val decoded = ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
			val w = info.size.width
			val h = info.size.height
			// Decode small right away: the shorter side becomes SIDE.
			val scale = SIDE.toFloat() / minOf(w, h)
			if (scale < 1f) decoder.setTargetSize((w * scale).toInt().coerceAtLeast(SIDE), (h * scale).toInt().coerceAtLeast(SIDE))
			decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
		}
		val side = minOf(decoded.width, decoded.height)
		val square = Bitmap.createBitmap(decoded, (decoded.width - side) / 2, (decoded.height - side) / 2, side, side)
		val out = ByteArrayOutputStream()
		square.compress(Bitmap.CompressFormat.JPEG, 88, out)
		return out.toByteArray()
	}
}

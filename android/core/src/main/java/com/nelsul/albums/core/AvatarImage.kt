package com.nelsul.albums.core

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import java.io.ByteArrayOutputStream

/**
 * Profile photos: decoded small enough for any phone (2048 px at most, EXIF rotation applied), framed by
 * the person in the circle cropper, then sent as a 512 px JPEG.
 */
object AvatarImage {
	private const val SIDE = 512

	/** The photo for the cropper, at most [maxSide] px on its longest side. Runs on a background thread. */
	fun decode(context: Context, uri: Uri, maxSide: Int = 2048): Bitmap =
		ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
			val w = info.size.width
			val h = info.size.height
			val scale = maxSide.toFloat() / maxOf(w, h)
			if (scale < 1f) decoder.setTargetSize((w * scale).toInt().coerceAtLeast(1), (h * scale).toInt().coerceAtLeast(1))
			decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
		}

	/** A framed rectangle (the bitmap's pixels) at most [maxWidth] wide, as JPEG: album covers. */
	fun cropRect(bitmap: Bitmap, left: Int, top: Int, width: Int, height: Int, maxWidth: Int = 1600): ByteArray {
		val l = left.coerceIn(0, bitmap.width - 1)
		val t = top.coerceIn(0, bitmap.height - 1)
		val w = width.coerceIn(1, bitmap.width - l)
		val h = height.coerceIn(1, bitmap.height - t)
		val part = Bitmap.createBitmap(bitmap, l, t, w, h)
		val scaled = if (w <= maxWidth) part else Bitmap.createScaledBitmap(part, maxWidth, (h * maxWidth.toFloat() / w).toInt().coerceAtLeast(1), true)
		val out = ByteArrayOutputStream()
		scaled.compress(Bitmap.CompressFormat.JPEG, 86, out)
		return out.toByteArray()
	}

	/** The square the person framed (in the bitmap's pixels), as a 512 px JPEG. */
	fun crop(bitmap: Bitmap, left: Int, top: Int, side: Int): ByteArray {
		val l = left.coerceIn(0, bitmap.width - 1)
		val t = top.coerceIn(0, bitmap.height - 1)
		val s = side.coerceAtMost(minOf(bitmap.width - l, bitmap.height - t)).coerceAtLeast(1)
		val square = Bitmap.createBitmap(bitmap, l, t, s, s)
		val scaled = if (s == SIDE) square else Bitmap.createScaledBitmap(square, SIDE, SIDE, true)
		val out = ByteArrayOutputStream()
		scaled.compress(Bitmap.CompressFormat.JPEG, 88, out)
		return out.toByteArray()
	}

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

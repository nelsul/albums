package com.nelsul.albums.full.feature.album

import android.content.Context
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import com.nelsul.albums.core.Media
import java.time.LocalDate
import java.time.ZoneId

/** The album's zoom levels, like Apple Photos: one whole photo per row, then 3 to 15 per row. */
enum class GalleryLevel(val columns: Int) {
	One(1), Three(3), Five(5), Seven(7), Nine(9), Eleven(11), Thirteen(13), Fifteen(15);

	val closer get() = entries[(ordinal - 1).coerceAtLeast(0)]
	val farther get() = entries[(ordinal + 1).coerceAtMost(entries.size - 1)]

	companion object {
		/** The last level used, kept between albums and launches. */
		fun saved(ctx: Context) = runCatching { valueOf(ctx.getSharedPreferences("gallery", 0).getString("level", "Three")!!) }.getOrDefault(Three)
		fun save(ctx: Context, l: GalleryLevel) = ctx.getSharedPreferences("gallery", 0).edit().putString("level", l.name).apply()
	}
}

/** The pinch in progress: the grid scales live around the fingers, then snaps to the next level. */
class Pinch {
	val scale = mutableFloatStateOf(1f)
	var origin = Offset.Zero
}

/**
 * Two fingers zoom the grid: it follows them live, and on release goes one level closer or farther. One finger
 * is left alone, so the grid still scrolls. [anchor] is told which item was under the fingers.
 */
fun Modifier.pinchLevels(level: MutableState<GalleryLevel>, pinch: Pinch, grid: LazyGridState, onLevel: (GalleryLevel, Int?) -> Unit): Modifier =
	this.pointerInput(Unit) {
		awaitEachGesture {
			awaitFirstDown(requireUnconsumed = false)
			var zoom = 1f
			var pinching = false
			do {
				val event = awaitPointerEvent()
				val pressed = event.changes.count { it.pressed }
				if (pressed >= 2) {
					zoom *= event.calculateZoom()
					if (!pinching) { pinching = true; pinch.origin = event.calculateCentroid(useCurrent = true) }
					pinch.scale.floatValue = zoom.coerceIn(0.4f, 2.6f)
					event.changes.forEach { if (it.positionChanged()) it.consume() }
				}
			} while (event.changes.any { it.pressed })
			if (pinching) {
				val o = pinch.origin
				val under = grid.layoutInfo.visibleItemsInfo.firstOrNull { i ->
					o.x >= i.offset.x && o.x < i.offset.x + i.size.width && o.y >= i.offset.y && o.y < i.offset.y + i.size.height
				}?.index
				val next = when {
					zoom > 1.2f -> level.value.closer
					zoom < 0.83f -> level.value.farther
					else -> level.value
				}
				pinch.scale.floatValue = 1f
				if (next != level.value) onLevel(next, under)
			}
		}
	}.graphicsLayer {
		val s = pinch.scale.floatValue
		scaleX = s; scaleY = s
		transformOrigin = if (size.width > 0) TransformOrigin(pinch.origin.x / size.width, pinch.origin.y / size.height) else TransformOrigin.Center
	}

/** The album split by trip day once per feed, so switching days is a lookup, not a pass over every photo's date. */
fun byDay(items: List<Media>, start: LocalDate?, end: LocalDate?): Map<LocalDate, List<Media>> {
	if (start == null || end == null) return emptyMap()
	val zone = ZoneId.systemDefault()
	return items.groupBy { m -> runCatching { java.time.OffsetDateTime.parse(m.moment).atZoneSameInstant(zone).toLocalDate() }.getOrNull() ?: LocalDate.MIN }
		.filterKeys { !it.isBefore(start) && !it.isAfter(end) }
}

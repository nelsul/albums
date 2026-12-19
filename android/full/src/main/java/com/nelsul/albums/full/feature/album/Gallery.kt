package com.nelsul.albums.full.feature.album

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.SystemClock
import android.provider.Settings
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyGridItemInfo
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.gestures.stopScroll
import androidx.compose.foundation.layout.statusBars
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.layout.layout
import androidx.compose.ui.zIndex
import coil3.imageLoader
import coil3.request.CachePolicy
import coil3.request.Disposable
import coil3.request.ImageRequest
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.mediaKey
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/** The album's zoom levels, like Apple Photos: one whole photo per row, then 3, 5, 7 and 9 per row. */
enum class GalleryLevel(val columns: Int) {
	One(1), Three(3), Five(5), Seven(7), Nine(9);

	val closer get() = entries[(ordinal - 1).coerceAtLeast(0)]
	val farther get() = entries[(ordinal + 1).coerceAtMost(entries.size - 1)]

	companion object {
		/** The last level used, kept between albums and launches (11, 13 and 15 per row, gone, open at 3). */
		fun saved(ctx: Context) = runCatching { valueOf(ctx.getSharedPreferences("gallery", 0).getString("level", "Three")!!) }.getOrDefault(Three)
		fun save(ctx: Context, l: GalleryLevel) = ctx.getSharedPreferences("gallery", 0).edit().putString("level", l.name).apply()
	}
}

/** The gap between tiles at a level. */
fun gapOf(columns: Int) = if (columns >= 7) 1.dp else 2.dp

/**
 * The pixel size a tile's picture is decoded at. Levels share sizes, so a pinch reuses what's already
 * decoded instead of decoding every photo again per level: one per row at the screen's width, 3 and 5 per
 * row at the 3-per-row size, and the dense levels at the 9-per-row size.
 */
fun tilePixels(columns: Int, widthPx: Int): Int = when {
	columns == 1 -> min(widthPx, 1400)
	columns <= 5 -> (widthPx / 3).coerceAtLeast(48)
	else -> (widthPx / 9).coerceAtLeast(48)
}

/** One of the two grids: the level shown at rest, or during a level change, the one being left or reached. */
@Stable
class GridSlot(val index: Int) {
	var level by mutableStateOf<GalleryLevel?>(null)
	var grid by mutableStateOf(LazyGridState())
}

/** What a grid's content needs to know about the slot it's drawn in. */
class SlotInfo(val columns: Int, val tilePx: Int, val grid: LazyGridState, val live: Boolean, internal val zoom: ZoomState, internal val index: Int)

/**
 * For what stands above the photos in the grid (the cover, the days, the section's title). While the
 * level changes with it on screen, [ZoomGrid] draws one copy of it, still, above both grids; the ones
 * inside the grids (which scale with them) hide meanwhile.
 */
fun SlotInfo.still(): Modifier {
	val zoom = zoom
	return Modifier.graphicsLayer { alpha = if (zoom.step?.headerStill == true) 0f else 1f }
}

/** A level change in progress: the grid in [fromSlot] shows [from], the other one [to]. */
class ZoomStep(
	val from: GalleryLevel, val to: GalleryLevel, val fromSlot: Int,
	/** A tile at [to] over a tile at [from]: above 1 zooming in. */
	val ratio: Float,
	/** How much the layers scale over the step: the ratio with the fingers, less from the menu, none over the header. */
	val zoom: Float,
	/** The gesture's scale when the step began (a long pinch chains steps). */
	val base: Float,
	/** The photo kept in place, and its center on the grid being left. */
	val anchorKey: Any?, val anchorAt: Offset?,
	val point: Offset,
	/** The header is on screen: it stands still (both grids scrolled alike) and only the photos zoom. */
	val headerStill: Boolean = false,
	/** Where the header ends on screen (px from the grid's top), when it stands still. */
	val headerBottom: Int = 0,
) {
	/** Where both grids scale around, once the new one is laid out: the anchor is in the same place on both. */
	var pivot: Offset? = null
}

/**
 * The album's grid at its zoom level, changed by pinching or from the menu the way Apple Photos does it: the
 * level being left fades out while the next one, already in place, grows in under it; only the two layers
 * scale, nothing is laid out per frame. A long pinch goes on through the levels.
 */
@Stable
class ZoomState(initial: GalleryLevel, private val scope: CoroutineScope, private val ctx: Context, private val onLevel: (GalleryLevel) -> Unit) {
	val slots = listOf(GridSlot(0), GridSlot(1)).also { it[0].level = initial }
	/** The slot shown at rest; during a step, the one being left. */
	var front by mutableIntStateOf(0)
		private set
	var step by mutableStateOf<ZoomStep?>(null)
		private set
	val t = mutableFloatStateOf(0f)
	var settling by mutableStateOf(false)
		private set
	var size = IntSize.Zero
	/** The status bar plus the album's buttons over it (px): the header's last row never lands under it. */
	var topClear = 0
	/** No photos (an empty day): a pinch would only zoom the header. */
	var hasPhotos = true
	/** A level picked in the menu while a change was settling: applied when it lands. */
	private var pending: GalleryLevel? = null
	/** Media keys and their index in the grid (the same in both grids), for the anchor and the menu. */
	val level: GalleryLevel get() = slots[front].level ?: GalleryLevel.Three
	val grid: LazyGridState get() = slots[front].grid
	val idle get() = step == null && !settling

	private fun neighbor(l: GalleryLevel, closer: Boolean): GalleryLevel? = (if (closer) l.closer else l.farther).takeIf { it != l }

	private fun tileWidth(columns: Int): Float {
		val w = size.width.toFloat()
		if (columns == 1) return w
		val gap = gapOf(columns).value * ctx.resources.displayMetrics.density
		return (w - gap * (columns - 1)) / columns
	}

	/** How far a step has gone, 0 to 1, from the gesture's scale (log: the same feel both ways). */
	fun progress(scale: Float, s: ZoomStep) = (ln(max(scale, 0.01f) / s.base) / ln(s.ratio))

	private fun tileAt(state: LazyGridState, p: Offset): LazyGridItemInfo? =
		state.layoutInfo.visibleItemsInfo.firstOrNull { i ->
			i.contentType == "tile" && p.x >= i.offset.x && p.x < i.offset.x + i.size.width && p.y >= i.offset.y && p.y < i.offset.y + i.size.height
		}

	/** The photo nearest a point (the fingers in a gap between tiles, or the middle of the screen from the menu). */
	private fun nearest(state: LazyGridState, p: Offset): LazyGridItemInfo? =
		state.layoutInfo.visibleItemsInfo.filter { it.contentType == "tile" }.minByOrNull { (center(it) - p).getDistanceSquared() }

	private fun center(i: LazyGridItemInfo) = Offset(i.offset.x + i.size.width / 2f, i.offset.y + i.size.height / 2f)

	/** Starts a level change from the grid as it is: the other grid is set up at [to], scrolled so the anchor lands where the zoom carries it. */
	private fun begin(to: GalleryLevel, point: Offset, base: Float, carried: Any? = null, motion: Motion = Motion.Fingers) {
		if (step != null || size == IntSize.Zero) return
		val fromSlot = slots[front]
		val from = fromSlot.level ?: return
		val ratio = tileWidth(to.columns) / max(tileWidth(from.columns), 1f)
		val zoom = when (motion) {
			Motion.Fingers -> ratio
			Motion.Menu -> if (reduceMotion()) 1f else ratio.pow(0.25f)
			Motion.Still -> 1f
		}
		// A fling still going would move the grid being left under its own transform.
		scope.launch { fromSlot.grid.stopScroll(androidx.compose.foundation.MutatePriority.PreventUserInput) }
		val info = fromSlot.grid.layoutInfo
		// With the header on screen the grid stays scrolled as it was: the header doesn't move.
		val headerBottom = info.visibleItemsInfo.filter { it.contentType in headerTypes }.maxOfOrNull { it.offset.y + it.size.height } ?: 0
		val headerShown = headerBottom > 0
		val anchor = when {
			motion == Motion.Still -> null
			// Its first row is then the same photos at both levels, in the same place: the zoom grows out
			// of that row, right under the header. (The photo under the fingers is rows away at the other
			// level: around it, the two grids would fly apart.)
			headerShown -> info.visibleItemsInfo.firstOrNull { it.contentType !in headerTypes }
			else -> carried?.let { k -> info.visibleItemsInfo.firstOrNull { it.key == k } } ?: tileAt(fromSlot.grid, point) ?: nearest(fromSlot.grid, point)
		}
		val at = anchor?.let { center(it) }
		val target = slots[1 - front]
		target.grid = if (motion == Motion.Still || headerShown || anchor == null || at == null) {
			LazyGridState(fromSlot.grid.firstVisibleItemIndex, fromSlot.grid.firstVisibleItemScrollOffset)
		} else {
			// Where the photo lands: as far from the fingers as it was, times the zoom, and on screen.
			val y = (point.y + zoom * (at.y - point.y)).coerceIn(0f, size.height.toFloat())
			val half = tileWidth(to.columns) / 2
			LazyGridState(anchor.index, 0).also { it.requestScrollToItem(anchor.index, -(y - half).toInt()) }
		}
		target.level = to
		step = ZoomStep(from, to, front, ratio, zoom, base, anchor?.key, at, point, headerStill = headerShown, headerBottom = headerBottom)
		t.floatValue = 0f
	}

	/** The pivot, once the grid being reached is laid out (null until then: the grid being left covers it). */
	fun pivotOf(s: ZoomStep): Offset? {
		s.pivot?.let { return it }
		val target = slots[1 - s.fromSlot]
		val info = target.grid.layoutInfo
		if (info.totalItemsCount == 0 || target.level != s.to) return null
		val old = s.anchorAt
		val new = s.anchorKey?.let { k -> info.visibleItemsInfo.firstOrNull { it.key == k } }?.let(::center)
		val p = if (old == null || new == null || abs(s.zoom - 1f) < 0.001f) s.point
		else Offset((old.x - new.x / s.zoom) / (1 - 1 / s.zoom), (old.y - new.y / s.zoom) / (1 - 1 / s.zoom))
		s.pivot = p
		return p
	}

	/** The fingers moved: the step follows them, goes on to the next level, or turns back. */
	fun pinch(scale: Float, point: Offset) {
		if (settling) return
		if (step == null) {
			if (scale == 1f || !hasPhotos) return
			val next = neighbor(level, closer = scale > 1f) ?: return
			begin(next, point, 1f)
		}
		val s = step ?: return
		if (pivotOf(s) == null) { t.floatValue = 0f; return }
		val p = progress(scale, s)
		// Past the next level in one gesture: it stays and the one after begins, around the same photo
		// (one level per touch event: the next grid needs a frame to be laid out).
		if (p >= 1f) {
			val next = neighbor(s.to, closer = s.ratio > 1f)
			if (next != null) {
				pass(s)
				begin(next, point, s.base * s.ratio, carried = s.anchorKey)
				return
			}
		}
		// Back past where it began (a little, so it doesn't flip back and forth): the grid being left stays,
		// and the one under it goes to the other side.
		val back = if (s.ratio > 1f) scale / s.base < 0.97f else scale / s.base > 1.03f
		val other = neighbor(s.from, closer = s.ratio < 1f)
		if (back && other != null) {
			step = null
			slots[1 - s.fromSlot].level = null
			begin(other, point, s.base, carried = s.anchorKey)
			return
		}
		// Catches up with the fingers over a few frames instead of jumping there (a new grid that took a moment
		// to lay out, after turning back or passing a level, found the fingers already far ahead).
		val target = p.coerceIn(0f, 1f)
		t.floatValue = if (target > t.floatValue) minOf(target, t.floatValue + 0.12f) else target
	}

	/** The fingers lifted: the rest of the way, or back, on a spring. A flick finishes a short pinch, or takes it back. */
	fun release(scale: Float, velocity: Float) {
		val s = step ?: return
		if (settling) return
		if (pivotOf(s) == null) { land(s, complete = false); return }
		val t = progress(scale, s)
		// Relative speed (the same both ways), and not a step barely begun.
		val v = velocity / max(scale, 0.01f)
		val ahead = t > 0.1f && (if (s.ratio > 1f) v > 1f else v < -1f)
		val back = if (s.ratio > 1f) v < -1f else v > 1f
		finish(s, complete = !back && (t > 0.3f || ahead))
	}

	private fun finish(s: ZoomStep, complete: Boolean) {
		settling = true
		scope.launch {
			try {
				animate(t.floatValue, if (complete) 1f else 0f, animationSpec = spring(dampingRatio = 0.92f, stiffness = Spring.StiffnessMediumLow)) { v, _ -> t.floatValue = v }
			} finally {
				settling = false
				land(s, complete)
			}
		}
	}

	/** A long pinch went past a level: it stays for now; the grid it left is let go. */
	private fun pass(s: ZoomStep) {
		slots[s.fromSlot].level = null
		front = 1 - s.fromSlot
		step = null
		t.floatValue = 0f
	}

	/** The change is over: the new level stays (or the old one, untouched, is back), the other grid goes. */
	private fun land(s: ZoomStep, complete: Boolean) {
		if (step !== s) return
		if (complete) {
			slots[s.fromSlot].level = null
			front = 1 - s.fromSlot
		} else {
			slots[1 - s.fromSlot].level = null
			front = s.fromSlot
		}
		step = null
		t.floatValue = 0f
		onLevel(level)
		val menu = pending
		pending = null
		if (menu != null && menu != level) { move(menu); return }
		clearOfStatusBar()
	}

	/** The header's last row (the title and the size menu) never stays under the status bar: whole below it, or gone. */
	private fun clearOfStatusBar() {
		val g = grid
		val head = g.layoutInfo.visibleItemsInfo.firstOrNull { it.contentType == "head" } ?: return
		val top = head.offset.y
		val bottom = top + head.size.height
		// Any of it between the top of the screen and the bottom of the buttons: the row is (partly) under them.
		if (bottom <= 0 || top >= topClear) return
		val below = (top - topClear).toFloat()
		val gone = bottom.toFloat()
		scope.launch { g.animateScrollBy(if (abs(below) < abs(gone)) below else gone) }
	}

	/** From the menu: the same crossfade, without the fingers. Over the header nothing moves but the fade. */
	fun move(to: GalleryLevel) {
		if (!idle) { pending = to; return }
		if (to == level || size == IntSize.Zero) return
		val headerShown = grid.layoutInfo.visibleItemsInfo.any { it.contentType == "head" && it.offset.y + it.size.height > 0 }
		begin(to, Offset(size.width / 2f, size.height / 2f), 1f, motion = if (headerShown) Motion.Still else Motion.Menu)
		val s = step ?: return
		finish(s, complete = true)
	}

	private fun reduceMotion() = Settings.Global.getFloat(ctx.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f

	private enum class Motion { Fingers, Menu, Still }

	/** The content types of what stands above the photos (see [SlotInfo.still]). */
	private val headerTypes = setOf("hero", "days", "head")
}

@Composable
fun rememberZoomState(onLevel: (GalleryLevel) -> Unit): ZoomState {
	val ctx = LocalContext.current
	val scope = rememberCoroutineScope()
	val latest by rememberUpdatedState(onLevel)
	val changed: (GalleryLevel) -> Unit = { l -> GalleryLevel.save(ctx, l); latest(l) }
	// The level and where the grid is scrolled survive leaving the album for a photo, its people or the
	// uploads (the screen leaves composition), so coming back finds the same photos, and the zoom back
	// into the tile has its tile.
	return rememberSaveable(saver = Saver(
		save = { listOf(it.level.name, it.grid.firstVisibleItemIndex, it.grid.firstVisibleItemScrollOffset) },
		restore = { v ->
			ZoomState(runCatching { GalleryLevel.valueOf(v[0] as String) }.getOrDefault(GalleryLevel.Three), scope, ctx, changed)
				.also { z -> z.slots[0].grid = LazyGridState(v[1] as Int, v[2] as Int) }
		},
	)) { ZoomState(GalleryLevel.saved(ctx), scope, ctx, changed) }
}

/**
 * The grid at its level, in one or (while the level changes) two layers. [content] builds the grid for a
 * slot (the same items in both: their keys tie a photo across levels; tiles use the content type "tile",
 * the section header "head"). While [selecting], a sideways drag across tiles reports the first and the
 * current tile's keys.
 */
@Composable
fun ZoomGrid(
	zoom: ZoomState,
	modifier: Modifier = Modifier,
	contentPadding: PaddingValues = PaddingValues(),
	selecting: Boolean = false,
	onDragSelect: (start: Any, end: Any) -> Unit = { _, _ -> },
	onDragEnd: () -> Unit = {},
	/** Each layer's own background: the level underneath doesn't show through the one on top. */
	background: androidx.compose.ui.graphics.Color = androidx.compose.ui.graphics.Color.Transparent,
	/**
	 * What stands above the photos (the same the grid's "hero", "days" and "head" items draw), to stand
	 * still over a level change: only the photos zoom.
	 */
	header: (@Composable (SlotInfo) -> Unit)? = null,
	content: LazyGridScope.(SlotInfo) -> Unit,
) {
	val ctx = LocalContext.current
	val density = androidx.compose.ui.platform.LocalDensity.current
	zoom.topClear = androidx.compose.foundation.layout.WindowInsets.statusBars.getTop(density) + with(density) { 56.dp.roundToPx() }
	Box(
		modifier
			.onSizeChanged { zoom.size = it }
			.pointerInput(zoom) {
				awaitEachGesture {
					val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
					// While a change settles the grids are only pictures: a tap mustn't open what's under it.
					if (!zoom.idle) down.consume()
					var scale = 1f
					var pinching = false
					var lastScale = 1f
					var lastAt = SystemClock.uptimeMillis()
					var velocity = 0f
					while (true) {
						val event = awaitPointerEvent(PointerEventPass.Initial)
						val pressed = event.changes.count { it.pressed }
						if (pressed >= 2) {
							pinching = true
							// While a step settles the pinch waits, and takes over from scale 1 (no jump).
							scale = if (zoom.settling) 1f else scale * event.calculateZoom()
							val now = SystemClock.uptimeMillis()
							if (now > lastAt && scale != lastScale) {
								velocity = (scale - lastScale) * 1000f / (now - lastAt)
								lastScale = scale
								lastAt = now
							}
							zoom.pinch(scale, event.calculateCentroid(useCurrent = true))
							event.changes.forEach { if (it.positionChanged()) it.consume() }
						} else if (pinching || pressed == 0) {
							break
						}
					}
					// Fingers held still before lifting: no flick.
					if (pinching) zoom.release(scale, if (SystemClock.uptimeMillis() - lastAt > 100) 0f else velocity)
				}
			}
			.then(if (selecting) Modifier.dragToSelect(zoom, onDragSelect, onDragEnd) else Modifier),
	) {
		val step = zoom.step
		zoom.slots.forEach { slot -> val level = slot.level; if (level != null) key(slot.index) {
			val isFrom = step != null && slot.index == step.fromSlot
			val live = step == null && slot.index == zoom.front
			val columns = level.columns
			val widthPx = zoom.size.width.takeIf { it > 0 } ?: ctx.resources.displayMetrics.widthPixels
			LazyVerticalGrid(
				GridCells.Fixed(columns),
				Modifier
					.fillMaxSize()
					.zIndex(if (isFrom) 1f else 0f)
					.graphicsLayer {
						val s = zoom.step ?: return@graphicsLayer
						val pivot = zoom.pivotOf(s)
						val t = if (pivot == null) 0f else zoom.t.floatValue
						val k = s.zoom.pow(t)
						val p = pivot ?: s.point
						transformOrigin = if (size.width > 0) TransformOrigin(p.x / size.width, p.y / size.height) else TransformOrigin.Center
						if (slot.index == s.fromSlot) {
							scaleX = k; scaleY = k
							// Quicker than linear in the middle, like Photos: mostly one level or the other.
							alpha = 1f - t * t * (3 - 2 * t)
						} else {
							scaleX = k / s.zoom; scaleY = k / s.zoom
							alpha = if (pivot == null) 0f else 1f
						}
					}
					.background(background),
				slot.grid,
				contentPadding = contentPadding,
				horizontalArrangement = Arrangement.spacedBy(gapOf(columns)),
				verticalArrangement = Arrangement.spacedBy(gapOf(columns)),
				userScrollEnabled = live,
			) { content(SlotInfo(columns, tilePixels(columns, widthPx), slot.grid, live, zoom, slot.index)) }
		} }
		// The header, once, above both grids and not scaled: its bottom where it was when the change
		// began, on the page's color so the photos zooming behind don't show through it.
		if (step != null && step.headerStill && header != null) {
			val from = zoom.slots[step.fromSlot]
			val columns = (from.level ?: step.from).columns
			val widthPx = zoom.size.width.takeIf { it > 0 } ?: ctx.resources.displayMetrics.widthPixels
			val bottom = step.headerBottom
			Box(
				Modifier.zIndex(2f).fillMaxWidth()
					.layout { measurable, constraints ->
						val p = measurable.measure(constraints.copy(minHeight = 0, maxHeight = androidx.compose.ui.unit.Constraints.Infinity))
						layout(p.width, 0) { p.place(0, bottom - p.height) }
					}
					.background(background),
			) { header(SlotInfo(columns, tilePixels(columns, widthPx), from.grid, false, zoom, from.index)) }
		}
	}
}

/** While selecting: a sideways drag marks every tile it passes, like Photos; up and down still scroll. */
private fun Modifier.dragToSelect(zoom: ZoomState, onDragSelect: (Any, Any) -> Unit, onDragEnd: () -> Unit): Modifier = pointerInput(zoom) {
	awaitEachGesture {
		val down = awaitFirstDown(requireUnconsumed = false)
		val slop = viewConfiguration.touchSlop
		var decided = false
		var dragging = false
		var start: Any? = null
		while (true) {
			val event = awaitPointerEvent()
			if (event.changes.count { it.pressed } != 1) break
			val c = event.changes.first()
			val d = c.position - down.position
			if (!decided && d.getDistance() > slop) {
				decided = true
				dragging = abs(d.x) > abs(d.y) * 1.2f
				if (dragging) start = keyAt(zoom, down.position)
			}
			if (dragging) {
				c.consume()
				val s = start ?: keyAt(zoom, c.position)?.also { start = it }
				val e = keyAt(zoom, c.position)
				if (s != null && e != null) onDragSelect(s, e)
			}
			if (decided && !dragging) break
		}
		// Each drag starts from what's picked then (it adds to it, or takes from it).
		if (dragging) onDragEnd()
	}
}

private fun keyAt(zoom: ZoomState, p: Offset): Any? = zoom.grid.layoutInfo.visibleItemsInfo.firstOrNull { i ->
	i.contentType == "tile" && p.x >= i.offset.x && p.x < i.offset.x + i.size.width && p.y >= i.offset.y && p.y < i.offset.y + i.size.height
}?.key

/** Is the network free to use for fetching ahead (Wi-Fi or wired, and no Data Saver)? */
fun cheapNetwork(ctx: Context): Boolean {
	val cm = ctx.getSystemService(ConnectivityManager::class.java) ?: return false
	val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
	return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) &&
		cm.restrictBackgroundStatus != ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
}

/**
 * Where the scrolling or a level change stops at 3 or 5 per row: the full-width versions of the photos on
 * screen (nearest the middle first, up to 40) go to disk ahead on a cheap network, so zooming in to one per
 * row decodes from disk instead of waiting. What's no longer on screen stops.
 */
@Composable
fun WarmFullWidth(zoom: ZoomState, items: (Any) -> Media?) {
	val ctx = LocalContext.current
	val warming = remember { mutableMapOf<String, Disposable>() }
	// The feed arrives after the first composition: always the latest lookup.
	val lookup by rememberUpdatedState(items)
	// Leaving the album stops what was being fetched ahead.
	androidx.compose.runtime.DisposableEffect(Unit) { onDispose { warming.values.forEach { it.dispose() }; warming.clear() } }
	LaunchedEffect(zoom) {
		snapshotFlow { Triple(zoom.idle, zoom.level, zoom.grid.isScrollInProgress) }.collect { (idle, level, scrolling) ->
			if (!idle || scrolling || level == GalleryLevel.One) return@collect
			val next = mutableMapOf<String, String>()
			if (cheapNetwork(ctx) && (level == GalleryLevel.Three || level == GalleryLevel.Five)) {
				val mid = zoom.size.height / 2f
				zoom.grid.layoutInfo.visibleItemsInfo.filter { it.contentType == "tile" }
					.sortedBy { abs(it.offset.y + it.size.height / 2f - mid) }
					.forEach { i ->
						if (next.size >= 40) return@forEach
						val m = lookup(i.key) ?: return@forEach
						if (!m.isPending && m.fullUrl.isNotEmpty()) next[mediaKey(m.fullUrl)] = m.fullUrl
					}
			}
			warming.keys.filter { it !in next }.forEach { k -> warming.remove(k)?.dispose() }
			next.filterKeys { it !in warming }.forEach { (k, url) ->
				// Only to disk: a tiny decode, nothing kept in memory.
				warming[k] = ctx.imageLoader.enqueue(ImageRequest.Builder(ctx).data(url).diskCacheKey(k).memoryCachePolicy(CachePolicy.DISABLED).size(16).build())
			}
		}
	}
}

/** The album split by trip day once per feed, so switching days is a lookup, not a pass over every photo's date. */
fun byDay(items: List<Media>, start: LocalDate?, end: LocalDate?): Map<LocalDate, List<Media>> {
	if (start == null || end == null) return emptyMap()
	val zone = ZoneId.systemDefault()
	return items.groupBy { m -> runCatching { java.time.OffsetDateTime.parse(m.moment).atZoneSameInstant(zone).toLocalDate() }.getOrNull() ?: LocalDate.MIN }
		.filterKeys { !it.isBefore(start) && !it.isAfter(end) }
}

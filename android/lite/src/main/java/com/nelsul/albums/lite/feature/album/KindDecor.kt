package com.nelsul.albums.lite.feature.album

import android.graphics.BlurMaskFilter
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.lite.ui.Sticker
import com.nelsul.albums.lite.ui.StickerColor
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin

/*
 * How each kind of album dresses its cover, its tags and its card in the list. The same as the full app (full/.../ui/KindDecor.kt)
 * and the iOS apps: fixed patterns drawn once on a Canvas, never animated, and nothing big over the middle
 * of a cover (it's a photo of people).
 */

private val Butter = Color(0xFFFFD36E)
private val Pink = Color(0xFFFF5FA2)
private val Mint = Color(0xFF7EE0B0)
private val Sky = Color(0xFF9CCBFF)
private val Peach = Color(0xFFFFB08A)

/** 0..<1, the same for the same index and channel every time (a SplitMix64 step, as on iOS): looks random, never changes. */
private fun steady(i: Int, channel: Int): Float {
	var x = i.toULong() * 0x9E3779B97F4A7C15uL + channel.toULong() * 0xBF58476D1CE4E5B9uL
	x = (x xor (x shr 30)) * 0xBF58476D1CE4E5B9uL
	x = (x xor (x shr 27)) * 0x94D049BB133111EBuL
	x = x xor (x shr 31)
	return ((x shr 11).toDouble() / (1uL shl 53).toDouble()).toFloat()
}

/** Falling confetti over a birthday's cover: a fixed pattern drawn once, not animated (cheap). */
@Composable
private fun Confetti(modifier: Modifier) {
	val colors = listOf(Color(0xFFFFD36E), Color(0xFFFF5FA2), Color(0xFF7EE0B0), Color(0xFF9CCBFF), Color(0xFFFFB08A))
	Canvas(modifier) {
		for (i in 0 until 70) {
			val x = ((i * 73) % 1000) / 1000f * size.width
			val y = ((i * 151) % 1000) / 1000f * size.height * 0.8f
			val w = if (i % 3 == 0) 10.dp.toPx() else 6.dp.toPx()
			rotate((i * 37 % 360).toFloat(), Offset(x, y)) {
				drawRoundRect(colors[i % colors.size].copy(alpha = 0.9f), Offset(x - w / 2, y - 3.dp.toPx()), Size(w, 6.dp.toPx()), CornerRadius(1.5f.dp.toPx()))
			}
		}
	}
}

/**
 * Snow over a Christmas cover: soft dots of a few sizes, some six-armed flakes and a few gold glints. Like the
 * confetti, a fixed pattern drawn once, not animated (cheap). How much snow follows the size, so the kind's small
 * card in the new-album form reads as snow too. The same pattern as the iOS app's `Snow` (Theme.swift).
 */
@Composable
private fun Snow(modifier: Modifier) {
	val snow = Color(0xFFFFF8EC)
	val gold = Color(0xFFF2C14E)
	Canvas(modifier) {
		val unit = 1.dp.toPx()
		val w = size.width / unit
		val h = size.height / unit
		val area = w * h
		// Clear of the bottom, where the title sits.
		val deep = h * 0.82f
		// Far away: dots, most small and soft, a few bigger and brighter.
		for (i in 0 until (area / 1500).toInt().coerceIn(24, 140)) {
			val r = 0.8f + 1.8f * steady(i, 2).let { it * it }
			drawCircle(snow.copy(alpha = 0.45f + 0.5f * steady(i, 3)), r * unit, Offset(steady(i, 0) * w * unit, steady(i, 1) * deep * unit))
		}
		// Close by: flakes, six arms with a little V on each, one per column so they never pile up.
		val arm = (w / 40).coerceIn(3.5f, 7f)
		val flakes = (area / 16000).toInt().coerceIn(2, 10)
		val stroke = maxOf(1f, arm / 6) * unit
		for (i in 0 until flakes) {
			val c = Offset((i + 0.15f + 0.7f * steady(i, 4)) / flakes * w * unit, (0.06f + 0.9f * steady(i, 5)) * deep * unit)
			val turn = steady(i, 6) * PI.toFloat() / 3
			for (k in 0 until 6) {
				val a = turn + k * PI.toFloat() / 3
				fun along(from: Offset, angle: Float, length: Float) = Offset(from.x + cos(angle) * length * unit, from.y + sin(angle) * length * unit)
				drawLine(snow.copy(alpha = 0.9f), c, along(c, a, arm), stroke, StrokeCap.Round)
				val mid = along(c, a, arm * 0.55f)
				for (side in listOf(-1f, 1f)) drawLine(snow.copy(alpha = 0.9f), mid, along(mid, a + side * PI.toFloat() / 4, arm * 0.35f), stroke, StrokeCap.Round)
			}
		}
		// A little gold: four-pointed glints, also one per column.
		val glints = (area / 26000).toInt().coerceIn(1, 6)
		for (i in 0 until glints) {
			val cx = (i + 0.2f + 0.6f * steady(i, 7)) / glints * w * unit
			val cy = (0.05f + 0.9f * steady(i, 8)) * deep * unit
			val g = arm * 0.9f * unit
			val glint = Path().apply {
				moveTo(cx, cy - g)
				quadraticTo(cx, cy, cx + g, cy)
				quadraticTo(cx, cy, cx, cy + g)
				quadraticTo(cx, cy, cx - g, cy)
				quadraticTo(cx, cy, cx, cy - g)
				close()
			}
			drawPath(glint, gold.copy(alpha = 0.95f))
		}
	}
}

/** What a kind scatters over its cover: confetti and a few balloons at a birthday, snow at Christmas, petals at a wedding. */
@Composable
fun CoverDecor(kind: AlbumKind, modifier: Modifier = Modifier) {
	when (kind) {
		AlbumKind.Birthday -> Box(modifier) { Confetti(Modifier.fillMaxSize()); Balloons(Modifier.fillMaxSize()) }
		AlbumKind.Christmas -> Snow(modifier)
		AlbumKind.Wedding -> Petals(modifier)
		else -> {}
	}
}

/** Three balloons tied in the cover's bottom corner, away from the faces. */
@Composable
private fun Balloons(modifier: Modifier) {
	Canvas(modifier) {
		val u = 1.dp.toPx()
		val tie = Offset(size.width - 58 * u, size.height - 30 * u)
		for ((x, y, r, color) in listOf(
			Quad(size.width - 36 * u, size.height - 128 * u, 15 * u, Pink),
			Quad(size.width - 74 * u, size.height - 150 * u, 17 * u, Butter),
			Quad(size.width - 108 * u, size.height - 118 * u, 14 * u, Sky),
		)) {
			val string = Path().apply { moveTo(x, y + r * 1.2f); quadraticTo(x, tie.y - 20 * u, tie.x, tie.y) }
			drawPath(string, Color.White.copy(alpha = 0.6f), style = Stroke(1.2f * u))
			val knot = Path().apply { moveTo(x, y + r * 1.12f); lineTo(x - 4 * u, y + r * 1.12f + 6 * u); lineTo(x + 4 * u, y + r * 1.12f + 6 * u); close() }
			drawPath(knot, color)
			drawOval(color.copy(alpha = 0.94f), Offset(x - r, y - r * 1.2f), Size(r * 2, r * 2.4f))
			drawOval(Color.White.copy(alpha = 0.4f), Offset(x - r * 0.55f, y - r * 0.85f), Size(r * 0.5f, r * 0.8f))
		}
	}
}

private data class Quad(val x: Float, val y: Float, val r: Float, val color: Color)

/** Petals drifting down, cream and blush, thinning out before the faces. */
@Composable
private fun Petals(modifier: Modifier) {
	val colors = listOf(Color(0xFFFBEFE6), Color(0xFFF6D5CC), Color(0xFFF3E3C3))
	Canvas(modifier) {
		val u = 1.dp.toPx()
		for (i in 0 until 34) {
			val w = (5 + 5 * steady(i, 1)) * u
			val h = w * 0.6f
			val fall = steady(i, 4).pow(1.8f)
			val c = Offset(steady(i, 3) * size.width, 50 * u + fall * size.height * 0.6f)
			rotate(steady(i, 2) * 180f, c) {
				drawOval(colors[i % colors.size].copy(alpha = 0.35f + 0.4f * steady(i, 5)), Offset(c.x - w / 2, c.y - h / 2), Size(w, h))
			}
		}
	}
}

/**
 * The cover's bottom edge in the kind's theme, where the photo meets the page: waves on a trip, hills with the sun behind
 * them on a day out, a skyline on a night out, bunting at a birthday, a string of lights at Christmas, a gold rule at a
 * wedding. As tall as [AlbumPalette.edge]; the album's title sits right above it.
 */
@Composable
fun CoverEdge(kind: AlbumKind, p: AlbumPalette, modifier: Modifier = Modifier) {
	if (p.edge == 0) return
	Canvas(modifier.fillMaxWidth().height(p.edge.dp)) {
		when (kind) {
			AlbumKind.Trip -> waves(p.bg)
			AlbumKind.DayOut -> hills(p.bg)
			AlbumKind.NightOut -> skyline(p.bg)
			AlbumKind.Birthday -> bunting(5.dp.toPx(), size.height * 0.9f)
			AlbumKind.Christmas -> lights()
			AlbumKind.Wedding -> goldRule(p.accent)
			else -> {}
		}
	}
}

private fun DrawScope.waves(page: Color) {
	val u = 1.dp.toPx()
	fun crest(width: Float, top: Float, base: Float, shift: Float) = Path().apply {
		var x = shift - width
		moveTo(x, base)
		while (x < size.width + width) {
			quadraticTo(x + width / 2, 2 * top - base, x + width, base)
			x += width
		}
	}
	fun filled(line: Path) = Path().apply {
		addPath(line)
		lineTo(size.width + 200 * u, size.height + 2 * u)
		lineTo(-200 * u, size.height + 2 * u)
		close()
	}
	val far = crest(92 * u, 4 * u, 22 * u, -34 * u)
	drawPath(filled(far), Color(0xFF1FAE9F))
	drawPath(far, Color.White.copy(alpha = 0.35f), style = Stroke(2 * u, cap = StrokeCap.Round))
	val near = crest(68 * u, 18 * u, 34 * u, 0f)
	drawPath(filled(near), page)
	drawPath(near, Color(0xFF6FD9CB).copy(alpha = 0.7f), style = Stroke(2 * u, cap = StrokeCap.Round))
}

private fun DrawScope.hills(page: Color) {
	val u = 1.dp.toPx()
	val top = size.height - 52 * u
	fun hill(mid: Float, swing: Float, turns: Float, phase: Float) = Path().apply {
		moveTo(0f, size.height + 2)
		var x = 0f
		while (x <= size.width + 6 * u) {
			lineTo(x, mid + swing * sin((x / size.width) * 2 * PI.toFloat() * turns + phase))
			x += 6 * u
		}
		lineTo(size.width, size.height + 2)
		close()
	}
	fun ground(at: Float) = top + 20 * u + 10 * u * sin(at * 2 * PI.toFloat() * 1.2f + 0.6f)
	// The sun coming up behind the far hill, with its rays.
	val sun = Offset(size.width * 0.74f, ground(0.74f) + 2 * u)
	drawCircle(Butter.copy(alpha = 0.25f), 40 * u, sun)
	for (k in 0 until 9) {
		val a = PI.toFloat() + k * PI.toFloat() / 8
		drawLine(Butter, Offset(sun.x + cos(a) * 29 * u, sun.y + sin(a) * 29 * u), Offset(sun.x + cos(a) * 37 * u, sun.y + sin(a) * 37 * u), 3.5f * u, StrokeCap.Round)
	}
	drawCircle(Butter, 22 * u, sun)
	drawPath(hill(top + 20 * u, 10 * u, 1.2f, 0.6f), Color(0xFF2F7A52))
	// A few round trees standing on it.
	for ((i, at) in listOf(0.14f, 0.4f, 0.93f).withIndex()) {
		val x = size.width * at
		val foot = ground(at) + 3 * u
		val r = (if (i == 1) 9 else 7) * u
		drawRect(Color(0xFF1D4A33), Offset(x - 1.5f * u, foot - r * 1.6f), Size(3 * u, r * 1.6f))
		drawCircle(Color(0xFF57B37D), r, Offset(x, foot - r * 2.1f))
	}
	drawPath(hill(top + 36 * u, 8 * u, 1.7f, 2.2f), page)
}

private fun DrawScope.skyline(page: Color) {
	val u = 1.dp.toPx()
	val lit = listOf(Butter, Color(0xFFFF2E93), Color(0xFF3BF0FF))
	val tower = Color(0xFF1D1338)
	var x = -6 * u
	var i = 0
	while (x < size.width) {
		val w = (18 + 26 * steady(i, 1)) * u
		val h = 22 * u + (size.height - 26 * u) * steady(i, 2)
		val r = Rect(x, size.height - h, x + w, size.height + 2)
		drawRect(tower, r.topLeft, r.size)
		if (steady(i, 3) > 0.7f) drawRect(tower, Offset(r.center.x - 0.75f * u, r.top - 9 * u), Size(1.5f * u, 9 * u))
		var wy = r.top + 6 * u
		var row = 0
		while (wy < size.height - 16 * u) {
			var wx = r.left + 4 * u
			var col = 0
			while (wx < r.right - 5 * u) {
				val n = i * 97 + row * 13 + col
				if (steady(n, 4) < 0.38f) drawRect(lit[n % lit.size].copy(alpha = 0.55f + 0.4f * steady(n, 5)), Offset(wx, wy), Size(2.5f * u, 3.5f * u))
				wx += 7 * u; col++
			}
			wy += 8 * u; row++
		}
		x += w + 2 * u
		i++
	}
	x = -10 * u
	i = 0
	while (x < size.width) {
		val w = (22 + 30 * steady(i, 6)) * u
		val h = (10 + 26 * steady(i, 7)) * u
		drawRect(page, Offset(x, size.height - h), Size(w, h + 2))
		x += w
		i++
	}
}

/** Party flags on a sagging string, from [top] down to a sag of [sag], across [width] from [left]. */
private fun DrawScope.bunting(top: Float, sag: Float, flagStep: Float = 30.dp.toPx(), left: Float = 0f, width: Float = size.width) {
	val u = 1.dp.toPx()
	val colors = listOf(Butter, Pink, Mint, Sky, Peach)
	fun y(x: Float): Float { val t = (x - left) / width; return top + sag * t * (1 - t) }
	val count = (width / flagStep).toInt()
	val start = left + (width - count * flagStep) / 2
	for (i in 0 until count) {
		val a = start + i * flagStep + flagStep * 0.1f
		val b = a + flagStep * 0.8f
		val flag = Path().apply { moveTo(a, y(a)); lineTo(b, y(b)); lineTo((a + b) / 2, y((a + b) / 2) + flagStep * 0.7f); close() }
		drawPath(flag, colors[i % colors.size])
	}
	val string = Path().apply {
		moveTo(left, y(left))
		var x = left
		while (x <= left + width) { lineTo(x, y(x)); x += 8 * u }
		lineTo(left + width, y(left + width))
	}
	drawPath(string, Color(0xFFFFF4FB).copy(alpha = 0.85f), style = Stroke(1.5f * u, cap = StrokeCap.Round))
}

private fun DrawScope.lights() {
	val u = 1.dp.toPx()
	val colors = listOf(Color(0xFFFF4D5E), Color(0xFFF2C14E), Color(0xFF58C98B), Color(0xFF6EC6FF), Color(0xFFFFF8EC))
	val wireColor = Color(0xFF4A6B58)
	val spans = maxOf(2, (size.width / (130 * u)).toInt())
	val span = size.width / spans
	fun y(x: Float): Float { val t = (x % span) / span; return 5 * u + 56 * u * t * (1 - t) * 0.9f }
	val wire = Path().apply {
		moveTo(0f, y(0f))
		var x = 0f
		while (x <= size.width) { lineTo(x, y(x)); x += 4 * u }
	}
	drawPath(wire, wireColor, style = Stroke(1.5f * u, cap = StrokeCap.Round))
	val step = 26 * u
	val count = (size.width / step).toInt()
	val start = (size.width - (count - 1) * step) / 2
	for (i in 0 until count) {
		val x = start + i * step
		val top = y(x)
		val color = colors[i % colors.size]
		drawOval(color.copy(alpha = 0.22f), Offset(x - 10 * u, top - 2 * u), Size(20 * u, 22 * u))
		drawRect(wireColor, Offset(x - 2 * u, top), Size(4 * u, 3.5f * u))
		drawOval(color, Offset(x - 4 * u, top + 3 * u), Size(8 * u, 11 * u))
		drawOval(Color.White.copy(alpha = 0.55f), Offset(x - 2.4f * u, top + 4.5f * u), Size(2.4f * u, 4 * u))
	}
}

private fun DrawScope.goldRule(gold: Color) {
	val u = 1.dp.toPx()
	val y = size.height / 2 + 2 * u
	val mid = size.width / 2
	for (side in listOf(-1f, 1f)) {
		val from = mid + side * (size.width / 2 - 28 * u)
		drawLine(Brush.linearGradient(listOf(gold.copy(alpha = 0f), gold.copy(alpha = 0.9f)), Offset(from, y), Offset(mid + side * 60 * u, y)), Offset(from, y), Offset(mid + side * 22 * u, y), 1 * u)
		drawCircle(gold, 1.5f * u, Offset(mid + side * 14 * u, y))
	}
	val diamond = Path().apply { moveTo(mid, y - 6 * u); lineTo(mid + 6 * u, y); lineTo(mid, y + 6 * u); lineTo(mid - 6 * u, y); close() }
	drawPath(diamond, gold)
}

/** Pale dots in rows, like printed paper, behind a trip's days and the section's title. */
@Composable
fun PageDots(modifier: Modifier = Modifier) {
	Canvas(modifier) {
		val u = 1.dp.toPx()
		val step = 22 * u
		var row = 0
		var y = 10 * u
		while (y < size.height) {
			var x = if (row % 2 == 0) 11 * u else 22 * u
			while (x < size.width) { drawCircle(Color.White.copy(alpha = 0.07f), 2.5f * u, Offset(x, y)); x += step }
			y += step * 0.86f
			row++
		}
	}
}

// Tags

private val ZigzagTicket = GenericShape { size, _ ->
	val teeth = maxOf(3, (size.height / 12).toInt())
	val step = size.height / teeth
	val depth = size.height * 0.16f
	moveTo(0f, 0f)
	lineTo(size.width, 0f)
	for (i in 0 until teeth) { lineTo(size.width - depth, step * (i + 0.5f)); lineTo(size.width, step * (i + 1)) }
	lineTo(0f, size.height)
	for (i in teeth - 1 downTo 0) { lineTo(depth, step * (i + 0.5f)); lineTo(0f, step * i) }
	close()
}

private val Signpost = GenericShape { size, _ ->
	val point = minOf(size.height * 0.45f, size.height / 2)
	val r = size.height * 0.2f
	addRoundRect(RoundRect(0f, 0f, size.width - point + 1, size.height, CornerRadius(r)))
	moveTo(size.width - point, 0f)
	lineTo(size.width, size.height / 2)
	lineTo(size.width - point, size.height)
	close()
}

private val GiftTag = GenericShape { size, _ ->
	val cut = minOf(size.height * 0.4f, size.height / 2)
	val r = size.height * 0.16f
	fillType = PathFillType.EvenOdd
	moveTo(cut, 0f)
	lineTo(size.width - r, 0f)
	quadraticTo(size.width, 0f, size.width, r)
	lineTo(size.width, size.height - r)
	quadraticTo(size.width, size.height, size.width - r, size.height)
	lineTo(cut, size.height)
	lineTo(0f, size.height / 2)
	close()
	val hole = size.height * 0.1f
	addOval(Rect(cut - hole, size.height / 2 - hole, cut + hole, size.height / 2 + hole))
}

/**
 * A label on an album's cover (its dates, who's in), shaped by the kind: a stitched pill on a trip, a gold-ruled
 * invitation label at a wedding, a raffle ticket at a birthday, a trail sign on a day out, a neon sign on a night out,
 * a gift tag at Christmas.
 */
@Composable
fun KindTag(text: String, kind: AlbumKind, p: AlbumPalette, people: Boolean = false, modifier: Modifier = Modifier) {
	val fill = if (people) p.second.fill else p.pick
	val edge = if (people) p.second.edge else p.pickEdge
	val ink = if (people) p.second.ink else p.pickInk
	val style = p.label(13f)
	when (kind) {
		AlbumKind.Trip -> {
			val shape = CircleShape
			Box(modifier.rotate(if (people) 2f else -3f)) {
					Row(
					Modifier.edgeBehind(shape, edge).background(fill, shape)
						.drawBehind {
							val inset = 3.dp.toPx()
							drawRoundRect(ink.copy(alpha = 0.35f), Offset(inset, inset), Size(size.width - inset * 2, size.height - inset * 2), CornerRadius(size.height),
								style = Stroke(1.2f.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 3.dp.toPx()))))
						}
						.padding(horizontal = 13.dp, vertical = 7.dp),
					verticalAlignment = Alignment.CenterVertically,
				) { Text(text, style = style, color = ink, maxLines = 1) }
			}
		}
		AlbumKind.Wedding -> {
			val gold = p.accent
			Text(text.uppercase(), style = androidx.compose.ui.text.TextStyle(fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold, fontSize = 12.sp, letterSpacing = 1.6.sp),
				color = if (people) p.accent else p.pick, maxLines = 1,
				modifier = modifier.background(Color.Black.copy(alpha = 0.45f)).border(1.dp, gold.copy(alpha = 0.9f))
					.drawBehind {
						val inset = 3.dp.toPx()
						drawRect(gold.copy(alpha = 0.45f), Offset(inset, inset), Size(size.width - inset * 2, size.height - inset * 2), style = Stroke(0.6f.dp.toPx()))
					}
					.padding(horizontal = 14.dp, vertical = 7.dp))
		}
		AlbumKind.Birthday -> Box(modifier.rotate(if (people) 4f else -5f)) {
			Row(Modifier.edgeBehind(ZigzagTicket, edge).background(fill, ZigzagTicket).padding(horizontal = 15.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically,
				horizontalArrangement = Arrangement.spacedBy(7.dp)) {
				Box(Modifier.width(1.dp).height(16.dp).background(ink.copy(alpha = 0.35f)))
				Text(text, style = style, color = ink, maxLines = 1)
			}
		}
		AlbumKind.DayOut -> Box(modifier) {
			Text(text, style = style, color = ink, maxLines = 1, modifier = Modifier.edgeBehind(Signpost, edge).background(fill, Signpost).padding(start = 11.dp, end = 20.dp, top = 7.dp, bottom = 7.dp))
		}
		AlbumKind.NightOut -> {
			val tube = if (people) p.accent else p.pick
			val shape = RoundedCornerShape(9.dp)
			Text(text, style = style.copy(shadow = Shadow(tube, Offset.Zero, 14f)), color = Color.White, maxLines = 1,
				modifier = modifier.shadow(8.dp, shape, clip = false, ambientColor = tube, spotColor = tube)
					.background(Color.Black.copy(alpha = 0.5f), shape).border(2.dp, tube, shape).padding(horizontal = 13.dp, vertical = 7.dp))
		}
		AlbumKind.Christmas -> {
			val paper = if (people) Color(0xFFC41E34) else Color(0xFFFFF8EC)
			val word = if (people) Color(0xFFFFF8EC) else Color(0xFFA01B2D)
			Box(modifier.rotate(if (people) 3f else -4f).drawBehind {
				// The string through the hole.
				val u = 1.dp.toPx()
				val string = Path().apply { moveTo(9 * u, size.height / 2); quadraticTo(-2 * u, size.height / 2 + 4 * u, -10 * u, size.height / 2 - 12 * u) }
				drawPath(string, Color(0xFFF2C14E), style = Stroke(1.4f * u))
			}) {
				Text(text, style = style, color = word, maxLines = 1, modifier = Modifier.background(paper, GiftTag).padding(start = 24.dp, end = 12.dp, top = 7.dp, bottom = 7.dp))
			}
		}
		else -> Sticker(text, StickerColor(fill, edge, ink), modifier, rotation = if (people) 2f else -3f)
	}
}

/** The tag's darker edge, its own shape 3 dp under it. */
private fun Modifier.edgeBehind(shape: androidx.compose.ui.graphics.Shape, color: Color) = drawBehind {
	translate(top = 3.dp.toPx()) { drawOutline(shape.createOutline(size, layoutDirection, this), color) }
}

// Frames

/**
 * Behind an album's card in the list (put it before the card's clip): a trip's card stands on its paper edge, a night
 * out's glows.
 */
fun Modifier.kindFrameBehind(kind: AlbumKind, radius: Dp, small: Boolean = false): Modifier = when (kind) {
	AlbumKind.Trip -> drawBehind {
		drawRoundRect(Color(0xFFC9B98C), Offset(0f, (if (small) 4 else 6).dp.toPx()), size, CornerRadius(radius.toPx()))
	}
	AlbumKind.NightOut -> drawBehind {
		drawIntoCanvas { canvas ->
			val paint = android.graphics.Paint().apply {
				color = Color(0xFFFF2E93).copy(alpha = 0.55f).toArgb()
				maskFilter = BlurMaskFilter((if (small) 8 else 14).dp.toPx(), BlurMaskFilter.Blur.NORMAL)
			}
			canvas.nativeCanvas.drawRoundRect(0f, 0f, size.width, size.height, radius.toPx(), radius.toPx(), paint)
		}
	}
	else -> this
}

/**
 * The frame on an album's card in the list, in its kind's theme, so each album is told apart before it's opened: cream
 * paper stitched round a trip with a leaf badge, a double gold rule round a wedding, party colors and bunting round a
 * birthday, a postcard's white border and stamp round a day out, a neon tube round a night out, a candy cane with a star
 * round Christmas. Put it after the card's clip.
 */
fun Modifier.kindFrame(kind: AlbumKind, radius: Dp, small: Boolean = false): Modifier = if (kind == AlbumKind.Other) this else drawWithContent {
	drawContent()
	val u = 1.dp.toPx()
	val r = radius.toPx()
	val w = (if (small) 5 else 8) * u
	fun ring(inset: Float, color: Color, width: Float, effect: PathEffect? = null) =
		drawRoundRect(color, Offset(inset + width / 2, inset + width / 2), Size(size.width - (inset + width / 2) * 2, size.height - (inset + width / 2) * 2),
			CornerRadius(maxOf(0f, r - inset - width / 2)), style = Stroke(width, pathEffect = effect))
	when (kind) {
		AlbumKind.Trip -> {
			ring(0f, Color(0xFFFBF4DA), w)
			ring(w - 3 * u, Color(0xFF6B5333).copy(alpha = 0.45f), 1.2f * u, PathEffect.dashPathEffect(floatArrayOf(4 * u, 4 * u)))
			// A leaf badge in the corner.
			val d = (if (small) 26 else 36) * u
			val c = Offset(size.width - (if (small) 8 else 12) * u - d / 2, (if (small) 8 else 12) * u + d / 2)
			drawCircle(Color(0xFF5FA33B), d / 2, c + Offset(0f, 2 * u))
			drawCircle(Color(0xFF9BDB6E), d / 2, c)
			val l = d * 0.28f
			val leaf = Path().apply { moveTo(c.x - l, c.y + l); quadraticTo(c.x - l, c.y - l, c.x + l, c.y - l); quadraticTo(c.x + l, c.y + l, c.x - l, c.y + l); close() }
			drawPath(leaf, Color(0xFF21430F))
		}
		AlbumKind.Wedding -> {
			ring((if (small) 6 else 9) * u, Color(0xFFE9C877), 1.2f * u)
			ring((if (small) 9 else 13) * u, Color(0xFFE9C877).copy(alpha = 0.55f), 0.6f * u)
			ring(0f, Color(0xFFC79A3E), 1 * u)
		}
		AlbumKind.Birthday -> {
			drawRoundRect(Brush.sweepGradient(listOf(Pink, Butter, Mint, Sky, Pink)), Offset(w * 0.4f, w * 0.4f), Size(size.width - w * 0.8f, size.height - w * 0.8f),
				CornerRadius(r - w * 0.4f), style = Stroke(w * 0.8f))
			val inset = r * 0.5f
			val flags = if (small) 6 else 12
			val width = size.width - inset * 2
			bunting(2 * u, (if (small) 8 else 13) * u, width / flags, left = inset, width = width)
		}
		AlbumKind.DayOut -> {
			ring(0f, Color.White, w)
			// A postage stamp in the corner, its edge scalloped.
			val sw = (if (small) 30 else 44) * u
			val sh = (if (small) 36 else 52) * u
			val at = Offset(size.width - (if (small) 9 else 14) * u - sw, (if (small) 9 else 14) * u)
			rotate(6f, at + Offset(sw / 2, sh / 2)) {
				drawRect(Color.Black.copy(alpha = 0.25f), at + Offset(0f, 1.5f * u), Size(sw, sh))
				drawRect(Color.White, at, Size(sw, sh))
				val hole = (if (small) 1.6f else 2.2f) * u
				var x = at.x + hole
				while (x < at.x + sw) { drawCircle(Color.White, hole, Offset(x, at.y)); drawCircle(Color.White, hole, Offset(x, at.y + sh)); x += hole * 3 }
				val inner = Rect(at.x + 4 * u, at.y + 4 * u, at.x + sw - 4 * u, at.y + sh - 4 * u)
				drawRect(Sky, inner.topLeft, inner.size)
				drawCircle(Butter, inner.width * 0.22f, Offset(inner.center.x, inner.center.y - inner.height * 0.08f))
				val hill = Path().apply { moveTo(inner.left, inner.bottom); quadraticTo(inner.center.x, inner.bottom - inner.height * 0.55f, inner.right, inner.bottom); close() }
				drawPath(hill, Color(0xFF2F7A52))
			}
		}
		AlbumKind.NightOut -> {
			ring(2 * u, Color(0xFF3BF0FF).copy(alpha = 0.7f), 1 * u)
			ring(0f, Color(0xFFFF2E93), (if (small) 2.5f else 3f) * u)
		}
		AlbumKind.Christmas -> {
			ring(0f, Color(0xFFFFF8EC), w)
			ring(0f, Color(0xFFD7263D), w, PathEffect.dashPathEffect(floatArrayOf(w * 1.4f, w * 1.4f)))
			// A gold star at the top.
			val s = (if (small) 8 else 11) * u
			val c = Offset(size.width / 2, s + 2 * u)
			val star = Path().apply {
				for (k in 0 until 10) {
					val a = -PI.toFloat() / 2 + k * PI.toFloat() / 5
					val len = if (k % 2 == 0) s else s * 0.45f
					val pt = Offset(c.x + cos(a) * len, c.y + sin(a) * len)
					if (k == 0) moveTo(pt.x, pt.y) else lineTo(pt.x, pt.y)
				}
				close()
			}
			drawPath(star, Color(0xFFF2C14E))
		}
		else -> {}
	}
}

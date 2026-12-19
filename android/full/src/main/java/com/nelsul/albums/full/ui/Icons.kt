package com.nelsul.albums.full.ui

import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.dp

/** The few line icons the app uses, from the design canvas (24×24, round 2 px strokes). */
object Icons {
	private fun icon(name: String, vararg paths: String, filled: Boolean = false): ImageVector =
		ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply {
			paths.forEach { d ->
				addPath(
					pathData = PathParser().parsePathString(d).toNodes(),
					fill = if (filled) SolidColor(androidx.compose.ui.graphics.Color.Black) else null,
					stroke = if (filled) null else SolidColor(androidx.compose.ui.graphics.Color.Black),
					strokeLineWidth = 2.2f,
					strokeLineCap = StrokeCap.Round,
					strokeLineJoin = StrokeJoin.Round,
				)
			}
		}.build()

	val back = icon("back", "M15 5l-7 7 7 7")
	val gauge = icon("gauge", "M4 17a8 8 0 1 1 16 0", "M12 17l4-6")
	val calendar = icon("calendar", "M4 6h16v14H4z", "M4 10h16M8 3v4M16 3v4")
	val close = icon("close", "M6 6l12 12M18 6L6 18")
	val plus = icon("plus", "M12 5v14M5 12h14")
	val camera = icon("camera", "M4 8h3l2-3h6l2 3h3v11H4z", "M15.5 13a3.5 3.5 0 1 1-7 0a3.5 3.5 0 1 1 7 0")
	val invite = icon("invite", "M12.5 8a3.5 3.5 0 1 1-7 0a3.5 3.5 0 1 1 7 0", "M3 20c0-3.3 2.7-6 6-6s6 2.7 6 6M19 8v6M16 11h6")
	/** An invite code ("#"): not a QR code, there's no scanner. */
	val code = icon("code", "M10 4L8 20M16 4l-2 16", "M4.5 9h15M3.5 15h15")
	val trash = icon("trash", "M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13")
	val share = icon("share", "M12 3v12M7 8l5-5 5 5", "M5 13v6a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6")
	val image = icon("image", "M3 5h18v14H3z", "M10.8 10a1.8 1.8 0 1 1-3.6 0a1.8 1.8 0 1 1 3.6 0", "M21 16l-5-5-9 8")
	val play = icon("play", "M8 5v14l11-7z", filled = true)
	val chevron = icon("chevron", "M9 5l7 7-7 7")
	val people = icon("people", "M12 8a3.5 3.5 0 1 1-7 0a3.5 3.5 0 1 1 7 0", "M2.5 20c0-3.3 2.7-6 6-6s6 2.7 6 6", "M15.5 4.6a3.5 3.5 0 0 1 0 6.8M17.5 14.3c2.3.8 4 3 4 5.7")
	val search = icon("search", "M17 10.5a6.5 6.5 0 1 1-13 0a6.5 6.5 0 1 1 13 0", "M15.2 15.2L20 20")
	val check = icon("check", "M5 12.5l4.5 4.5L19 7.5")
	val heart = icon("heart", "M12 20.3s-7.6-4.6-7.6-10.1A4.3 4.3 0 0 1 12 7.4a4.3 4.3 0 0 1 7.6 2.8c0 5.5-7.6 10.1-7.6 10.1z")
	val heartFilled = icon("heartFilled", "M12 20.3s-7.6-4.6-7.6-10.1A4.3 4.3 0 0 1 12 7.4a4.3 4.3 0 0 1 7.6 2.8c0 5.5-7.6 10.1-7.6 10.1z", filled = true)
	val comment = icon("comment", "M20 14.5a2 2 0 0 1-2 2H8.5L4 20.5V6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2z")
	val send = icon("send", "M5 12h13M12.5 6l6 6-6 6")
	val bell = icon("bell", "M6 16V11a6 6 0 0 1 12 0v5l1.5 2h-15z", "M10 20.5a2 2 0 0 0 4 0")
	val download = icon("download", "M12 4v11M7 10l5 5 5-5", "M5 20h14")
	val more = icon("more", "M5.5 12h.01M12 12h.01M18.5 12h.01")
	val edit = icon("edit", "M4 20h4L19 9l-4-4L4 16z", "M13.5 6.5l4 4")
	val grid = icon("grid", "M4 4h6v6H4z", "M14 4h6v6h-6z", "M4 14h6v6H4z", "M14 14h6v6h-6z")
	val map = icon("map", "M9 4L3 6v14l6-2 6 2 6-2V4l-6 2z", "M9 4v14M15 6v14")
	val pin = icon("pin", "M12 21s-7-6.2-7-11.5a7 7 0 0 1 14 0C19 14.8 12 21 12 21z", "M14.5 9.5a2.5 2.5 0 1 1-5 0a2.5 2.5 0 1 1 5 0")
	val home = icon("home", "M4 11l8-7 8 7v9H4z")
	val sound = icon("sound", "M4 9h4l5-4v14l-5-4H4z", "M16 9a4 4 0 0 1 0 6M18.5 6.5a7.5 7.5 0 0 1 0 11")
	val mute = icon("mute", "M4 9h4l5-4v14l-5-4H4z", "M16 9l5 6M21 9l-5 6")
	val pause = icon("pause", "M7 5h3v14H7zM14 5h3v14h-3z", filled = true)
	val up = icon("up", "M6 15l6-6 6 6")
	val down = icon("down", "M6 9l6 6 6-6")
	val link = icon("link", "M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1", "M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1")
	val retry = icon("retry", "M4 12a8 8 0 0 1 14-5.3M20 4v5h-5", "M20 12a8 8 0 0 1-14 5.3M4 20v-5h5")
}

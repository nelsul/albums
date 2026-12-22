package com.nelsul.albums.full.system

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.widget.RemoteViews
import coil3.SingletonImageLoader
import coil3.request.ImageRequest
import coil3.request.allowHardware
import coil3.toBitmap
import com.nelsul.albums.core.Album
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.core.Trips
import com.nelsul.albums.core.mediaKey
import com.nelsul.albums.full.MainActivity
import com.nelsul.albums.full.R
import java.io.File
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/**
 * The trip widget: the trip happening now ("Dia 3 de 8"), else the next one ("Faltam 12 dias"), over its cover.
 * A tap opens the album. The app writes what to show when the albums load ([update]); the widget only reads it.
 */
class TripWidget : AppWidgetProvider() {
	override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = draw(context, manager, ids)

	companion object {
		private fun prefs(ctx: Context) = ctx.getSharedPreferences("widget", Context.MODE_PRIVATE)
		private fun coverFile(ctx: Context) = File(ctx.filesDir, "widget-cover.jpg")

		/** Picks the trip to show, keeps its cover small on disk and redraws every widget. Runs off the main thread. */
		suspend fun update(ctx: Context, albums: List<Album>, covers: Map<String, String>) {
			val today = LocalDate.now()
			val trips = albums.filter { it.albumKind == AlbumKind.Trip && it.startsOn != null }
			val now = trips.firstOrNull { Trips.today(Trips.parse(it.startsOn), Trips.parse(it.endsOn ?: it.startsOn)) != null }
			val next = trips.filter { Trips.parse(it.startsOn)!!.isAfter(today) }.minByOrNull { Trips.parse(it.startsOn)!! }
			val a = now ?: next
			val e = prefs(ctx).edit()
			if (a == null) { e.clear().apply(); coverFile(ctx).delete() }
			else {
				val s = Trips.parse(a.startsOn)!!
				val end = Trips.parse(a.endsOn ?: a.startsOn) ?: s
				val line = if (a == now) "Dia ${Trips.today(s, end)} de ${Trips.days(s, end).size}"
					else ChronoUnit.DAYS.between(today, s).let { if (it == 1L) "Amanhã" else "Faltam $it dias" }
				e.putString("id", a.id).putString("title", a.title).putString("line", line).putString("dates", Trips.range(s, Trips.parse(a.endsOn))).apply()
				val url = com.nelsul.albums.core.coverOf(a, covers).orEmpty()
				if (url.isNotEmpty()) runCatching {
					val req = ImageRequest.Builder(ctx).data(url).diskCacheKey(mediaKey(url)).memoryCacheKey(mediaKey(url) + "@widget").size(600).allowHardware(false).build()
					SingletonImageLoader.get(ctx).execute(req).image?.toBitmap()?.let { b -> coverFile(ctx).outputStream().use { b.compress(Bitmap.CompressFormat.JPEG, 85, it) } }
				} else coverFile(ctx).delete()
			}
			val m = AppWidgetManager.getInstance(ctx)
			draw(ctx, m, m.getAppWidgetIds(ComponentName(ctx, TripWidget::class.java)))
		}

		private fun draw(ctx: Context, manager: AppWidgetManager, ids: IntArray) {
			val p = prefs(ctx)
			val id = p.getString("id", null)
			val v = RemoteViews(ctx.packageName, R.layout.widget_trip)
			if (id == null) {
				v.setTextViewText(R.id.line, "Albums")
				v.setTextViewText(R.id.title, "Nenhuma viagem por vir")
				v.setTextViewText(R.id.dates, "")
			} else {
				v.setTextViewText(R.id.line, p.getString("line", ""))
				v.setTextViewText(R.id.title, p.getString("title", ""))
				v.setTextViewText(R.id.dates, p.getString("dates", ""))
			}
			val cover = coverFile(ctx).takeIf { id != null && it.exists() }?.let { BitmapFactory.decodeFile(it.path) }
			if (cover != null) v.setImageViewBitmap(R.id.cover, cover) else v.setImageViewResource(R.id.cover, R.drawable.widget_bg)
			val intent = if (id != null) Intent(Intent.ACTION_VIEW, Uri.parse("albums://album/$id"), ctx, MainActivity::class.java) else Intent(ctx, MainActivity::class.java)
			v.setOnClickPendingIntent(R.id.root, PendingIntent.getActivity(ctx, 3, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
			manager.updateAppWidget(ids, v)
		}
	}
}

package com.nelsul.albums.full.feature.map

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.graphics.Typeface
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import coil3.SingletonImageLoader
import coil3.request.ImageRequest
import coil3.request.allowHardware
import coil3.toBitmap
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.mediaKey
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.Type
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression
import org.maplibre.android.style.layers.CircleLayer
import org.maplibre.android.style.layers.PropertyFactory
import org.maplibre.android.style.layers.SymbolLayer
import org.maplibre.android.style.sources.GeoJsonOptions
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point

/** Free map tiles from OpenStreetMap data (OpenFreeMap: no key, no account). */
const val MAP_STYLE = "https://tiles.openfreemap.org/styles/liberty"

/** One thing on a map: a photo, a Roteiro place or a stay. [number] draws a stop's number on it. */
data class Pin(val id: String, val lat: Double, val lng: Double, val image: String = "", val number: Int? = null, val color: Int = 0xFFFFFFFF.toInt(), val label: String = "")

/**
 * A MapLibre map in Compose with pins. Each pin is a round picture (a photo or a place's first picture) with a
 * white ring and, for Roteiro stops, its number; with [cluster], nearby pins merge into a count that zooms in on
 * a tap. [route] draws a dashed line through points in order (a day's stops).
 */
@Composable
fun PinMap(
	pins: List<Pin>,
	modifier: Modifier = Modifier,
	cluster: Boolean = false,
	route: List<Pair<Double, Double>> = emptyList(),
	accent: Int = 0xFF5AB0FF.toInt(),
	padding: Int = 80,
	/** Room kept free at the top and bottom (dp): the album's buttons and bars float over the map. */
	top: Int = 0,
	bottom: Int = 0,
	/** A pin to center on, close up ("Ver no mapa"), instead of all of them. */
	focus: String? = null,
	onPin: (String) -> Unit = {},
) {
	val ctx = LocalContext.current
	val density = LocalDensity.current.density
	val lifecycle = LocalLifecycleOwner.current.lifecycle
	val mapView = remember { MapView(ctx).also { it.onCreate(null) } }
	var map by remember { mutableStateOf<Pair<MapLibreMap, Style>?>(null) }
	val tap by rememberUpdatedState(onPin)

	DisposableEffect(lifecycle) {
		val obs = LifecycleEventObserver { _, e ->
			when (e) {
				Lifecycle.Event.ON_START -> mapView.onStart()
				Lifecycle.Event.ON_RESUME -> mapView.onResume()
				Lifecycle.Event.ON_PAUSE -> mapView.onPause()
				Lifecycle.Event.ON_STOP -> mapView.onStop()
				else -> {}
			}
		}
		lifecycle.addObserver(obs)
		if (lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) mapView.onStart()
		if (lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) mapView.onResume()
		onDispose {
			lifecycle.removeObserver(obs)
			mapView.onPause(); mapView.onStop(); mapView.onDestroy()
		}
	}
	LaunchedEffect(Unit) {
		mapView.getMapAsync { m ->
			m.uiSettings.isRotateGesturesEnabled = false
			m.uiSettings.isTiltGesturesEnabled = false
			m.uiSettings.isAttributionEnabled = true
			m.uiSettings.isLogoEnabled = false
			// OpenStreetMap's credit stays visible above whatever floats at the bottom.
			m.uiSettings.setAttributionMargins((12 * density).toInt(), 0, 0, ((bottom + 8) * density).toInt())
			m.setStyle(Style.Builder().fromUri(MAP_STYLE)) { style ->
				style.addSource(GeoJsonSource("route"))
				style.addLayer(org.maplibre.android.style.layers.LineLayer("route", "route").withProperties(
					PropertyFactory.lineColor(accent), PropertyFactory.lineWidth(3.5f), PropertyFactory.lineDasharray(arrayOf(1.5f, 1.5f)),
					PropertyFactory.lineCap("round")))
				style.addSource(GeoJsonSource("pins", GeoJsonOptions().withCluster(cluster).withClusterRadius(48).withClusterMaxZoom(16)))
				style.addLayer(CircleLayer("clusters", "pins").withFilter(Expression.has("point_count")).withProperties(
					PropertyFactory.circleColor(accent), PropertyFactory.circleRadius(20f),
					PropertyFactory.circleStrokeColor(0xFFFFFFFF.toInt()), PropertyFactory.circleStrokeWidth(3f)))
				style.addLayer(SymbolLayer("counts", "pins").withFilter(Expression.has("point_count")).withProperties(
					PropertyFactory.textField(Expression.toString(Expression.get("point_count"))), PropertyFactory.textSize(14f),
					PropertyFactory.textFont(arrayOf("Noto Sans Bold")), PropertyFactory.textColor(0xFF0B0B10.toInt()),
					PropertyFactory.textAllowOverlap(true), PropertyFactory.textIgnorePlacement(true)))
				style.addLayer(SymbolLayer("pins", "pins").withFilter(Expression.not(Expression.has("point_count"))).withProperties(
					PropertyFactory.iconImage(Expression.get("icon")), PropertyFactory.iconAllowOverlap(true), PropertyFactory.iconIgnorePlacement(true)))
				m.addOnMapClickListener { at ->
					val pt = m.projection.toScreenLocation(at)
					val c = m.queryRenderedFeatures(pt, "clusters").firstOrNull()
					if (c != null) {
						m.animateCamera(CameraUpdateFactory.newLatLngZoom(LatLng((c.geometry() as Point).latitude(), (c.geometry() as Point).longitude()), m.cameraPosition.zoom + 2))
						return@addOnMapClickListener true
					}
					val f = m.queryRenderedFeatures(android.graphics.RectF(pt.x - 30, pt.y - 30, pt.x + 30, pt.y + 30), "pins").firstOrNull()
					f?.getStringProperty("id")?.let { tap(it); true } ?: false
				}
				map = m to style
			}
		}
	}

	// Pins and their pictures: drawn as they load, in a size that's sharp on this screen.
	LaunchedEffect(map, pins, route) {
		val (m, style) = map ?: return@LaunchedEffect
		val sidePx = (46 * density).toInt()
		pins.forEach { p -> if (style.getImage(iconKey(p)) == null) style.addImage(iconKey(p), pinBitmap(null, p, sidePx, density)) }
		style.getSourceAs<GeoJsonSource>("pins")?.setGeoJson(FeatureCollection.fromFeatures(pins.map { p ->
			Feature.fromGeometry(Point.fromLngLat(p.lng, p.lat)).apply { addStringProperty("id", p.id); addStringProperty("icon", iconKey(p)) }
		}))
		style.getSourceAs<GeoJsonSource>("route")?.setGeoJson(FeatureCollection.fromFeatures(
			if (route.size >= 2) listOf(Feature.fromGeometry(LineString.fromLngLats(route.map { Point.fromLngLat(it.second, it.first) }))) else emptyList()))
		val points = pins.map { LatLng(it.lat, it.lng) }
		val focused = focus?.let { f -> pins.firstOrNull { it.id == f } }
		val pad = (padding * density).toInt()
		when {
			focused != null -> m.moveCamera(CameraUpdateFactory.newLatLngZoom(LatLng(focused.lat, focused.lng), 16.0))
			// One place: the area around it (about 8 km), not a street.
			points.size == 1 -> m.moveCamera(CameraUpdateFactory.newLatLngZoom(points[0], 11.5))
			points.size > 1 -> runCatching {
				m.moveCamera(CameraUpdateFactory.newLatLngBounds(LatLngBounds.Builder().includes(mainGroup(points)).build(), pad, pad + (top * density).toInt(), pad, pad + (bottom * density).toInt()))
			}
		}
		val loader = SingletonImageLoader.get(ctx)
		for (p in pins) {
			if (p.image.isEmpty()) continue
			val req = ImageRequest.Builder(ctx).data(p.image).memoryCacheKey(mediaKey(p.image) + "@pin").diskCacheKey(mediaKey(p.image)).size(sidePx).allowHardware(false).build()
			val bmp = runCatching { loader.execute(req).image?.toBitmap() }.getOrNull() ?: continue
			style.addImage(iconKey(p), pinBitmap(bmp, p, sidePx, density))
		}
	}

	// The style takes a few seconds to arrive the first time: a spinner instead of an empty beige square.
	androidx.compose.foundation.layout.Box(modifier) {
		AndroidView({ mapView }, Modifier.fillMaxSize())
		if (map == null) androidx.compose.material3.CircularProgressIndicator(Modifier.align(androidx.compose.ui.Alignment.Center), color = androidx.compose.ui.graphics.Color(0x99FFFFFF))
	}
}

private fun iconKey(p: Pin) = "pin-${p.id}-${p.number ?: ""}"

/**
 * Where most of the pins are: a trip with one photo from home shouldn't open on the whole country. When
 * the pins spread over more than ~600 km, those within ~300 km of the middle one (by latitude and
 * longitude), if that's at least half of them.
 */
private fun mainGroup(points: List<LatLng>): List<LatLng> {
	if (points.size < 3) return points
	val lat = points.map { it.latitude }.sorted()[points.size / 2]
	val lng = points.map { it.longitude }.sorted()[points.size / 2]
	val mid = LatLng(lat, lng)
	if (points.maxOf { it.distanceTo(mid) } < 600_000) return points
	val near = points.filter { it.distanceTo(mid) < 300_000 }
	return if (near.size * 2 >= points.size && near.size >= 2) near else points
}

/** A round picture with a white ring (or a colored dot without one), and a numbered badge for stops. */
private fun pinBitmap(photo: Bitmap?, p: Pin, side: Int, density: Float): Bitmap {
	val ring = 3 * density
	val out = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
	val c = Canvas(out)
	val paint = Paint(Paint.ANTI_ALIAS_FLAG)
	val r = side / 2f
	paint.color = 0x55000000
	c.drawCircle(r, r + density, r - density, paint)
	paint.color = 0xFFFFFFFF.toInt()
	c.drawCircle(r, r, r - density, paint)
	if (photo != null) {
		val inner = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
		val ic = Canvas(inner)
		val ip = Paint(Paint.ANTI_ALIAS_FLAG)
		ic.drawCircle(r, r, r - density - ring, ip)
		ip.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
		val s = minOf(photo.width, photo.height)
		val src = android.graphics.Rect((photo.width - s) / 2, (photo.height - s) / 2, (photo.width + s) / 2, (photo.height + s) / 2)
		ic.drawBitmap(photo, src, RectF(0f, 0f, side.toFloat(), side.toFloat()), ip)
		c.drawBitmap(inner, 0f, 0f, null)
	} else {
		paint.color = p.color
		c.drawCircle(r, r, r - density - ring, paint)
	}
	p.number?.let { n ->
		val br = side * 0.22f
		paint.color = 0xFF0B0B10.toInt()
		c.drawCircle(side - br, br, br, paint)
		paint.color = 0xFFFFFFFF.toInt()
		paint.textSize = br * 1.25f
		paint.typeface = Typeface.DEFAULT_BOLD
		paint.textAlign = Paint.Align.CENTER
		c.drawText("$n", side - br, br + paint.textSize * 0.36f, paint)
	}
	return out
}

/** The album's photos with GPS on the map, grouped where they're close; a tap opens the photo. */
@Composable
fun PhotoMap(items: List<Media>?, p: AlbumPalette, onPhoto: (String) -> Unit, focus: String? = null) {
	val pins = remember(items) { items.orEmpty().filter { it.lat != null && it.lng != null }.map { Pin(it.id, it.lat!!, it.lng!!, it.gridUrl.ifEmpty { it.fullUrl }) } }
	Box(Modifier.fillMaxSize().background(p.bg)) {
		when {
			items == null -> androidx.compose.material3.CircularProgressIndicator(Modifier.align(Alignment.Center), color = p.muted)
			pins.isEmpty() -> Text("Nenhuma foto com localização ainda.", style = Type.body, color = p.muted, textAlign = androidx.compose.ui.text.style.TextAlign.Center, modifier = Modifier.align(Alignment.Center).padding(32.dp))
			else -> PinMap(pins, Modifier.fillMaxSize(), cluster = true, accent = p.accent.toArgb(), top = 60, bottom = 90, focus = focus, onPin = onPhoto)
		}
	}
}

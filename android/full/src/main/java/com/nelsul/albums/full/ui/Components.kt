package com.nelsul.albums.full.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import kotlinx.coroutines.launch
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.core.stableHash
import com.nelsul.albums.core.mediaKey

/** A glass panel: a translucent tint with a light edge over whatever is behind. */
@Composable
fun Glass(modifier: Modifier = Modifier, shape: Shape = RoundedCornerShape(24.dp), color: Color = AppColors.glass, content: @Composable BoxScope.() -> Unit) {
	Box(modifier.clip(shape).background(color).border(1.dp, AppColors.glassLine, shape), content = content)
}

/** The white pill of Apple Invites. */
@Composable
fun PillButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, loading: Boolean = false) {
	Box(
		modifier.height(50.dp).clip(CircleShape).background(if (enabled) AppColors.pill else AppColors.pillOff)
			.clickable(enabled = enabled && !loading, role = Role.Button, onClick = onClick),
		contentAlignment = Alignment.Center,
	) {
		if (loading) CircularProgressIndicator(Modifier.size(22.dp), color = AppColors.pillInk, strokeWidth = 2.5.dp)
		else Text(text, style = Type.button, color = AppColors.pillInk)
	}
}

/** The quieter pill next to a [PillButton]: a translucent fill and light text. */
@Composable
fun GhostButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, color: Color = AppColors.text, enabled: Boolean = true, loading: Boolean = false) {
	Box(
		modifier.height(50.dp).clip(CircleShape).background(AppColors.field)
			.clickable(enabled = enabled && !loading, role = Role.Button, onClick = onClick),
		contentAlignment = Alignment.Center,
	) {
		if (loading) CircularProgressIndicator(Modifier.size(22.dp), color = color, strokeWidth = 2.5.dp)
		else Text(text, style = Type.button, color = color)
	}
}

/** A compact pill for list rows (44 dp tall, to stay easy to tap). */
@Composable
fun SmallPill(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, light: Boolean = true, enabled: Boolean = true) {
	Box(
		modifier.height(44.dp).clip(CircleShape).background(if (light) AppColors.pill else AppColors.field)
			.clickable(enabled = enabled, role = Role.Button, onClick = onClick).padding(horizontal = 14.dp),
		contentAlignment = Alignment.Center,
	) { Text(text, style = Type.label, color = if (light) AppColors.pillInk else AppColors.text) }
}

/** A 44 dp round glass button with an icon. */
@Composable
fun GlassIconButton(icon: ImageVector, label: String, onClick: () -> Unit, modifier: Modifier = Modifier, tint: Color = AppColors.text) {
	Glass(modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = label, onClick = onClick), CircleShape) {
		Icon(icon, label, Modifier.align(Alignment.Center).size(21.dp), tint = tint)
	}
}

/**
 * The trip's tactile button: a pill sitting on a darker copy of itself 4 dp lower, like a key you can press.
 */
@Composable
fun TactileButton(
	text: String,
	onClick: () -> Unit,
	modifier: Modifier = Modifier,
	fill: Color = TripColors.accent,
	edge: Color = TripColors.accentShadow,
	ink: Color = TripColors.accentInk,
	icon: ImageVector? = null,
	height: Dp = 52.dp,
	enabled: Boolean = true,
	loading: Boolean = false,
) {
	// Dimmed as a whole when off, so the edge doesn't show through the fill.
	Box(modifier.height(height + 4.dp).graphicsLayer { alpha = if (enabled) 1f else 0.55f }) {
		Box(Modifier.fillMaxWidth().height(height).offset(y = 4.dp).clip(CircleShape).background(edge))
		Box(
			Modifier.fillMaxWidth().height(height).clip(CircleShape).background(fill)
				.clickable(enabled = enabled && !loading, role = Role.Button, onClick = onClick),
			contentAlignment = Alignment.Center,
		) {
			if (loading) CircularProgressIndicator(Modifier.size(22.dp), color = ink, strokeWidth = 2.5.dp)
			else Row(verticalAlignment = Alignment.CenterVertically) {
				if (icon != null) Icon(icon, null, Modifier.padding(end = 8.dp).size(20.dp), tint = ink)
				Text(text, style = Type.button.copy(fontWeight = FontWeight.ExtraBold), color = ink)
			}
		}
	}
}

/** The tactile button as a round key with an icon: the album's add button, in the corner. 60 dp. */
@Composable
fun TactileCircle(icon: ImageVector, label: String, onClick: () -> Unit, modifier: Modifier = Modifier, fill: Color = TripColors.accent, edge: Color = TripColors.accentShadow, ink: Color = TripColors.accentInk) {
	Box(modifier.size(width = 60.dp, height = 64.dp)) {
		Box(Modifier.size(60.dp).offset(y = 4.dp).clip(CircleShape).background(edge))
		Box(
			Modifier.size(60.dp).clip(CircleShape).background(fill).clickable(role = Role.Button, onClickLabel = label, onClick = onClick),
			contentAlignment = Alignment.Center,
		) { Icon(icon, label, Modifier.size(28.dp), tint = ink) }
	}
}

/** A pastel sticker, slightly tilted, with its pressed edge. */
@Composable
fun Sticker(text: String, color: StickerColor, modifier: Modifier = Modifier, rotation: Float = -3f) {
	Box(modifier.rotate(rotation)) {
		Text(
			text,
			Modifier.offset(y = 3.dp).clip(RoundedCornerShape(11.dp)).background(color.edge).padding(horizontal = 10.dp, vertical = 5.dp),
			style = Type.small.copy(fontWeight = FontWeight.ExtraBold), color = Color.Transparent,
		)
		Text(
			text,
			Modifier.clip(RoundedCornerShape(11.dp)).background(color.fill).padding(horizontal = 10.dp, vertical = 5.dp),
			style = Type.small.copy(fontWeight = FontWeight.ExtraBold), color = color.ink,
		)
	}
}

private val avatarColors = listOf(Stickers.butter, Stickers.peach, Stickers.mint, Stickers.lilac, StickerColor(Color(0xFF8EC9FF), Color(0xFF5A93C7), Color(0xFF06213A)))

/**
 * A person's photo, or their initial on a pastel picked from their name (the same in Albums and in the
 * account service, whose ids differ; [id] only breaks ties when there's no name).
 */
@Composable
fun Avatar(name: String, id: String, url: String, size: Dp, modifier: Modifier = Modifier) {
	val c = avatarColors[stableHash(name.trim().lowercase().ifEmpty { id }) % avatarColors.size]
	Box(modifier.size(size).clip(CircleShape).background(c.fill), contentAlignment = Alignment.Center) {
		Text(name.firstOrNull()?.uppercase() ?: "?", color = c.ink, fontSize = (size.value * 0.4f).sp, fontWeight = FontWeight.ExtraBold, textAlign = TextAlign.Center)
		if (url.isNotEmpty()) AsyncImage(url, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
	}
}

/**
 * A photo from the album. [sizePx] asks Coil for a small decode (grid tiles); the cache key leaves out
 * the URL's signature, which changes daily.
 */
@Composable
fun MediaImage(url: String, modifier: Modifier = Modifier, sizePx: Int? = null, contentScale: ContentScale = ContentScale.Crop, description: String? = null, standIn: String? = null) {
	val ctx = LocalContext.current
	val key = mediaKey(url) + (sizePx?.let { "@$it" } ?: "")
	AsyncImage(
		model = ImageRequest.Builder(ctx).data(url).memoryCacheKey(key).diskCacheKey(mediaKey(url)).apply { sizePx?.let { size(it) } }
			// Something already decoded to show while this loads (the same photo, smaller).
			.apply { if (standIn != null) placeholderMemoryCacheKey(standIn) }.build(),
		contentDescription = description,
		modifier = modifier,
		contentScale = contentScale,
	)
}

/** A cover: the photo when there is one, else the kind's gradient. */
@Composable
fun Cover(kind: AlbumKind, url: String?, modifier: Modifier = Modifier, sizePx: Int? = 720) {
	Box(modifier.background(kindBrush(kind))) {
		if (!url.isNullOrEmpty()) MediaImage(url, Modifier.fillMaxSize(), sizePx = sizePx)
	}
}

/**
 * The soft, color-filled backdrop of Apple Invites screens: the cover, blurred live where Android can
 * (12+, a RenderEffect) and the effects are on (Perfil › Desempenho). Otherwise a 24 px decode of it
 * stretched out, which is as soft and costs nothing per frame.
 */
@Composable
fun Backdrop(kind: AlbumKind, url: String?, modifier: Modifier = Modifier, scrim: Brush = Brush.verticalGradient(listOf(Color(0x590B0B0F), Color(0xE60B0B0F)))) {
	Box(modifier.fillMaxSize().background(AppColors.bg)) {
		Box(Modifier.fillMaxSize().background(kindBrush(kind)))
		if (!url.isNullOrEmpty()) {
			if (liveBlur()) MediaImage(url, Modifier.fillMaxSize().blur(60.dp), sizePx = 300)
			else MediaImage(url, Modifier.fillMaxSize(), sizePx = 24)
		}
		Box(Modifier.fillMaxSize().background(scrim))
	}
}

/** Whether to blur live: Android 12 and later, with the visual effects on. */
@Composable
fun liveBlur(): Boolean = android.os.Build.VERSION.SDK_INT >= 31 && com.nelsul.albums.full.Tuning.effects

/** The ~24 px placeholder from the API (a data: URI), stretched smoothly; blurred where Android can (12+). */
@Composable
fun Placeholder(dataUri: String, modifier: Modifier = Modifier, contentScale: ContentScale = ContentScale.Crop, blur: Boolean = false) {
	val bitmap = PlaceholderCache.image(dataUri) ?: return
	// A blur per tile is a render effect per tile (a whole level of them in one frame during a pinch): the
	// tiny picture stretched smoothly is soft enough there. One photo full screen gets the blur.
	val blurred = blur && liveBlur()
	androidx.compose.foundation.Image(bitmap, null, if (blurred) modifier.blur(14.dp) else modifier, contentScale = contentScale,
		filterQuality = if (blurred) androidx.compose.ui.graphics.FilterQuality.Low else androidx.compose.ui.graphics.FilterQuality.Medium)
}

/** Decoded placeholders (~1 KB each), kept while the app runs: a level change composes hundreds of tiles at once. */
object PlaceholderCache {
	private val cache = android.util.LruCache<String, androidx.compose.ui.graphics.ImageBitmap>(2000)

	fun image(dataUri: String): androidx.compose.ui.graphics.ImageBitmap? {
		if (dataUri.isEmpty()) return null
		cache.get(dataUri)?.let { return it }
		val img = runCatching {
			val bytes = android.util.Base64.decode(dataUri.substringAfter("base64,"), android.util.Base64.DEFAULT)
			android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap()
		}.getOrNull() ?: return null
		cache.put(dataUri, img)
		return img
	}
}

/**
 * A photo the way Apple Photos shows it: the tiny placeholder at once, then the quick version (thumbnail
 * or the uploader's preview), then — full screen — the sharp one on top as soon as it arrives. Layers
 * that don't exist yet are skipped, so a file still uploading or being processed just looks low-res.
 */
@Composable
fun ProgressiveImage(m: com.nelsul.albums.core.Media, full: Boolean, modifier: Modifier = Modifier, contentScale: ContentScale = ContentScale.Crop, fullPx: Int? = null, fill: Boolean = false) {
	val aspect = m.aspect
	if (full && aspect != null && !fill) {
		// Full screen with the shape known: every layer fills the same box, so a lower one never sticks out
		// around the sharp one, and the screen around a wide or tall photo stays black.
		Box(modifier, contentAlignment = Alignment.Center) {
			ProgressiveLayers(m, true, Modifier.aspectRatio(aspect).clipToBounds(), ContentScale.Crop, fullPx)
		}
	} else ProgressiveLayers(m, full, modifier, contentScale, fullPx)
}

@Composable
private fun ProgressiveLayers(m: com.nelsul.albums.core.Media, full: Boolean, modifier: Modifier, contentScale: ContentScale, fullPx: Int? = null) {
	Box(modifier) {
		if (m.placeholder.isNotEmpty()) Placeholder(m.placeholder, Modifier.fillMaxSize(), contentScale)
		val quick = if (full) m.quickUrl else m.gridUrl
		if (quick.isNotEmpty()) MediaImage(quick, Modifier.fillMaxSize(), sizePx = if (full) 480 else 240, contentScale = contentScale)
		if (full) {
			val best = m.fullUrl
			if (best.isNotEmpty() && best != quick) MediaImage(best, Modifier.fillMaxSize(), sizePx = fullPx ?: com.nelsul.albums.full.Tuning.photoPx(LocalContext.current), contentScale = contentScale, description = "Foto de ${m.uploader.name}")
		}
	}
}

/**
 * "Apagar o álbum?", saying what goes and for whom, then the deletion (`Repo.eraseAlbum`). Only the
 * owner is offered it. [onDone] once it's gone; [onFailed] with the server's words.
 */
@Composable
fun EraseAlbumDialog(album: com.nelsul.albums.core.Album, onDismiss: () -> Unit, onDone: () -> Unit, onFailed: (com.nelsul.albums.core.ApiError) -> Unit) {
	val scope = androidx.compose.runtime.rememberCoroutineScope()
	val people = album.memberCount
	// The dialog stays (saying so) until the server answers: closing it first would stop the deletion
	// with it, since the work belongs to the dialog.
	var busy by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(false) }
	androidx.compose.material3.AlertDialog(
		onDismissRequest = { if (!busy) onDismiss() },
		title = { Text("Apagar ${album.title}?") },
		text = { Text("Todas as fotos e vídeos, curtidas, comentários e o roteiro são apagados${if (people > 1) " para as $people pessoas do álbum" else ""}. Não dá para desfazer.") },
		confirmButton = {
			androidx.compose.material3.TextButton({
				busy = true
				scope.launch {
					try { com.nelsul.albums.core.Repo.eraseAlbum(album.id); onDismiss(); onDone() }
					catch (e: com.nelsul.albums.core.ApiError) { onDismiss(); onFailed(e) }
				}
			}, enabled = !busy) { Text(if (busy) "Apagando…" else "Apagar álbum", color = Color(0xFFE5484D)) }
		},
		dismissButton = { androidx.compose.material3.TextButton(onDismiss, enabled = !busy) { Text("Cancelar") } },
	)
}

/** "Are you sure?" before something that can't be taken back: [action] in red when [destructive]. */
@Composable
fun Confirm(title: String, text: String, action: String, onConfirm: () -> Unit, onDismiss: () -> Unit, destructive: Boolean = true) {
	androidx.compose.material3.AlertDialog(
		onDismissRequest = onDismiss,
		title = { Text(title) },
		text = { Text(text) },
		confirmButton = { androidx.compose.material3.TextButton({ onDismiss(); onConfirm() }) { Text(action, color = if (destructive) Color(0xFFE5484D) else Color.Unspecified) } },
		dismissButton = { androidx.compose.material3.TextButton(onDismiss) { Text("Cancelar") } },
	)
}

/** A font size that grows with the person's text size only up to [max] times (labels in fixed-size boxes). */
@Composable
fun cappedSp(size: Float, max: Float): androidx.compose.ui.unit.TextUnit {
	val scale = androidx.compose.ui.platform.LocalDensity.current.fontScale
	return (size * kotlin.math.min(scale, max) / scale).sp
}

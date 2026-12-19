package com.nelsul.albums.full.feature.people

import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.AvatarImage
import com.nelsul.albums.full.ui.GhostButton
import com.nelsul.albums.full.ui.PillButton
import com.nelsul.albums.full.ui.Type
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import androidx.compose.ui.platform.LocalConfiguration
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Picking a photo to frame: the photo picker, then the framer, then a JPEG to [onPicked]. A profile photo
 * is framed in a circle (512 px square); an album cover in a 4:3 rectangle (1600 px wide at most).
 */
@Stable
class AvatarPicker internal constructor(
	internal val onPicked: (ByteArray) -> Unit,
	internal val scope: kotlinx.coroutines.CoroutineScope,
	/** Width / height of the frame; null for the profile circle. */
	internal val aspect: Float? = null,
) {
	internal var launch: () -> Unit = {}
	internal var cropping by mutableStateOf<Bitmap?>(null)
	var failed by mutableStateOf<String?>(null)
		internal set

	fun pick() = launch()
}

@Composable
fun rememberCoverPicker(onPicked: (ByteArray) -> Unit): AvatarPicker = rememberAvatarPicker(aspect = 4f / 3f, onPicked = onPicked)

@Composable
fun rememberAvatarPicker(aspect: Float? = null, onPicked: (ByteArray) -> Unit): AvatarPicker {
	val ctx = LocalContext.current
	val scope = rememberCoroutineScope()
	// The screen's scope, not the framer's: the framer leaves the screen as soon as "Usar foto" is tapped.
	val picker = remember { AvatarPicker(onPicked, scope, aspect) }
	val launcher = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
		if (uri == null) return@rememberLauncherForActivityResult
		scope.launch {
			// Decoded at 2048 px at most: a 50 MP photo would not fit a small phone's memory otherwise.
			picker.cropping = runCatching { withContext(Dispatchers.IO) { AvatarImage.decode(ctx, uri) } }
				.onFailure { picker.failed = "Não deu para ler essa foto. Tente outra." }.getOrNull()
		}
	}
	picker.launch = { picker.failed = null; launcher.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
	return picker
}

/** Put last in the screen's Box: the full-screen framer while a photo is being framed. */
@Composable
fun AvatarCropHost(picker: AvatarPicker) {
	val bitmap = picker.cropping ?: return
	AvatarCropScreen(bitmap, picker.aspect, onCancel = { picker.cropping = null }) { left, top, width, height ->
		picker.cropping = null
		picker.scope.launch {
			val jpeg = withContext(Dispatchers.Default) {
				if (picker.aspect == null) AvatarImage.crop(bitmap, left, top, width) else AvatarImage.cropRect(bitmap, left, top, width, height)
			}
			picker.onPicked(jpeg)
		}
	}
}

/**
 * The framer: a circle (profile) or a rectangle of [aspect] (cover). The photo always covers the frame;
 * pinch to zoom, drag to place. Answers the framed rectangle in the bitmap's own pixels.
 */
@Composable
private fun AvatarCropScreen(bitmap: Bitmap, aspect: Float?, onCancel: () -> Unit, onDone: (left: Int, top: Int, width: Int, height: Int) -> Unit) {
	BackHandler(onBack = onCancel)
	val image = remember(bitmap) { bitmap.asImageBitmap() }
	val density = LocalDensity.current
	val frameW = with(density) { if (aspect == null) 300.dp.toPx() else (LocalConfigurationWidth() - 32).dp.toPx() }
	val frameH = if (aspect == null) frameW else frameW / aspect
	var scale by remember { mutableFloatStateOf(1f) }
	var offset by remember { mutableStateOf(Offset.Zero) }
	// Screen pixels per bitmap pixel at scale 1: just enough to cover the frame.
	val base = max(frameW / bitmap.width, frameH / bitmap.height)

	fun clamp(o: Offset, s: Float): Offset {
		val maxX = (bitmap.width * base * s - frameW) / 2
		val maxY = (bitmap.height * base * s - frameH) / 2
		return Offset(o.x.coerceIn(-maxX, maxX), o.y.coerceIn(-maxY, maxY))
	}

	BoxWithConstraints(
		Modifier.fillMaxSize().background(Color.Black).clickable(enabled = false) {}
			.pointerInput(bitmap) {
				detectTransformGestures { _, pan, zoom, _ ->
					scale = (scale * zoom).coerceIn(1f, 5f)
					offset = clamp(offset + pan, scale)
				}
			},
	) {
		val w = constraints.maxWidth.toFloat()
		val h = constraints.maxHeight.toFloat()
		val k = base * scale
		val imgW = bitmap.width * k
		val imgH = bitmap.height * k
		val imgLeft = w / 2 - imgW / 2 + offset.x
		val imgTop = h / 2 - imgH / 2 + offset.y
		val frame = Rect(w / 2 - frameW / 2, h / 2 - frameH / 2, w / 2 + frameW / 2, h / 2 + frameH / 2)
		Canvas(Modifier.fillMaxSize()) {
			drawImage(image, dstOffset = IntOffset(imgLeft.roundToInt(), imgTop.roundToInt()), dstSize = IntSize(imgW.roundToInt(), imgH.roundToInt()))
			// Dim everything but the frame: the whole screen with a hole, filled even-odd.
			val corner = 24.dp.toPx()
			val hole = Path().apply {
				fillType = PathFillType.EvenOdd
				addRect(Rect(0f, 0f, size.width, size.height))
				if (aspect == null) addOval(frame) else addRoundRect(androidx.compose.ui.geometry.RoundRect(frame, corner, corner))
			}
			drawPath(hole, Color.Black.copy(alpha = 0.6f))
			val edge = Path().apply { if (aspect == null) addOval(frame) else addRoundRect(androidx.compose.ui.geometry.RoundRect(frame, corner, corner)) }
			drawPath(edge, Color.White.copy(alpha = 0.8f), style = Stroke(1.5.dp.toPx()))
		}
		Column(Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = 16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
			Text(if (aspect == null) "Ajuste sua foto" else "Ajuste a capa", style = Type.heading.copy(fontSize = 17.sp), color = Color.White)
			Text("Arraste e use dois dedos para aproximar", style = Type.small.copy(fontSize = 13.sp), color = Color.White.copy(alpha = 0.7f))
		}
		Row(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(16.dp).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
			GhostButton("Cancelar", onCancel, Modifier.weight(1f))
			PillButton("Usar foto", {
				val left = ((frame.left - imgLeft) / k).roundToInt()
				val top = ((frame.top - imgTop) / k).roundToInt()
				onDone(max(0, left), max(0, top), (frameW / k).roundToInt(), (frameH / k).roundToInt())
			}, Modifier.weight(1f))
		}
	}
}

@Composable
private fun LocalConfigurationWidth(): Int = LocalConfiguration.current.screenWidthDp

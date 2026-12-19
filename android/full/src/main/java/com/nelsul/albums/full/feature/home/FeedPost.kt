package com.nelsul.albums.full.feature.home

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.Album
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.formatMoment
import com.nelsul.albums.full.Tuning
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Avatar
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.KindTag
import com.nelsul.albums.full.ui.ProgressiveImage
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.kindFrame
import com.nelsul.albums.full.ui.kindFrameBehind
import com.nelsul.albums.full.ui.paletteOf

private val heartRed = Color(0xFFFF5F7A)

/**
 * One photo or video in the home feed, Instagram style (iOS's `FeedPost`): who sent it and when, the
 * picture in its album's frame wearing the album's tag, then the likes, the comments and what was
 * written about it. The frame and the tag are the album kind's own (`kindFrame`, `KindTag`), so a trip's
 * photo is told from a wedding's while scrolling. Tapping the picture opens it in its album; the tag
 * opens the album.
 */
@Composable
fun FeedPost(m: Media, album: Album?, modifier: Modifier = Modifier, onPhoto: () -> Unit, onAlbum: () -> Unit, onLike: () -> Unit) {
	val kind = album?.albumKind ?: AlbumKind.Other
	val look = paletteOf(kind)
	// Tall photos are cut to 4:5 and wide ones to 1.91:1, as feeds do: a panorama or a screenshot doesn't
	// take a sliver or two screens.
	val shape = (m.aspect ?: 1f).coerceIn(0.8f, 1.91f)
	val who = m.uploader.name.ifEmpty { "Alguém" }
	Column(modifier.fillMaxWidth().padding(top = 26.dp)) {
		Row(Modifier.padding(horizontal = 20.dp).clearAndSetSemantics { contentDescription = "$who, ${formatMoment(m.moment)}" }, verticalAlignment = Alignment.CenterVertically) {
			Avatar(m.uploader.name, m.uploader.id, m.uploader.avatarUrl, 36.dp)
			Column(Modifier.padding(start = 10.dp)) {
				Text(who, style = Type.body.copy(fontWeight = FontWeight.Bold), color = AppColors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
				Text(formatMoment(m.moment), style = Type.small, color = AppColors.muted, maxLines = 1)
			}
		}
		Box(
			Modifier.padding(horizontal = 12.dp).padding(top = 10.dp).fillMaxWidth().aspectRatio(shape)
				.kindFrameBehind(kind, 26.dp).clip(RoundedCornerShape(26.dp)).kindFrame(kind, 26.dp)
				.clickable(role = Role.Button, onClickLabel = "Abrir no álbum", onClick = onPhoto),
		) {
			Box(Modifier.fillMaxSize().background(Color(0x0FFFFFFF)))
			// Filling the post's shape (the part past it is cut), decoded for the feed's width.
			ProgressiveImage(m, full = true, Modifier.fillMaxSize(), ContentScale.Crop, fullPx = Tuning.feedPx, fill = true)
			if (m.isVideo) Row(
				Modifier.align(Alignment.BottomEnd).padding(16.dp).height(28.dp).clip(CircleShape).background(Color(0x8C000000)).padding(horizontal = 10.dp),
				verticalAlignment = Alignment.CenterVertically,
			) {
				Icon(Icons.play, null, Modifier.size(12.dp), tint = Color.White)
				m.durationS?.let { Text(clock(it), style = Type.small.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold), color = Color.White, modifier = Modifier.padding(start = 5.dp)) }
			}
			if (album != null) Box(
				Modifier.align(Alignment.BottomStart).padding(start = 12.dp, bottom = 10.dp).heightIn(min = 44.dp).widthIn(max = 230.dp)
					.clickable(role = Role.Button, onClickLabel = "Abrir o álbum ${album.title}", onClick = onAlbum).padding(6.dp),
				contentAlignment = Alignment.BottomStart,
			) { KindTag(album.title, kind, look) }
		}
		Row(Modifier.padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
			Counter(if (m.liked) Icons.heartFilled else Icons.heart, m.likeCount, if (m.liked) heartRed else AppColors.text,
				if (m.liked) "Descurtir" else "Curtir", onLike)
			Counter(Icons.comment, m.commentCount, AppColors.text, if (m.commentCount == 1) "1 comentário" else "${m.commentCount} comentários", onPhoto)
		}
		if (m.caption.isNotEmpty()) Text(m.caption, style = Type.body, color = AppColors.text, maxLines = 3, overflow = TextOverflow.Ellipsis,
			modifier = Modifier.padding(horizontal = 20.dp))
	}
}

/** An icon with its number (none at zero), 44 dp to touch. */
@Composable
private fun Counter(icon: androidx.compose.ui.graphics.vector.ImageVector, count: Int, tint: Color, label: String, onClick: () -> Unit) {
	Row(
		Modifier.heightIn(min = 44.dp).widthIn(min = 44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = label, onClick = onClick).padding(horizontal = 8.dp),
		verticalAlignment = Alignment.CenterVertically,
	) {
		Icon(icon, label, Modifier.size(23.dp), tint = tint)
		if (count > 0) Text("$count", style = Type.body.copy(fontWeight = FontWeight.SemiBold), color = AppColors.text, modifier = Modifier.padding(start = 6.dp))
	}
}

private fun clock(seconds: Double): String {
	val s = Math.round(seconds).toInt()
	return "${s / 60}:${if (s % 60 < 10) "0" else ""}${s % 60}"
}

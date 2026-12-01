package com.nelsul.albums.full.ui

import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Modifier

/**
 * The photo grows out of its tile and shrinks back into it (iOS: the zoom transition). The NavHost sits in a
 * SharedTransitionLayout; each destination provides its AnimatedVisibilityScope.
 */
@OptIn(ExperimentalSharedTransitionApi::class)
val LocalShared = compositionLocalOf<SharedTransitionScope?> { null }
val LocalNavScope = compositionLocalOf<AnimatedVisibilityScope?> { null }

/** Marks a photo as the same one on both screens, by its id. */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun Modifier.sharedMedia(id: String, enabled: Boolean = true): Modifier {
	val shared = LocalShared.current ?: return this
	val scope = LocalNavScope.current ?: return this
	if (!enabled) return this
	return with(shared) { this@sharedMedia.sharedBounds(rememberSharedContentState("media-$id"), scope) }
}

/** An album's cover, the same on the home screen and in the album. */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun Modifier.sharedCover(id: String): Modifier {
	val shared = LocalShared.current ?: return this
	val scope = LocalNavScope.current ?: return this
	return with(shared) { this@sharedCover.sharedBounds(rememberSharedContentState("cover-$id"), scope) }
}

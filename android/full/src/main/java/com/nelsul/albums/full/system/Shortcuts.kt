package com.nelsul.albums.full.system

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.net.Uri
import com.nelsul.albums.core.Album
import com.nelsul.albums.full.MainActivity
import com.nelsul.albums.full.R

/**
 * Long-pressing the app icon (and the Assistant's "open … in Albums"): the newest albums, and sending photos
 * to the one happening now. Android's version of the iOS App Shortcuts.
 */
object Shortcuts {
	fun update(ctx: Context, albums: List<Album>, current: Album?) {
		val sm = ctx.getSystemService(ShortcutManager::class.java) ?: return
		fun intent(id: String, pick: Boolean) = Intent(Intent.ACTION_VIEW, Uri.parse("albums://album/$id" + if (pick) "?pick=1" else ""), ctx, MainActivity::class.java)
		val list = buildList {
			current?.let { a ->
				add(ShortcutInfo.Builder(ctx, "send-${a.id}").setShortLabel("Enviar fotos").setLongLabel("Enviar fotos para ${a.title}")
					.setIcon(Icon.createWithResource(ctx, R.drawable.ic_shortcut_add)).setIntent(intent(a.id, true)).setRank(0).build())
			}
			albums.filter { it.id != current?.id }.take(if (current != null) 2 else 3).forEachIndexed { i, a ->
				add(ShortcutInfo.Builder(ctx, "album-${a.id}").setShortLabel(a.title.take(24)).setLongLabel("Abrir ${a.title}")
					.setIcon(Icon.createWithResource(ctx, R.drawable.ic_shortcut_album)).setIntent(intent(a.id, false)).setRank(i + 1).build())
			}
		}
		runCatching { sm.dynamicShortcuts = list.take(sm.maxShortcutCountPerActivity) }
	}
}

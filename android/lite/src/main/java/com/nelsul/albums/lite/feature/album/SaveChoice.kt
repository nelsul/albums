package com.nelsul.albums.lite.feature.album

import android.widget.Toast
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.Saver

/**
 * Before saving originals to the gallery: as new (on top, as if just taken) or with the original date (on the
 * day they were taken). The same question as iOS; the words come from [Saver.ask].
 */
@Composable
fun SaveChoice(items: List<Media>, onDismiss: () -> Unit, onSaved: () -> Unit = {}) {
	val ctx = LocalContext.current
	val q = Saver.ask(items)
	fun save(asNew: Boolean) {
		Toast.makeText(ctx, Saver.message(Saver.save(ctx, items, asNew), items.size), Toast.LENGTH_LONG).show()
		onDismiss()
		onSaved()
	}
	AlertDialog(
		onDismissRequest = onDismiss,
		title = { Text(q.title) },
		text = {
			Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
				q.note?.let { Text(it, Modifier.padding(bottom = 8.dp)) }
				Choice(q.asNew, q.asNewHint) { save(true) }
				Choice(q.original, q.originalHint) { save(false) }
			}
		},
		confirmButton = {},
		dismissButton = { TextButton(onDismiss) { Text("Cancelar") } },
	)
}

@Composable
private fun Choice(title: String, hint: String, onClick: () -> Unit) {
	Column(
		Modifier.fillMaxWidth().heightIn(min = 56.dp).clip(RoundedCornerShape(14.dp))
			.clickable(role = Role.Button, onClick = onClick).padding(horizontal = 12.dp, vertical = 10.dp),
	) {
		Text(title, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold), color = MaterialTheme.colorScheme.primary)
		Text(hint, style = MaterialTheme.typography.bodyMedium)
	}
}

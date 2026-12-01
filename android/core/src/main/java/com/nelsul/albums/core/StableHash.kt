package com.nelsul.albums.core

/**
 * The same number for the same text on every phone, Android and iOS alike (AlbumsKit has the same
 * function): djb2 with xor over the UTF-8 bytes, in 32 bits. Picks a person's avatar color.
 */
fun stableHash(s: String): Int {
	var h = 5381L
	for (b in s.encodeToByteArray()) h = ((h * 33) xor (b.toLong() and 0xFF)) and 0xFFFFFFFFL
	return (h % 1_000_003).toInt()
}

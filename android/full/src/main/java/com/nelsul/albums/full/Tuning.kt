package com.nelsul.albums.full

import android.app.ActivityManager
import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.disk.DiskCache
import coil3.disk.directory
import coil3.memory.MemoryCache
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade
import com.nelsul.albums.core.Http

/**
 * How heavy the app lets itself be on this phone (Perfil › Desempenho), the same as iOS's `Tuning`. A
 * cheap Android 11 phone has 2 or 3 GB of memory and the newest ones 12 or more: what the app decodes,
 * keeps in memory and blurs follows the phone, and the person changes each piece. Read from here
 * everywhere, never a number written in a screen. Compose state: screens that read it follow it.
 */
object Tuning {
	/** Three steps of the same thing: how sharp, how much in memory. */
	enum class Level { Low, Medium, High }

	/** The three choices at the top of the screen: each sets the pieces below it. */
	enum class Preset(val quality: Level, val memory: Level, val effects: Boolean) {
		Light(Level.Low, Level.Low, false), Balanced(Level.Medium, Level.Medium, true), Full(Level.High, Level.High, true)
	}

	private lateinit var app: Context
	private lateinit var prefs: SharedPreferences

	/** Little memory (under 4.5 GB, or what Android itself calls a low-RAM phone): the app starts light there. */
	var modest = false
		private set
	val standard get() = if (modest) Preset.Light else Preset.Full

	private var qualityState by mutableStateOf(Level.High)
	private var memoryState by mutableStateOf(Level.High)
	private var effectsState by mutableStateOf(true)
	private var autoplayState by mutableStateOf(true)
	private var mapsState by mutableStateOf(true)

	/** How sharp photos are decoded full screen and in the home's feed. */
	var quality: Level
		get() = qualityState
		set(v) { qualityState = v; prefs.edit().putString("quality", v.name).apply() }

	/** How many decoded pictures stay in memory, and how many download at once. */
	var memory: Level
		get() = memoryState
		set(v) {
			val changed = v != memoryState
			memoryState = v
			prefs.edit().putString("memory", v.name).apply()
			if (changed) applyImages()
		}

	/** The live blur behind the home screen and full-screen photos (Android 12+) and the cover's parallax. */
	var effects: Boolean
		get() = effectsState
		set(v) { effectsState = v; prefs.edit().putBoolean("effects", v).apply() }

	/** Videos start by themselves full screen; off, with a tap. */
	var autoplay: Boolean
		get() = autoplayState
		set(v) { autoplayState = v; prefs.edit().putBoolean("autoplay", v).apply() }

	/** The photo map, the Roteiro's map and "Ver no mapa". */
	var maps: Boolean
		get() = mapsState
		set(v) { mapsState = v; prefs.edit().putBoolean("maps", v).apply() }

	fun init(context: Context) {
		app = context.applicationContext
		prefs = app.getSharedPreferences("tuning", 0)
		val am = app.getSystemService(ActivityManager::class.java)
		val total = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }.totalMem
		modest = am.isLowRamDevice || total < 4_500_000_000L
		val start = standard
		qualityState = prefs.getString("quality", null)?.let { n -> Level.entries.firstOrNull { it.name == n } } ?: start.quality
		memoryState = prefs.getString("memory", null)?.let { n -> Level.entries.firstOrNull { it.name == n } } ?: start.memory
		effectsState = if (prefs.contains("effects")) prefs.getBoolean("effects", true) else start.effects
		autoplayState = prefs.getBoolean("autoplay", true)
		mapsState = prefs.getBoolean("maps", true)
		Http.client.dispatcher.maxRequestsPerHost = picturesAtATime
	}

	/** The preset the pieces add up to, if any. */
	val preset: Preset? get() = Preset.entries.firstOrNull { it.quality == quality && it.memory == memory && it.effects == effects }

	fun use(p: Preset) {
		quality = p.quality
		memory = p.memory
		effects = p.effects
	}

	/** What this phone starts with. */
	fun reset() {
		use(standard)
		autoplay = true
		maps = true
	}

	// What the pieces mean

	/**
	 * The longest side, in pixels, a full-screen photo is decoded at: never more than the screen shows
	 * (the display version is 1600 px at most).
	 */
	fun photoPx(context: Context): Int {
		val screen = context.resources.displayMetrics.let { maxOf(it.widthPixels, it.heightPixels) }
		return when (quality) {
			Level.Low -> minOf(screen, 1000)
			Level.Medium -> minOf(screen, 1600)
			Level.High -> screen
		}
	}

	/** The same for a photo in the home's feed (as wide as the screen, not as tall). */
	val feedPx: Int
		get() = when (quality) {
			Level.Low -> 750
			Level.Medium -> 1100
			Level.High -> 1400
		}

	/** The share of the app's memory that decoded pictures may take. */
	private val memoryShare: Double
		get() = when (memory) {
			Level.Low -> 0.10
			Level.Medium -> 0.18
			Level.High -> 0.25
		}

	/** How many pictures download at once (and how many connections the bucket gets). */
	val picturesAtATime: Int
		get() = when (memory) {
			Level.Low -> 6
			Level.Medium -> 10
			Level.High -> 16
		}

	/**
	 * The picture loader for the memory chosen. Photos come from presigned URLs that change once a day
	 * while the file's path never does, so the caches are keyed by the path (see `mediaKey`).
	 */
	fun imageLoader(context: Context): ImageLoader = ImageLoader.Builder(context)
		// Pictures kept on this phone are found first, and what's downloaded moves in (`KeptPhotos`).
		.components { add(KeptInterceptor()); add(OkHttpNetworkFetcherFactory(callFactory = { Http.client })) }
		.memoryCache { MemoryCache.Builder().maxSizePercent(context, memoryShare).build() }
		.diskCache { DiskCache.Builder().directory(context.cacheDir.resolve("images")).maxSizeBytes(600L * 1024 * 1024).build() }
		.crossfade(true)
		.build()

	/** The choice of memory changed: a new loader with it (the disk cache is the same folder). */
	private fun applyImages() {
		Http.client.dispatcher.maxRequestsPerHost = picturesAtATime
		SingletonImageLoader.setUnsafe(imageLoader(app))
	}
}

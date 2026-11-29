package com.motoodo.app

import android.content.Context
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.LinkedHashMap
import java.util.zip.GZIPInputStream
import kotlin.math.PI
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

data class WidgetSlippyTileKey(
    val z: Int,
    val x: Int,
    val y: Int
) {
    val cacheKey: String get() = "${z}_${x}_${y}"
}

/**
 * Geometri vektor satu tile OpenFreeMap dalam koordinat lokal [0f..1f].
 * Setiap FloatArray menyimpan pasangan berurutan [x0, y0, x1, y1, ...] tanpa boxing objek.
 */
class DecodedWidgetVectorTile(
    val waterRings: List<FloatArray>,
    val waterwayLines: List<FloatArray>,
    val parkRings: List<FloatArray>,
    val buildingRings: List<FloatArray>,
    val minorRoads: List<FloatArray>,
    val majorRoads: List<FloatArray>,
    val highwayRoads: List<FloatArray>
) {
    val isEmpty: Boolean
        get() = waterRings.isEmpty() &&
            waterwayLines.isEmpty() &&
            parkRings.isEmpty() &&
            buildingRings.isEmpty() &&
            minorRoads.isEmpty() &&
            majorRoads.isEmpty() &&
            highwayRoads.isEmpty()
}

data class PositionedWidgetTile(
    val key: WidgetSlippyTileKey,
    val tile: DecodedWidgetVectorTile,
    val screenLeft: Float,
    val screenTop: Float,
    val screenSize: Float
)

data class WidgetMapViewport(
    val widthPx: Int,
    val heightPx: Int,
    val centerNormX: Double,
    val centerNormY: Double,
    val viewZoom: Double
) {
    val worldPx: Double = 256.0 * 2.0.pow(viewZoom)

    fun normToScreenX(normX: Double): Float {
        return (widthPx * 0.5 + (normX - centerNormX) * worldPx).toFloat()
    }

    fun normToScreenY(normY: Double): Float {
        return (heightPx * 0.5 + (normY - centerNormY) * worldPx).toFloat()
    }

    fun lonLatToScreen(lon: Double, lat: Double): Pair<Float, Float> {
        val nx = WidgetVectorTileManager.lonToNormX(lon)
        val ny = WidgetVectorTileManager.latToNormY(lat)
        return Pair(normToScreenX(nx), normToScreenY(ny))
    }
}

/**
 * Pengelola & Decoder Vector Tile OpenFreeMap (.pbf) khusus Android Home Screen Widget:
 * - Zero API Key (OpenFreeMap Planet Vector Tiles).
 * - Disk cache (TTL 14 hari, maks 64 file) + LRU memory cache (maks 24 tile) sehingga hemat baterai & kuota.
 * - Maksimal 4 tile per render dengan timeout jaringan pendek agar aman di dalam goAsync() AppWidgetProvider.
 */
object WidgetVectorTileManager {
    private const val TILEJSON_URL = "https://tiles.openfreemap.org/planet"
    private const val FALLBACK_TEMPLATE = "https://tiles.openfreemap.org/planet/{z}/{x}/{y}.pbf"
    private const val USER_AGENT = "MOTO-ODO/2.3 (com.motoodo.app; AndroidWidgetMap)"
    private const val PREF_TILE_TEMPLATE = "widgetOfmTileTemplate"
    private const val PREF_TILE_TEMPLATE_TS = "widgetOfmTileTemplateTs"
    private const val TEMPLATE_TTL_MS = 12L * 60L * 60L * 1000L // 12 jam
    private const val DISK_TILE_TTL_MS = 14L * 24L * 60L * 60L * 1000L // 14 hari
    private const val MAX_MEMORY_TILES = 24
    private const val MAX_DISK_FILES = 64

    private const val DEFAULT_LON = 106.827153
    private const val DEFAULT_LAT = -6.175392

    private val memoryLock = Any()
    private val memoryCache = object : LinkedHashMap<String, DecodedWidgetVectorTile>(32, 0.75f, true) {
        override fun removeEldestEntry(
            eldest: MutableMap.MutableEntry<String, DecodedWidgetVectorTile>?
        ): Boolean = size > MAX_MEMORY_TILES
    }

    @Volatile
    private var cachedTemplate: String? = null
    @Volatile
    private var cachedTemplateAtMs: Long = 0L

    fun lonToNormX(lon: Double): Double {
        return ((lon + 180.0) / 360.0).coerceIn(0.0, 1.0)
    }

    fun latToNormY(lat: Double): Double {
        val clamped = lat.coerceIn(-85.05112878, 85.05112878)
        val rad = Math.toRadians(clamped)
        val sinLat = sin(rad)
        val y = 0.5 - ln((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * PI)
        return y.coerceIn(0.0, 1.0)
    }

    /**
     * Menghitung viewport Web Mercator North-Up untuk peta widget:
     * - Saat sesi Auto Track ON & belum bergerak jauh (< 90m / < 2 titik): fokus jalan dekat Z15.8 di posisi GPS motor.
     * - Saat sesi Auto Track ON & rute memanjang: auto-fit rute aktif + posisi GPS motor terkini (atau fokus ke posisi motor bila user menekan Zoom +).
     * - Saat sesi Auto Track OFF: auto-fit seluruh garis rute sesi Auto Track terakhir yang sudah selesai.
     */
    fun computeViewport(
        widthPx: Int,
        heightPx: Int,
        route: List<Pair<Double, Double>>,
        liveLon: Double?,
        liveLat: Double?,
        isSessionActive: Boolean,
        zoomBias: Int
    ): WidgetMapViewport {
        val safeW = max(120, widthPx)
        val safeH = max(96, heightPx)

        val focusPts = ArrayList<Pair<Double, Double>>(route.size + 1)
        focusPts.addAll(route)
        if (isSessionActive &&
            liveLon != null && liveLat != null &&
            liveLon.isFinite() && liveLat.isFinite() &&
            liveLon in -180.0..180.0 && liveLat in -90.0..90.0
        ) {
            val last = focusPts.lastOrNull()
            if (last == null || last.first != liveLon || last.second != liveLat) {
                focusPts.add(Pair(liveLon, liveLat))
            }
        }

        val anchorLon = when {
            isSessionActive && liveLon != null && liveLon.isFinite() -> liveLon
            focusPts.isNotEmpty() -> focusPts.last().first
            liveLon != null && liveLon.isFinite() -> liveLon
            else -> DEFAULT_LON
        }
        val anchorLat = when {
            isSessionActive && liveLat != null && liveLat.isFinite() -> liveLat
            focusPts.isNotEmpty() -> focusPts.last().second
            liveLat != null && liveLat.isFinite() -> liveLat
            else -> DEFAULT_LAT
        }

        var centerNormX = lonToNormX(anchorLon)
        var centerNormY = latToNormY(anchorLat)
        var baseZoom = if (isSessionActive) 15.8 else 15.3

        if (focusPts.size >= 2) {
            var minX = Double.POSITIVE_INFINITY
            var maxX = Double.NEGATIVE_INFINITY
            var minY = Double.POSITIVE_INFINITY
            var maxY = Double.NEGATIVE_INFINITY
            for ((lon, lat) in focusPts) {
                val nx = lonToNormX(lon)
                val ny = latToNormY(lat)
                if (nx < minX) minX = nx
                if (nx > maxX) maxX = nx
                if (ny < minY) minY = ny
                if (ny > maxY) maxY = ny
            }
            val spanX = maxX - minX
            val spanY = maxY - minY
            val maxSpan = max(spanX, spanY)

            // 2.2e-6 dalam Web Mercator setara ~88 meter di ekuator
            val minMeaningfulSpan = if (isSessionActive) 2.2e-6 else 1.4e-6
            if (maxSpan >= minMeaningfulSpan) {
                centerNormX = (minX + maxX) * 0.5
                centerNormY = (minY + maxY) * 0.5
                val availW = safeW * 0.72
                val availH = safeH * 0.66
                val effSpanX = max(spanX, 1.2e-6)
                val effSpanY = max(spanY, 1.2e-6)
                val worldSizePx = min(availW / effSpanX, availH / effSpanY)
                val minZ = if (isSessionActive) 10.5 else 9.5
                val maxZ = if (isSessionActive) 15.9 else 15.8
                baseZoom = (ln(worldSizePx / 256.0) / ln(2.0)).coerceIn(minZ, maxZ)
            }
        }

        val clampedBias = zoomBias.coerceIn(-4, 4)
        val viewZoom = (baseZoom + clampedBias * 0.65).coerceIn(8.5, 17.0)

        // Bila Auto Track ON dan pengguna menekan tombol '+' (zoom in), geser titik tengah mendekati posisi GPS motor terkini
        if (isSessionActive && clampedBias > 0 && focusPts.isNotEmpty()) {
            val liveNx = lonToNormX(anchorLon)
            val liveNy = latToNormY(anchorLat)
            val blend = (clampedBias * 0.25).coerceIn(0.0, 0.85)
            centerNormX = centerNormX * (1.0 - blend) + liveNx * blend
            centerNormY = centerNormY * (1.0 - blend) + liveNy * blend
        }

        return WidgetMapViewport(
            widthPx = safeW,
            heightPx = safeH,
            centerNormX = centerNormX,
            centerNormY = centerNormY,
            viewZoom = viewZoom
        )
    }

    /**
     * Memuat maksimal 4 tile vektor OpenFreeMap yang menutupi viewport saat ini.
     * Aman dipanggil dari background thread; bila offline & belum ter-cache, mengembalikan list kosong tanpa throw.
     */
    fun loadTilesForViewport(
        context: Context,
        viewport: WidgetMapViewport,
        allowNetwork: Boolean = true
    ): List<PositionedWidgetTile> {
        val halfSpanX = (viewport.widthPx * 0.52) / viewport.worldPx
        val halfSpanY = (viewport.heightPx * 0.52) / viewport.worldPx
        val leftX = (viewport.centerNormX - halfSpanX).coerceIn(0.0, 0.999999)
        val rightX = (viewport.centerNormX + halfSpanX).coerceIn(0.0, 0.999999)
        val topY = (viewport.centerNormY - halfSpanY).coerceIn(0.0, 0.999999)
        val bottomY = (viewport.centerNormY + halfSpanY).coerceIn(0.0, 0.999999)

        var tileZ = floor(viewport.viewZoom).toInt().coerceIn(8, 14)
        var tx0: Int
        var tx1: Int
        var ty0: Int
        var ty1: Int

        while (true) {
            val n = 1 shl tileZ
            tx0 = floor(leftX * n).toInt().coerceIn(0, n - 1)
            tx1 = floor(rightX * n).toInt().coerceIn(0, n - 1)
            ty0 = floor(topY * n).toInt().coerceIn(0, n - 1)
            ty1 = floor(bottomY * n).toInt().coerceIn(0, n - 1)
            val count = (tx1 - tx0 + 1) * (ty1 - ty0 + 1)
            if (count <= 4 || tileZ <= 8) break
            tileZ -= 1
        }

        val n = 1 shl tileZ
        val tileNormSpan = 1.0 / n.toDouble()
        val tileScreenSize = (tileNormSpan * viewport.worldPx).toFloat()
        val out = ArrayList<PositionedWidgetTile>(4)

        for (ty in ty0..ty1) {
            for (tx in tx0..tx1) {
                if (out.size >= 4) break
                val key = WidgetSlippyTileKey(tileZ, tx, ty)
                val decoded = getOrFetchTile(context, key, allowNetwork) ?: continue
                if (!decoded.isEmpty) {
                    val originX = tx.toDouble() * tileNormSpan
                    val originY = ty.toDouble() * tileNormSpan
                    out.add(
                        PositionedWidgetTile(
                            key = key,
                            tile = decoded,
                            screenLeft = viewport.normToScreenX(originX),
                            screenTop = viewport.normToScreenY(originY),
                            screenSize = tileScreenSize
                        )
                    )
                }
            }
        }
        return out
    }

    private fun getOrFetchTile(
        context: Context,
        key: WidgetSlippyTileKey,
        allowNetwork: Boolean
    ): DecodedWidgetVectorTile? {
        synchronized(memoryLock) {
            memoryCache[key.cacheKey]?.let { return it }
        }

        val cacheDir = File(context.cacheDir, "ofm_widget_mvt").apply {
            if (!exists()) mkdirs()
        }
        val diskFile = File(cacheDir, "ofm_${key.cacheKey}.pbf")
        val nowMs = System.currentTimeMillis()

        var rawBytes: ByteArray? = null
        if (diskFile.exists() && diskFile.length() > 16L) {
            val ageMs = nowMs - diskFile.lastModified()
            if (ageMs <= DISK_TILE_TTL_MS || !allowNetwork) {
                rawBytes = try {
                    diskFile.readBytes()
                } catch (_: Exception) {
                    null
                }
            }
        }

        if (rawBytes == null && allowNetwork) {
            rawBytes = downloadTileBytes(context, key)
            if (rawBytes != null && rawBytes.isNotEmpty()) {
                try {
                    diskFile.writeBytes(rawBytes)
                    pruneDiskCacheIfNeeded(cacheDir)
                } catch (_: Exception) {
                }
            } else if (diskFile.exists()) {
                // Fallback ke file disk yang sudah kedaluwarsa apabila sedang susah sinyal
                rawBytes = try {
                    diskFile.readBytes()
                } catch (_: Exception) {
                    null
                }
            }
        }

        if (rawBytes == null || rawBytes.isEmpty()) return null

        val uncompressed = try {
            decompressIfGzip(rawBytes)
        } catch (_: Exception) {
            return null
        }

        val decoded = try {
            WidgetMvtDecoder.decode(uncompressed, includeBuildings = key.z >= 14)
        } catch (_: Exception) {
            null
        } ?: return null

        synchronized(memoryLock) {
            memoryCache[key.cacheKey] = decoded
        }
        return decoded
    }

    private fun resolveTileUrlTemplate(context: Context): String {
        val nowMs = System.currentTimeMillis()
        val mem = cachedTemplate
        if (mem != null && nowMs - cachedTemplateAtMs < TEMPLATE_TTL_MS) {
            return mem
        }

        val prefs = context.getSharedPreferences(OdoWidgetUpdater.PREFS_NAME, Context.MODE_PRIVATE)
        val storedTpl = prefs.getString(PREF_TILE_TEMPLATE, null)
        val storedTs = prefs.getLong(PREF_TILE_TEMPLATE_TS, 0L)
        if (!storedTpl.isNullOrBlank() && nowMs - storedTs < TEMPLATE_TTL_MS) {
            cachedTemplate = storedTpl
            cachedTemplateAtMs = storedTs
            return storedTpl
        }

        var conn: HttpURLConnection? = null
        try {
            conn = (URL(TILEJSON_URL).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 3000
                readTimeout = 3500
                setRequestProperty("User-Agent", USER_AGENT)
                setRequestProperty("Accept-Encoding", "gzip")
            }
            if (conn.responseCode == HttpURLConnection.HTTP_OK) {
                val raw = readStreamBytes(conn)
                val body = String(decompressIfGzip(raw), Charsets.UTF_8)
                val json = JSONObject(body)
                val tilesArr = json.optJSONArray("tiles")
                if (tilesArr != null && tilesArr.length() > 0) {
                    val first = tilesArr.optString(0, "")
                    if (first.contains("{z}") && first.contains("{x}") && first.contains("{y}")) {
                        cachedTemplate = first
                        cachedTemplateAtMs = nowMs
                        prefs.edit()
                            .putString(PREF_TILE_TEMPLATE, first)
                            .putLong(PREF_TILE_TEMPLATE_TS, nowMs)
                            .apply()
                        return first
                    }
                }
            }
        } catch (_: Exception) {
        } finally {
            conn?.disconnect()
        }

        if (!storedTpl.isNullOrBlank()) {
            cachedTemplate = storedTpl
            cachedTemplateAtMs = nowMs
            return storedTpl
        }
        return FALLBACK_TEMPLATE
    }

    private fun downloadTileBytes(
        context: Context,
        key: WidgetSlippyTileKey
    ): ByteArray? {
        val tpl = resolveTileUrlTemplate(context)
        val urlStr = tpl
            .replace("{z}", key.z.toString())
            .replace("{x}", key.x.toString())
            .replace("{y}", key.y.toString())

        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 3200
                readTimeout = 4000
                setRequestProperty("User-Agent", USER_AGENT)
                setRequestProperty("Accept-Encoding", "gzip")
            }
            if (conn.responseCode == HttpURLConnection.HTTP_OK) {
                readStreamBytes(conn)
            } else {
                null
            }
        } catch (_: Exception) {
            null
        } finally {
            conn?.disconnect()
        }
    }

    private fun readStreamBytes(conn: HttpURLConnection): ByteArray {
        val encoding = conn.contentEncoding?.lowercase() ?: ""
        val rawInput = conn.inputStream
        val stream = if (encoding.contains("gzip")) GZIPInputStream(rawInput) else rawInput
        stream.use { input ->
            val out = ByteArrayOutputStream(32 * 1024)
            val buf = ByteArray(8 * 1024)
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                out.write(buf, 0, n)
                if (out.size() > 2 * 1024 * 1024) break // pengaman batas memori 2MB/tile
            }
            return out.toByteArray()
        }
    }

    private fun decompressIfGzip(bytes: ByteArray): ByteArray {
        if (bytes.size >= 2 &&
            (bytes[0].toInt() and 0xFF) == 0x1F &&
            (bytes[1].toInt() and 0xFF) == 0x8B
        ) {
            GZIPInputStream(ByteArrayInputStream(bytes)).use { gis ->
                val out = ByteArrayOutputStream(bytes.size * 2)
                val buf = ByteArray(8 * 1024)
                while (true) {
                    val n = gis.read(buf)
                    if (n <= 0) break
                    out.write(buf, 0, n)
                    if (out.size() > 3 * 1024 * 1024) break
                }
                return out.toByteArray()
            }
        }
        return bytes
    }

    private fun pruneDiskCacheIfNeeded(dir: File) {
        val files = dir.listFiles() ?: return
        if (files.size <= MAX_DISK_FILES) return
        val sorted = files.sortedBy { it.lastModified() }
        val toDelete = sorted.size - MAX_DISK_FILES
        for (i in 0 until toDelete) {
            try {
                sorted[i].delete()
            } catch (_: Exception) {
            }
        }
    }
}

/**
 * Decoder Protobuf biner ringan untuk Mapbox Vector Tile (MVT v2.1 / OpenMapTiles).
 * Hanya mendekode layer geografis jalan, air, taman, dan gedung tanpa satu pun layer teks/POI.
 */
private object WidgetMvtDecoder {
    private val ALLOWED_LAYERS = setOf(
        "water",
        "waterway",
        "park",
        "landuse",
        "landcover",
        "building",
        "transportation"
    )

    private val GREEN_CLASSES = setOf(
        "park",
        "grass",
        "wood",
        "forest",
        "recreation_ground",
        "cemetery",
        "pitch"
    )

    private val EXCLUDED_TRANSPORT_CLASSES = setOf(
        "ferry",
        "path",
        "footway",
        "steps",
        "corridor",
        "bridleway",
        "rail",
        "transit",
        "aerialway"
    )

    fun decode(bytes: ByteArray, includeBuildings: Boolean): DecodedWidgetVectorTile {
        val waterRings = ArrayList<FloatArray>()
        val waterwayLines = ArrayList<FloatArray>()
        val parkRings = ArrayList<FloatArray>()
        val buildingRings = ArrayList<FloatArray>()
        val minorRoads = ArrayList<FloatArray>()
        val majorRoads = ArrayList<FloatArray>()
        val highwayRoads = ArrayList<FloatArray>()

        val root = MvtProtoCursor(bytes, 0, bytes.size)
        while (!root.isAtEnd) {
            val tag = root.readVarintInt()
            val fieldNum = tag ushr 3
            val wireType = tag and 0x07
            if (fieldNum == 3 && wireType == 2) {
                val len = root.readVarintInt()
                val end = min(root.limit, root.pos + len)
                if (len > 0) {
                    decodeLayer(
                        MvtProtoCursor(bytes, root.pos, end),
                        includeBuildings = includeBuildings,
                        waterRings = waterRings,
                        waterwayLines = waterwayLines,
                        parkRings = parkRings,
                        buildingRings = buildingRings,
                        minorRoads = minorRoads,
                        majorRoads = majorRoads,
                        highwayRoads = highwayRoads
                    )
                }
                root.pos = end
            } else {
                root.skipField(wireType)
            }
        }

        return DecodedWidgetVectorTile(
            waterRings = waterRings,
            waterwayLines = waterwayLines,
            parkRings = parkRings,
            buildingRings = buildingRings,
            minorRoads = minorRoads,
            majorRoads = majorRoads,
            highwayRoads = highwayRoads
        )
    }

    private fun decodeLayer(
        r: MvtProtoCursor,
        includeBuildings: Boolean,
        waterRings: MutableList<FloatArray>,
        waterwayLines: MutableList<FloatArray>,
        parkRings: MutableList<FloatArray>,
        buildingRings: MutableList<FloatArray>,
        minorRoads: MutableList<FloatArray>,
        majorRoads: MutableList<FloatArray>,
        highwayRoads: MutableList<FloatArray>
    ) {
        var layerName = ""
        var extent = 4096
        var featStarts = IntArray(64)
        var featEnds = IntArray(64)
        var featCount = 0
        val keys = ArrayList<String>()
        val values = ArrayList<Any?>()

        while (!r.isAtEnd) {
            val tag = r.readVarintInt()
            val fieldNum = tag ushr 3
            val wireType = tag and 0x07
            when {
                fieldNum == 1 && wireType == 2 -> {
                    layerName = r.readString()
                    if (layerName !in ALLOWED_LAYERS || (layerName == "building" && !includeBuildings)) {
                        return // Early-exit instan tanpa menyentuh ratusan KB POI / label teks!
                    }
                }
                fieldNum == 2 && wireType == 2 -> {
                    val len = r.readVarintInt()
                    val end = min(r.limit, r.pos + len)
                    if (featCount == featStarts.size) {
                        featStarts = featStarts.copyOf(featStarts.size * 2)
                        featEnds = featEnds.copyOf(featEnds.size * 2)
                    }
                    featStarts[featCount] = r.pos
                    featEnds[featCount] = end
                    featCount++
                    r.pos = end
                }
                fieldNum == 3 && wireType == 2 -> {
                    keys.add(r.readString())
                }
                fieldNum == 4 && wireType == 2 -> {
                    val len = r.readVarintInt()
                    val end = min(r.limit, r.pos + len)
                    values.add(decodeValue(MvtProtoCursor(r.bytes, r.pos, end)))
                    r.pos = end
                }
                fieldNum == 5 && wireType == 0 -> {
                    extent = r.readVarintInt()
                }
                else -> r.skipField(wireType)
            }
        }

        if (layerName !in ALLOWED_LAYERS || (layerName == "building" && !includeBuildings)) return
        if (extent <= 0) extent = 4096
        val invExtent = 1f / extent.toFloat()

        var classKeyIdx = -1
        for (i in keys.indices) {
            if (keys[i] == "class") {
                classKeyIdx = i
                break
            }
        }

        val maxFeaturesToDecode = if (layerName == "building") min(featCount, 320) else featCount
        for (idx in 0 until maxFeaturesToDecode) {
            decodeFeature(
                MvtProtoCursor(r.bytes, featStarts[idx], featEnds[idx]),
                layerName = layerName,
                invExtent = invExtent,
                classKeyIdx = classKeyIdx,
                values = values,
                waterRings = waterRings,
                waterwayLines = waterwayLines,
                parkRings = parkRings,
                buildingRings = buildingRings,
                minorRoads = minorRoads,
                majorRoads = majorRoads,
                highwayRoads = highwayRoads
            )
        }
    }

    private fun decodeValue(r: MvtProtoCursor): Any? {
        var result: Any? = null
        while (!r.isAtEnd) {
            val tag = r.readVarintInt()
            val fieldNum = tag ushr 3
            val wireType = tag and 0x07
            when {
                fieldNum == 1 && wireType == 2 -> result = r.readString()
                fieldNum == 2 && wireType == 5 -> result = r.readFloat32()
                fieldNum == 3 && wireType == 1 -> result = r.readFloat64()
                (fieldNum == 4 || fieldNum == 5) && wireType == 0 -> result = r.readVarintLong()
                fieldNum == 6 && wireType == 0 -> {
                    val v = r.readVarintLong()
                    result = (v ushr 1) xor -(v and 1L)
                }
                fieldNum == 7 && wireType == 0 -> result = (r.readVarintLong() != 0L)
                else -> r.skipField(wireType)
            }
        }
        return result
    }

    private fun decodeFeature(
        r: MvtProtoCursor,
        layerName: String,
        invExtent: Float,
        classKeyIdx: Int,
        values: List<Any?>,
        waterRings: MutableList<FloatArray>,
        waterwayLines: MutableList<FloatArray>,
        parkRings: MutableList<FloatArray>,
        buildingRings: MutableList<FloatArray>,
        minorRoads: MutableList<FloatArray>,
        majorRoads: MutableList<FloatArray>,
        highwayRoads: MutableList<FloatArray>
    ) {
        var geomType = 0
        var tagsStart = -1
        var tagsEnd = -1
        var geomStart = -1
        var geomEnd = -1

        while (!r.isAtEnd) {
            val tag = r.readVarintInt()
            val fieldNum = tag ushr 3
            val wireType = tag and 0x07
            when {
                fieldNum == 2 && wireType == 2 -> {
                    val len = r.readVarintInt()
                    tagsStart = r.pos
                    tagsEnd = min(r.limit, r.pos + len)
                    r.pos = tagsEnd
                }
                fieldNum == 3 && wireType == 0 -> {
                    geomType = r.readVarintInt()
                }
                fieldNum == 4 && wireType == 2 -> {
                    val len = r.readVarintInt()
                    geomStart = r.pos
                    geomEnd = min(r.limit, r.pos + len)
                    r.pos = geomEnd
                }
                else -> r.skipField(wireType)
            }
        }

        // geomType: 2 = LineString, 3 = Polygon
        if (geomStart < 0 || geomEnd <= geomStart || (geomType != 2 && geomType != 3)) return

        var classTag = ""
        if (classKeyIdx >= 0 && tagsStart >= 0 && tagsEnd > tagsStart) {
            val tc = MvtProtoCursor(r.bytes, tagsStart, tagsEnd)
            while (!tc.isAtEnd) {
                val kIdx = tc.readVarintInt()
                if (tc.isAtEnd) break
                val vIdx = tc.readVarintInt()
                if (kIdx == classKeyIdx && vIdx in values.indices) {
                    val v = values[vIdx]
                    if (v is String) classTag = v
                    break
                }
            }
        }

        when {
            layerName == "water" && geomType == 3 -> {
                decodeGeometry(r.bytes, geomStart, geomEnd, invExtent, closeRing = true, out = waterRings)
            }
            layerName == "waterway" && geomType == 2 -> {
                decodeGeometry(r.bytes, geomStart, geomEnd, invExtent, closeRing = false, out = waterwayLines)
            }
            (layerName == "park" || layerName == "landuse" || layerName == "landcover") && geomType == 3 -> {
                if (layerName == "park" || classTag in GREEN_CLASSES) {
                    decodeGeometry(r.bytes, geomStart, geomEnd, invExtent, closeRing = true, out = parkRings)
                }
            }
            layerName == "building" && geomType == 3 -> {
                decodeGeometry(r.bytes, geomStart, geomEnd, invExtent, closeRing = true, out = buildingRings)
            }
            layerName == "transportation" && geomType == 2 -> {
                if (classTag in EXCLUDED_TRANSPORT_CLASSES) return
                val targetList = when (classTag) {
                    "motorway", "trunk", "primary" -> highwayRoads
                    "secondary", "tertiary" -> majorRoads
                    else -> minorRoads
                }
                decodeGeometry(r.bytes, geomStart, geomEnd, invExtent, closeRing = false, out = targetList)
            }
        }
    }

    private fun decodeGeometry(
        bytes: ByteArray,
        start: Int,
        end: Int,
        invExtent: Float,
        closeRing: Boolean,
        out: MutableList<FloatArray>
    ) {
        val c = MvtProtoCursor(bytes, start, end)
        var coords = FloatArray(32)
        var coordLen = 0
        var cursorX = 0
        var cursorY = 0

        fun pushPoint(px: Float, py: Float) {
            if (coordLen + 2 > coords.size) {
                coords = coords.copyOf(coords.size * 2)
            }
            coords[coordLen++] = px
            coords[coordLen++] = py
        }

        fun flushCurrent() {
            val minFloats = if (closeRing) 6 else 4
            if (coordLen >= minFloats) {
                out.add(coords.copyOf(coordLen))
            }
            coordLen = 0
        }

        while (!c.isAtEnd) {
            val cmdHeader = c.readVarintInt()
            val cmdId = cmdHeader and 0x07
            val cmdCount = cmdHeader ushr 3
            when (cmdId) {
                1 -> {
                    for (i in 0 until cmdCount) {
                        if (c.isAtEnd) break
                        flushCurrent()
                        val dx = zigZag32(c.readVarintInt())
                        if (c.isAtEnd) break
                        val dy = zigZag32(c.readVarintInt())
                        cursorX += dx
                        cursorY += dy
                        pushPoint(cursorX * invExtent, cursorY * invExtent)
                    }
                }
                2 -> {
                    for (i in 0 until cmdCount) {
                        if (c.isAtEnd) break
                        val dx = zigZag32(c.readVarintInt())
                        if (c.isAtEnd) break
                        val dy = zigZag32(c.readVarintInt())
                        cursorX += dx
                        cursorY += dy
                        pushPoint(cursorX * invExtent, cursorY * invExtent)
                    }
                }
                7 -> {
                    if (closeRing && coordLen >= 6) {
                        pushPoint(coords[0], coords[1])
                        flushCurrent()
                    }
                }
                else -> break
            }
        }
        flushCurrent()
    }

    private fun zigZag32(n: Int): Int = (n ushr 1) xor -(n and 1)
}

private class MvtProtoCursor(
    val bytes: ByteArray,
    var pos: Int,
    val limit: Int
) {
    val isAtEnd: Boolean get() = pos >= limit

    fun readVarintLong(): Long {
        var result = 0L
        var shift = 0
        while (pos < limit) {
            val b = bytes[pos++].toInt()
            result = result or ((b and 0x7F).toLong() shl shift)
            if ((b and 0x80) == 0) return result
            shift += 7
            if (shift > 63) break
        }
        return result
    }

    fun readVarintInt(): Int = readVarintLong().toInt()

    fun readString(): String {
        val len = readVarintInt()
        if (len <= 0) return ""
        val end = min(limit, pos + len)
        val s = String(bytes, pos, end - pos, Charsets.UTF_8)
        pos = end
        return s
    }

    fun readFloat32(): Float {
        if (pos + 4 > limit) {
            pos = limit
            return 0f
        }
        val f = ByteBuffer.wrap(bytes, pos, 4).order(ByteOrder.LITTLE_ENDIAN).float
        pos += 4
        return f
    }

    fun readFloat64(): Double {
        if (pos + 8 > limit) {
            pos = limit
            return 0.0
        }
        val d = ByteBuffer.wrap(bytes, pos, 8).order(ByteOrder.LITTLE_ENDIAN).double
        pos += 8
        return d
    }

    fun skipField(wireType: Int) {
        when (wireType) {
            0 -> readVarintLong()
            1 -> pos = min(limit, pos + 8)
            2 -> {
                val len = readVarintInt().coerceAtLeast(0)
                pos = min(limit, pos + len)
            }
            5 -> pos = min(limit, pos + 4)
            else -> pos = limit
        }
    }
}

package com.newlooks.hairbeard.customar.render

/** Reads the `fit` map that Dart sends with `loadModel` (from assets/models/3d/fit.json). Pure, unit-tested. */
internal object FitProfileCodec {
    /** Returns null when [map] is null or not usable, so a bad profile can never reach the renderer half-parsed. */
    fun fromMap(map: Map<*, *>?): FitProfile? {
        if (map == null) return null
        val kind = (map["kind"] as? String)?.lowercase()
        if (kind != "hair" && kind != "beard") return null
        val offset = vec(map["offsetCm"], 3) ?: return null
        val scale = (map["modelScale"] as? Number)?.toFloat() ?: 1f
        if (!(scale in 0.2f..5f)) return null
        val occluders = mutableListOf<Ellipsoid>()
        val raw = map["occluders"]
        if (raw is List<*>) {
            for (o in raw) {
                val m = o as? Map<*, *> ?: return null
                val c = vec(m["centerM"], 3) ?: return null
                val r = vec(m["radiiM"], 3) ?: return null
                if (r.any { !(it > 0.001f && it < 1f) }) return null
                occluders.add(
                    Ellipsoid(
                        centerM = c,
                        radiiM = r,
                        minYM = (m["minYM"] as? Number)?.toFloat() ?: -1f,
                        scale = ((m["scale"] as? Number)?.toFloat() ?: 0.985f).coerceIn(0.5f, 1.2f),
                    ),
                )
            }
        }
        return FitProfile(
            kind = kind,
            offsetCm = offset,
            modelScale = scale,
            adaptWidth = (map["adaptWidth"] as? Boolean) ?: true,
            adaptChin = (map["adaptChin"] as? Boolean) ?: (kind == "beard"),
            chinModelYCm = (map["chinModelYCm"] as? Number)?.toFloat() ?: -11.8f,
            adaptRange = ((map["adaptRange"] as? Number)?.toFloat() ?: 0.10f).coerceIn(0f, 0.3f),
            jawMorph = (map["jawMorph"] as? String)?.takeIf { it.isNotBlank() },
            jawGain = ((map["jawGain"] as? Number)?.toFloat() ?: 1.2f).coerceIn(0f, 4f),
            occluders = occluders,
        )
    }

    private fun vec(value: Any?, n: Int): FloatArray? {
        val f = toFloatArray(value) ?: return null
        return if (f.size == n && f.all { it.isFinite() }) f else null
    }
}

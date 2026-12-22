package com.newlooks.hairbeard.customar.render

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Builds, in memory, a tiny GLB holding one ellipsoid. It is loaded through the same gltfio path as the hair and beard models
 * and then made depth-only (colour writes off) so it hides the part of a model that lies behind the head without painting
 * anything over the camera image. No texture, no file, nothing to download.
 *
 * Model space, metres: the same space as the hair/beard GLB, so the occluder shares the model's transform exactly.
 */
internal object OccluderGlb {
    private const val SEGMENTS = 40 // around
    private const val RINGS = 24 // pole to pole

    /** [minYM]: everything lower than this is flattened onto the plane y = minYM (so a skull occluder does not extend over the jaw). */
    fun build(e: Ellipsoid): ByteBuffer {
        val rx = e.radiiM[0] * e.scale
        val ry = e.radiiM[1] * e.scale
        val rz = e.radiiM[2] * e.scale
        val vertexCount = (RINGS + 1) * (SEGMENTS + 1)
        val pos = FloatArray(vertexCount * 3)
        val nrm = FloatArray(vertexCount * 3)
        val uv = FloatArray(vertexCount * 2)
        var minX = Float.MAX_VALUE; var minY = Float.MAX_VALUE; var minZ = Float.MAX_VALUE
        var maxX = -Float.MAX_VALUE; var maxY = -Float.MAX_VALUE; var maxZ = -Float.MAX_VALUE
        var v = 0
        for (r in 0..RINGS) {
            val theta = Math.PI * r / RINGS // 0 = top pole
            for (s in 0..SEGMENTS) {
                val phi = 2 * Math.PI * s / SEGMENTS
                val ux = (sin(theta) * cos(phi)).toFloat()
                val uy = cos(theta).toFloat()
                val uz = (sin(theta) * sin(phi)).toFloat()
                val x = e.centerM[0] + rx * ux
                val y = max(e.centerM[1] + ry * uy, e.minYM)
                val z = e.centerM[2] + rz * uz
                pos[v * 3] = x; pos[v * 3 + 1] = y; pos[v * 3 + 2] = z
                // Normal of an ellipsoid: gradient of the implicit function, normalised.
                val nx = ux / rx; val ny = uy / ry; val nz = uz / rz
                val len = kotlin.math.sqrt(nx * nx + ny * ny + nz * nz).coerceAtLeast(1e-9f)
                nrm[v * 3] = nx / len; nrm[v * 3 + 1] = ny / len; nrm[v * 3 + 2] = nz / len
                uv[v * 2] = s.toFloat() / SEGMENTS; uv[v * 2 + 1] = r.toFloat() / RINGS
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
                minZ = min(minZ, z); maxZ = max(maxZ, z)
                v++
            }
        }
        val indices = ShortArray(RINGS * SEGMENTS * 6)
        var i = 0
        for (r in 0 until RINGS) {
            for (s in 0 until SEGMENTS) {
                val a = r * (SEGMENTS + 1) + s
                val b = a + SEGMENTS + 1
                // Counter-clockwise seen from outside.
                indices[i++] = a.toShort(); indices[i++] = (a + 1).toShort(); indices[i++] = b.toShort()
                indices[i++] = (a + 1).toShort(); indices[i++] = (b + 1).toShort(); indices[i++] = b.toShort()
            }
        }
        val posBytes = vertexCount * 12
        val nrmBytes = vertexCount * 12
        val uvBytes = vertexCount * 8
        val idxBytes = indices.size * 2
        val idxPad = (4 - idxBytes % 4) % 4
        val binLength = posBytes + nrmBytes + uvBytes + idxBytes + idxPad
        val json = """{"asset":{"version":"2.0","generator":"newlooks-occluder"},"extensionsUsed":["KHR_materials_unlit"],"scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"mesh":0,"name":"occluder"}],"meshes":[{"primitives":[{"attributes":{"POSITION":0,"NORMAL":1,"TEXCOORD_0":2},"indices":3,"material":0}]}],"materials":[{"name":"occluder","pbrMetallicRoughness":{"baseColorFactor":[0,0,0,1],"metallicFactor":0},"alphaMode":"OPAQUE","extensions":{"KHR_materials_unlit":{}}}],"accessors":[{"bufferView":0,"componentType":5126,"count":$vertexCount,"type":"VEC3","min":[$minX,$minY,$minZ],"max":[$maxX,$maxY,$maxZ]},{"bufferView":1,"componentType":5126,"count":$vertexCount,"type":"VEC3"},{"bufferView":2,"componentType":5126,"count":$vertexCount,"type":"VEC2"},{"bufferView":3,"componentType":5123,"count":${indices.size},"type":"SCALAR"}],"bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":$posBytes,"target":34962},{"buffer":0,"byteOffset":$posBytes,"byteLength":$nrmBytes,"target":34962},{"buffer":0,"byteOffset":${posBytes + nrmBytes},"byteLength":$uvBytes,"target":34962},{"buffer":0,"byteOffset":${posBytes + nrmBytes + uvBytes},"byteLength":$idxBytes,"target":34963}],"buffers":[{"byteLength":$binLength}]}"""
        val jsonBytes = json.toByteArray(Charsets.UTF_8)
        val jsonPad = (4 - jsonBytes.size % 4) % 4
        val jsonLength = jsonBytes.size + jsonPad
        val total = 12 + 8 + jsonLength + 8 + binLength
        val out = ByteBuffer.allocateDirect(total).order(ByteOrder.LITTLE_ENDIAN)
        out.putInt(0x46546C67) // "glTF"
        out.putInt(2)
        out.putInt(total)
        out.putInt(jsonLength)
        out.putInt(0x4E4F534A) // "JSON"
        out.put(jsonBytes)
        repeat(jsonPad) { out.put(' '.code.toByte()) }
        out.putInt(binLength)
        out.putInt(0x004E4942) // "BIN\0"
        pos.forEach { out.putFloat(it) }
        nrm.forEach { out.putFloat(it) }
        uv.forEach { out.putFloat(it) }
        indices.forEach { out.putShort(it) }
        repeat(idxPad) { out.put(0) }
        out.flip()
        return out
    }
}

package com.newlooks.hairbeard.customar.render

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GlbValidatorTest {
    private fun glb(
        magic: Int = 0x46546C67,
        version: Int = 2,
        length: Int? = null,
        chunkLength: Int = 4,
        chunkType: Int = 0x4E4F534A,
        extra: Int = 0,
    ): ByteArray {
        val total = 20 + chunkLength + extra
        val b = ByteBuffer.allocate(total).order(ByteOrder.LITTLE_ENDIAN)
        b.putInt(magic).putInt(version).putInt(length ?: total)
        b.putInt(chunkLength).putInt(chunkType)
        return b.array()
    }

    @Test
    fun acceptsAWellFormedHeader() {
        val r = GlbValidator.validate(glb())
        assertTrue(r.ok)
        assertEquals(24, r.declaredLength)
    }

    @Test
    fun acceptsTrailingPadding() {
        assertTrue(GlbValidator.validate(glb(length = 24, extra = 8)).ok)
    }

    @Test
    fun rejectsEmptyAndTinyInput() {
        assertEquals(GlbValidator.Problem.TOO_SMALL, GlbValidator.validate(ByteArray(0)).problem)
        assertEquals(GlbValidator.Problem.TOO_SMALL, GlbValidator.validate(ByteArray(19)).problem)
    }

    @Test
    fun rejectsOtherFormats() {
        val png = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A) + ByteArray(40)
        assertEquals(GlbValidator.Problem.BAD_MAGIC, GlbValidator.validate(png).problem)
        assertEquals(GlbValidator.Problem.BAD_MAGIC, GlbValidator.validate("{\"asset\":{\"version\":\"2.0\"}}  padding".toByteArray()).problem)
    }

    @Test
    fun rejectsWrongVersionTruncationAndMissingJsonChunk() {
        assertEquals(GlbValidator.Problem.BAD_VERSION, GlbValidator.validate(glb(version = 1)).problem)
        assertEquals(GlbValidator.Problem.LENGTH_MISMATCH, GlbValidator.validate(glb(length = 500)).problem)
        assertEquals(GlbValidator.Problem.LENGTH_MISMATCH, GlbValidator.validate(glb(chunkLength = 1000).copyOf(40)).problem)
        assertEquals(GlbValidator.Problem.NO_JSON_CHUNK, GlbValidator.validate(glb(chunkType = 0x004E4942)).problem)
    }

    @Test
    fun errorCodesMapToChannelCodes() {
        assertEquals("model_invalid", GlbValidator.Problem.BAD_MAGIC.code)
        assertEquals("model_too_large", GlbValidator.Problem.TOO_LARGE.code)
    }

    /** The ten real models bundled for the renderer must all pass the structural check (skipped if the folder is absent). */
    @Test
    fun theTenBundledModelsAreStructurallyValid() {
        val dir = File("../../assets/models/3d")
        val files = dir.listFiles { f -> f.name.endsWith(".glb") }?.sortedBy { it.name }
        if (files == null) {
            println("assets/models/3d not found from ${File(".").canonicalPath}: skipped")
            return
        }
        assertEquals(10, files.size)
        for (f in files) {
            val r = GlbValidator.validate(f.readBytes())
            assertTrue("${f.name}: ${r.problem}", r.ok)
            assertEquals(f.name, f.length().toInt(), r.declaredLength)
        }
    }

    @Test
    fun aTruncatedRealModelIsRejected() {
        val f = File("../../assets/models/3d/classic_short.glb")
        if (!f.exists()) return
        val bytes = f.readBytes()
        assertFalse(GlbValidator.validate(bytes.copyOf(bytes.size / 2)).ok)
    }
}

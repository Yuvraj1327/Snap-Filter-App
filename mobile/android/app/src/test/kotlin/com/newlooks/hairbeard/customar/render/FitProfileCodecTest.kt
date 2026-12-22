package com.newlooks.hairbeard.customar.render

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FitProfileCodecTest {
    private fun beardMap() = mutableMapOf<String, Any?>(
        "kind" to "beard",
        "offsetCm" to listOf(0.0, 2.45, -3.9),
        "modelScale" to 1.0,
        "chinModelYCm" to -11.8,
        "jawMorph" to "jawOpen",
        "jawGain" to 1.2,
        "occluders" to listOf(
            mapOf("centerM" to listOf(0.0, -0.04, 0.012), "radiiM" to listOf(0.071, 0.078, 0.088), "minYM" to -0.062, "scale" to 0.985),
        ),
    )

    @Test
    fun readsAFullBeardProfile() {
        val p = FitProfileCodec.fromMap(beardMap())!!
        assertEquals("beard", p.kind)
        assertEquals(2.45f, p.offsetCm[1], 1e-6f)
        assertTrue("a beard follows the chin unless told otherwise", p.adaptChin)
        assertEquals("jawOpen", p.jawMorph)
        assertEquals(1, p.occluders.size)
        assertEquals(-0.062f, p.occluders[0].minYM, 1e-6f)
    }

    @Test
    fun hairDefaultsToNoChinAdaptation() {
        val p = FitProfileCodec.fromMap(mapOf("kind" to "Hair", "offsetCm" to listOf(0, 2.7, -4.2)))!!
        assertEquals("hair", p.kind)
        assertFalse(p.adaptChin)
        assertTrue(p.occluders.isEmpty())
        assertNull(p.jawMorph)
    }

    @Test
    fun rejectsAnythingUnusableInsteadOfHalfParsingIt() {
        assertNull(FitProfileCodec.fromMap(null))
        assertNull(FitProfileCodec.fromMap(emptyMap<String, Any>()))
        assertNull(FitProfileCodec.fromMap(beardMap().apply { put("kind", "hat") }))
        assertNull(FitProfileCodec.fromMap(beardMap().apply { put("offsetCm", listOf(0.0, 1.0)) }))
        assertNull(FitProfileCodec.fromMap(beardMap().apply { put("offsetCm", listOf(0.0, Double.NaN, 0.0)) }))
        assertNull(FitProfileCodec.fromMap(beardMap().apply { put("modelScale", 50.0) }))
        assertNull(FitProfileCodec.fromMap(beardMap().apply { put("occluders", listOf(mapOf("centerM" to listOf(0, 0, 0), "radiiM" to listOf(0.0, 0.1, 0.1)))) }))
        assertNull(FitProfileCodec.fromMap(beardMap().apply { put("occluders", listOf("nope")) }))
    }

    @Test
    fun clampsTheTunableRanges() {
        val p = FitProfileCodec.fromMap(beardMap().apply { put("adaptRange", 5.0); put("jawGain", 99.0) })!!
        assertEquals(0.3f, p.adaptRange, 1e-6f)
        assertEquals(4f, p.jawGain, 1e-6f)
        assertNotNull(p)
    }
}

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

    private fun hairMap(extra: Map<String, Any?> = emptyMap()) = mutableMapOf<String, Any?>(
        "kind" to "hair",
        "offsetCm" to listOf(0.0, 2.7, -4.2),
        "modelScale" to 0.95,
        "occluders" to listOf(
            mapOf("centerM" to listOf(0.0, 0.0, 0.0), "radiiM" to listOf(0.078, 0.115, 0.095), "minYM" to -0.02, "scale" to 0.985),
        ),
    ).apply { putAll(extra) }

    @Test
    fun aHairstyleGetsTheLowerFaceAsAnOccluderSoBackHairIsNotDrawnAcrossTheFace() {
        val p = FitProfileCodec.fromMap(hairMap())!!
        assertEquals("skull + lower face + 2 ears + eye band", 5, p.occluders.size)
        val face = p.occluders[1]
        // Back in the face frame: centre (0, -1.55, -2.7) cm, and the volume reaches the chin (about -9.4 cm).
        assertEquals(-1.55f, p.offsetCm[1] + 100f * p.modelScale * face.centerM[1], 0.01f)
        assertEquals(-2.7f, p.offsetCm[2] + 100f * p.modelScale * face.centerM[2], 0.01f)
        val bottom = p.offsetCm[1] + 100f * p.modelScale * (face.centerM[1] - face.radiiM[1] * face.scale)
        assertTrue("reaches the jaw, was $bottom", bottom < -8.5f)
        assertEquals(0.071f, face.radiiM[0] * p.modelScale, 1e-4f)
    }

    @Test
    fun hairGetsTwoEarOccludersThatKeepTheEarClearAndCanBeSwitchedOff() {
        val p = FitProfileCodec.fromMap(hairMap())!!
        val ears = p.occluders.filter { it.radiiM[0] < 0.03f }
        assertEquals(2, ears.size)
        assertEquals("one per side", 0f, ears[0].centerM[0] + ears[1].centerM[0], 1e-6f)
        // At the head's ears (x +-7.6 cm), wider than the real ear is thick so the hair cap in front of it is hidden.
        assertEquals(0.076f, kotlin.math.abs(ears[0].centerM[0]), 1e-6f)
        assertTrue(ears.all { it.radiiM[0] >= 0.016f && it.radiiM[1] >= 0.03f })
        assertEquals(3, FitProfileCodec.fromMap(hairMap(mapOf("earOccluders" to false)))!!.occluders.size)
        assertEquals("beards are untouched", 1, FitProfileCodec.fromMap(beardMap())!!.occluders.size)
    }

    @Test
    fun hairGetsAThinEyeBandSoFringeCardsCannotCrossTheEyesWhenLookingUp() {
        val p = FitProfileCodec.fromMap(hairMap())!!
        val band = p.occluders.single { kotlin.math.abs(it.centerM[0]) < 1e-6f && it.radiiM[0] > 0.06f && it.radiiM[1] < 0.06f }
        // Covers eyes and cheeks (authoring-head eyes at y 0.012 m) but stops below the hairline, or it would cut real hair.
        assertTrue(band.centerM[1] - band.radiiM[1] < -0.04f && band.centerM[1] + band.radiiM[1] > 0.03f)
        assertTrue(band.centerM[1] + band.radiiM[1] < 0.05f)
        assertEquals("off switch", p.occluders.size - 1, FitProfileCodec.fromMap(hairMap(mapOf("eyeClearOccluder" to false)))!!.occluders.size)
        assertEquals("beards are untouched", 1, FitProfileCodec.fromMap(beardMap())!!.occluders.size)
    }

    @Test
    fun theLowerFaceIsNotAddedTwiceNorToBeardsNorWhenSwitchedOff() {
        val once = FitProfileCodec.fromMap(hairMap())!!
        val again = FitProfileCodec.fromMap(hairMap(mapOf("occluders" to once.occluders.map { mapOf("centerM" to it.centerM.toList(), "radiiM" to it.radiiM.toList(), "minYM" to it.minYM, "scale" to it.scale) })))!!
        assertEquals("a profile that already covers the jaw is left alone", 5, again.occluders.size)
        assertEquals(1, FitProfileCodec.fromMap(hairMap(mapOf("lowerFaceOccluder" to false)))!!.occluders.size - 3)
        assertEquals("beards have their own", 1, FitProfileCodec.fromMap(beardMap())!!.occluders.size)
        assertEquals("no occluders at all stays none", 0, FitProfileCodec.fromMap(hairMap(mapOf("occluders" to emptyList<Any>())))!!.occluders.size)
    }

    @Test
    fun hairlineAdaptationIsOnByDefaultAndCanBeDisabled() {
        assertTrue(FitProfileCodec.fromMap(mapOf("kind" to "hair", "offsetCm" to listOf(0, 2.7, -4.2)))!!.adaptHairline)
        val off = FitProfileCodec.fromMap(mapOf("kind" to "hair", "offsetCm" to listOf(0, 2.7, -4.2), "adaptHairline" to false))!!
        assertFalse(off.adaptHairline)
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

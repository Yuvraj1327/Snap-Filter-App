package com.newlooks.hairbeard.customar.render

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * The renderer's own GLB validator (the one that guards every model before Filament sees it) over all 150 shipping models of the
 * catalogue (lens_studio/catalog/catalog.json). Skipped when the catalogue is not on this machine.
 */
class CatalogueGlbTest {
    private fun manifest(): File? {
        var dir: File? = File("").absoluteFile
        while (dir != null) {
            val f = File(dir, "lens_studio/catalog/catalog.json")
            if (f.exists()) return f
            dir = dir.parentFile
        }
        return null
    }

    @Test
    fun everyShippingModelPassesTheNativeValidatorAndIsAllowedFromAppStorage() {
        val m = manifest()
        assumeTrue("catalogue not present", m != null)
        val root = m!!.parentFile.parentFile.parentFile
        val paths = Regex("\"model\": \"([^\"]+\\.glb)\"").findAll(m.readText()).map { it.groupValues[1] }.toList()
        assertEquals(150, paths.size)
        val appDir = File(System.getProperty("java.io.tmpdir"), "newlooks-files").also { it.mkdirs() }
        for (p in paths) {
            val bytes = File(root, p).readBytes()
            val r = GlbValidator.validate(bytes)
            assertTrue("$p: ${r.problem}", r.ok)
            assertTrue("$p must fit the native size cap", bytes.size < 8 * 1024 * 1024)
            // A downloaded copy lives in the app's private folder and must be accepted there (and only there).
            val stored = File(appDir, "custom_ar_models/x/${File(p).name}").also { it.parentFile.mkdirs() }
            stored.writeBytes(bytes)
            assertTrue(ModelSources.isFileAllowed(stored.path, listOf(appDir)))
        }
        assertTrue(!ModelSources.isFileAllowed(File(root, paths[0]).path, listOf(appDir)))
        appDir.deleteRecursively()
    }
}

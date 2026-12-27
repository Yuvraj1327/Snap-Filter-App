package com.newlooks.hairbeard.customar.render

import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ModelSourcesTest {
    @get:Rule
    val tmp = TemporaryFolder()

    @Test
    fun acceptsOnlyModelAssetKeys() {
        assertTrue(ModelSources.isSafeAssetKey("assets/models/3d/classic_short.glb"))
        assertTrue(ModelSources.isSafeAssetKey("assets/models/x/y.GLTF"))
        assertFalse(ModelSources.isSafeAssetKey(null))
        assertFalse(ModelSources.isSafeAssetKey(""))
        assertFalse(ModelSources.isSafeAssetKey("assets/models/face_landmarker.task"))
        assertFalse(ModelSources.isSafeAssetKey("assets/env/.env"))
        assertFalse(ModelSources.isSafeAssetKey("assets/models/../env/a.glb"))
        assertFalse(ModelSources.isSafeAssetKey("assets/models/a\\b.glb"))
        assertFalse(ModelSources.isSafeAssetKey("/etc/passwd.glb"))
    }

    @Test
    fun filesMustBeGlbInsideAnAllowedDirectory() {
        val files = tmp.newFolder("files")
        val other = tmp.newFolder("other")
        val inside = File(files, "m.glb").also { it.writeText("x") }
        val outside = File(other, "m.glb").also { it.writeText("x") }
        val wrongExt = File(files, "m.txt").also { it.writeText("x") }
        assertTrue(ModelSources.isFileAllowed(inside.path, listOf(files)))
        assertFalse(ModelSources.isFileAllowed(outside.path, listOf(files)))
        assertFalse(ModelSources.isFileAllowed(wrongExt.path, listOf(files)))
        assertFalse(ModelSources.isFileAllowed(null, listOf(files)))
        assertFalse(ModelSources.isFileAllowed("", listOf(files)))
    }

    @Test
    fun dotDotAndSiblingPrefixTricksAreRejected() {
        val files = tmp.newFolder("files")
        val sibling = tmp.newFolder("files-evil")
        val evil = File(sibling, "m.glb").also { it.writeText("x") }
        File(files, "m.glb").writeText("x")
        assertFalse(ModelSources.isFileAllowed(evil.path, listOf(files)))
        assertFalse(ModelSources.isFileAllowed(File(files, "../files-evil/m.glb").path, listOf(files)))
    }

    @Test
    fun photosMustBeImagesInsideAnAllowedDirectory() {
        val files = tmp.newFolder("files")
        val other = tmp.newFolder("other")
        for (ext in listOf("jpg", "JPEG", "png", "webp")) {
            assertTrue(ext, ModelSources.isImageAllowed(File(files, "p.$ext").also { it.writeText("x") }.path, listOf(files)))
        }
        assertFalse(ModelSources.isImageAllowed(File(other, "p.jpg").also { it.writeText("x") }.path, listOf(files)))
        // A model, a text file or an extension-less file is not a photo, and a photo is not a model.
        assertFalse(ModelSources.isImageAllowed(File(files, "m.glb").also { it.writeText("x") }.path, listOf(files)))
        assertFalse(ModelSources.isImageAllowed(File(files, "p.txt").also { it.writeText("x") }.path, listOf(files)))
        assertFalse(ModelSources.isFileAllowed(File(files, "p.jpg").path, listOf(files)))
        assertFalse(ModelSources.isImageAllowed(null, listOf(files)))
        assertFalse(ModelSources.isImageAllowed(File(files, "../other/p.jpg").path, listOf(files)))
    }
}

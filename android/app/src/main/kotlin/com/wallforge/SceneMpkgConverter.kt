package com.wallforge

import android.graphics.BitmapFactory
import java.io.File
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import org.json.JSONObject

internal fun JSONObject.scenePreviewName() = optString("preview").replace('\\', '/').removePrefix("./")

internal class SceneMpkgConverter(private val reduction: Int = 2) {
    fun convert(
        id: String,
        projectFile: File,
        scenePackage: File,
        output: File,
        externalPreview: File? = null,
    ) {
        if (!VideoLibrary.validId(id)) throw UserFailure("工坊 ID 无效")
        if (reduction !in setOf(1, 2, 4, 8)) throw UserFailure("场景缩放参数无效")
        val archive = try {
            PkgArchive.open(scenePackage)
        } catch (_: Exception) {
            throw UserFailure("场景包格式不受支持或已损坏")
        }
        if (!archive.magic.startsWith("PKGV")) throw UserFailure("场景包格式不受支持或已损坏")
        val work = File(scenePackage.parentFile, "convert-$id.partial")
        if (Files.isSymbolicLink(work.toPath())) throw UserFailure("场景暂存目录无效")
        work.deleteRecursively()
        if (!work.mkdirs()) throw UserFailure("无法创建场景转换目录")
        try {
            val extracted = mutableMapOf<String, File>()
            for (entry in archive.entries) {
                val target = File(work, entry.name)
                archive.extract(entry, target)
                extracted[entry.name] = target
            }
            val (normalizedProject, normalizedScene, referencedScene, previewName) =
                normalizeMetadata(projectFile, extracted, id, work)
            val projectPreview = extracted.entries.firstOrNull { it.key.equals(previewName, true) }
            val declaredPreview = when {
                projectPreview == null -> null
                projectPreview.key.isGif() -> projectPreview.value
                projectPreview.key.isStillPreview() -> staticPreview(projectPreview.value, work)
                else -> null
            }
            val fallbackStill = extracted.entries.firstOrNull { it.key.isPreferredStillPreview() }
                ?: extracted.entries.firstOrNull { it.key.isImage() }
            val preview = declaredPreview
                ?: externalPreview?.takeIf { it.isFile && it.extension.equals("gif", true) }
                ?: staticPreview(externalPreview, work)
                ?: extracted.entries.firstOrNull { it.key.isPreferredGifPreview() }?.value
                ?: staticPreview(fallbackStill?.value, work)
            val normalizedPreview = preview ?: File.createTempFile("preview-", ".gif", work).apply {
                writeBytes(
                    GifEncoder.encode(160, 160, IntArray(160 * 160) { 0xff202020.toInt() }),
                )
            }

            // A custom preview file may also be referenced by the scene itself.
            val previewAssets = setOf(
                "preview.gif",
                "preview.jpg",
                "preview.jpeg",
                "preview.png",
                "gifpreview.gif",
            )
            val sources = mutableListOf(
                PkgSource("project.json", normalizedProject),
                PkgSource("scene.json", normalizedScene),
                PkgSource("preview.gif", normalizedPreview),
            )
            for ((name, file) in extracted) {
                if (name.equals("project.json", true) || name.equals(referencedScene, true) ||
                    name.equals("scene.json", true) || name.lowercase() in previewAssets) continue
                val extension = name.substringAfterLast('.', "").lowercase()
                val transformed = when (extension) {
                    "tex" -> transformTexture(name, file, work)
                    "frag", "vert", "h" -> transformShader(file, work)
                    else -> file
                }
                sources.add(PkgSource(name, transformed))
            }
            PkgArchive.write(output, "PKGM0020", sources)
            AppLog.write(Diagnostic(Event.SCENE_CONVERTED, count = sources.size))
        } finally {
            work.deleteRecursively()
        }
    }

    private data class NormalizedMetadata(
        val projectFile: File,
        val sceneFile: File,
        val referencedScene: String,
        val previewName: String,
    )

    // Keep parsed JSON DOMs scoped here so large scene.json trees can be reclaimed before texture conversion.
    private fun normalizeMetadata(
        projectFile: File,
        extracted: Map<String, File>,
        id: String,
        work: File,
    ): NormalizedMetadata {
        val sourceProject = projectFile.takeIf { it.isFile }
            ?: extracted["project.json"] ?: throw UserFailure("场景包缺少作品描述")
        val project = readJson(sourceProject)
        if (!project.optString("type").equals("scene", true)) {
            throw UserFailure("作品不属于场景类型")
        }
        val referencedScene = try {
            PkgArchive.validatePath(project.optString("file").ifBlank { "scene.json" })
        } catch (_: IllegalArgumentException) {
            throw UserFailure("场景描述中的文件路径无效")
        }
        val sceneSource = extracted[referencedScene]
            ?: extracted.entries.firstOrNull { it.key.equals("scene.json", true) }?.value
            ?: throw UserFailure("场景包缺少 scene.json")
        val scene = readJson(sceneSource)
        scene.optJSONObject("general")?.put("texturereduction", reduction)
            ?: scene.put("general", JSONObject().put("texturereduction", reduction))
        val normalizedScene = File(work, "scene.json").apply { writeText(scene.toString(), Charsets.UTF_8) }
        val previewName = project.scenePreviewName()
        val normalizedProject = normalizeProject(project, id).let {
            File(work, "project.json").apply { writeText(it.toString(), Charsets.UTF_8) }
        }
        return NormalizedMetadata(normalizedProject, normalizedScene, referencedScene, previewName)
    }

    private fun normalizeProject(project: JSONObject, id: String) = project.apply {
        put("type", "scene")
        put("file", "scene.json")
        put("preview", "preview.gif")
        put("workshopurl", "https://steamcommunity.com/sharedfiles/filedetails/?id=$id")
    }

    private fun readJson(file: File): JSONObject {
        if (file.length() !in 1..(4L shl 20)) throw UserFailure("场景描述大小异常")
        val text = file.readText(Charsets.UTF_8).removePrefix("\uFEFF")
        return try {
            JSONObject(text)
        } catch (_: Exception) {
            throw UserFailure("场景描述格式无效")
        }
    }

    private fun transformTexture(name: String, source: File, work: File): File {
        val output = File.createTempFile("tex-", ".converted", work)
        try {
            if (SceneVideoTexture.convertIfVideo(source, output)) return output
            TexConverter.convert(source, output, reduction)
        } catch (error: UserFailure) {
            throw error
        } catch (error: UnsupportedTextureException) {
            AppLog.write(
                Diagnostic(
                    Event.SCENE_TEXTURE_REJECTED,
                    Fault.UNSUPPORTED,
                    textureReason = error.reason,
                    textureFormat = error.format,
                    textureImageFormat = error.imageFormat,
                ),
            )
            if (BuildConfig.PRIVATE_DIAGNOSTICS) {
                PrivacyLog.debug(
                    "场景贴图拒绝",
                    "file=$name reason=${error.reason.name} format=${error.format} imageFormat=${error.imageFormat} " +
                        "msg=${error.message.orEmpty()}",
                    failed = true,
                )
            }
            throw UserFailure("场景包含暂不支持或损坏的贴图，未能转换")
        } catch (error: OutOfMemoryError) {
            AppLog.write(
                Diagnostic(
                    Event.SCENE_TEXTURE_REJECTED,
                    Fault.OTHER,
                    textureReason = TextureRejection.MEMORY,
                ),
            )
            if (BuildConfig.PRIVATE_DIAGNOSTICS) {
                PrivacyLog.debug("场景贴图拒绝", "file=$name reason=MEMORY err=${error.message.orEmpty()}", failed = true)
            }
            throw UserFailure("设备内存不足，场景贴图无法转换")
        } catch (error: Exception) {
            AppLog.write(Diagnostic(Event.SCENE_TEXTURE_REJECTED, Fault.UNSUPPORTED))
            if (BuildConfig.PRIVATE_DIAGNOSTICS) {
                PrivacyLog.debug(
                    "场景贴图拒绝",
                    "file=$name err=${error.javaClass.simpleName}: ${error.message.orEmpty()}",
                    failed = true,
                )
            }
            throw UserFailure("场景包含暂不支持或损坏的贴图，未能转换")
        }
        return output
    }

    private fun transformShader(source: File, work: File): File {
        if (source.length() > (4L shl 20)) throw UserFailure("场景着色器过大")
        val bytes = source.readBytes()
        val text = try {
            StandardCharsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(java.nio.ByteBuffer.wrap(bytes)).toString()
        } catch (_: Exception) {
            throw UserFailure("场景着色器格式无效")
        }
        val fixed = ShaderGlesFixer.fix(text)
        return File.createTempFile("shader-", ".converted", work).apply {
            writeText(fixed, Charsets.UTF_8)
        }
    }

    private fun staticPreview(image: File?, work: File): File? {
        if (image == null || !image.isFile) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(image.absolutePath, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sampleSize = 1
        while (maxOf(bounds.outWidth / sampleSize, bounds.outHeight / sampleSize) > 640) {
            sampleSize *= 2
        }
        val bitmap = BitmapFactory.decodeFile(
            image.absolutePath,
            BitmapFactory.Options().apply { inSampleSize = sampleSize },
        ) ?: return null
        return try {
            val pixels = IntArray(bitmap.width * bitmap.height)
            bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
            File.createTempFile("preview-", ".gif", work).apply {
                writeBytes(GifEncoder.encode(bitmap.width, bitmap.height, pixels))
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun String.isGif() = endsWith(".gif", true)
    private fun String.isStillPreview() =
        substringAfterLast('.', "").lowercase() in setOf("png", "jpg", "jpeg")
    private fun String.isImage() = isGif() || isStillPreview()
    private fun String.isPreferredGifPreview() =
        equals("preview.gif", true) || equals("gifpreview.gif", true)
    private fun String.isPreferredStillPreview() =
        substringAfterLast('/', "").lowercase() in setOf("preview.png", "preview.jpg", "preview.jpeg")
}

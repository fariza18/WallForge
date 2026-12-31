package com.wallforge

import android.graphics.BitmapFactory
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

internal object TexConverter {
    private const val HEADER_MAGIC_SIZE = 9
    private const val MAX_PIXELS = 8_500_000L
    private const val MAX_MIP_BYTES = 64 shl 20
    private val supportedImageFormats = setOf(2, 13, 25, 35)
    private data class Mip(
        val width: Int,
        val height: Int,
        val bytes: ByteArray,
    )

    private data class Texture(
        val format: Int,
        val freeImageFormat: Int,
        val flags: Int,
        val width: Int,
        val height: Int,
        val originalWidth: Int,
        val originalHeight: Int,
        val averageColor: Int,
        val mip: Mip,
        val frames: ByteArray,
    )

    fun convert(source: File, output: File, reduction: Int) {
        source.inputStream().buffered().use { input ->
            output.outputStream().buffered().use { convert(input, it, reduction) }
        }
    }

    fun convert(bytes: ByteArray, reduction: Int = 2): ByteArray =
        ByteArrayOutputStream().apply { convert(ByteArrayInputStream(bytes), this, reduction) }.toByteArray()

    private fun convert(input: InputStream, output: OutputStream, reduction: Int) {
        require(reduction in setOf(1, 2, 4, 8)) { "Invalid texture reduction" }
        val texture = parse(input)
        if (texture.freeImageFormat >= 0 &&
            texture.freeImageFormat !in supportedImageFormats &&
            !looksLikeBitmap(texture.mip.bytes)
        ) {
            throw IllegalArgumentException("Unsupported FreeImage format")
        }
        if (texture.freeImageFormat < 0 &&
            texture.format in setOf(5, 8, 9)) {
            return write(output, texture, texture.format, texture.mip)
        }
        require(texture.format in setOf(0, 1, 4, 6, 7) ||
            texture.freeImageFormat >= 0) { "Unsupported texture format" }
        val source = texture.mip
        // Atlas frame coordinates refer to the original pixels.
        val divisor = if (texture.frames.isEmpty()) reduction else 1
        val width = (source.width / divisor).coerceAtLeast(1)
        val height = (source.height / divisor).coerceAtLeast(1)
        val scaled = if (texture.freeImageFormat >= 0) {
            decodeImage(source, divisor, width, height)
        } else {
            val decoded = requireNotNull(decodePixels(texture.format, source)) {
                "Invalid or unsupported color texture payload"
            }
            downsample(decoded, source.width, source.height, width, height)
        }
        write(output, texture, 0, Mip(width, height, scaled))
    }

    private fun parse(source: InputStream): Texture {
        return DataInputStream(source).use { input ->
            require(input.readMagic() == "TEXV0005\u0000")
            require(input.readMagic() == "TEXI0001\u0000")
            val format = input.readIntLE()
            val flags = input.readIntLE()
            val width = input.readIntLE()
            val height = input.readIntLE()
            val originalWidth = input.readIntLE()
            val originalHeight = input.readIntLE()
            val average = input.readIntLE()
            require(width in 1..16384 && height in 1..16384)
            require(originalWidth in 1..16384 && originalHeight in 1..16384)
            val containerMagic = input.readMagic()
            require(containerMagic.matches(Regex("TEXB000[1-4]\u0000"))) {
                "Unsupported texture container"
            }
            val version = containerMagic.substring(7, 8).toInt()
            val imageCount = input.readIntLE()
            require(imageCount in 1..32) { "Invalid texture image count" }
            val freeImageFormat = if (version >= 3) input.readIntLE() else -1
            if (version == 4) require(input.readIntLE() == 0)
            val animated = flags and 4 != 0
            if (animated) require(imageCount == 1)
            var selectedMip: Mip? = null
            repeat(imageCount) { image ->
                val mipCount = input.readIntLE()
                require(mipCount in 1..32)
                repeat(mipCount) { index ->
                    val mipWidth = input.readIntLE()
                    val mipHeight = input.readIntLE()
                    require(mipWidth in 1..16384 && mipHeight in 1..16384)
                    val compression = if (version == 1) 0 else input.readIntLE()
                    val unpackedSize = input.readIntLE()
                    val compressedSize = if (version == 1) unpackedSize else input.readIntLE()
                    require(compression in 0..1) { "Unsupported texture compression" }
                    require(compressedSize > 0)
                    val effectiveUnpackedSize = if (compression == 0 && unpackedSize == 0) {
                        compressedSize
                    } else {
                        unpackedSize
                    }
                    require(effectiveUnpackedSize > 0)
                    require(compressedSize <= input.available())
                    require(compression != 0 || unpackedSize == 0 || compressedSize == unpackedSize) {
                        "Invalid uncompressed texture size"
                    }
                    expectedPayloadSize(format, freeImageFormat, mipWidth, mipHeight)?.let {
                        require(effectiveUnpackedSize == it) { "Invalid texture payload size" }
                    }
                    val keep = image == 0 && selectedMip == null &&
                        mipWidth.toLong() * mipHeight <= MAX_PIXELS &&
                        compressedSize <= MAX_MIP_BYTES && effectiveUnpackedSize <= MAX_MIP_BYTES
                    if (animated && index == 0) require(keep)
                    val packed = if (keep) {
                        ByteArray(compressedSize).also(input::readFully)
                    } else {
                        require(input.skipBytes(compressedSize) == compressedSize)
                        byteArrayOf()
                    }
                    if (keep) {
                        val raw = if (compression == 0) packed else Lz4Block.decompress(packed, effectiveUnpackedSize)
                        require(raw.size == effectiveUnpackedSize)
                        selectedMip = Mip(mipWidth, mipHeight, raw)
                    }
                }
            }
            val frames = if (animated) readFrames(input) else byteArrayOf()
            require(input.available() == 0)
            Texture(
                format, freeImageFormat, flags, width, height, originalWidth, originalHeight, average,
                requireNotNull(selectedMip) {
                    "Texture has no mip within size limits"
                }, frames,
            )
        }
    }

    private fun readFrames(input: DataInputStream): ByteArray {
        require(input.available() in 53..(21 + 32 * 65536))
        val table = input.readBytes()
        val data = ByteBuffer.wrap(table).order(ByteOrder.LITTLE_ENDIAN)
        require(ByteArray(9).also { data.get(it) }.toString(Charsets.US_ASCII) == "TEXS0003\u0000")
        val count = data.int
        require(count in 1..65536 && table.size == 21 + count * 32)
        require(data.int in 1..16384 && data.int in 1..16384)
        repeat(count) {
            require(data.int == 0)
            val duration = data.float
            require(duration.isFinite() && duration > 0f)
            repeat(6) { require(data.float in -16384f..16384f) }
        }
        return table
    }

    private fun expectedPayloadSize(format: Int, freeImageFormat: Int, width: Int, height: Int): Int? {
        if (freeImageFormat >= 0) return null
        val size = when (format) {
            0 -> width.toLong() * height * 4
            1 -> width.toLong() * height * 3
            4, 5, 6 -> ((width + 3L) / 4) * ((height + 3L) / 4) * 16
            7 -> ((width + 3L) / 4) * ((height + 3L) / 4) * 8
            8 -> width.toLong() * height * 2
            9 -> width.toLong() * height
            else -> throw IllegalArgumentException("Unsupported texture format")
        }
        return size.toInt()
    }

    private fun decodePixels(format: Int, mip: Mip): ByteArray? {
        val expected = mip.width.toLong() * mip.height * 4
        if (expected > Int.MAX_VALUE) return null
        val raw = mip.bytes
        return when (format) {
            0 -> raw.takeIf { it.size == expected.toInt() }
            1 -> decodeRgb888(raw, mip.width, mip.height)
            4 -> decodeDxt(raw, mip.width, mip.height, Dxt.DXT5)
            6 -> decodeDxt(raw, mip.width, mip.height, Dxt.DXT3)
            7 -> decodeDxt(raw, mip.width, mip.height, Dxt.DXT1)
            else -> null
        }
    }

    private fun decodeImage(mip: Mip, divisor: Int, width: Int, height: Int): ByteArray {
        val bytes = mip.bytes
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        require(bounds.outWidth == mip.width && bounds.outHeight == mip.height)
        val options = BitmapFactory.Options().apply { inSampleSize = divisor }
        val bitmap = requireNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options))
        try {
            val row = IntArray(bitmap.width)
            val out = ByteArray(width * height * 4)
            for (y in 0 until height) {
                // Android codecs round odd sampled dimensions differently. Keep the declared mip size.
                bitmap.getPixels(row, 0, row.size, 0, y * bitmap.height / height, row.size, 1)
                for (x in 0 until width) {
                    val argb = row[x * row.size / width]
                    val offset = (y * width + x) * 4
                    out[offset] = (argb ushr 16).toByte()
                    out[offset + 1] = (argb ushr 8).toByte()
                    out[offset + 2] = argb.toByte()
                    out[offset + 3] = (argb ushr 24).toByte()
                }
            }
            return out
        } finally {
            bitmap.recycle()
        }
    }

    private fun looksLikeBitmap(bytes: ByteArray): Boolean =
        bytes.startsWith(byteArrayOf(0x89.toByte(), 0x50, 0x4e, 0x47)) ||
            bytes.startsWith(byteArrayOf(0xff.toByte(), 0xd8.toByte(), 0xff.toByte())) ||
            bytes.startsWith("GIF".toByteArray()) ||
            bytes.startsWith("RIFF".toByteArray()) && bytes.size >= 12 &&
            bytes.copyOfRange(8, 12).contentEquals("WEBP".toByteArray()) ||
            bytes.startsWith("BM".toByteArray())

    private fun ByteArray.startsWith(prefix: ByteArray): Boolean =
        size >= prefix.size && prefix.indices.all { this[it] == prefix[it] }

    private enum class Dxt { DXT1, DXT3, DXT5 }

    private fun decodeRgb888(input: ByteArray, width: Int, height: Int): ByteArray? {
        if (input.size != width * height * 3) return null
        return ByteArray(width * height * 4).also { output ->
            for (index in 0 until width * height) {
                val source = index * 3
                val target = index * 4
                output[target] = input[source]
                output[target + 1] = input[source + 1]
                output[target + 2] = input[source + 2]
                output[target + 3] = 0xff.toByte()
            }
        }
    }

    private fun decodeDxt(input: ByteArray, width: Int, height: Int, type: Dxt): ByteArray? {
        val blockBytes = if (type == Dxt.DXT1) 8 else 16
        val blocksX = (width + 3) / 4
        val blocksY = (height + 3) / 4
        if (input.size != blocksX * blocksY * blockBytes) return null
        val output = ByteArray(width * height * 4)
        var cursor = 0
        for (blockY in 0 until blocksY) for (blockX in 0 until blocksX) {
            val alpha = when (type) {
                Dxt.DXT1 -> null
                Dxt.DXT3 -> decodeDxt3Alpha(input, cursor).also { cursor += 8 }
                Dxt.DXT5 -> decodeDxt5Alpha(input, cursor).also { cursor += 8 }
            }
            val colorOffset = cursor
            val color0 = u16(input, cursor)
            val color1 = u16(input, cursor + 2)
            val colors = colors(color0, color1, type == Dxt.DXT1)
            val indices = u32(input, cursor + 4)
            cursor += 8
            for (pixel in 0 until 16) {
                val x = blockX * 4 + pixel % 4
                val y = blockY * 4 + pixel / 4
                if (x >= width || y >= height) continue
                val color = colors[((indices ushr (pixel * 2)) and 3).toInt()]
                val a = alpha?.get(pixel) ?: color[3]
                val target = (y * width + x) * 4
                output[target] = color[0].toByte()
                output[target + 1] = color[1].toByte()
                output[target + 2] = color[2].toByte()
                output[target + 3] = a.toByte()
            }
            check(cursor == colorOffset + 8)
        }
        return output
    }

    private fun decodeDxt3Alpha(input: ByteArray, offset: Int): IntArray {
        val bits = u64(input, offset)
        return IntArray(16) { pixel -> (((bits ushr (pixel * 4)) and 15) * 17).toInt() }
    }

    private fun decodeDxt5Alpha(input: ByteArray, offset: Int): IntArray {
        val a0 = input[offset].toInt() and 0xff
        val a1 = input[offset + 1].toInt() and 0xff
        val bits = u48(input, offset + 2)
        val table = IntArray(8)
        table[0] = a0
        table[1] = a1
        if (a0 > a1) {
            for (index in 1..6) table[index + 1] = ((7 - index) * a0 + index * a1) / 7
        } else {
            for (index in 1..4) table[index + 1] = ((5 - index) * a0 + index * a1) / 5
            table[6] = 0
            table[7] = 255
        }
        return IntArray(16) { pixel -> table[((bits ushr (pixel * 3)) and 7).toInt()] }
    }

    private fun colors(first: Int, second: Int, allowTransparent: Boolean): Array<IntArray> {
        fun color(value: Int): IntArray {
            val red = (value ushr 11) and 31
            val green = (value ushr 5) and 63
            val blue = value and 31
            return intArrayOf(red * 255 / 31, green * 255 / 63, blue * 255 / 31, 255)
        }
        val a = color(first)
        val b = color(second)
        val result = arrayOf(a, b, IntArray(4), IntArray(4))
        if (allowTransparent && first <= second) {
            for (channel in 0..2) result[2][channel] = (a[channel] + b[channel]) / 2
            result[2][3] = 255
            result[3][3] = 0
        } else {
            for (channel in 0..2) {
                result[2][channel] = (2 * a[channel] + b[channel]) / 3
                result[3][channel] = (a[channel] + 2 * b[channel]) / 3
            }
            result[2][3] = 255
            result[3][3] = 255
        }
        return result
    }

    private fun downsample(input: ByteArray, sourceWidth: Int, sourceHeight: Int, width: Int, height: Int): ByteArray {
        if (width == sourceWidth && height == sourceHeight) return input
        val output = ByteArray(width * height * 4)
        for (y in 0 until height) for (x in 0 until width) {
            val left = x * sourceWidth / width
            val right = ((x + 1) * sourceWidth / width).coerceAtLeast(left + 1)
            val top = y * sourceHeight / height
            val bottom = ((y + 1) * sourceHeight / height).coerceAtLeast(top + 1)
            val count = (right - left) * (bottom - top)
            for (channel in 0..3) {
                var sum = 0
                for (sy in top until bottom) for (sx in left until right) {
                    sum += input[(sy * sourceWidth + sx) * 4 + channel].toInt() and 0xff
                }
                output[(y * width + x) * 4 + channel] = (sum / count).toByte()
            }
        }
        return output
    }

    private fun write(output: OutputStream, texture: Texture, format: Int, mip: Mip) {
        val compressed = if (format in setOf(0, 5, 8, 9)) Lz4Block.compress(mip.bytes) else mip.bytes
        DataOutputStream(output).use { out ->
            out.writeMagic("TEXV0005\u0000")
            out.writeMagic("TEXI0001\u0000")
            out.writeIntLE(format)
            out.writeIntLE(texture.flags)
            out.writeIntLE(texture.width)
            out.writeIntLE(texture.height)
            out.writeIntLE(texture.originalWidth)
            out.writeIntLE(texture.originalHeight)
            out.writeIntLE(texture.averageColor)
            out.writeMagic("TEXB0004\u0000")
            out.writeIntLE(1)
            out.writeIntLE(-1)
            out.writeIntLE(0)
            out.writeIntLE(1)
            out.writeIntLE(mip.width)
            out.writeIntLE(mip.height)
            out.writeIntLE(1)
            out.writeIntLE(mip.bytes.size)
            out.writeIntLE(compressed.size)
            out.write(compressed)
            out.write(texture.frames)
        }
    }

    private fun DataInputStream.readMagic(): String {
        val bytes = ByteArray(HEADER_MAGIC_SIZE).also(::readFully)
        return bytes.toString(Charsets.US_ASCII)
    }

    private fun DataInputStream.readIntLE(): Int {
        val bytes = ByteArray(4).also(::readFully)
        return ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).int
    }

    private fun DataOutputStream.writeIntLE(value: Int) {
        write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(value).array())
    }

    private fun DataOutputStream.writeMagic(value: String) {
        require(value.toByteArray(Charsets.US_ASCII).size == HEADER_MAGIC_SIZE)
        write(value.toByteArray(Charsets.US_ASCII))
    }

    private fun u16(bytes: ByteArray, offset: Int) =
        (bytes[offset].toInt() and 0xff) or ((bytes[offset + 1].toInt() and 0xff) shl 8)

    private fun u32(bytes: ByteArray, offset: Int) = ByteBuffer.wrap(bytes, offset, 4)
        .order(ByteOrder.LITTLE_ENDIAN).int.toLong() and 0xffff_ffffL

    private fun u48(bytes: ByteArray, offset: Int): Long {
        var result = 0L
        for (index in 0 until 6) result = result or ((bytes[offset + index].toLong() and 0xff) shl (index * 8))
        return result
    }

    private fun u64(bytes: ByteArray, offset: Int): Long {
        var result = 0L
        for (index in 0 until 8) result = result or ((bytes[offset + index].toLong() and 0xff) shl (index * 8))
        return result
    }
}

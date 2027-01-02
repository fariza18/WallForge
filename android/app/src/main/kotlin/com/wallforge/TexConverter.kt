package com.wallforge

import android.graphics.BitmapFactory
import java.io.BufferedOutputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

internal class UnsupportedTextureException(
    val reason: TextureRejection,
    val format: Int? = null,
    val imageFormat: Int? = null,
) : IllegalArgumentException(reason.label)

internal object TexConverter {
    private const val HEADER_MAGIC_SIZE = 9
    private const val OUTPUT_HEADER_SIZE = 91
    private const val COMPRESSED_SIZE_OFFSET = 87
    private const val MAX_PIXELS = 8_500_000L
    private const val MAX_MIP_BYTES = 64 shl 20
    private val supportedImageFormats = setOf(2, 13, 25, 35)
    private val supportedTexVersions = setOf("TEXV0005\u0000", "TEXV0004\u0000")

    private sealed interface TexInput : AutoCloseable {
        val length: Long
        var position: Long
        val remaining: Long get() = (length - position).coerceAtLeast(0L)
        fun readFully(buffer: ByteArray)
        fun skipExact(count: Long)
    }

    private class FileTexInput(private val file: RandomAccessFile) : TexInput {
        override val length: Long = file.length()
        override var position: Long
            get() = file.filePointer
            set(value) = file.seek(value)

        override fun readFully(buffer: ByteArray) {
            if (buffer.size.toLong() > remaining) throw UnsupportedTextureException(TextureRejection.PAYLOAD)
            file.readFully(buffer)
        }

        override fun skipExact(count: Long) {
            if (count < 0L || count > remaining) throw UnsupportedTextureException(TextureRejection.PAYLOAD)
            file.seek(file.filePointer + count)
        }

        override fun close() = file.close()
    }

    private class BytesTexInput(private val bytes: ByteArray) : TexInput {
        override val length: Long = bytes.size.toLong()
        private var cursor = 0
        override var position: Long
            get() = cursor.toLong()
            set(value) {
                if (value !in 0L..length) throw UnsupportedTextureException(TextureRejection.PAYLOAD)
                cursor = value.toInt()
            }

        override fun readFully(buffer: ByteArray) {
            if (buffer.size.toLong() > remaining) throw UnsupportedTextureException(TextureRejection.PAYLOAD)
            System.arraycopy(bytes, cursor, buffer, 0, buffer.size)
            cursor += buffer.size
        }

        override fun skipExact(count: Long) {
            if (count < 0L || count > remaining) throw UnsupportedTextureException(TextureRejection.PAYLOAD)
            cursor += count.toInt()
        }

        override fun close() = Unit
    }

    private data class MipHeader(
        val width: Int,
        val height: Int,
        val compression: Int,
        val unpackedSize: Int,
        val compressedSize: Int,
        val offset: Long,
    )

    private data class TextureHeader(
        val format: Int,
        val freeImageFormat: Int,
        val flags: Int,
        val width: Int,
        val height: Int,
        val originalWidth: Int,
        val originalHeight: Int,
        val averageColor: Int,
        val frames: ByteArray,
    )

    private data class ConversionPlan(
        val header: TextureHeader,
        val mip: MipHeader,
        val directMip: Boolean,
    )

    private data class OutputMip(
        val format: Int,
        val width: Int,
        val height: Int,
        val bytes: ByteArray,
    )

    fun convert(source: File, output: File, reduction: Int) {
        FileTexInput(RandomAccessFile(source, "r")).use { input ->
            convert(input, reduction) { header, mip -> writeToFile(output, header, mip) }
        }
    }

    fun convert(bytes: ByteArray, reduction: Int = 2): ByteArray = BytesTexInput(bytes).use { input ->
        lateinit var result: ByteArray
        convert(input, reduction) { header, mip -> result = writeToBytes(header, mip) }
        result
    }

    private fun convert(
        input: TexInput,
        reduction: Int,
        writeOutput: (TextureHeader, OutputMip) -> Unit,
    ) {
        require(reduction in setOf(1, 2, 4, 8)) { "Invalid texture reduction" }
        val plan = parsePlan(input, reduction)
        // Decode in a separate frame so packed/raw mip bytes become eligible for GC before LZ4 compression.
        val outMip = decodeChosenMip(input, plan, reduction)
        writeOutput(plan.header, outMip)
    }

    private fun decodeChosenMip(input: TexInput, plan: ConversionPlan, reduction: Int): OutputMip {
        val header = plan.header
        val mip = plan.mip
        val raw = readMipBytes(input, mip, header.format)
        if (header.freeImageFormat >= 0 &&
            header.freeImageFormat !in supportedImageFormats &&
            !looksLikeBitmap(raw)
        ) {
            throw UnsupportedTextureException(
                TextureRejection.IMAGE_FORMAT,
                format = header.format,
                imageFormat = header.freeImageFormat,
            )
        }
        if (header.freeImageFormat < 0 && header.format in setOf(5, 8, 9)) {
            return OutputMip(header.format, mip.width, mip.height, raw)
        }
        if (header.format !in setOf(0, 1, 4, 6, 7) && header.freeImageFormat < 0) {
            throw UnsupportedTextureException(TextureRejection.FORMAT, format = header.format)
        }
        // Atlas frame coordinates refer to the original pixels.
        val divisor = if (header.frames.isEmpty() && !plan.directMip) reduction else 1
        val width = (mip.width / divisor).coerceAtLeast(1)
        val height = (mip.height / divisor).coerceAtLeast(1)
        val scaled = if (header.freeImageFormat >= 0) {
            decodeImage(raw, mip.width, mip.height, divisor, width, height, header.format, header.freeImageFormat)
        } else {
            TexPixelCodec.decodeAndDownsample(header.format, raw, mip.width, mip.height, width, height)
        }
        return OutputMip(0, width, height, scaled)
    }

    private fun parsePlan(input: TexInput, reduction: Int): ConversionPlan {
        if (input.readMagic() !in supportedTexVersions) throw UnsupportedTextureException(TextureRejection.HEADER)
        if (input.readMagic() != "TEXI0001\u0000") throw UnsupportedTextureException(TextureRejection.HEADER)
        val format = input.readIntLE()
        val flags = input.readIntLE()
        val width = input.readIntLE()
        val height = input.readIntLE()
        val originalWidth = input.readIntLE()
        val originalHeight = input.readIntLE()
        val average = input.readIntLE()
        if (width !in 1..16384 || height !in 1..16384 || originalWidth !in 1..16384 || originalHeight !in 1..16384) {
            throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
        }
        val containerMagic = input.readMagic()
        if (!containerMagic.matches(Regex("TEXB000[1-4]\u0000"))) {
            throw UnsupportedTextureException(TextureRejection.CONTAINER, format = format)
        }
        val version = containerMagic.substring(7, 8).toInt()
        val imageCount = input.readIntLE()
        if (imageCount !in 1..32) throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
        val freeImageFormat = if (version >= 3) input.readIntLE() else -1
        if (version == 4 && input.readIntLE() != 0) {
            throw UnsupportedTextureException(
                TextureRejection.CONTAINER,
                format = format,
                imageFormat = freeImageFormat.takeIf { it >= 0 },
            )
        }
        val animated = flags and 4 != 0
        if (animated && imageCount != 1) {
            throw UnsupportedTextureException(TextureRejection.FRAMES, format = format)
        }
        var firstFit: MipHeader? = null
        var exactMip: MipHeader? = null
        val canUseLowerMip = !animated && freeImageFormat < 0 && format in setOf(0, 1, 4, 6, 7) && reduction > 1
        repeat(imageCount) { image ->
            val mipCount = input.readIntLE()
            if (mipCount !in 1..32) throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
            repeat(mipCount) { index ->
                val mipWidth = input.readIntLE()
                val mipHeight = input.readIntLE()
                if (mipWidth !in 1..16384 || mipHeight !in 1..16384) {
                    throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
                }
                val compression = if (version == 1) 0 else input.readIntLE()
                val unpackedSize = input.readIntLE()
                val compressedSize = if (version == 1) unpackedSize else input.readIntLE()
                if (compression !in 0..1) {
                    throw UnsupportedTextureException(TextureRejection.COMPRESSION, format = format)
                }
                if (compressedSize <= 0) throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
                val effectiveUnpackedSize = if (compression == 0 && unpackedSize == 0) {
                    compressedSize
                } else {
                    unpackedSize
                }
                if (effectiveUnpackedSize <= 0 || compressedSize.toLong() > input.remaining ||
                    (compression == 0 && unpackedSize != 0 && compressedSize != unpackedSize)
                ) {
                    throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
                }
                expectedPayloadSize(format, freeImageFormat, mipWidth, mipHeight)?.let {
                    if (effectiveUnpackedSize != it) {
                        throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
                    }
                }
                val offset = input.position
                input.skipExact(compressedSize.toLong())
                val fits = mipWidth.toLong() * mipHeight <= MAX_PIXELS &&
                    compressedSize <= MAX_MIP_BYTES && effectiveUnpackedSize <= MAX_MIP_BYTES
                if (animated && image == 0 && index == 0 && !fits) {
                    throw UnsupportedTextureException(TextureRejection.MIP_LIMIT, format = format)
                }
                if (image == 0 && fits) {
                    val candidate = MipHeader(
                        mipWidth, mipHeight, compression, effectiveUnpackedSize, compressedSize, offset,
                    )
                    val base = firstFit
                    if (base == null) {
                        firstFit = candidate
                    } else if (canUseLowerMip && exactMip == null) {
                        val targetW = (base.width / reduction).coerceAtLeast(1)
                        val targetH = (base.height / reduction).coerceAtLeast(1)
                        if (mipWidth == targetW && mipHeight == targetH) exactMip = candidate
                    }
                }
            }
        }
        val frames = if (animated) readFrames(input, format) else byteArrayOf()
        if (input.remaining != 0L) throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
        val chosen = exactMip ?: firstFit ?: throw UnsupportedTextureException(
            TextureRejection.MIP_LIMIT,
            format = format,
            imageFormat = freeImageFormat.takeIf { it >= 0 },
        )
        val header = TextureHeader(
            format, freeImageFormat, flags, width, height, originalWidth, originalHeight, average, frames,
        )
        return ConversionPlan(header, chosen, directMip = exactMip != null)
    }

    private fun readMipBytes(input: TexInput, mip: MipHeader, format: Int): ByteArray {
        input.position = mip.offset
        val packed = ByteArray(mip.compressedSize).also(input::readFully)
        if (mip.compression == 0) return packed
        val raw = try {
            Lz4Block.decompress(packed, mip.unpackedSize)
        } catch (_: IllegalArgumentException) {
            throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
        } catch (_: ArithmeticException) {
            throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
        }
        if (raw.size != mip.unpackedSize) {
            throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
        }
        return raw
    }

    private fun readFrames(input: TexInput, format: Int): ByteArray {
        val remaining = input.remaining
        if (remaining !in 53L..(21L + 32L * 65536L)) {
            throw UnsupportedTextureException(TextureRejection.FRAMES, format = format)
        }
        val table = ByteArray(remaining.toInt()).also(input::readFully)
        val data = ByteBuffer.wrap(table).order(ByteOrder.LITTLE_ENDIAN)
        val magic = ByteArray(HEADER_MAGIC_SIZE).also { data.get(it) }.toString(Charsets.US_ASCII)
        if (magic != "TEXS0003\u0000") throw UnsupportedTextureException(TextureRejection.FRAMES, format = format)
        val count = data.int
        if (count !in 1..65536 || table.size != 21 + count * 32) {
            throw UnsupportedTextureException(TextureRejection.FRAMES, format = format)
        }
        if (data.int !in 1..16384 || data.int !in 1..16384) {
            throw UnsupportedTextureException(TextureRejection.FRAMES, format = format)
        }
        repeat(count) {
            if (data.int != 0) throw UnsupportedTextureException(TextureRejection.FRAMES, format = format)
            val duration = data.float
            if (!duration.isFinite() || duration <= 0f) {
                throw UnsupportedTextureException(TextureRejection.FRAMES, format = format)
            }
            repeat(6) {
                if (data.float !in -16384f..16384f) {
                    throw UnsupportedTextureException(TextureRejection.FRAMES, format = format)
                }
            }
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
            else -> throw UnsupportedTextureException(TextureRejection.FORMAT, format = format)
        }
        return size.toInt()
    }

    private fun decodeImage(
        bytes: ByteArray,
        mipWidth: Int,
        mipHeight: Int,
        divisor: Int,
        width: Int,
        height: Int,
        format: Int,
        freeImageFormat: Int,
    ): ByteArray {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth != mipWidth || bounds.outHeight != mipHeight) {
            throw UnsupportedTextureException(
                TextureRejection.IMAGE_FORMAT,
                format = format,
                imageFormat = freeImageFormat,
            )
        }
        val options = BitmapFactory.Options().apply { inSampleSize = divisor }
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            ?: throw UnsupportedTextureException(
                TextureRejection.IMAGE_FORMAT,
                format = format,
                imageFormat = freeImageFormat,
            )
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

    private fun buildOutputHeader(header: TextureHeader, mip: OutputMip): ByteArray {
        val buffer = ByteBuffer.allocate(OUTPUT_HEADER_SIZE).order(ByteOrder.LITTLE_ENDIAN)
        buffer.put("TEXV0005\u0000".toByteArray(Charsets.US_ASCII))
        buffer.put("TEXI0001\u0000".toByteArray(Charsets.US_ASCII))
        buffer.putInt(mip.format)
        buffer.putInt(header.flags)
        buffer.putInt(header.width)
        buffer.putInt(header.height)
        buffer.putInt(header.originalWidth)
        buffer.putInt(header.originalHeight)
        buffer.putInt(header.averageColor)
        buffer.put("TEXB0004\u0000".toByteArray(Charsets.US_ASCII))
        buffer.putInt(1)
        buffer.putInt(-1)
        buffer.putInt(0)
        buffer.putInt(1)
        buffer.putInt(mip.width)
        buffer.putInt(mip.height)
        buffer.putInt(1)
        buffer.putInt(mip.bytes.size)
        buffer.putInt(0)
        check(buffer.position() == OUTPUT_HEADER_SIZE)
        return buffer.array()
    }

    private fun writeToFile(output: File, header: TextureHeader, mip: OutputMip) {
        val prefix = buildOutputHeader(header, mip)
        val compressedSize: Int
        BufferedOutputStream(output.outputStream(), 64 shl 10).use { out ->
            out.write(prefix)
            compressedSize = Lz4Block.compress(mip.bytes, out)
            if (header.frames.isNotEmpty()) out.write(header.frames)
        }
        RandomAccessFile(output, "rw").use { raf ->
            raf.seek(COMPRESSED_SIZE_OFFSET.toLong())
            raf.write(littleInt(compressedSize))
        }
    }

    private fun writeToBytes(header: TextureHeader, mip: OutputMip): ByteArray {
        val prefix = buildOutputHeader(header, mip)
        val out = ByteArrayOutputStream(minOf(mip.bytes.size, 64 shl 10) + OUTPUT_HEADER_SIZE + header.frames.size)
        out.write(prefix)
        val compressedSize = Lz4Block.compress(mip.bytes, out)
        if (header.frames.isNotEmpty()) out.write(header.frames)
        val result = out.toByteArray()
        littleInt(compressedSize).copyInto(result, COMPRESSED_SIZE_OFFSET)
        return result
    }

    private fun littleInt(value: Int) = ByteBuffer.allocate(4)
        .order(ByteOrder.LITTLE_ENDIAN).putInt(value).array()

    private fun TexInput.readMagic(): String {
        val bytes = ByteArray(HEADER_MAGIC_SIZE).also(::readFully)
        return bytes.toString(Charsets.US_ASCII)
    }

    private fun TexInput.readIntLE(): Int {
        val bytes = ByteArray(4).also(::readFully)
        return ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).int
    }
}

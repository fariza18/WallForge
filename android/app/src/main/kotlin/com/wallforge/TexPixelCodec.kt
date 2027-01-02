package com.wallforge

import java.nio.ByteBuffer
import java.nio.ByteOrder

internal object TexPixelCodec {
    private enum class Dxt { DXT1, DXT3, DXT5 }

    fun decodeAndDownsample(
        format: Int,
        raw: ByteArray,
        sourceWidth: Int,
        sourceHeight: Int,
        width: Int,
        height: Int,
    ): ByteArray = when (format) {
        0 -> downsampleRgba(raw, sourceWidth, sourceHeight, width, height)
        1 -> decodeAndDownsampleRgb888(raw, sourceWidth, sourceHeight, width, height)
        4 -> decodeAndDownsampleDxt(raw, sourceWidth, sourceHeight, width, height, Dxt.DXT5)
        6 -> decodeAndDownsampleDxt(raw, sourceWidth, sourceHeight, width, height, Dxt.DXT3)
        7 -> decodeAndDownsampleDxt(raw, sourceWidth, sourceHeight, width, height, Dxt.DXT1)
        else -> throw UnsupportedTextureException(TextureRejection.FORMAT, format = format)
    }

    private fun downsampleRgba(
        input: ByteArray,
        sourceWidth: Int,
        sourceHeight: Int,
        width: Int,
        height: Int,
    ): ByteArray {
        val expected = sourceWidth.toLong() * sourceHeight * 4
        if (input.size.toLong() != expected) {
            throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = 0)
        }
        if (width == sourceWidth && height == sourceHeight) return input
        val output = ByteArray(width * height * 4)
        for (y in 0 until height) {
            val top = y * sourceHeight / height
            val bottom = ((y + 1) * sourceHeight / height).coerceAtLeast(top + 1)
            for (x in 0 until width) {
                val left = x * sourceWidth / width
                val right = ((x + 1) * sourceWidth / width).coerceAtLeast(left + 1)
                val count = (right - left) * (bottom - top)
                val target = (y * width + x) * 4
                for (channel in 0..3) {
                    var sum = 0
                    for (sy in top until bottom) for (sx in left until right) {
                        sum += input[(sy * sourceWidth + sx) * 4 + channel].toInt() and 0xff
                    }
                    output[target + channel] = (sum / count).toByte()
                }
            }
        }
        return output
    }

    private fun decodeAndDownsampleRgb888(
        input: ByteArray,
        sourceWidth: Int,
        sourceHeight: Int,
        width: Int,
        height: Int,
    ): ByteArray {
        val expected = sourceWidth.toLong() * sourceHeight * 3
        if (input.size.toLong() != expected) {
            throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = 1)
        }
        val output = ByteArray(width * height * 4)
        if (width == sourceWidth && height == sourceHeight) {
            for (index in 0 until width * height) {
                val source = index * 3
                val target = index * 4
                output[target] = input[source]
                output[target + 1] = input[source + 1]
                output[target + 2] = input[source + 2]
                output[target + 3] = 0xff.toByte()
            }
            return output
        }
        for (y in 0 until height) {
            val top = y * sourceHeight / height
            val bottom = ((y + 1) * sourceHeight / height).coerceAtLeast(top + 1)
            for (x in 0 until width) {
                val left = x * sourceWidth / width
                val right = ((x + 1) * sourceWidth / width).coerceAtLeast(left + 1)
                val count = (right - left) * (bottom - top)
                val target = (y * width + x) * 4
                for (channel in 0..2) {
                    var sum = 0
                    for (sy in top until bottom) for (sx in left until right) {
                        sum += input[(sy * sourceWidth + sx) * 3 + channel].toInt() and 0xff
                    }
                    output[target + channel] = (sum / count).toByte()
                }
                output[target + 3] = 0xff.toByte()
            }
        }
        return output
    }

    // Decode DXT in 4-row strips during downsampling to avoid allocating a full-resolution RGBA buffer.
    private fun decodeAndDownsampleDxt(
        input: ByteArray,
        sourceWidth: Int,
        sourceHeight: Int,
        width: Int,
        height: Int,
        type: Dxt,
    ): ByteArray {
        val format = when (type) {
            Dxt.DXT5 -> 4
            Dxt.DXT3 -> 6
            Dxt.DXT1 -> 7
        }
        val blockBytes = if (type == Dxt.DXT1) 8 else 16
        val blocksX = (sourceWidth + 3) / 4
        val blocksY = (sourceHeight + 3) / 4
        if (input.size.toLong() != blocksX.toLong() * blocksY * blockBytes) {
            throw UnsupportedTextureException(TextureRejection.PAYLOAD, format = format)
        }
        val output = ByteArray(width * height * 4)
        if (width == sourceWidth && height == sourceHeight) {
            for (blockY in 0 until blocksY) {
                decodeDxtBlockRow(input, sourceWidth, sourceHeight, blocksX, blockY, type, output, blockY * 4)
            }
            return output
        }
        val strips = HashMap<Int, ByteArray>(4)
        for (y in 0 until height) {
            val top = y * sourceHeight / height
            val bottom = ((y + 1) * sourceHeight / height).coerceAtLeast(top + 1)
            val firstBlock = top / 4
            val lastBlock = (bottom - 1) / 4
            strips.keys.removeAll { it < firstBlock }
            for (blockY in firstBlock..lastBlock) {
                strips.getOrPut(blockY) {
                    val stripRows = minOf(4, sourceHeight - blockY * 4)
                    ByteArray(sourceWidth * stripRows * 4).also { strip ->
                        decodeDxtBlockRow(input, sourceWidth, sourceHeight, blocksX, blockY, type, strip, 0)
                    }
                }
            }
            for (x in 0 until width) {
                val left = x * sourceWidth / width
                val right = ((x + 1) * sourceWidth / width).coerceAtLeast(left + 1)
                val count = (right - left) * (bottom - top)
                val target = (y * width + x) * 4
                for (channel in 0..3) {
                    var sum = 0
                    for (sy in top until bottom) {
                        val strip = strips.getValue(sy / 4)
                        val rowBase = (sy % 4) * sourceWidth
                        for (sx in left until right) {
                            sum += strip[(rowBase + sx) * 4 + channel].toInt() and 0xff
                        }
                    }
                    output[target + channel] = (sum / count).toByte()
                }
            }
        }
        return output
    }

    private fun decodeDxtBlockRow(
        input: ByteArray,
        width: Int,
        height: Int,
        blocksX: Int,
        blockY: Int,
        type: Dxt,
        output: ByteArray,
        outputStartRow: Int,
    ) {
        val blockBytes = if (type == Dxt.DXT1) 8 else 16
        val stripRows = minOf(4, height - blockY * 4)
        var cursor = blockY * blocksX * blockBytes
        for (blockX in 0 until blocksX) {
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
                val localY = pixel / 4
                if (x >= width || localY >= stripRows) continue
                val color = colors[((indices ushr (pixel * 2)) and 3).toInt()]
                val a = alpha?.get(pixel) ?: color[3]
                val target = ((outputStartRow + localY) * width + x) * 4
                output[target] = color[0].toByte()
                output[target + 1] = color[1].toByte()
                output[target + 2] = color[2].toByte()
                output[target + 3] = a.toByte()
            }
            check(cursor == colorOffset + 8)
        }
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

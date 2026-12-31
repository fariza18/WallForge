package com.wallforge

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

internal object SceneVideoTexture {
    // A desktop movie is stored as a single uncompressed mip. Its byte count
    // has no relation to the decoded pixel size or to the bitmap memory limit.
    fun convertIfVideo(source: File, output: File): Boolean {
        if (source.length() < 95) return false
        return RandomAccessFile(source, "r").use { file ->
            val header = ByteArray(91).also(file::readFully)
            val data = ByteBuffer.wrap(header).order(ByteOrder.LITTLE_ENDIAN)
            if (data.getInt(18) != 0) return false
            if (header.decodeToString(0, 18) != "TEXV0005\u0000TEXI0001\u0000") return false
            val version = when (header.decodeToString(46, 55)) {
                "TEXB0003\u0000" -> 3
                "TEXB0004\u0000" -> 4
                else -> return false
            }
            data.position(55)
            if (data.int != 1) return false
            val format = data.int
            val marker = if (version == 4) data.int else 0
            if (marker !in 0..1 || (format != -1 && format != 35)) return false
            if (marker == 0 && data.getInt(22) and 32 == 0) return false
            if (data.int != 1) return false
            file.seek(data.position().toLong())
            // TEXB0004 can prefix the mip with 1, 2, a NUL-terminated condition and 1.
            var width = file.readLE()
            var height = file.readLE()
            var compression = file.readLE()
            if (version == 4 && (marker == 1 || format == 35) && width == 1 && height == 2 && compression != 0) {
                file.seek(file.filePointer - 4)
                val limit = minOf(file.length() - 24, file.filePointer + 65536)
                while (true) {
                    require(file.filePointer < limit)
                    if (file.readUnsignedByte() == 0) break
                }
                require(file.readLE() == 1)
                width = file.readLE()
                height = file.readLE()
                compression = file.readLE()
            }
            if (compression != 0) return false
            val unpacked = file.readLE()
            val size = file.readLE()
            val offset = file.filePointer
            file.seek(offset + 4)
            if (file.readInt() != FTYP) return false
            require(data.getInt(22) and 4 == 0)
            for (i in 26..38 step 4) require(data.getInt(i) in 1..16384)
            require(width in 1..16384 && height in 1..16384)
            require(size > 0 && (unpacked == 0 || unpacked == size) && file.length() == offset + size.toLong())
            checkMovie(file, offset)
            // Keep existing v4 video headers verbatim; v3 has no conditional metadata.
            output.outputStream().buffered().use { out ->
                source.inputStream().use { input ->
                    if (version == 3) {
                        header[53] = '4'.code.toByte()
                        out.write(header, 0, 63)
                        out.write(ByteArray(4))
                        require(input.skip(63) == 63L)
                    }
                    val remaining = file.length() - if (version == 3) 63 else 0
                    require(input.copyTo(out, 64 * 1024) == remaining)
                }
            }
            true
        }
    }

    private const val FTYP = 0x66747970
    private fun RandomAccessFile.readLE() = Integer.reverseBytes(readInt())

    private fun checkMovie(file: RandomAccessFile, start: Long) {
        var cursor = start
        val end = file.length()
        var movie = false
        var media = false
        var boxes = 0
        while (cursor < end) {
            require(++boxes <= 65536 && end - cursor >= 8)
            file.seek(cursor)
            val size = file.readInt().toLong() and 0xffffffffL
            val type = file.readInt()
            val length = when (size) {
                0L -> end - cursor
                1L -> file.readLong()
                else -> size
            }
            val prefix = if (size == 1L) 16 else 8
            require(length >= prefix && length <= end - cursor)
            when (type) {
                FTYP -> require(length >= prefix + 8)
                0x6d6f6f76 -> movie = length > prefix // moov
                0x6d646174 -> media = length > prefix // mdat
            }
            cursor += length
        }
        require(movie && media)
    }
}

package com.wallforge

internal data class VideoWallpaperGeometry(
    val positionScaleX: Float = 1f,
    val positionScaleY: Float = 1f,
    val textureScaleX: Float = 1f,
    val textureScaleY: Float = 1f,
    val textureOffsetX: Float = 0f,
    val textureOffsetY: Float = 0f,
)

internal fun videoWallpaperGeometry(
    videoWidth: Int,
    videoHeight: Int,
    surfaceWidth: Int,
    surfaceHeight: Int,
    scaling: String,
    cropX: Float = 0.5f,
    cropY: Float = 0.5f,
): VideoWallpaperGeometry {
    if (videoWidth <= 0 || videoHeight <= 0 || surfaceWidth <= 0 || surfaceHeight <= 0) {
        return VideoWallpaperGeometry()
    }

    val videoAspect = videoWidth.toFloat() / videoHeight
    val surfaceAspect = surfaceWidth.toFloat() / surfaceHeight
    if (videoAspect > surfaceAspect) {
        val ratio = surfaceAspect / videoAspect
        return if (scaling == "fit") {
            VideoWallpaperGeometry(positionScaleY = ratio)
        } else {
            VideoWallpaperGeometry(
                textureScaleX = ratio,
                textureOffsetX = (cropX.coerceIn(0f, 1f) - 0.5f) * (1f - ratio),
            )
        }
    }

    val ratio = videoAspect / surfaceAspect
    return if (scaling == "fit") {
        VideoWallpaperGeometry(positionScaleX = ratio)
    } else {
        VideoWallpaperGeometry(
            textureScaleY = ratio,
                // SurfaceTexture flips Y, so the normalized UI value runs in the opposite direction.
                textureOffsetY = (0.5f - cropY.coerceIn(0f, 1f)) * (1f - ratio),
        )
    }
}

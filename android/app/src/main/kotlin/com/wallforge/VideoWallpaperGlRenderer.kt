package com.wallforge

import android.graphics.SurfaceTexture
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

internal class VideoWallpaperGlRenderer(
    output: Surface,
    width: Int,
    height: Int,
    initialScaling: String,
    initialRotation: Int,
    private val main: Handler,
    private val onReady: (Surface) -> Unit,
    private val onFailure: (Throwable) -> Unit,
) {
    private val thread = HandlerThread("VideoWallpaperGL").apply { start() }
    private val gl = Handler(thread.looper)

    @Volatile private var closed = false
    @Volatile private var failureReported = false
    @Volatile private var input: Surface? = null

    private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var config: EGLConfig? = null
    private var context: EGLContext = EGL14.EGL_NO_CONTEXT
    private var window: EGLSurface = EGL14.EGL_NO_SURFACE
    private var target: Surface? = null
    private var textureSource: SurfaceTexture? = null
    private var textureSurface: Surface? = null
    private var textureId = 0
    private var program = 0
    private var positionAttribute = -1
    private var textureAttribute = -1
    private var textureMatrixUniform = -1
    private var positionScaleUniform = -1
    private var textureScaleUniform = -1
    private var textureOffsetUniform = -1
    private var samplerUniform = -1
    private var rotationUniform = -1
    private var surfaceWidth = width
    private var surfaceHeight = height
    private var videoWidth = 1
    private var videoHeight = 1
    private var scaling = initialScaling
    private var rotation = initialRotation.takeIf { it in setOf(0, 90, 180, 270) } ?: 0
    @Volatile private var cropX = 0.5f
    @Volatile private var cropY = 0.5f
    private var hasFrame = false
    private var acceptingFrames = false
    private val transform = FloatArray(16)
    private val positions = floatBuffer(
        floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f),
    )
    private val coordinates = floatBuffer(floatArrayOf(0f, 0f, 1f, 0f, 0f, 1f, 1f, 1f))

    val inputSurface: Surface?
        get() = input?.takeIf { it.isValid }

    init {
        gl.post { initialize(output, width, height) }
    }

    fun resizeOutput(output: Surface, width: Int, height: Int) {
        postGl { bindOutput(output, width, height) }
    }

    fun setVideoSize(width: Int, height: Int) {
        if (width <= 0 || height <= 0) return
        postGl {
            videoWidth = width
            videoHeight = height
            textureSource?.setDefaultBufferSize(width, height)
            drawCurrentFrame()
        }
    }

    fun setScaling(value: String) {
        postGl {
            scaling = value
            drawCurrentFrame()
        }
    }

    fun setCrop(x: Float, y: Float) {
        postGl {
            cropX = x.coerceIn(0f, 1f)
            cropY = y.coerceIn(0f, 1f)
            drawCurrentFrame()
        }
    }

    fun setRotation(value: Int) {
        postGl {
            rotation = value.takeIf { it in setOf(0, 90, 180, 270) } ?: 0
            drawCurrentFrame()
        }
    }

    fun enableVideoFrames() {
        postGl { acceptingFrames = true }
    }

    fun drawFallback() {
        postGl {
            acceptingFrames = false
            hasFrame = false
            drawCurrentFrame()
        }
    }

    fun close() {
        if (closed) return
        closed = true
        if (Thread.currentThread() === thread) {
            releaseGl()
            thread.quitSafely()
            return
        }
        val released = CountDownLatch(1)
        if (gl.post {
                try {
                    releaseGl()
                } finally {
                    released.countDown()
                }
            }
        ) {
            released.await(1, TimeUnit.SECONDS)
        }
        thread.quitSafely()
    }

    private fun initialize(output: Surface, width: Int, height: Int) {
        try {
            display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            check(display != EGL14.EGL_NO_DISPLAY) { eglError("eglGetDisplay") }
            val versions = IntArray(2)
            check(EGL14.eglInitialize(display, versions, 0, versions, 1)) {
                eglError("eglInitialize")
            }
            check(EGL14.eglBindAPI(EGL14.EGL_OPENGL_ES_API)) { eglError("eglBindAPI") }

            val configs = arrayOfNulls<EGLConfig>(1)
            val count = IntArray(1)
            val attributes = intArrayOf(
                EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_NONE,
            )
            check(EGL14.eglChooseConfig(display, attributes, 0, configs, 0, 1, count, 0)) {
                eglError("eglChooseConfig")
            }
            config = configs.firstOrNull() ?: error("eglChooseConfig returned no config")
            context = EGL14.eglCreateContext(
                display,
                requireNotNull(config),
                EGL14.EGL_NO_CONTEXT,
                intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE),
                0,
            )
            check(context != EGL14.EGL_NO_CONTEXT) { eglError("eglCreateContext") }
            bindOutput(output, width, height)
            createProgram()
            createInputSurface()
            drawCurrentFrame()
            main.post {
                val source = inputSurface
                if (!closed && source != null) onReady(source)
            }
        } catch (error: Throwable) {
            reportFailure(error)
        }
    }

    private fun createInputSurface() {
        val textures = IntArray(1)
        GLES20.glGenTextures(1, textures, 0)
        textureId = textures[0]
        check(textureId != 0) { "Unable to create video texture" }
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
        GLES20.glTexParameteri(
            GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
            GLES20.GL_TEXTURE_MIN_FILTER,
            GLES20.GL_LINEAR,
        )
        GLES20.glTexParameteri(
            GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
            GLES20.GL_TEXTURE_MAG_FILTER,
            GLES20.GL_LINEAR,
        )
        GLES20.glTexParameteri(
            GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
            GLES20.GL_TEXTURE_WRAP_S,
            GLES20.GL_CLAMP_TO_EDGE,
        )
        GLES20.glTexParameteri(
            GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
            GLES20.GL_TEXTURE_WRAP_T,
            GLES20.GL_CLAMP_TO_EDGE,
        )
        textureSource = SurfaceTexture(textureId).also { source ->
            source.setDefaultBufferSize(videoWidth, videoHeight)
            source.setOnFrameAvailableListener({ frame -> renderFrame(frame) }, gl)
        }
        textureSurface = Surface(textureSource).also { input = it }
    }

    private fun createProgram() {
        val vertex = compileShader(
            GLES20.GL_VERTEX_SHADER,
            """
                attribute vec4 aPosition;
                attribute vec2 aTextureCoordinate;
                uniform mat4 uTextureMatrix;
                uniform vec2 uPositionScale;
                uniform vec2 uTextureScale;
                uniform vec2 uTextureOffset;
                uniform mat2 uRotation;
                varying vec2 vTextureCoordinate;
                void main() {
                    gl_Position = vec4(uRotation * (aPosition.xy * uPositionScale), 0.0, 1.0);
                    vec2 coordinate =
                        (aTextureCoordinate - vec2(0.5)) * uTextureScale + vec2(0.5) + uTextureOffset;
                    vTextureCoordinate = (uTextureMatrix * vec4(coordinate, 0.0, 1.0)).xy;
                }
            """.trimIndent(),
        )
        val fragment = compileShader(
            GLES20.GL_FRAGMENT_SHADER,
            """
                #extension GL_OES_EGL_image_external : require
                precision mediump float;
                uniform samplerExternalOES uTexture;
                varying vec2 vTextureCoordinate;
                void main() {
                    gl_FragColor = texture2D(uTexture, vTextureCoordinate);
                }
            """.trimIndent(),
        )
        program = GLES20.glCreateProgram()
        GLES20.glAttachShader(program, vertex)
        GLES20.glAttachShader(program, fragment)
        GLES20.glLinkProgram(program)
        GLES20.glDeleteShader(vertex)
        GLES20.glDeleteShader(fragment)
        val linked = IntArray(1)
        GLES20.glGetProgramiv(program, GLES20.GL_LINK_STATUS, linked, 0)
        check(linked[0] == GLES20.GL_TRUE) {
            "Unable to link wallpaper shader: ${GLES20.glGetProgramInfoLog(program)}"
        }
        positionAttribute = GLES20.glGetAttribLocation(program, "aPosition")
        textureAttribute = GLES20.glGetAttribLocation(program, "aTextureCoordinate")
        textureMatrixUniform = GLES20.glGetUniformLocation(program, "uTextureMatrix")
        positionScaleUniform = GLES20.glGetUniformLocation(program, "uPositionScale")
        textureScaleUniform = GLES20.glGetUniformLocation(program, "uTextureScale")
        textureOffsetUniform = GLES20.glGetUniformLocation(program, "uTextureOffset")
        rotationUniform = GLES20.glGetUniformLocation(program, "uRotation")
        samplerUniform = GLES20.glGetUniformLocation(program, "uTexture")
    }

    private fun compileShader(type: Int, source: String): Int {
        val shader = GLES20.glCreateShader(type)
        GLES20.glShaderSource(shader, source)
        GLES20.glCompileShader(shader)
        val compiled = IntArray(1)
        GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, compiled, 0)
        if (compiled[0] != GLES20.GL_TRUE) {
            val message = GLES20.glGetShaderInfoLog(shader)
            GLES20.glDeleteShader(shader)
            error("Unable to compile wallpaper shader: $message")
        }
        return shader
    }

    private fun bindOutput(output: Surface, width: Int, height: Int) {
        check(output.isValid) { "Wallpaper output surface is invalid" }
        if (target !== output || window == EGL14.EGL_NO_SURFACE) {
            destroyWindowSurface()
            window = EGL14.eglCreateWindowSurface(
                display,
                requireNotNull(config),
                output,
                intArrayOf(EGL14.EGL_NONE),
                0,
            )
            check(window != EGL14.EGL_NO_SURFACE) { eglError("eglCreateWindowSurface") }
            target = output
        }
        surfaceWidth = width
        surfaceHeight = height
        drawCurrentFrame()
    }

    private fun renderFrame(source: SurfaceTexture) {
        if (closed || failureReported || source !== textureSource) return
        try {
            makeCurrent()
            source.updateTexImage()
            source.getTransformMatrix(transform)
            hasFrame = acceptingFrames
            drawCurrentFrame()
        } catch (error: Throwable) {
            reportFailure(error)
        }
    }

    private fun drawCurrentFrame() {
        if (closed || window == EGL14.EGL_NO_SURFACE) return
        try {
            makeCurrent()
            GLES20.glViewport(0, 0, surfaceWidth, surfaceHeight)
            GLES20.glClearColor(16f / 255f, 18f / 255f, 22f / 255f, 1f)
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
            if (hasFrame) drawVideo()
            check(EGL14.eglSwapBuffers(display, window)) { eglError("eglSwapBuffers") }
        } catch (error: Throwable) {
            reportFailure(error)
        }
    }

    private fun drawVideo() {
        val geometry = videoWallpaperGeometry(
            videoWidth,
            videoHeight,
            if (rotation % 180 == 0) surfaceWidth else surfaceHeight,
            if (rotation % 180 == 0) surfaceHeight else surfaceWidth,
            scaling,
            cropX,
            cropY,
        )
        GLES20.glUseProgram(program)
        GLES20.glEnableVertexAttribArray(positionAttribute)
        GLES20.glVertexAttribPointer(positionAttribute, 2, GLES20.GL_FLOAT, false, 0, positions)
        GLES20.glEnableVertexAttribArray(textureAttribute)
        GLES20.glVertexAttribPointer(textureAttribute, 2, GLES20.GL_FLOAT, false, 0, coordinates)
        GLES20.glUniformMatrix4fv(textureMatrixUniform, 1, false, transform, 0)
        GLES20.glUniform2f(
            positionScaleUniform,
            geometry.positionScaleX,
            geometry.positionScaleY,
        )
        GLES20.glUniform2f(
            textureScaleUniform,
            geometry.textureScaleX,
            geometry.textureScaleY,
        )
        GLES20.glUniform2f(textureOffsetUniform, geometry.textureOffsetX, geometry.textureOffsetY)
        val rotationMatrix = when (rotation) {
            90 -> floatArrayOf(0f, -1f, 1f, 0f)
            180 -> floatArrayOf(-1f, 0f, 0f, -1f)
            270 -> floatArrayOf(0f, 1f, -1f, 0f)
            else -> floatArrayOf(1f, 0f, 0f, 1f)
        }
        GLES20.glUniformMatrix2fv(rotationUniform, 1, false, rotationMatrix, 0)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
        GLES20.glUniform1i(samplerUniform, 0)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(positionAttribute)
        GLES20.glDisableVertexAttribArray(textureAttribute)
    }

    private fun makeCurrent() {
        check(
            EGL14.eglMakeCurrent(display, window, window, context),
        ) { eglError("eglMakeCurrent") }
    }

    private fun destroyWindowSurface() {
        if (display == EGL14.EGL_NO_DISPLAY || window == EGL14.EGL_NO_SURFACE) return
        EGL14.eglMakeCurrent(
            display,
            EGL14.EGL_NO_SURFACE,
            EGL14.EGL_NO_SURFACE,
            EGL14.EGL_NO_CONTEXT,
        )
        EGL14.eglDestroySurface(display, window)
        window = EGL14.EGL_NO_SURFACE
        target = null
    }

    private fun reportFailure(error: Throwable) {
        if (failureReported || closed) return
        failureReported = true
        releaseGl()
        main.post {
            if (!closed) onFailure(error)
        }
    }

    private fun releaseGl() {
        runCatching { textureSource?.setOnFrameAvailableListener(null) }
        runCatching { textureSurface?.release() }
        textureSurface = null
        input = null
        runCatching { textureSource?.release() }
        textureSource = null
        if (display != EGL14.EGL_NO_DISPLAY) {
            if (window != EGL14.EGL_NO_SURFACE && context != EGL14.EGL_NO_CONTEXT) {
                runCatching { makeCurrent() }
            }
            if (textureId != 0) runCatching { GLES20.glDeleteTextures(1, intArrayOf(textureId), 0) }
            if (program != 0) runCatching { GLES20.glDeleteProgram(program) }
            textureId = 0
            program = 0
            destroyWindowSurface()
            if (context != EGL14.EGL_NO_CONTEXT) {
                EGL14.eglDestroyContext(display, context)
                context = EGL14.EGL_NO_CONTEXT
            }
            EGL14.eglTerminate(display)
            EGL14.eglReleaseThread()
            display = EGL14.EGL_NO_DISPLAY
        }
    }

    private fun postGl(action: () -> Unit) {
        if (closed || failureReported) return
        gl.post {
            if (closed || failureReported) return@post
            try {
                action()
            } catch (error: Throwable) {
                reportFailure(error)
            }
        }
    }

    private fun eglError(operation: String) =
        "$operation failed with EGL error 0x${EGL14.eglGetError().toString(16)}"

    private fun floatBuffer(values: FloatArray): FloatBuffer =
        ByteBuffer.allocateDirect(values.size * Float.SIZE_BYTES)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .apply { put(values); position(0) }
}

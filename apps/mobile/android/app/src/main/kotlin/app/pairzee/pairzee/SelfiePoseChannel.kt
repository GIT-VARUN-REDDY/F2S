package app.pairzee.pairzee

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.YuvImage
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/** On-device feedback only. The server still validates the submitted camera evidence. */
internal class SelfiePoseChannel(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.pairzee/selfie_pose")
    private val detectorInstance = lazy { FaceDetection.getClient(
        FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
            .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
            .setMinFaceSize(0.2f)
            .build()
    ) }

    private val detector by detectorInstance

    init {
        channel.setMethodCallHandler { call, result ->
            val bytes = call.argument<ByteArray>("bytes")
            val w = call.argument<Int>("width") ?: 0
            val h = call.argument<Int>("height") ?: 0
            val rotation = call.argument<Int>("rotation") ?: -1
            if (bytes == null || w !in 2..1280 || h !in 2..1280 ||
                w % 2 != 0 || h % 2 != 0 || bytes.size != w * h * 3 / 2 ||
                rotation !in listOf(0, 90, 180, 270)
            ) {
                bytes?.fill(0)
                result.error("INVALID_FRAME", null, null)
            } else if (call.method == "jpeg") {
                try {
                    result.success(jpeg(bytes, w, h, rotation))
                } catch (_: Exception) {
                    result.error("CAPTURE_FAILED", null, null)
                } finally {
                    bytes.fill(0)
                }
            } else if (call.method == "pose") {
                try {
                    detector.process(InputImage.fromByteArray(bytes, w, h, rotation, InputImage.IMAGE_FORMAT_NV21))
                        .addOnCompleteListener { task ->
                            try {
                                if (!task.isSuccessful) {
                                    result.error("FACE_SCAN_FAILED", null, null)
                                    return@addOnCompleteListener
                                }
                                val faces = task.result
                                val face = faces.singleOrNull()
                                val eyeA = face?.getLandmark(FaceLandmark.LEFT_EYE)?.position
                                val eyeB = face?.getLandmark(FaceLandmark.RIGHT_EYE)?.position
                                val nose = face?.getLandmark(FaceLandmark.NOSE_BASE)?.position
                                val imageWidth = if (rotation % 180 == 0) w else h
                                val imageHeight = if (rotation % 180 == 0) h else w
                                val box = face?.boundingBox
                                if (eyeA == null || eyeB == null || nose == null || box == null ||
                                    box.width() < 100 || box.height() < 100 || box.left < 0 ||
                                    box.right > imageWidth || box.top < 0 || box.bottom > imageHeight
                                ) {
                                    result.success(null)
                                    return@addOnCompleteListener
                                }
                                // Sort by image x, not viewer or anatomical side. The server measures
                                // the same signed nose projection in the unmirrored JPEG.
                                val (a, b) = if (eyeA.x < eyeB.x) eyeA to eyeB else eyeB to eyeA
                                val dx = b.x - a.x
                                val dy = b.y - a.y
                                val norm = dx * dx + dy * dy
                                val pose = ((nose.x - a.x) * dx + (nose.y - a.y) * dy) / norm - 0.5f
                                result.success(pose.toDouble().takeIf { norm > 400f && it.isFinite() })
                            } finally {
                                bytes.fill(0)
                            }
                        }
                } catch (_: Exception) {
                    bytes.fill(0)
                    result.error("FACE_SCAN_FAILED", null, null)
                }
            } else {
                bytes.fill(0)
                result.notImplemented()
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        if (detectorInstance.isInitialized()) detector.close()
    }

    private fun jpeg(bytes: ByteArray, w: Int, h: Int, rotation: Int): ByteArray {
        val raw = ByteArrayOutputStream().use { out ->
            check(YuvImage(bytes, ImageFormat.NV21, w, h, null).compressToJpeg(Rect(0, 0, w, h), 91, out))
            out.toByteArray()
        }
        if (rotation == 0 && maxOf(w, h) <= 640) return raw
        try {
            val source = requireNotNull(BitmapFactory.decodeByteArray(raw, 0, raw.size))
            try {
                val matrix = Matrix().apply { postRotate(rotation.toFloat()) }
                val upright = Bitmap.createBitmap(source, 0, 0, source.width, source.height, matrix, true)
                try {
                    val maxSide = maxOf(upright.width, upright.height)
                    val sized = if (maxSide > 640) Bitmap.createScaledBitmap(
                        upright, maxOf(1, upright.width * 640 / maxSide),
                        maxOf(1, upright.height * 640 / maxSide), true,
                    ) else upright
                    try {
                        return ByteArrayOutputStream().use { out ->
                            check(sized.compress(Bitmap.CompressFormat.JPEG, 89, out))
                            out.toByteArray()
                        }
                    } finally {
                        if (sized !== upright) sized.recycle()
                    }
                } finally {
                    if (upright !== source) upright.recycle()
                }
            } finally {
                source.recycle()
            }
        } finally {
            raw.fill(0)
        }
    }
}

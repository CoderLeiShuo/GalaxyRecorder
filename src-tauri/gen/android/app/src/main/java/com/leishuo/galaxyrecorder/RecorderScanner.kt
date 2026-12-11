package com.leishuo.galaxyrecorder

import android.app.Activity
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.drawable.GradientDrawable
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.InputMethodManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.OnBackPressedCallback
import androidx.appcompat.app.AppCompatActivity
import com.google.zxing.BarcodeFormat
import com.journeyapps.barcodescanner.BarcodeCallback
import com.journeyapps.barcodescanner.BarcodeResult
import com.journeyapps.barcodescanner.CameraPreview
import com.journeyapps.barcodescanner.DecoratedBarcodeView
import com.journeyapps.barcodescanner.DefaultDecoderFactory
import com.journeyapps.barcodescanner.Size
import com.journeyapps.barcodescanner.camera.CenterCropStrategy

/** 扫码浮层的结果。 */
sealed class ScanOutcome {
    /** 扫到了内容。 */
    data class Scanned(val text: String) : ScanOutcome()

    /** 用户主动取消。 */
    object Cancelled : ScanOutcome()

    /** 扫码失败，例如相机被其它应用占用。 */
    data class Failed(val message: String) : ScanOutcome()
}

/**
 * 应用内扫码浮层：半透明遮罩盖在当前界面上，中间是居中的正方形取景卡片。
 *
 * 之前用的是 zxing 自带的 CaptureActivity。库清单里把那个 Activity 固定成
 * `android:screenOrientation="sensorLandscape"`，所以扫码页一打开就是横屏全屏；
 * 横屏下预览容器是宽的，而 zxing 的取景框只做「不高于宽」的修正，最终变成扁横条，
 * 看起来像在扫条形码。
 *
 * 改成应用内浮层后：
 * - 不再另起全屏页面，原界面在半透明遮罩后仍然可见；
 * - 取景框由 [RecorderScanFrame] 统一按短边算成正方形，横竖屏都不会变形；
 * - 相机预览用 TextureView，才能被圆角卡片裁剪并与遮罩正常合成。
 */
class RecorderScanner(private val activity: Activity, private val onResult: (ScanOutcome) -> Unit) {
    companion object {
        /** 扫码卡片边长相对屏幕宽度的比例。 */
        const val CARD_WIDTH_RATIO = 0.78f

        /** 扫码卡片边长相对屏幕高度的比例上限，给提示与按钮留出空间。 */
        const val CARD_HEIGHT_RATIO = 0.58f

        /** 浮层遮罩颜色，半透明黑，底下的界面仍然可见。 */
        private const val SCRIM = 0x8c000000.toInt()
    }

    private var overlay: FrameLayout? = null
    private var scanner: DecoratedBarcodeView? = null
    private var backCallback: OnBackPressedCallback? = null
    private var cameraRunning = false
    private var delivered = false

    /** 浮层是否还在显示。 */
    val isActive: Boolean get() = overlay != null

    /** 视图与相机操作必须在主线程，插件命令不一定在主线程触发。 */
    private fun onMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else activity.runOnUiThread(block)
    }

    /** 显示扫码浮层。 */
    fun start() = onMain {
        try {
            show()
        } catch (error: Exception) {
            fail("无法启动扫码：${error.message ?: "相机初始化失败"}")
        }
    }

    private fun show() {
        if (overlay != null) return
        val root = activity.findViewById<ViewGroup>(android.R.id.content) ?: return
        val density = activity.resources.displayMetrics.density
        fun dp(value: Int) = (value * density).toInt()
        // 收起软键盘，避免输入法把浮层挤到屏幕上方。
        (activity.getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager)
            ?.hideSoftInputFromWindow(activity.currentFocus?.windowToken, 0)

        val decorated = DecoratedBarcodeView(activity).apply {
            getStatusView()?.visibility = View.GONE
            getBarcodeView().apply {
                val preview = this
                // TextureView 才能被圆角卡片裁剪，并和半透明遮罩正常合成。
                setUseTextureView(true)
                setPreviewScalingStrategy(CenterCropStrategy())
                // 取景框必须先于相机预览尺寸确定，否则 zxing 会退回默认的横向扁框。
                addOnLayoutChangeListener { _, left, top, right, bottom, _, _, _, _ ->
                    val side = RecorderScanFrame.side((right - left).toFloat(), (bottom - top).toFloat())
                    if (side > 0f) preview.setFramingRectSize(Size(side.toInt(), side.toInt()))
                }
                addStateListener(object : CameraPreview.StateListener {
                    override fun previewSized() {}
                    override fun previewStarted() {}
                    override fun previewStopped() {}
                    override fun cameraClosed() {}
                    override fun cameraError(error: Exception) {
                        fail("无法打开相机：${error.message ?: "相机可能正被其它应用占用"}")
                    }
                })
            }
            setDecoderFactory(DefaultDecoderFactory(listOf(BarcodeFormat.QR_CODE)))
            decodeSingle(object : BarcodeCallback {
                override fun barcodeResult(result: BarcodeResult) {
                    finish(ScanOutcome.Scanned(result.text))
                }
            })
        }

        val brackets = ScanBrackets(activity)
        val cardView = FrameLayout(activity).apply {
            background = GradientDrawable().apply {
                cornerRadius = dp(20).toFloat()
                setColor(Color.BLACK)
            }
            clipToOutline = true
            addView(decorated, FrameLayout.LayoutParams(-1, -1))
            addView(brackets, FrameLayout.LayoutParams(-1, -1))
            addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> startCamera() }
        }
        val hint = TextView(activity).apply {
            text = "扫描车机热点二维码"
            setTextColor(Color.WHITE)
            textSize = 15f
            gravity = Gravity.CENTER
            setPadding(0, dp(16), 0, 0)
        }
        val cancel = TextView(activity).apply {
            text = "取消"
            setTextColor(Color.WHITE)
            textSize = 15f
            gravity = Gravity.CENTER
            setPadding(dp(26), dp(11), dp(26), dp(11))
            background = GradientDrawable().apply {
                cornerRadius = dp(24).toFloat()
                setColor(0x33ffffff)
            }
            setOnClickListener { finish(ScanOutcome.Cancelled) }
        }
        val column = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            addView(cardView, LinearLayout.LayoutParams(1, 1).apply { gravity = Gravity.CENTER_HORIZONTAL })
            addView(hint, LinearLayout.LayoutParams(-1, -2))
            addView(cancel, LinearLayout.LayoutParams(-2, -2).apply { topMargin = dp(14) })
        }
        val overlayView = FrameLayout(activity).apply {
            setBackgroundColor(SCRIM)
            isClickable = true
            isFocusable = true
            // 抬高层级，确保浮层盖在 WebView 之上。
            elevation = 100f
            setOnClickListener { finish(ScanOutcome.Cancelled) }
            addView(column, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER))
            addOnLayoutChangeListener { _, left, top, right, bottom, _, _, _, _ ->
                val width = right - left
                val height = bottom - top
                if (width <= 0 || height <= 0) return@addOnLayoutChangeListener
                val side = minOf(width * CARD_WIDTH_RATIO, height * CARD_HEIGHT_RATIO).toInt().coerceAtLeast(1)
                val params = cardView.layoutParams
                if (params.width != side || params.height != side) {
                    cardView.layoutParams = LinearLayout.LayoutParams(side, side).apply { gravity = Gravity.CENTER_HORIZONTAL }
                }
            }
        }

        overlay = overlayView
        scanner = decorated
        backCallback = object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() { finish(ScanOutcome.Cancelled) }
        }.also { (activity as? AppCompatActivity)?.onBackPressedDispatcher?.addCallback(it) }
        root.addView(overlayView, FrameLayout.LayoutParams(-1, -1))
    }

    /** 关闭浮层并回传结果。 */
    fun close() = onMain { finish(ScanOutcome.Cancelled) }

    /** 活动暂停时释放相机。 */
    fun pauseCamera() = onMain {
        if (!cameraRunning) return@onMain
        cameraRunning = false
        scanner?.pause()
    }

    /** 活动恢复时重新打开相机。 */
    fun resumeCamera() = onMain {
        if (!isActive || cameraRunning) return@onMain
        startCamera()
    }

    private fun startCamera() {
        if (cameraRunning || !isActive) return
        val view = scanner ?: return
        if (view.width <= 0 || view.height <= 0) return
        cameraRunning = true
        try {
            view.resume()
        } catch (error: Exception) {
            cameraRunning = false
            fail("无法打开相机：${error.message ?: "相机可能正被其它应用占用"}")
        }
    }

    private fun fail(message: String) {
        finish(ScanOutcome.Failed(message))
    }

    private fun finish(outcome: ScanOutcome) {
        if (delivered) return
        delivered = true
        cameraRunning = false
        scanner?.pause()
        scanner = null
        overlay?.let { (it.parent as? ViewGroup)?.removeView(it) }
        overlay = null
        backCallback?.remove()
        backCallback = null
        onResult(outcome)
    }

    /** 取景框四角标记，跟随 [RecorderScanFrame] 的正方形计算。 */
    private class ScanBrackets(context: Context) : View(context) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 3f, resources.displayMetrics)
            color = 0xff3b76f2.toInt()
        }

        override fun onDraw(canvas: Canvas) {
            val rect = RecorderScanFrame.square(width.toFloat(), height.toFloat())
            if (rect[2] <= rect[0] || rect[3] <= rect[1]) return
            val frame = RectF(rect[0], rect[1], rect[2], rect[3])
            val length = minOf(frame.width(), frame.height()) * 0.2f
            val right = frame.right
            val bottom = frame.bottom
            canvas.drawLine(frame.left, frame.top, frame.left + length, frame.top, paint)
            canvas.drawLine(frame.left, frame.top, frame.left, frame.top + length, paint)
            canvas.drawLine(right - length, frame.top, right, frame.top, paint)
            canvas.drawLine(right, frame.top, right, frame.top + length, paint)
            canvas.drawLine(frame.left, bottom - length, frame.left, bottom, paint)
            canvas.drawLine(frame.left, bottom, frame.left + length, bottom, paint)
            canvas.drawLine(right - length, bottom, right, bottom, paint)
            canvas.drawLine(right, bottom - length, right, bottom, paint)
        }
    }
}

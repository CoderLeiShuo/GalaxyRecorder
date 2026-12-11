package com.leishuo.galaxyrecorder

/**
 * 扫码取景框的几何计算。
 *
 * zxing 自带的取景框直接沿用相机预览算出的矩形，横屏时容器是宽的，取景框就成了
 * 扁横条，看起来像在扫条形码。这里改成按容器短边取正方形，屏幕方向不再影响取景框形状。
 *
 * 纯 Kotlin 实现，不依赖 Android 框架，便于用 JVM 单元测试覆盖。
 */
object RecorderScanFrame {
    /** 取景框边长占容器短边的比例。 */
    const val RATIO = 0.72f

    /**
     * 计算正方形取景框的边长。
     *
     * @param width 容器宽度（像素）
     * @param height 容器高度（像素）
     * @param ratio 边长占短边的比例
     * @return 边长（像素），容器尺寸无效时返回 0
     */
    fun side(width: Float, height: Float, ratio: Float = RATIO): Float {
        if (width <= 0f || height <= 0f) return 0f
        return minOf(width, height) * ratio
    }

    /**
     * 计算居中的正方形取景框。
     *
     * @param width 容器宽度（像素）
     * @param height 容器高度（像素）
     * @param ratio 边长占短边的比例
     * @return left、top、right、bottom 四个坐标（像素）
     */
    fun square(width: Float, height: Float, ratio: Float = RATIO): FloatArray {
        val side = side(width, height, ratio)
        if (side <= 0f) return floatArrayOf(0f, 0f, 0f, 0f)
        val left = (width - side) / 2f
        val top = (height - side) / 2f
        return floatArrayOf(left, top, left + side, top + side)
    }
}

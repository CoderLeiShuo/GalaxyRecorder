package com.leishuo.galaxyrecorder

import org.junit.Test
import org.junit.Assert.*

class RecorderScanFrameTest {
  @Test fun keepsTheFramingRectSquareInPortrait(){
    val rect = RecorderScanFrame.square(1080f, 1920f)
    val side = rect[2] - rect[0]
    assertEquals(side, rect[3] - rect[1], 0.001f)
    assertEquals(1080f * RecorderScanFrame.RATIO, side, 0.001f)
    assertEquals((1080f - side) / 2f, rect[0], 0.001f)
    assertEquals((1920f - side) / 2f, rect[1], 0.001f)
  }
  @Test fun keepsTheFramingRectSquareInLandscape(){
    // 横屏时容器是宽的，取景框仍然按短边取正方形，不会变成扁横条。
    val rect = RecorderScanFrame.square(1920f, 1080f)
    val side = rect[2] - rect[0]
    assertEquals(side, rect[3] - rect[1], 0.001f)
    assertEquals(1080f * RecorderScanFrame.RATIO, side, 0.001f)
    assertEquals((1920f - side) / 2f, rect[0], 0.001f)
    assertEquals((1080f - side) / 2f, rect[1], 0.001f)
  }
  @Test fun centresTheFramingRect(){
    val rect = RecorderScanFrame.square(1000f, 1000f, 0.5f)
    assertEquals(250f, rect[0], 0.001f)
    assertEquals(250f, rect[1], 0.001f)
    assertEquals(750f, rect[2], 0.001f)
    assertEquals(750f, rect[3], 0.001f)
  }
  @Test fun handlesEmptyContainers(){
    assertEquals(0f, RecorderScanFrame.side(0f, 100f), 0.001f)
    assertEquals(0f, RecorderScanFrame.side(100f, -1f), 0.001f)
    assertArrayEquals(floatArrayOf(0f, 0f, 0f, 0f), RecorderScanFrame.square(0f, 0f), 0.001f)
  }
}

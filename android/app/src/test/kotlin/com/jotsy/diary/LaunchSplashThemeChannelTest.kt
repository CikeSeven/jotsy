package com.jotsy.diary

import android.content.Context
import androidx.core.content.ContextCompat
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.File

@RunWith(RobolectricTestRunner::class)
class LaunchSplashThemeChannelTest {
  private lateinit var context: Context
  private lateinit var recordFile: File

  @Before
  fun setUp() {
    context = RuntimeEnvironment.getApplication()
    recordFile = File(context.noBackupFilesDir, "launch_splash_theme")
    recordFile.delete()
  }

  @After
  fun tearDown() {
    recordFile.delete()
  }

  @Test
  @Config(sdk = [29])
  fun belowAndroid13IgnoresRecordAndFallsBackToLaunchBackground() {
    recordFile.writeText("0 ${BuildConfig.VERSION_CODE}")
    assertNull(LaunchSplashThemeChannel.recordedSlot(context))
    assertEquals(
      ContextCompat.getColor(context, R.color.launch_background),
      LaunchSplashThemeChannel.resolveBackgroundColor(context),
    )
  }

  @Test
  @Config(sdk = [33])
  fun android13ResolvesRecordedSlotBackgroundColor() {
    // 无记录时回退默认启动背景色。
    assertNull(LaunchSplashThemeChannel.recordedSlot(context))
    val defaultBackground = ContextCompat.getColor(context, R.color.launch_background)
    assertEquals(defaultBackground, LaunchSplashThemeChannel.resolveBackgroundColor(context))

    // 写入合法档位 2（对应 R.array.launch_splash_themes 第 2 项）：返回该档闪屏背景色。
    recordFile.writeText("2 ${BuildConfig.VERSION_CODE}")
    assertEquals(2, LaunchSplashThemeChannel.recordedSlot(context))
    val themes = context.resources.obtainTypedArray(R.array.launch_splash_themes)
    val expectedColor = try {
      val themeId = themes.getResourceId(2, 0)
      val attrs = context.obtainStyledAttributes(
        themeId,
        intArrayOf(android.R.attr.windowSplashScreenBackground),
      )
      try {
        attrs.getColor(0, defaultBackground)
      } finally {
        attrs.recycle()
      }
    } finally {
      themes.recycle()
    }
    assertEquals(expectedColor, LaunchSplashThemeChannel.resolveBackgroundColor(context))
  }

  @Test
  @Config(sdk = [33])
  fun android13FallsBackSafelyOnCorruptedOrOutOfRangeRecord() {
    val defaultBackground = ContextCompat.getColor(context, R.color.launch_background)

    recordFile.writeText("not-a-number")
    assertNull(LaunchSplashThemeChannel.recordedSlot(context))
    assertEquals(defaultBackground, LaunchSplashThemeChannel.resolveBackgroundColor(context))

    recordFile.writeText("9999 ${BuildConfig.VERSION_CODE}")
    assertEquals(9999, LaunchSplashThemeChannel.recordedSlot(context))
    assertEquals(defaultBackground, LaunchSplashThemeChannel.resolveBackgroundColor(context))

    recordFile.writeText("-1 ${BuildConfig.VERSION_CODE}")
    assertNull(LaunchSplashThemeChannel.recordedSlot(context))
    assertEquals(defaultBackground, LaunchSplashThemeChannel.resolveBackgroundColor(context))
  }
}

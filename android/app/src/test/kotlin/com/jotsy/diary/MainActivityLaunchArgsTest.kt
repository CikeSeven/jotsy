package com.jotsy.diary

import android.content.Context
import android.os.Bundle
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentActivity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Simulates an Activity holding a Fragment restored via FragmentManager savedInstanceState
 * (the exact "Don't keep activities" / process recreation path where FlutterFragmentActivity
 * reuses the restored FlutterFragment without calling createFlutterFragment()).
 */
class TestRestoredFlutterFragment : Fragment() {
  var argsSeenInOnAttach: List<String>? = null
  var argsSeenInOnStart: List<String>? = null

  override fun onAttach(context: Context) {
    super.onAttach(context)
    argsSeenInOnAttach =
      arguments?.getStringArrayList(MainActivity.ARG_DART_ENTRYPOINT_ARGS)?.toList()
  }

  override fun onStart() {
    super.onStart()
    argsSeenInOnStart =
      arguments?.getStringArrayList(MainActivity.ARG_DART_ENTRYPOINT_ARGS)?.toList()
  }
}

class TestRestoreHostActivity : FragmentActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    val sanitizer = if (savedInstanceState != null) {
      MainActivity.installRestoredFragmentLaunchArgSanitizer(
        supportFragmentManager,
        matchesFragment = { it is TestRestoredFlutterFragment },
      )
    } else {
      null
    }
    super.onCreate(savedInstanceState)
    if (sanitizer != null) {
      supportFragmentManager.unregisterFragmentLifecycleCallbacks(sanitizer)
      MainActivity.sanitizeRestoredFlutterFragments(
        supportFragmentManager,
        matchesFragment = { it is TestRestoredFlutterFragment },
      )
    }
  }
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33])
class MainActivityLaunchArgsTest {
  @Test
  fun stripColdStartLaunchArgsRemovesBrandAndSplashThemeWhileKeepingCustomArgs() {
    val withCustom = Bundle().apply {
      putStringArrayList(
        MainActivity.ARG_DART_ENTRYPOINT_ARGS,
        arrayListOf(
          "--custom-flag",
          MainActivity.LAUNCH_BRAND_MARK_ARG,
          "${MainActivity.LAUNCH_SPLASH_THEME_ARG_PREFIX}12",
        ),
      )
    }
    MainActivity.stripColdStartLaunchArgs(withCustom)
    assertEquals(
      listOf("--custom-flag"),
      withCustom.getStringArrayList(MainActivity.ARG_DART_ENTRYPOINT_ARGS),
    )

    val onlyColdStart = Bundle().apply {
      putStringArrayList(
        MainActivity.ARG_DART_ENTRYPOINT_ARGS,
        arrayListOf(
          MainActivity.LAUNCH_BRAND_MARK_ARG,
          "${MainActivity.LAUNCH_SPLASH_THEME_ARG_PREFIX}4",
        ),
      )
    }
    MainActivity.stripColdStartLaunchArgs(onlyColdStart)
    assertNull(onlyColdStart.getStringArrayList(MainActivity.ARG_DART_ENTRYPOINT_ARGS))
  }

  @Test
  fun savedInstanceStateRecreationStripsLaunchArgsBeforeFragmentOnAttachAndOnStart() {
    // 1. 首次冷启动：Fragment 带着 --launch-brand-mark 与 --launch-splash-theme 正常启动。
    val initialController = Robolectric.buildActivity(TestRestoreHostActivity::class.java).setup()
    val initialActivity = initialController.get()
    val initialFragment = TestRestoredFlutterFragment().apply {
      arguments = Bundle().apply {
        putStringArrayList(
          MainActivity.ARG_DART_ENTRYPOINT_ARGS,
          arrayListOf(
            MainActivity.LAUNCH_BRAND_MARK_ARG,
            "${MainActivity.LAUNCH_SPLASH_THEME_ARG_PREFIX}7",
            "--keep-me",
          ),
        )
      }
    }
    initialActivity.supportFragmentManager
      .beginTransaction()
      .add(initialFragment, "flutter_fragment")
      .commitNow()
    assertEquals(
      listOf(
        MainActivity.LAUNCH_BRAND_MARK_ARG,
        "${MainActivity.LAUNCH_SPLASH_THEME_ARG_PREFIX}7",
        "--keep-me",
      ),
      initialFragment.argsSeenInOnStart,
    )

    // 2. 模拟“不保留活动”：保存状态并销毁旧 Activity。
    val savedState = Bundle()
    initialController.pause().stop().saveInstanceState(savedState).destroy()

    // 3. 经 savedInstanceState 重建：FragmentManager 复用保存的 Fragment，但冷启动参数
    //    在 onAttach 与 onStart（引擎读取 getDartEntrypointArgs）之前即已被剥离。
    val restoredController =
      Robolectric.buildActivity(TestRestoreHostActivity::class.java)
        .create(savedState)
        .start()
        .resume()
    val restoredFragment = restoredController.get().supportFragmentManager
      .findFragmentByTag("flutter_fragment") as TestRestoredFlutterFragment

    assertEquals(listOf("--keep-me"), restoredFragment.argsSeenInOnAttach)
    assertEquals(listOf("--keep-me"), restoredFragment.argsSeenInOnStart)
  }
}

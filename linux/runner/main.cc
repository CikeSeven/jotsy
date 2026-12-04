#include "my_application.h"

#if defined(__GLIBC__)
#include <cstdlib>
#include <malloc.h>
#endif

int main(int argc, char** argv) {
#if defined(__GLIBC__)
  // Tune glibc malloc before GTK / Flutter engine threads spawn:
  // - Cap arenas to 2 (unless overridden via MALLOC_ARENA_MAX) so multi-core
  //   systems do not retain dozens of fragmented 64 MiB per-thread arenas;
  // - Keep trim and mmap thresholds tight (128 KiB) so large transient buffers
  //   (decoded images, JSON snapshots, exports) return pages to the OS promptly.
  if (std::getenv("MALLOC_ARENA_MAX") == nullptr) {
    mallopt(M_ARENA_MAX, 2);
  }
  mallopt(M_TRIM_THRESHOLD, 128 * 1024);
  mallopt(M_MMAP_THRESHOLD, 128 * 1024);
#endif

  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}

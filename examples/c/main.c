#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <stdlib.h>

#include "gecko_view.h"

static gv_session* g_session;

/* Default page: the test page shipped in the bundle's Resources. */
static const char* default_url(char* buffer, size_t size) {
  CFURLRef url = CFBundleCopyResourceURL(CFBundleGetMainBundle(), CFSTR("test-page"), CFSTR("html"), NULL);
  if (!url) return "about:blank";
  CFStringRef string = CFURLGetString(url);
  if (!CFStringGetCString(string, buffer, (CFIndex)size, kCFStringEncodingUTF8)) buffer[0] = 0;
  CFRelease(url);
  return buffer[0] ? buffer : "about:blank";
}

static void on_page_start(gv_session* s, const char* url, void* ud) {
  printf("[c] page start: %s\n", url);
}

static void on_page_stop(gv_session* s, bool success, void* ud) {
  printf("[c] page stop, success=%d\n", success);
}

static void on_location_change(gv_session* s, const char* url, void* ud) {
  printf("[c] location: %s\n", url);
}

/* Automation shared by all examples: GV_CLICK_AT="x,y" [GV_CLICK_AFTER=6] clicks at a point of the page,
 * GV_SNAPSHOT=file.png [GV_SNAPSHOT_AFTER=10] (alias GV_SHOT) saves the page as a PNG and exits. */
static void do_click(void* ctx) {
  double x = 0, y = 0;
  if (sscanf((const char*)ctx, "%lf,%lf", &x, &y) == 2) {
    gv_session_click(g_session, x, y);
    printf("[c] clicked at %g,%g\n", x, y);
  }
}

static void take_snapshot(void* path) {
  bool ok = gv_session_save_snapshot(g_session, (const char*)path);
  printf("[c] snapshot %s: %s\n", ok ? "saved" : "FAILED", (const char*)path);
  exit(ok ? 0 : 1);
}

static double env_seconds(const char* name, double fallback) {
  const char* v = getenv(name);
  return v ? atof(v) : fallback;
}

static void on_ready(void* ud) {
  g_session = gv_session_create();

  gv_session_callbacks callbacks = {
      .struct_size = sizeof(callbacks),
      .on_page_start = on_page_start,
      .on_page_stop = on_page_stop,
      .on_location_change = on_location_change,
  };
  gv_session_set_callbacks(g_session, &callbacks);

  gv_session_use_default_prompts(g_session);
  if (!gv_session_open(g_session)) {
    fprintf(stderr, "[c] could not open session\n");
    exit(1);
  }
  int width = 900, height = 640;  /* GV_SIZE=WxH overrides the window size */
  if (getenv("GV_SIZE")) sscanf(getenv("GV_SIZE"), "%dx%d", &width, &height);
  gv_session_show_in_window(g_session, width, height, "GeckoView (C example)");

  char buffer[2048];
  const char* url = getenv("GV_URL");
  gv_session_load_uri(g_session, url ? url : default_url(buffer, sizeof(buffer)));

  const char* click = getenv("GV_CLICK_AT");
  if (click) {
    dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(env_seconds("GV_CLICK_AFTER", 6) * NSEC_PER_SEC)),
                     dispatch_get_main_queue(), (void*)click, do_click);
  }
  const char* shot = getenv("GV_SNAPSHOT") ? getenv("GV_SNAPSHOT") : getenv("GV_SHOT");
  if (shot) {
    dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(env_seconds("GV_SNAPSHOT_AFTER", 10) * NSEC_PER_SEC)),
                     dispatch_get_main_queue(), (void*)shot, take_snapshot);
  }
}

int main(int argc, char** argv) {
  return gv_run(argc, argv, on_ready, NULL);
}

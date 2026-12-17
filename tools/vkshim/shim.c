// Stands in for libMoltenVK.dylib, which Wine's win32u.so opens by name, and hands every Vulkan
// call to KosmicKrisp (libvulkan_kosmickrisp.dylib in the same folder). KosmicKrisp is a plain
// driver: it exports only the vk_icd* entry points, not the vkGet*ProcAddr ones Wine looks up.
// Build: clang -arch x86_64 -O2 -dynamiclib -install_name @rpath/libMoltenVK.dylib -o ../../kosmickrisp/libMoltenVK.dylib shim.c
#include <dlfcn.h>
#include <libgen.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/param.h>
#include <time.h>

typedef void (*fn)(void);
typedef fn (*gipa_t)(void *, const char *);

static gipa_t icd_gipa;
static void *last_instance;
static fn keep(fn *real, fn f, fn ours) { if (!f) return NULL; *real = f; return ours; }

__attribute__((constructor)) static void load(void) {
  Dl_info me;
  char dir[MAXPATHLEN], path[MAXPATHLEN];
  if (!dladdr((void *)load, &me)) return;
  strlcpy(dir, me.dli_fname, sizeof dir);
  snprintf(path, sizeof path, "%s/libvulkan_kosmickrisp.dylib", dirname(dir));
  void *h = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (!h) { fprintf(stderr, "vkshim: %s\n", dlerror()); return; }
  int (*negotiate)(uint32_t *) = (int (*)(uint32_t *))dlsym(h, "vk_icdNegotiateLoaderICDInterfaceVersion");
  uint32_t version = 5;
  if (negotiate) negotiate(&version);
  icd_gipa = (gipa_t)dlsym(h, "vk_icdGetInstanceProcAddr");
  fprintf(stderr, "vkshim: using %s\n", path);
}

// What to blame for a stutter: time spent compiling pipelines (shaders) and the graphics memory in use.
static fn real_pipelines, real_alloc, real_free;
static atomic_ullong compile_ns, compiled, live_bytes;
static uint64_t now_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

static int create_pipelines(void *dev, uint64_t cache, uint32_t n, const void *infos, const void *alloc, uint64_t *out) {
  uint64_t t = now_ns();
  int r = ((int (*)(void *, uint64_t, uint32_t, const void *, const void *, uint64_t *))real_pipelines)(dev, cache, n, infos, alloc, out);
  compile_ns += now_ns() - t;
  compiled += n;
  return r;
}

enum { SLOTS = 1 << 16 };  // sizes of live allocations, by handle (open addressing)
static struct { uint64_t handle, size; } slots[SLOTS];
static pthread_mutex_t slots_lock = PTHREAD_MUTEX_INITIALIZER;
static void track(uint64_t handle, uint64_t size) {  // size 0: freed
  pthread_mutex_lock(&slots_lock);
  for (unsigned i = (handle * 0x9E3779B97F4A7C15ull) >> 48, k = 0; k < SLOTS; i = (i + 1) % SLOTS, k++) {
    if (size ? slots[i].size == 0 : slots[i].handle == handle) {
      if (size) live_bytes += size; else live_bytes -= slots[i].size;
      slots[i].handle = handle;
      slots[i].size = size;
      break;
    }
    if (!size && !slots[i].handle) break;
  }
  pthread_mutex_unlock(&slots_lock);
}

struct alloc_info { int type; const void *next; uint64_t size; uint32_t memory_type; };
static int allocate(void *dev, const struct alloc_info *info, const void *alloc, uint64_t *out) {
  int r = ((int (*)(void *, const void *, const void *, uint64_t *))real_alloc)(dev, info, alloc, out);
  if (!r) track(*out, info->size);
  else fprintf(stderr, "vkshim: allocating %llu MB failed: %d\n", info->size >> 20, r);
  return r;
}
static void release(void *dev, uint64_t memory, const void *alloc) {
  if (memory) track(memory, 0);
  ((void (*)(void *, uint64_t, const void *))real_free)(dev, memory, alloc);
}

// Prints the frame rate every 1.5 s in the format of Wine's +fps output, for watch_game.sh, and
// every gap of more than 0.3 s between two frames.
static fn real_present;
static int present(void *queue, const void *info) {
  static uint64_t t0;
  static unsigned frames;
  static uint64_t last, last_ns, last_n;
  uint64_t now = now_ns(), ns = compile_ns, n = compiled;
  if (last && now - last > 300000000ull)
    fprintf(stderr, "vkshim: stall %llu ms: compiled %llu pipelines in %llu ms, graphics memory %llu MB\n",
            (now - last) / 1000000, n - last_n, (ns - last_ns) / 1000000, live_bytes >> 20);
  last = now; last_ns = ns; last_n = n;
  frames++;
  if (!t0) { t0 = now; frames = 0; }
  else if (now - t0 > 1500000000ull) {
    fprintf(stderr, "vkshim: graphics memory %llu MB, %llu pipelines compiled in %llu ms\n", live_bytes >> 20, n, ns / 1000000);
    fprintf(stderr, "vkshim: @ approx %.2ffps\n", frames * 1e9 / (now - t0));
    t0 = now; frames = 0;
  }
  return ((int (*)(void *, const void *))real_present)(queue, info);
}

__attribute__((visibility("default"))) fn vkGetDeviceProcAddr(void *device, const char *name) {
  static gipa_t gdpa;
  if (!gdpa && icd_gipa && last_instance) gdpa = (gipa_t)icd_gipa(last_instance, "vkGetDeviceProcAddr");
  fn f = gdpa ? gdpa(device, name) : NULL;
  if (!f) return NULL;
  if (!strcmp(name, "vkQueuePresentKHR")) return keep(&real_present, f, (fn)present);
  if (!strcmp(name, "vkCreateGraphicsPipelines")) return keep(&real_pipelines, f, (fn)create_pipelines);
  if (!strcmp(name, "vkAllocateMemory")) return keep(&real_alloc, f, (fn)allocate);
  if (!strcmp(name, "vkFreeMemory")) return keep(&real_free, f, (fn)release);
  return f;
}

// Says in the log why an instance could not be created.
struct instance_info { int type; const void *next; uint32_t flags; const void *app; uint32_t nlayers; const char *const *layers; uint32_t nexts; const char *const *exts; };
struct app_info { int type; const void *next; const char *app; uint32_t app_version; const char *engine; uint32_t engine_version, api; };
// Wine's win32u makes a Vulkan 1.0 instance for itself but then calls 1.1 functions through it.
// MoltenVK allows that; KosmicKrisp returns no function, and Wine crashes while holding its display
// lock, which later freezes the game when it goes fullscreen. So always ask for at least 1.3.
static int create_instance(const struct instance_info *orig, const void *alloc, void **out) {
  const uint32_t v13 = (1u << 22) | (3u << 12);
  struct instance_info copy = *orig, *ci = &copy;
  struct app_info app = {0};
  if (orig->app) app = *(const struct app_info *)orig->app;
  if (app.api < v13) app.api = v13;
  copy.app = &app;
  int (*real)(const void *, const void *, void **) = (int (*)(const void *, const void *, void **))icd_gipa(NULL, "vkCreateInstance");
  int r = real(ci, alloc, out);
  if (r) {
    fprintf(stderr, "vkshim: vkCreateInstance failed: %d, flags %x, extensions:", r, ci->flags);
    for (uint32_t i = 0; i < ci->nexts; i++) fprintf(stderr, " %s", ci->exts[i]);
    fprintf(stderr, "\n");
  }
  return r;
}

// Wine's winemac.so looks this one up as an exported symbol; without it, it falls back to
// VK_MVK_macos_surface, which only MoltenVK has.
__attribute__((visibility("default"))) int vkCreateMetalSurfaceEXT(void *instance, const void *info, const void *alloc, void *out) {
  int (*real)(void *, const void *, const void *, void *) =
      icd_gipa ? (int (*)(void *, const void *, const void *, void *))icd_gipa(instance, "vkCreateMetalSurfaceEXT") : NULL;
  return real ? real(instance, info, alloc, out) : -7;  // VK_ERROR_EXTENSION_NOT_PRESENT
}

// KosmicKrisp has no wireframe/point fill (fillModeNonSolid), but DXVK refuses to start without it,
// although it only uses it when a game asks for wireframe. So report it as supported, and take it
// out again when the device is created, because the driver rejects features it doesn't have.
enum { FILL_MODE_NON_SOLID = 13, FEATURES2 = 1000059000 };  // index in VkPhysicalDeviceFeatures; sType
struct features2 { int type; struct features2 *next; uint32_t f[55]; };
struct device_info { int type; struct features2 *next; uint32_t flags, nqueues; const void *queues; uint32_t nlayers; const void *layers; uint32_t nexts; const char *const *exts; uint32_t *features; };

// The driver's own functions, kept when Wine looks them up. Wine makes a second, Vulkan 1.0 instance
// for itself that doesn't have all of them, so they can't be looked up later on the latest instance.
static fn real_features, real_features2, real_create_device;

static void get_features(void *pd, uint32_t *f) {
  ((void (*)(void *, uint32_t *))real_features)(pd, f);
  f[FILL_MODE_NON_SOLID] = 1;
}

static void get_features2(void *pd, struct features2 *f) {
  ((void (*)(void *, struct features2 *))real_features2)(pd, f);
  f->f[FILL_MODE_NON_SOLID] = 1;
}

static int create_device(void *pd, const struct device_info *ci, const void *alloc, void **out) {
  uint32_t *flag[2] = {0}, saved[2];
  if (ci->features) flag[0] = &ci->features[FILL_MODE_NON_SOLID];
  for (struct features2 *n = ci->next; n; n = n->next)
    if (n->type == FEATURES2) flag[1] = &n->f[FILL_MODE_NON_SOLID];
  for (int i = 0; i < 2; i++) if (flag[i]) { saved[i] = *flag[i]; *flag[i] = 0; }
  int r = ((int (*)(void *, const void *, const void *, void **))real_create_device)(pd, ci, alloc, out);
  for (int i = 0; i < 2; i++) if (flag[i]) *flag[i] = saved[i];
  if (r) {
    fprintf(stderr, "vkshim: vkCreateDevice failed: %d, extensions:", r);
    for (uint32_t i = 0; i < ci->nexts; i++) fprintf(stderr, " %s", ci->exts[i]);
    fprintf(stderr, "\n");
  }
  return r;
}

__attribute__((visibility("default"))) fn vkGetInstanceProcAddr(void *instance, const char *name) {
  if (instance) last_instance = instance;
  if (!strcmp(name, "vkGetInstanceProcAddr")) return (fn)vkGetInstanceProcAddr;
  if (!strcmp(name, "vkGetDeviceProcAddr")) return (fn)vkGetDeviceProcAddr;
  if (!strcmp(name, "vkCreateInstance") && icd_gipa) return (fn)create_instance;
  if (icd_gipa && instance) {
    if (!strcmp(name, "vkGetPhysicalDeviceFeatures")) return keep(&real_features, icd_gipa(instance, name), (fn)get_features);
    if (!strcmp(name, "vkGetPhysicalDeviceFeatures2") || !strcmp(name, "vkGetPhysicalDeviceFeatures2KHR")) return keep(&real_features2, icd_gipa(instance, name), (fn)get_features2);
    if (!strcmp(name, "vkCreateDevice")) return keep(&real_create_device, icd_gipa(instance, name), (fn)create_device);
  }
  return icd_gipa ? icd_gipa(instance, name) : NULL;
}

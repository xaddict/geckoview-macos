/* Bundle executable that embeds the Python interpreter: Gecko locates its resources from
 * the executable's own bundle, so Python must run as the bundle's main executable.
 * PYTHON_HOME and LIBPYTHON are supplied at build time; GV_PYTHONHOME and GV_LIBPYTHON override them
 * (geckoview-run sets them for the interpreter it was started with). */
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char** argv) {
  const char* home = getenv("GV_PYTHONHOME");
  const char* libpython = getenv("GV_LIBPYTHON");
#ifdef PYTHON_HOME
  if (!home) home = PYTHON_HOME;
#endif
#ifdef LIBPYTHON
  if (!libpython) libpython = LIBPYTHON;
#endif
  if (!home || !libpython) {
    fprintf(stderr, "launcher: set GV_PYTHONHOME and GV_LIBPYTHON (or run geckoview-run)\n");
    return 1;
  }
  setenv("PYTHONHOME", home, 1);
  void* lib = dlopen(libpython, RTLD_NOW | RTLD_GLOBAL);
  if (!lib) {
    fprintf(stderr, "launcher: %s\n", dlerror());
    return 1;
  }
  int (*bytes_main)(int, char**) = (int (*)(int, char**))dlsym(lib, "Py_BytesMain");
  if (!bytes_main) {
    fprintf(stderr, "launcher: Py_BytesMain not found\n");
    return 1;
  }
  return bytes_main(argc, argv);
}

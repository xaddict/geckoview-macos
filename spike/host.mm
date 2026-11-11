#include "mozilla/Bootstrap.h"
#include <cstdio>

int main(int argc, char** argv) {
  auto bootstrap = mozilla::GetBootstrap();
  if (bootstrap.isErr()) {
    fprintf(stderr, "Couldn't load XPCOM.\n");
    return 255;
  }
  auto b = bootstrap.unwrap();
  b->NS_LogInit();
  mozilla::BootstrapConfig config;
  config.appData = nullptr;
  config.appDataPath = getenv("GV_APP_INI");
  int rc = b->XRE_main(argc, argv, config);
  b->NS_LogTerm();
  return rc;
}

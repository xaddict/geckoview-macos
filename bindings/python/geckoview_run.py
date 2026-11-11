"""geckoview-run script.py (or python -m geckoview_run script.py) [args]: runs a script inside the bundled Gecko app.

Gecko finds its helpers and resources from the running executable's bundle, so the script has to run as
the main executable of an app bundle that ships inside this package (it embeds the Python interpreter
this command was started with). Arguments after the script name are the script's own (sys.argv[1:]).
"""

import os
import sys
import sysconfig
from pathlib import Path



def main():
    exe = Path(__file__).resolve().parent / "geckoview/_app/GeckoView.app/Contents/MacOS/gv-python"
    if not exe.exists():
        sys.exit("geckoview-run: this installation does not include the Gecko runtime (build the wheel with tools/make-wheel.py)")
    if len(sys.argv) < 2:
        sys.exit("usage: geckoview-run script.py [args...]")

    libpython = Path(sysconfig.get_config_var("LIBDIR")) / sysconfig.get_config_var("LDLIBRARY")
    if not libpython.exists():
        sys.exit(f"geckoview: {libpython} not found; a Python built with a shared libpython is required")
    env = dict(os.environ)
    env["GV_PYTHONHOME"] = sys.base_prefix
    env["GV_LIBPYTHON"] = str(libpython)
    env["PYTHONPATH"] = os.pathsep.join([p for p in sys.path if p] + ([env["PYTHONPATH"]] if env.get("PYTHONPATH") else []))
    os.execve(exe, [str(exe)] + sys.argv[1:], env)


if __name__ == "__main__":
    main()

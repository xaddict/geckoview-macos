import os
import sys
from pathlib import Path

import geckoview


def default_url():
    """The test page shipped in the bundle's Resources (this script is in Resources/python)."""
    page = Path(__file__).resolve().parent.parent / "test-page.html"
    return page.as_uri() if page.exists() else "about:blank"


def seconds(name, fallback):
    return float(os.environ.get(name, fallback))


def ready():
    session = geckoview.Session()
    session.use_default_prompts()
    session.on_page_start = lambda url: print(f"[python] page start: {url}", flush=True)
    session.on_page_stop = lambda ok: print(f"[python] page stop, success={ok}", flush=True)
    session.on_location_change = lambda url: print(f"[python] location: {url}", flush=True)

    assert session.open(), "could not open session"
    width, height = (int(v) for v in os.environ.get("GV_SIZE", "900x640").split("x"))  # GV_SIZE=WxH
    session.show_in_window(width, height, "GeckoView (Python example)")
    session.load_uri(os.environ.get("GV_URL") or default_url())
    ready.session = session  # keep alive

    # Automation shared by all examples: GV_CLICK_AT="x,y" [GV_CLICK_AFTER=6] clicks at a point of the page,
    # GV_SNAPSHOT=file.png [GV_SNAPSHOT_AFTER=10] (alias GV_SHOT) saves the page as a PNG and exits.
    click_at = os.environ.get("GV_CLICK_AT")
    if click_at:
        x, y = (float(v) for v in click_at.split(","))

        def click():
            session.click(x, y)
            print(f"[python] clicked at {x},{y}", flush=True)

        geckoview.main_after(seconds("GV_CLICK_AFTER", 6), click)

    shot = os.environ.get("GV_SNAPSHOT") or os.environ.get("GV_SHOT")
    if shot:
        def snapshot():
            ok = session.save_snapshot(shot)
            print(f"[python] snapshot {'saved' if ok else 'FAILED'}: {shot}", flush=True)
            os._exit(0 if ok else 1)

        geckoview.main_after(seconds("GV_SNAPSHOT_AFTER", 10), snapshot)


# Arguments after the script name (e.g. --profile <dir>) go to Gecko.
sys.exit(geckoview.run([sys.argv[0]] + sys.argv[2:], ready))

# Benchmarks

Scores from the five examples (Swift, SwiftUI, C, Rust, Python), all running the same Gecko engine through the same
`libGeckoView.dylib`. Higher is better for all three benchmarks. The numbers are **not comparable with other browsers**
or other machines: one run per example per round, one machine, an embedded view instead of a full browser window, and a
build with `--without-wasm-sandboxed-libraries` (see README). What they show is that the language binding makes no
real difference; differences between rows are mostly run-to-run noise.

**Machine:** Apple M5 Pro, 48 GB, macOS 27.2. **Engine:** Firefox base commit `d4a9923` (user agent `Firefox/162.0`).
Examples run one at a time (they share the CPU), display kept awake.

## Run 2 (2026-11-11, all examples rebuilt, identical page view size): use this one

| Example | Speedometer 3.1 | JetStream 3.0 | MotionMark 1.3.2 (at 60 fps) |
|---|---|---|---|
| Swift | 36.1 ± 2.2 | 247.76 | 2240.73 ± 5.76% |
| SwiftUI | 36.4 ± 1.9 | 250.16 | 2023.88 ± 1.71% |
| C | 35.6 ± 2.0 | 244.90 | 1866.73 ± 3.02% |
| Rust | 35.1 ± 2.4 | 235.34 | 2056.75 ± 11.78% |
| Python | 33.5 ± 1.9 | 253.55 | 2086.48 ± 1.76% |

Speedometer is within 8 % across examples, JetStream within 8 %, MotionMark within 20 % (C lowest, Swift highest; the Rust
run had one very noisy sub-test, Paths ±46 %). I would not read a ranking into any of that from a single run each.

## Run 1 (2026-11-10, earlier; some examples on older builds; kept for reference)

| Example | Speedometer 3.1 | JetStream 3.0 | MotionMark 1.3.2 (at 120 fps) |
|---|---|---|---|
| Swift | 33.6 ± 2.1 | 267.91 | 1192.36 ± 1.13% |
| SwiftUI | 36.3 ± 2.2 ¹ | 266.82 | 1168.31 ± 8.38% |
| C | 28.2 ± 1.9 | 259.58 | 1187.59 ± 1.40% |
| Rust | 31.7 ± 2.2 | 263.64 | 1192.14 ± 8.58% |
| Python | 30.2 ± 2.1 | 270.61 | 1173.22 ± 10.23% |

¹ Re-run on a current build; the first value, 24.3 ± 1.8, came from a stale example bundle and is discarded.

### Why the two rounds differ

* **MotionMark is not comparable between rounds.** The page reports the display refresh rate it saw: 120 fps in run 1,
  60 fps in run 2 (MotionMark's score scales with the target frame rate, so ~1190 @ 120 fps and ~2000 @ 60 fps are the same
  order of work). I did not change anything on the display between rounds; the machine simply reported 60 Hz the second
  time. MotionMark recommends 60 Hz when comparing browsers, which makes run 2 the better round for MotionMark.
* **Speedometer rose about 10 %** (28 to 34 in run 1, 34 to 36 in run 2) and **JetStream fell about 5 to 10 %**. Run 1
  mixed old and new example bundles and two different page sizes (Swift 900x600, others 900x640, SwiftUI 900x600 first);
  run 2 used the same 900x640 page view everywhere. The remaining difference could be machine state (thermals, background
  load); I did not isolate it.

## How each was run

Run 2 was one script (outside the repository) that launched each example in turn with these settings, clicked the start
button at a fixed point of the page view, waited, and saved a snapshot of the composited page (`GeckoSession.saveSnapshot`);
the scores above are read from those snapshots, kept in `examples/results/<benchmark>/run2/` (run 1 in
`examples/results/<benchmark>/`). Equivalent to `examples/run-all.sh <url> <outdir> <x,y> <click-after> <snapshot-after>`
with `GV_SIZE` set per example.

| Benchmark | URL | Page view | Click | Snapshot after |
|---|---|---|---|---|
| Speedometer 3.1 | https://browserbench.org/Speedometer3.1/ | 900x640 (SwiftUI window 900x680: toolbar) | "Start Test" at 443,353 after 10 s | 200 s |
| JetStream 3.0 | https://browserbench.org/JetStream3.0/ | 900x640 (SwiftUI window 900x680) | "Start Test" at 450,242 after 30 s (15 s is too early: the page is still loading) | 780 s |
| MotionMark 1.3.2 | https://browserbench.org/MotionMark1.3.2/ | 900x1000 (SwiftUI window 900x1040); the "Run Benchmark" button is below the fold of 900x640 | "Run Benchmark" at 212,656 after 30 s | 600 s |

Per-test scores are visible in the snapshots; this file only lists the totals.

## User agent

DuckDuckGo's "user agent" page (`https://duckduckgo.com/?q=user%20agent&t=ffab&ia=answer`) shows
`Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:162.0) Gecko/20100101 Firefox/162.0` in the Swift, C and Python examples
(identical request headers). The SwiftUI and Rust snapshots of that page were taken with stale example builds and came out
cropped or blank; they were not repeated.

use gecko_view::{main_after, run, Session};

/// Default page: the test page shipped in the bundle's Resources (next to Contents/MacOS).
fn default_url() -> String {
    std::env::current_exe()
        .ok()
        .and_then(|exe| exe.parent().map(|dir| dir.join("../Resources/test-page.html")))
        .and_then(|path| path.canonicalize().ok())
        .map(|path| format!("file://{}", path.display().to_string().replace(' ', "%20")))
        .unwrap_or_else(|| "about:blank".into())
}

fn env_seconds(name: &str, fallback: f64) -> f64 {
    std::env::var(name).ok().and_then(|v| v.parse().ok()).unwrap_or(fallback)
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    std::process::exit(run(&args, || {
        let session = std::rc::Rc::new(Session::new());
        session.use_default_prompts();
        session.on_page_start(|url| println!("[rust] page start: {url}"));
        session.on_page_stop(|ok| println!("[rust] page stop, success={ok}"));
        session.on_location_change(|url| println!("[rust] location: {url}"));

        assert!(session.open(), "could not open session");
        let size = std::env::var("GV_SIZE").ok().and_then(|v| {
            let (w, h) = v.split_once('x')?;
            Some((w.parse().ok()?, h.parse().ok()?))
        });
        let (width, height) = size.unwrap_or((900, 640)); // GV_SIZE=WxH overrides the window size
        session.show_in_window(width, height, "GeckoView (Rust example)");
        session.load_uri(&std::env::var("GV_URL").unwrap_or_else(|_| default_url()));

        // Automation shared by all examples: GV_CLICK_AT="x,y" [GV_CLICK_AFTER=6] clicks at a point of the
        // page, GV_SNAPSHOT=file.png [GV_SNAPSHOT_AFTER=10] (alias GV_SHOT) saves the page as a PNG and exits.
        if let Ok(at) = std::env::var("GV_CLICK_AT") {
            let xy: Vec<f64> = at.split(',').filter_map(|v| v.parse().ok()).collect();
            if xy.len() == 2 {
                let s = session.clone();
                main_after(env_seconds("GV_CLICK_AFTER", 6.0), move || {
                    s.click(xy[0], xy[1]);
                    println!("[rust] clicked at {},{}", xy[0], xy[1]);
                });
            }
        }
        if let Ok(shot) = std::env::var("GV_SNAPSHOT").or_else(|_| std::env::var("GV_SHOT")) {
            let s = session.clone();
            main_after(env_seconds("GV_SNAPSHOT_AFTER", 10.0), move || {
                let ok = s.save_snapshot(&shot);
                println!("[rust] snapshot {}: {shot}", if ok { "saved" } else { "FAILED" });
                std::process::exit(if ok { 0 } else { 1 });
            });
        }
        // Keep the session alive for the life of the app.
        std::mem::forget(session);
    }));
}

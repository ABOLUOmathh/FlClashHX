//! The probe's config.apply requests, read as the core reads them; see spike/ios/README.md.

use concord_proto::types::{ApplySource, ConfigApplyParams};

fn check(path: &str) -> Result<(), String> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("{path}: {e}"))?;
    let params: ConfigApplyParams =
        serde_json::from_str(&text).map_err(|e| format!("{path}: {e}"))?;
    let ApplySource::Compose { compose, setup } = params.source else {
        return Err(format!("{path}: not a compose source"));
    };
    if setup.selection.get("Proxy").map(String::as_str) != Some("node-a") {
        return Err(format!("{path}: the selection did not reach the setup"));
    }
    let source = compose.get("source").and_then(|s| s.get("path"));
    let patch = compose.get("patch").and_then(|p| p.as_array());
    if source.and_then(|p| p.as_str()).is_none() || patch.is_none() {
        return Err(format!("{path}: the recipe lacks source.path or patch"));
    }
    Ok(())
}

fn main() {
    let paths: Vec<String> = std::env::args().skip(1).collect();
    assert!(!paths.is_empty(), "no request to check");
    let mut failed = false;
    for path in &paths {
        match check(path) {
            Ok(()) => println!("ok {path}"),
            Err(e) => {
                eprintln!("{e}");
                failed = true;
            }
        }
    }
    if failed {
        std::process::exit(1);
    }
}

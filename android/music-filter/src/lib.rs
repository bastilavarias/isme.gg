//! JNI boundary for a bounded, general-purpose network filter.
use adblock::{lists::{FilterSet, ParseOptions}, request::Request, Engine};
use jni::{objects::{JClass, JString}, sys::{jboolean, JNI_FALSE, JNI_TRUE}, JNIEnv};
use std::{panic::{catch_unwind, AssertUnwindSafe}, sync::{Mutex, OnceLock}};

static ENGINE: OnceLock<Mutex<Option<Engine>>> = OnceLock::new();

fn engine(rules: &str) -> Option<Engine> {
    if rules.len() > 16_384 || rules.lines().count() > 256 { return None; }
    let mut filters = FilterSet::new(false);
    filters.add_filters(rules.lines().filter(|line| !line.trim().is_empty()), ParseOptions::default());
    Some(Engine::from_filter_set(filters, true))
}

fn matches(engine: &Engine, url: &str, source: &str) -> bool {
    if url.len() > 8192 || source.len() > 8192 { return false; }
    Request::new(url, source, "other").map(|r| engine.check_network_request(&r).matched).unwrap_or(false)
}

fn guard(f: impl FnOnce() -> bool) -> jboolean {
    if catch_unwind(AssertUnwindSafe(f)).unwrap_or(false) { JNI_TRUE } else { JNI_FALSE }
}

#[no_mangle]
pub extern "system" fn Java_gg_isme_tv_MusicContentFilter_nativeConfigure(mut env: JNIEnv, _class: JClass, rules: JString) -> jboolean {
    guard(|| {
        let Ok(value) = env.get_string(&rules) else { return false; };
        let rules: String = value.into();
        let Some(next) = engine(&rules) else { return false; };
        let Ok(mut active) = ENGINE.get_or_init(|| Mutex::new(None)).lock() else { return false; };
        *active = Some(next);
        true
    })
}

#[no_mangle]
pub extern "system" fn Java_gg_isme_tv_MusicContentFilter_nativeMatches(mut env: JNIEnv, _class: JClass, url: JString, source: JString) -> jboolean {
    guard(|| {
        let Ok(value) = env.get_string(&url) else { return false; };
        let url: String = value.into();
        let Ok(value) = env.get_string(&source) else { return false; };
        let source: String = value.into();
        let Some(active) = ENGINE.get() else { return false; };
        let Ok(active) = active.lock() else { return false; };
        active.as_ref().map(|e| matches(e, &url, &source)).unwrap_or(false)
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn brave_network_rules_and_exceptions() {
        let e = engine("||ads.example^\n@@||ads.example/allowed\n||tracking.example^").unwrap();
        assert!(matches(&e, "https://ads.example/banner", "https://site.example/"));
        assert!(!matches(&e, "https://ads.example/allowed", "https://site.example/"));
        assert!(!matches(&e, "https://site.example/banner", "https://site.example/"));
        assert!(matches(&e, "https://tracking.example/pixel", "https://site.example/"));
    }
    #[test]
    fn bounded_input_and_invalid_urls() {
        assert!(engine(&"x".repeat(16_385)).is_none());
        assert!(engine(&"x\n".repeat(257)).is_none());
        assert!(!matches(&engine("||ads.example^").unwrap(), "", "https://site.example/"));
    }
}

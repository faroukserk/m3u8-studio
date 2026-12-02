//! Self-update from GitHub Releases.
//!
//! Checks `GET https://api.github.com/repos/<repo>/releases/latest`, compares
//! the `tag_name` with `CARGO_PKG_VERSION`, and (on Windows) downloads the
//! Inno Setup installer asset `m3u8-studio-<ver>-windows-x86_64-setup.exe`
//! and runs it **silently**. The installer force-closes the running app,
//! installs to `C:\Program Files\m3u8 studio`, and re-launches it.
//!
//! Honest limits:
//! - Windows builds installed in a read-only `C:\Program Files` require
//!   **administrator** to apply an update; `PrivilegesRequired=admin` Inno
//!   will show a **UAC** prompt. Silent auto-install needs elevation.
//! - We do not verify a store signature on the downloaded setup; use the
//!   project's released asset over HTTPS. (Self-signed CRX extension inside is
//!   unaffected; app update = signed store `setup.exe` ideally.)
//! - Non-Windows builds only check + report and open the release page; no
//!   self-replace. `M3U8_UPDATE_DISABLED=1` disables. GitHub API is rate-
//!   limited (unauthenticated); failures are non-fatal.
//!
//! GitHub page: https://github.com/faroukserk/m3u8-studio

use serde::Deserialize;

pub const GITHUB_REPO: &str = "faroukserk/m3u8-studio";
pub const GITHUB_PAGE: &str = "https://github.com/faroukserk/m3u8-studio";
pub const RELEASES_URL: &str = "https://github.com/faroukserk/m3u8-studio/releases";
const USER_AGENT: &str = concat!("m3u8-studio/", env!("CARGO_PKG_VERSION"));
const WIN_SETUP_SUFFIX: &str = "windows-x86_64-setup.exe";

#[derive(Debug, Clone, Deserialize)]
pub struct Release {
    pub tag_name: String,
    pub html_url: String,
    #[serde(default)]
    pub body: Option<String>,
    #[serde(default)]
    pub assets: Vec<ReleaseAsset>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct ReleaseAsset {
    pub name: String,
    pub browser_download_url: String,
    #[serde(default)]
    pub size: u64,
}

#[derive(Debug, Clone)]
pub struct Update {
    pub version: String,
    pub tag: String,
    pub release_url: String,
    pub notes: String,
    /// Windows Inno setup asset, if present.
    pub installer_url: Option<String>,
    pub installer_name: Option<String>,
}

/// `(major, minor, patch)` parsed from `1.2.3`, `v1.2.3`, `1.2.3-pre`, `1.2`.
fn parse_version(s: &str) -> Option<(u64, u64, u64)> {
    let s = s.trim().trim_start_matches('v').trim();
    let core = s.split(['-', '+']).next().unwrap_or(s);
    let mut it = core.split('.');
    let major = it.next()?.parse().ok()?;
    let minor = it.next().unwrap_or("0").parse().ok()?;
    let patch = it.next().unwrap_or("0").parse().ok()?;
    Some((major, minor, patch))
}

/// Is `latest` strictly newer than `current`?
pub fn version_newer(latest: &str, current: &str) -> bool {
    match (parse_version(latest), parse_version(current)) {
        (Some(a), Some(b)) => a > b,
        _ => false,
    }
}

pub fn current_version() -> &'static str {
    env!("CARGO_PKG_VERSION")
}

pub fn update_disabled() -> bool {
    std::env::var("M3U8_UPDATE_DISABLED").map(|v| v == "1").unwrap_or(false)
}

/// `GET /releases/latest`. Returns `Ok(None)` if already up to date or no usable version.
pub fn check_latest() -> Result<Option<Update>, String> {
    if update_disabled() {
        return Ok(None);
    }
    let client = reqwest::blocking::Client::builder()
        .user_agent(USER_AGENT)
        .timeout(std::time::Duration::from_secs(20))
        .build()
        .map_err(|e| format!("HTTP client: {e}"))?;
    let url = format!("https://api.github.com/repos/{GITHUB_REPO}/releases/latest");
    let resp = client
        .get(&url)
        .header("Accept", "application/vnd.github+json")
        .header("X-GitHub-Api-Version", "2022-11-28")
        .send()
        .map_err(|e| format!("check update: {e}"))?;
    if !resp.status().is_success() {
        return Err(format!("check update: HTTP {}", resp.status()));
    }
    let body = resp.text().map_err(|e| format!("check update: read body: {e}"))?;
    let release: Release = serde_json::from_str(&body).map_err(|e| format!("check update: parse: {e}"))?;

    let tag = release.tag_name.clone();
    let version = tag.trim().trim_start_matches('v').trim().to_string();
    if version.is_empty() || !version_newer(&version, current_version()) {
        return Ok(None);
    }

    let (installer_name, installer_url) = pick_windows_installer(&release, &version);
    Ok(Some(Update {
        version,
        tag,
        release_url: release.html_url,
        notes: release.body.unwrap_or_default(),
        installer_url,
        installer_name,
    }))
}

fn pick_windows_installer(release: &Release, version: &str) -> (Option<String>, Option<String>) {
    let wanted = format!("m3u8-studio-{version}-{WIN_SETUP_SUFFIX}");
    if let Some(a) = release.assets.iter().find(|a| a.name == wanted) {
        return (Some(a.name.clone()), Some(a.browser_download_url.clone()));
    }
    if let Some(a) = release.assets.iter().find(|a| a.name.ends_with(WIN_SETUP_SUFFIX)) {
        return (Some(a.name.clone()), Some(a.browser_download_url.clone()));
    }
    (None, None)
}

/// Download `url` to `dest` (HTTPS, streaming, no buffering the whole file).
pub fn download(client: &reqwest::blocking::Client, url: &str, dest: &std::path::Path) -> Result<(), String> {
    let mut resp = client
        .get(url)
        .header("Accept", "application/octet-stream")
        .send()
        .map_err(|e| format!("download update: {e}"))?;
    if !resp.status().is_success() {
        return Err(format!("download update: HTTP {}", resp.status()));
    }
    let mut file = std::fs::File::create(dest).map_err(|e| format!("create {}: {e}", dest.display()))?;
    resp.copy_to(&mut file).map_err(|e| format!("download update: read body: {e}"))?;
    Ok(())
}

/// Download + run the Windows installer silently. App should quit afterwards
/// (the installer force-closes + relaunches it). Windows + installer only.
#[cfg(target_os = "windows")]
pub fn apply_windows_installer(installer_url: &str, installer_name: &str) -> Result<std::path::PathBuf, String> {
    let client = reqwest::blocking::Client::builder()
        .user_agent(USER_AGENT)
        .timeout(std::time::Duration::from_secs(300))
        .build()
        .map_err(|e| format!("HTTP client: {e}"))?;
    let dest = std::env::temp_dir().join(installer_name);
    download(&client, installer_url, &dest)?;

    let install_dir = std::env::current_exe()
        .ok()
        .and_then(|e| e.parent().map(|p| p.to_path_buf()))
        .unwrap_or_else(|| std::path::PathBuf::from(r"C:\Program Files\m3u8 studio"));
    let dir_arg = format!("/DIR={}", install_dir.display());

    // Inno `PrivilegesRequired=admin` self-elevates (UAC); silent + no reboot +
    // force-close app + re-launch. Not fully silent if elevation is required.
    std::process::Command::new(&dest)
        .args([
            "/VERYSILENT",
            "/SUPPRESSMSGBOXES",
            "/NORESTART",
            "/CLOSEAPPLICATIONS",
            "/SP-",
            "/NOICONS",
            &dir_arg,
        ])
        .spawn()
        .map_err(|e| format!("launch installer {}: {e}", dest.display()))?;
    Ok(dest)
}

#[cfg(not(target_os = "windows"))]
pub fn apply_windows_installer(_installer_url: &str, _installer_name: &str) -> Result<std::path::PathBuf, String> {
    Err("automatic install is Windows-only; open the release page".to_string())
}

/// Open the GitHub release page (non-Windows / no installer asset).
pub fn open_release_page(update: &Update) -> std::io::Result<()> {
    let url = if update.release_url.is_empty() { RELEASES_URL.to_string() } else { update.release_url.clone() };
    crate::extension::open_url(&url)
}

# Publishing m3u8 studio bridge (silent auto-install)
#
# The honest limitation: no browser silently installs an *unpacked / self-signed*
# extension into an *existing* profile on a standalone machine. Silent
# auto-install requires publishing a **signed** extension and force-installing
# it by policy: a hidden/unsearchable **Chrome Web Store** listing (and **Edge
# Add-ons** / **Firefox AMO**), which is how commercial bundled-extension apps
# do it. We can't publish or sign here; this no-ops until you provide store IDs
# / a signed XPI. Best-effort `postinstall-extension.ps1` remains the fallback.
#
# v1.3.4 ships best-effort `postinstall-extension.ps1`. The `extensionpolicy`
# task + `install-extension-policy.ps1` implement the real silent mechanism once
# you have store IDs / a signed XPI.

## 1. Build the shipped extension
Release CI already produces:
- `m3u8-studio-vX-extension.crx`  — self-signed CRX (`M3U8_CRX_KEY`, `crx3`); *not* Chrome-Web-Store-signed
- `m3u8-studio-vX-extension.xpi`  — **unsigned** XPI; *not* Mozilla-signed
- ready-to-load unpacked `extension\` folder (manifest.json / manifest.firefox.json)

## 2. Publish signed (required for silent install)
### Chrome Web Store
1. upload the extension; **publish hidden/unlisted** (unsearchable); add `m3u8 studio` users / org distribution.
2. Note `M3U8_CWS_ID` (32-letter `[a-p]`). Update URL default `https://clients2.google.com/service/update2/crx`. (CWS re-packages + signs; keep a stable key/store ID.)
3. don't let users remove it (policy re-adds); restart browser; don't run elevated.

### Microsoft Edge Add-ons
- publish to Edge Add-ons (can also use Chromium Edge's store-compatible install on managed Edge); `M3U8_EDGE_ID`; `M3U8_EDGE_UPDATE_URL` default `https://edge.microsoft.com/extensionwebstorebase/v1/crx`.

### Firefox AMO
- `M3U8_FIREFOX_ID` = `@m3u8-studio.faroukserkini` (`browser_specific_settings.gecko.id` in `extension/manifest.firefox.json`).
- AMO **signs** the XPI (`npx web-ext sign ...`, API key/secret); host signed XPI; `M3U8_FIREFOX_XPI_URL`.
- Use `extension/manifest.firefox.json` (event page, not MV3 service worker).

## 3. Enterprise policy (admin + managed + restart)
### Chromium `ExtensionInstallForcelist` + `ExtensionInstallSources`
```text
HKLM\SOFTWARE\Policies\Google\Chrome\ExtensionInstallForcelist\1 = "<id>;<update_url>"
HKLM\SOFTWARE\Policies\Microsoft\Edge\ExtensionInstallForcelist\1 = "<id>;<update_url>"
HKLM\SOFTWARE\Policies\BraveSoftware\Brave\ExtensionInstallForcelist\1 = "<id>;<update_url>"
...\ExtensionInstallSources\1 = "https://*"   (+ "https://clients2.google.com/service/update2/crx", "https://edge.microsoft.com/*", "file://*", ...)
```
- silent, can't uninstall/disable; `ExtensionInstallForcelist` supersedes blocklist; unchecking removes.
- **On Windows, non-store force-install requires managed device:** AD-joined / Azure AD-Entra / Chrome Enterprise Core. Standalone => use store update URLs.
- optional `ExtensionSettings` to override update URL + `runtime_allowed_hosts`, `default_area`, `file_access`, `incognito`, `toolbar_pin`.
- `update.xml` `<gupdate protocol="2.0" xmlns="http://www.google.com/update2/response"><app appid="<id>"><updatecheck codebase="<crx url>" version="X"/></app></gupdate>`.
- self-hosted non-store `file://`/`http` CRX + `update.xml` (`M3U8_SELFHOST_UPDATE_XML`) still needs managed device + admin.

### Firefox `policies.json`
`C:\Program Files\Mozilla Firefox\distribution\policies.json`:
```json
{ "policies": { "ExtensionSettings": { "@m3u8-studio.faroukserkini": {
  "installation_mode": "force_installed", "install_url": "https://.../m3u8-studio-signed.xpi",
  "default_area": "navbar", "allowed_types": ["extension"], "updates_disabled": false } } } }
```
- needs signed XPI; restart; can't uninstall.

## 4. Browser compatibility
- Chromium MV3 unpacked `manifest.json`, `--load-extension`, `--user-data-dir`, `--remote-debugging-port`, CDP `Extensions.loadUnpacked`.
- Firefox event page `manifest.firefox.json`; Marionette `Addon:Install`, BiDi `webExtension.install` (temporary), `policies.json`.
- **Chrome 136+** blocks `--load-extension` + `--remote-debugging-port` on default profile; use custom `--user-data-dir`.
- **Never run browser elevated**; `extensioninstall`/`extensionautoload` run `runasoriginaluser`. 
- No store listing / not managed / unsigned XPI => not silent; fall back to `extensioninstall` (reveal + open page + one click).

## 5. Wiring in this installer
`installer\install-extension-policy.ps1`, task `extensionpolicy` (**admin/elevated** to write `HKLM\SOFTWARE\Policies\...` + Firefox `policies.json`; restart; `[UninstallRun] -Remove` on uninstall; `extensioninstall`/`extensionautoload` `runasoriginaluser`). 
Set `M3U8_CWS_ID`, `M3U8_EDGE_ID`, `M3U8_FIREFOX_XPI_URL`, `M3U8_SELFHOST_UPDATE_XML`, `M3U8_FIREFOX_ID`; `-Remove` removes. No-ops until IDs/signed XPI are supplied. We can't publish or sign here.

# Post-install helper for the Inno Setup installer.
#
# NOTE: no major browser lets an external installer silently install an
# unpacked / self-signed extension into an existing profile (Chrome Web Store
# + signing is required for silent install; Firefox needs Mozilla signing;
# Safari can't; machine-wide "force install" needs enterprise policy + a
# self-hosted CRX/XPI + update.xml). So this automates everything that IS
# allowed: it reveals the ready-to-load `extension` folder and opens the
# browser's extensions page; the user clicks "Load unpacked" / "Load Temporary
# Add-on" once. With -AutoLoad it additionally launches a Chromium browser with
# `--load-extension` into a dedicated profile so the extension is loaded for
# that session automatically.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$AppDir,

    [switch]$AutoLoad
)

$ErrorActionPreference = 'SilentlyContinue'
$extensionDir = Join-Path $AppDir 'extension'

if (-not (Test-Path $extensionDir)) {
    Write-Warning "Extension folder not found: $extensionDir"
}

# 1. Reveal the ready-to-load folder in Explorer.
Start-Process -FilePath 'explorer.exe' -ArgumentList @($extensionDir)

# 2. Locate browsers.
$chromeExe = @(
    (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe')
) | Where-Object { Test-Path $_ }

$edgeExe = @(
    (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe')
) | Where-Object { Test-Path $_ }

$firefoxExe = @(
    (Join-Path $env:ProgramFiles 'Mozilla Firefox\firefox.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'Mozilla Firefox\firefox.exe')
) | Where-Object { Test-Path $_ }

# 3. Open the extension management page in whichever browser is installed.
if ($AutoLoad -and $chromeExe) {
    # Chromium refuses --load-extension into the default profile for normal
    # Chrome; use a dedicated profile dir so it works reliably.
    $profile = Join-Path $AppDir 'browser-profile'
    Start-Process -FilePath $chromeExe[0] -ArgumentList @(
        "--user-data-dir=`"$profile`"",
        "--load-extension=`"$extensionDir`"",
        'chrome://extensions'
    )
} elseif ($AutoLoad -and $edgeExe) {
    $profile = Join-Path $AppDir 'browser-profile'
    Start-Process -FilePath $edgeExe[0] -ArgumentList @(
        "--user-data-dir=`"$profile`"",
        "--load-extension=`"$extensionDir`"",
        'edge://extensions'
    )
} elseif ($chromeExe) {
    Start-Process -FilePath $chromeExe[0] -ArgumentList @('chrome://extensions')
} elseif ($edgeExe) {
    Start-Process -FilePath $edgeExe[0] -ArgumentList @('edge://extensions')
} elseif ($firefoxExe) {
    Start-Process -FilePath $firefoxExe[0] -ArgumentList @('about:debugging#/runtime/this-firefox')
}

exit 0

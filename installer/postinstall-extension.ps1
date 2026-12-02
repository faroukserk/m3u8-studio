# Post-install helper for the Inno Setup installer.
#
# No major browser lets an external installer silently add an unpacked
# extension to an existing profile. This helper therefore automates only the
# allowed part: it reveals the ready-to-load `extension` folder and opens the
# browser's extensions page. The user completes the one-click step:
#   * Chrome / Edge / Brave / Chromium: "Load unpacked" -> extension folder
#   * Firefox: "Load Temporary Add-on" -> extension\manifest.firefox.json
#
# The app's Setup overlay repeats the same instructions after install.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$AppDir
)

$ErrorActionPreference = 'SilentlyContinue'
$extensionDir = Join-Path $AppDir 'extension'

if (-not (Test-Path $extensionDir)) {
    Write-Warning "Extension folder not found: $extensionDir"
}

# 1. Reveal the ready-to-load folder in Explorer.
Start-Process -FilePath 'explorer.exe' -ArgumentList @($extensionDir)

# 2. Locate browsers (never launch them elevated: this runs as the original user).
$chromeExe = @(
    (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
    (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe')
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
if ($chromeExe) {
    Start-Process -FilePath $chromeExe[0] -ArgumentList @('chrome://extensions')
} elseif ($edgeExe) {
    Start-Process -FilePath $edgeExe[0] -ArgumentList @('edge://extensions')
} elseif ($firefoxExe) {
    Start-Process -FilePath $firefoxExe[0] -ArgumentList @('about:debugging#/runtime/this-firefox')
}

exit 0

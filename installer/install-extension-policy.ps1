# Silent / auto-install policy for Chromium + Firefox.
#
# This writes enterprise policy so a *signed, store-published or self-hosted
# signed* extension is force-installed silently. Honest prerequisites:
#   * admin rights (this installer already has them)
#   * restart browser; do NOT run browser elevated; run this as original user for launch
#   * Chromium non-CWS force-install requires a MANAGED Windows device
#     (AD-joined / Azure AD-Entra / Chrome Enterprise Core); otherwise use
#     Chrome Web Store / Edge Add-ons update URLs.
#   * Firefox requires a Mozilla-signed XPI.
# No store IDs / signed XPI are shipped in this repo; this no-ops until you
# publish. See installer\PUBLISHING.md. Falls back to `postinstall-extension.ps1`.

[CmdletBinding()]
param(
    [string]$AppDir = "$env:ProgramFiles\m3u8 studio",

    # Chromium store IDs / update URLs. Defaults read env (set by your build).
    [string]$ChromeId = $env:M3U8_CWS_ID,
    [string]$ChromeUpdateUrl = $(if ($env:M3U8_CWS_UPDATE_URL) { $env:M3U8_CWS_UPDATE_URL } else { 'https://clients2.google.com/service/update2/crx' }),

    [string]$EdgeId = $env:M3U8_EDGE_ID,
    [string]$EdgeUpdateUrl = $(if ($env:M3U8_EDGE_UPDATE_URL) { $env:M3U8_EDGE_UPDATE_URL } else { 'https://edge.microsoft.com/extensionwebstorebase/v1/crx' }),

    [string]$ChromiumId = $env:M3U8_CHROMIUM_ID,
    [string]$ChromiumUpdateUrl = $(if ($env:M3U8_SELFHOST_UPDATE_XML) { $env:M3U8_SELFHOST_UPDATE_XML } else { '' }),

    # Firefox
    [string]$FirefoxId = $(if ($env:M3U8_FIREFOX_ID) { $env:M3U8_FIREFOX_ID } else { '@m3u8-studio.faroukserkini' }),
    [string]$FirefoxXpiUrl = $env:M3U8_FIREFOX_XPI_URL,
    [string]$FirefoxDir = $(if ($env:ProgramFiles) { Join-Path $env:ProgramFiles 'Mozilla Firefox' } else { 'C:\Program Files\Mozilla Firefox' }),

    [switch]$Remove
)

$ErrorActionPreference = 'SilentlyContinue'

# ---------------------------------------------------------------- Chromium
function Get-PolicyRoots {
    @(
        @{ Name = 'Chrome';    Root = 'HKLM:\SOFTWARE\Policies\Google\Chrome' },
        @{ Name = 'Chromium';  Root = 'HKLM:\SOFTWARE\Policies\Chromium' },
        @{ Name = 'Edge';      Root = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' },
        @{ Name = 'Brave';     Root = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave' },
        @{ Name = 'Vivaldi';   Root = 'HKLM:\SOFTWARE\Policies\Vivaldi' },
        @{ Name = 'Opera';     Root = 'HKLM:\SOFTWARE\Policies\Opera Software' },
        @{ Name = 'Arc';       Root = 'HKLM:\SOFTWARE\Policies\The Browser Company\Arc' }
    )
}

function Next-ValueName($Path) {
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null; return '1' }
    $key = Get-Item $Path
    $nums = @($key.GetValueNames() | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ })
    if ($nums.Count -eq 0) { return '1' }
    return [string](($nums | Measure-Object -Maximum).Maximum + 1)
}

function Set-ForceInstall($PolicyRoot, $ExtensionId, $UpdateUrl) {
    if (-not $ExtensionId) { return }
    if ($Remove) {
        $key = Join-Path $PolicyRoot 'ExtensionInstallForcelist'
        if (Test-Path $key) {
            foreach ($n in (Get-Item $key).GetValueNames()) {
                if ((Get-ItemPropertyValue -Path $key -Name $n) -like "$ExtensionId;*" -or (Get-ItemPropertyValue -Path $key -Name $n) -eq $ExtensionId) {
                    Remove-ItemProperty -Path $key -Name $n
                }
            }
        }
        return
    }
    $key = Join-Path $PolicyRoot 'ExtensionInstallForcelist'
    New-Item -Path $key -Force | Out-Null
    $value = if ($UpdateUrl) { "$ExtensionId;$UpdateUrl" } else { $ExtensionId }
    Set-ItemProperty -Path $key -Name (Next-ValueName $key) -Value $value

    $src = Join-Path $PolicyRoot 'ExtensionInstallSources'
    New-Item -Path $src -Force | Out-Null
    $sources = @('https://*', 'http://127.0.0.1/*', 'file://*')
    $i = 1
    foreach ($s in $sources) {
        Set-ItemProperty -Path $src -Name ([string]$i) -Value $s
        $i++
    }
}

foreach ($b in Get-PolicyRoots) {
    $id = $null; $url = $null
    switch ($b.Name) {
        'Chrome'   { $id = $ChromeId;   $url = $ChromeUpdateUrl }
        'Edge'     { $id = $EdgeId;     $url = $EdgeUpdateUrl }
        'Chromium' { $id = $ChromiumId; $url = $ChromiumUpdateUrl }
        default {
            # Other Chromium browsers: only enable if caller supplied a matching env id.
            $envName = "M3U8_$($b.Name.ToUpper())_ID"
            $id = [Environment]::GetEnvironmentVariable($envName)
            $url = $ChromiumUpdateUrl
        }
    }
    Set-ForceInstall -PolicyRoot $b.Root -ExtensionId $id -UpdateUrl $url
}

# ---------------------------------------------------------------- Firefox
function ConvertTo-Hashtable($obj) {
    if ($null -eq $obj) { return $null }
    if ($obj -is [System.Collections.IDictionary]) {
        $h = @{}
        foreach ($k in $obj.Keys) { $h[$k] = ConvertTo-Hashtable $obj[$k] }
        return $h
    }
    if ($obj -is [System.Collections.IEnumerable] -and $obj -isnot [string]) {
        return @($obj | ForEach-Object { ConvertTo-Hashtable $_ })
    }
    if ($obj -is [pscustomobject]) {
        $h = @{}
        foreach ($p in $obj.PSObject.Properties) { $h[$p.Name] = ConvertTo-Hashtable $p.Value }
        return $h
    }
    return $obj
}

function Write-FirefoxPolicy($Dir, $GeckoId, $XpiUrl) {
    if (-not $XpiUrl -and -not $Remove) { return }
    if (-not (Test-Path $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
    $policyPath = Join-Path $Dir 'distribution\policies.json'
    if (-not (Test-Path (Split-Path $policyPath -Parent))) { New-Item -ItemType Directory -Path (Split-Path $policyPath -Parent) -Force | Out-Null }

    $root = @{ policies = @{} }
    if (Test-Path $policyPath) {
        try { $root = ConvertTo-Hashtable (Get-Content $policyPath -Raw | ConvertFrom-Json) } catch { $root = @{ policies = @{} } }
    }
    if (-not $root) { $root = @{ policies = @{} } }
    if (-not $root.policies) { $root.policies = @{} }
    if (-not $root.policies.ExtensionSettings) { $root.policies.ExtensionSettings = @{} }

    if ($Remove) {
        if ($root.policies.ExtensionSettings.ContainsKey($GeckoId)) { $root.policies.ExtensionSettings.Remove($GeckoId) }
    } else {
        $root.policies.ExtensionSettings[$GeckoId] = @{
            installation_mode = 'force_installed'
            install_url       = $XpiUrl
            default_area      = 'navbar'
            allowed_types     = @('extension')
            updates_disabled  = $false
        }
    }
    $root | ConvertTo-Json -Depth 12 | Set-Content -Path $policyPath -Encoding UTF8
}

Write-FirefoxPolicy -Dir $FirefoxDir -GeckoId $FirefoxId -XpiUrl $FirefoxXpiUrl

# Honest note: nothing silent unless a SIGNED store-published / self-hosted
# extension + store IDs + managed device are provided; `extensioninstall`
# (postinstall-extension.ps1) remains the best-effort fallback. See PUBLISHING.md.
exit 0

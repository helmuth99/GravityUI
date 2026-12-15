# GravityUI v2 - refresh the vendored libraries for local testing
# (the release packager fetches them on its own via .pkgmeta externals).
#
#   powershell -ExecutionPolicy Bypass -File Tools\update-libs.ps1            # newest releases
#   powershell -ExecutionPolicy Bypass -File Tools\update-libs.ps1 -OUFTag 14.3.1
#
# Updates: oUF (latest tagged release) and LibCustomGlow (main branch).
# LibStub / CallbackHandler / LibSharedMedia change very rarely; the packager
# keeps them current in releases.
param(
    [string]$OUFTag = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$libs = Join-Path $root "Libs"
$tmp  = Join-Path ([IO.Path]::GetTempPath()) ("gui2libs_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null
$headers = @{ "User-Agent" = "GravityUI-update-libs" }

function Get-Zip($url, $name) {
    $zip = Join-Path $tmp "$name.zip"
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip -Headers $headers -TimeoutSec 60
    $dir = Join-Path $tmp $name
    Expand-Archive -Path $zip -DestinationPath $dir -Force
    # GitHub zips contain one top-level folder
    return (Get-ChildItem $dir -Directory | Select-Object -First 1).FullName
}

function Replace-Lib($srcDir, $dstDir, $patterns) {
    if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Path $dstDir | Out-Null }
    Get-ChildItem $dstDir -Recurse -File | Where-Object { $_.Extension -in ".lua", ".xml", ".toc" } | Remove-Item -Force
    foreach ($pat in $patterns) {
        Get-ChildItem $srcDir -Recurse -File -Filter $pat | ForEach-Object {
            $rel = $_.FullName.Substring($srcDir.Length).TrimStart("\")
            if ($rel -match "^(\.github|tests?|docs?)\\") { return }
            $target = Join-Path $dstDir $rel
            New-Item -ItemType Directory -Path (Split-Path $target) -Force | Out-Null
            Copy-Item $_.FullName $target -Force
        }
    }
}

try {
    # oUF
    if ($OUFTag -eq "") {
        $OUFTag = (Invoke-RestMethod -Uri "https://api.github.com/repos/oUF-wow/oUF/releases/latest" -Headers $headers).tag_name
    }
    Write-Host "oUF -> $OUFTag"
    $src = Get-Zip "https://github.com/oUF-wow/oUF/archive/refs/tags/$OUFTag.zip" "oUF"
    Replace-Lib $src (Join-Path $libs "oUF") @("*.lua", "*.xml", "*.toc", "LICENSE*")

    # LibCustomGlow
    Write-Host "LibCustomGlow -> master"
    $src = Get-Zip "https://github.com/Stanzilla/LibCustomGlow/archive/refs/heads/master.zip" "LibCustomGlow"
    Replace-Lib $src (Join-Path $libs "LibCustomGlow-1.0") @("LibCustomGlow-1.0.lua", "LibCustomGlow-1.0.xml", "LibCustomGlow-1.0.toc", "LICENSE*")

    Write-Host ""
    Write-Host "Done. Next: git diff Libs, run the lua checks, /reload and test unit / party / raid frames."
}
finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

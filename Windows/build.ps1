# Builds Reader for Windows into Windows\build\Reader-<architecture>:
#
#   Hanami (Apple\Hanami) behind Windows\ReaderBridge, as ReaderCore.dll, with the Swift runtime beside it
#   a string table for each language, from the Apple apps' catalogues
#   the WinUI app, self-contained, so the folder runs on a PC with nothing installed
#
# Needs the swift.org toolchain, Git, Visual Studio's C++ build tools for both architectures and
# the .NET SDK (see README.md). Either architecture builds on either kind of PC.
param(
    [ValidateSet("arm64", "x64")][string[]]$Architecture = @("arm64", "x64"),
    [ValidateSet("Debug", "Release")][string]$Configuration = "Release",
    # After changing only the app's own files.
    [switch]$SkipEngine,
    [switch]$SkipStrings
)
$ErrorActionPreference = "Stop"

$windows = $PSScriptRoot
$root = Split-Path $windows
$build = Join-Path $windows "build"
$stringsDir = Join-Path $build "strings"
$hostArchitecture = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "x64" }

# The DLLs a module loads, by name, from its import tables.
function Get-Imports([string]$path) {
    $bytes = [IO.File]::ReadAllBytes($path)
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    $sections = [BitConverter]::ToUInt16($bytes, $pe + 6)
    $optional = $pe + 24
    $plus = [BitConverter]::ToUInt16($bytes, $optional) -eq 0x20B
    $directories = $optional + $(if ($plus) { 112 } else { 96 })
    $table = $optional + [BitConverter]::ToUInt16($bytes, $pe + 20)
    $toOffset = {
        param($rva)
        for ($i = 0; $i -lt $sections; $i++) {
            $section = $table + $i * 40
            $address = [BitConverter]::ToUInt32($bytes, $section + 12)
            if ($rva -ge $address -and $rva -lt $address + [BitConverter]::ToUInt32($bytes, $section + 8)) {
                return $rva - $address + [BitConverter]::ToUInt32($bytes, $section + 20)
            }
        }
    }
    $names = @()
    # The import table, then the delay-load table.
    foreach ($entry in @(@{ Index = 1; Size = 20; Name = 12 }, @{ Index = 13; Size = 32; Name = 4 })) {
        $rva = [BitConverter]::ToUInt32($bytes, $directories + $entry.Index * 8)
        if ($rva -eq 0) { continue }
        $offset = & $toOffset $rva
        while (($name = [BitConverter]::ToUInt32($bytes, $offset + $entry.Name)) -ne 0) {
            $start = & $toOffset $name
            $end = [Array]::IndexOf($bytes, [byte]0, [int]$start)
            $names += [Text.Encoding]::ASCII.GetString($bytes, $start, $end - $start)
            $offset += $entry.Size
        }
    }
    $names
}

function Invoke-Checked([string]$command, [string[]]$arguments) {
    & $command @arguments
    if ($LASTEXITCODE -ne 0) { throw "$command failed ($LASTEXITCODE)." }
}

if (-not $SkipStrings -and (-not $SkipEngine -or -not (Test-Path $stringsDir))) {
    Write-Host "Converting strings..."
    $catalogues = @(Get-ChildItem (Join-Path $root "Apple\Shared\Strings\*.xcstrings")) +
        @(Get-Item (Join-Path $root "Apple\Mac\Strings\Mac.xcstrings")) | ForEach-Object { $_.FullName }
    & (Join-Path $windows "convert-strings.ps1") -Destination $stringsDir -Catalogues $catalogues
}

if (-not $SkipEngine) {
    $swiftRoot = if ($env:SWIFT_ROOT) { $env:SWIFT_ROOT } else { Join-Path $env:LOCALAPPDATA "Programs\Swift" }
    $swiftVersion = (Get-ChildItem (Join-Path $swiftRoot "Runtimes") | Sort-Object Name | Select-Object -Last 1).Name
}

foreach ($architecture in $Architecture) {
    $platform = if ($architecture -eq "arm64") { "ARM64" } else { "x64" }
    $triple = if ($architecture -eq "arm64") { "aarch64-unknown-windows-msvc" } else { "x86_64-unknown-windows-msvc" }
    $engine = Join-Path $build "engine\$platform"

    if (-not $SkipEngine) {
        Write-Host "Building ReaderCore for $architecture..."
        $scratch = Join-Path $build "swift-$architecture"
        Invoke-Checked "swift" @(
            "build", "--package-path", $root, "--scratch-path", $scratch, "--build-system", "native",
            "-c", "release", "-debug-info-format", "none", "--triple", $triple, "--product", "ReaderCore",
            # MSVC 14.52's STL rejects the toolchain's bundled Clang 21.
            "-Xcc", "-D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH",
            "-Xcxx", "-D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH"
        )
        if (Test-Path $engine) { Remove-Item -Recurse -Force $engine }
        New-Item -ItemType Directory -Force $engine | Out-Null

        # The Swift runtime: installed for this PC's own architecture, a merge module for the other.
        if ($architecture -eq $hostArchitecture) {
            Copy-Item (Join-Path $swiftRoot "Runtimes\$swiftVersion\usr\bin\*.dll") $engine
        } else {
            $module = if ($architecture -eq "arm64") { "rtl.shared.arm64.msm" } else { "rtl.shared.amd64.msm" }
            & (Join-Path $windows "expand-msm.ps1") -Module (Join-Path $swiftRoot "Redistributables\$swiftVersion\$module") -Destination $engine
            Get-ChildItem $engine -Exclude *.dll | Remove-Item -Force
            $redistributable = Get-ChildItem "${env:ProgramFiles(x86)}\Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\$architecture\Microsoft.VC*.CRT" -ErrorAction SilentlyContinue |
                Sort-Object FullName | Select-Object -Last 1
            if ($redistributable) { Copy-Item (Join-Path $redistributable.FullName "*.dll") $engine }
        }
        Copy-Item (Join-Path $scratch "$triple\release\ReaderCore.dll") $engine

        # Keep only the runtime DLLs ReaderCore loads, directly or through each other.
        $needed = @{}
        $queue = [Collections.Generic.Queue[string]]::new()
        $queue.Enqueue("ReaderCore.dll")
        while ($queue.Count -gt 0) {
            $file = Get-Item (Join-Path $engine $queue.Dequeue()) -ErrorAction SilentlyContinue
            if (-not $file -or $needed.ContainsKey($file.Name.ToLowerInvariant())) { continue }
            $needed[$file.Name.ToLowerInvariant()] = $true
            Get-Imports $file.FullName | ForEach-Object { $queue.Enqueue($_) }
        }
        Get-ChildItem $engine -File | Where-Object { -not $needed.ContainsKey($_.Name.ToLowerInvariant()) } | Remove-Item -Force
    }

    Write-Host "Building the app for $architecture..."
    $appVersion = (Select-String -Path (Join-Path $root "Apple\SakuraRSS.xcodeproj\project.pbxproj") -Pattern "MARKETING_VERSION = ([0-9.]+);" | Select-Object -First 1).Matches[0].Groups[1].Value
    $revision = try { (git -C $root rev-parse --short HEAD 2>$null) } catch { "" }
    Get-Process Reader -ErrorAction SilentlyContinue | Stop-Process -Force
    $output = Join-Path $build "Reader-$architecture"
    if (Test-Path $output) { Remove-Item -Recurse -Force $output }
    Invoke-Checked "dotnet" @(
        "publish", (Join-Path $windows "Reader\Reader.csproj"), "-c", $Configuration, "-r", "win-$architecture",
        "-p:Platform=$platform", "-p:Version=$appVersion", "-p:SourceRevisionId=$revision", "-o", $output, "-nologo", "-v", "q"
    )

    # WinUI's own resources come in every Windows language; keep those the app is translated into.
    $languages = (Get-Content (Join-Path $stringsDir "languages.json") -Raw | ConvertFrom-Json).languages |
        ForEach-Object { $_.Split("-")[0].ToLowerInvariant() }
    Get-ChildItem $output -Directory | Where-Object { $_.Name -match "^[a-z]{2,3}-" -and $_.Name.Split("-")[0].ToLowerInvariant() -notin $languages } |
        Remove-Item -Recurse -Force
}
Write-Host "Built Reader into $build"

# Converts the Apple apps' string catalogues into one JSON table per language for Loc.cs.
# Keys are "<Table>:<Key>", or just "<Key>" for Localizable.
param(
    [Parameter(Mandatory)][string]$Destination,
    [Parameter(Mandatory)][string[]]$Catalogues
)
$ErrorActionPreference = "Stop"
# Windows PowerShell's ConvertFrom-Json rejects the empty keys catalogues can hold.
$modern = $PSVersionTable.PSVersion.Major -ge 6
if (-not $modern) {
    Add-Type -AssemblyName System.Web.Extensions
    $serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $serializer.MaxJsonLength = [int]::MaxValue
}

function Read-Json([string]$path) {
    $text = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)
    if ($modern) { return $text | ConvertFrom-Json -AsHashtable }
    return $serializer.DeserializeObject($text)
}

function Write-Json($value, [string]$path) {
    $text = if ($modern) { $value | ConvertTo-Json -Compress -Depth 4 } else { $serializer.Serialize($value) }
    [IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-UnitValue($localization) {
    if ($localization.ContainsKey("stringUnit")) { return $localization["stringUnit"]["value"] }
    if ($localization.ContainsKey("variations") -and $localization["variations"].ContainsKey("plural")) {
        $plural = $localization["variations"]["plural"]
        foreach ($form in @("other", "one")) {
            if ($plural.ContainsKey($form)) { return $plural[$form]["stringUnit"]["value"] }
        }
    }
    return $null
}

$tables = @{}
foreach ($catalogue in $Catalogues) {
    $name = [IO.Path]::GetFileNameWithoutExtension($catalogue)
    $prefix = if ($name -eq "Localizable") { "" } else { "${name}:" }
    $json = Read-Json $catalogue
    foreach ($entry in $json["strings"].GetEnumerator()) {
        if (-not $entry.Value -or -not $entry.Value.ContainsKey("localizations")) { continue }
        foreach ($language in $entry.Value["localizations"].GetEnumerator()) {
            $value = Get-UnitValue $language.Value
            if ($null -eq $value) { continue }
            if (-not $tables.ContainsKey($language.Key)) {
                $tables[$language.Key] = New-Object 'System.Collections.Generic.Dictionary[string,string]'
            }
            $tables[$language.Key]["$prefix$($entry.Key)"] = $value
        }
    }
}

New-Item -ItemType Directory -Force $Destination | Out-Null
[string[]]$languages = @($tables.Keys | Sort-Object)
foreach ($language in $languages) {
    Write-Json $tables[$language] (Join-Path $Destination "app-$language.json")
}
Write-Json @{ languages = $languages } (Join-Path $Destination "languages.json")
Write-Host "Wrote $($languages.Count) languages to $Destination"

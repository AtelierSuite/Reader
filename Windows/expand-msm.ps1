# Unpacks the files of a Windows Installer merge module, under their own names.
# The Swift toolchain ships its runtime for the architectures it isn't running
# on only as merge modules (Redistributables\<version>\rtl.shared.<arch>.msm).
param([Parameter(Mandatory)][string]$Module, [Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference = "Stop"

function Invoke-Member($object, $name, $kind, $arguments) {
    $object.GetType().InvokeMember($name, $kind, $null, $object, $arguments)
}

$installer = New-Object -ComObject WindowsInstaller.Installer
$database = Invoke-Member $installer "OpenDatabase" "InvokeMethod" @((Resolve-Path $Module).Path, 0)

$names = @{}
$view = Invoke-Member $database "OpenView" "InvokeMethod" @("SELECT ``File``, ``FileName`` FROM ``File``")
Invoke-Member $view "Execute" "InvokeMethod" $null | Out-Null
while ($record = Invoke-Member $view "Fetch" "InvokeMethod" $null) {
    $key = Invoke-Member $record "StringData" "GetProperty" @(1)
    $name = (Invoke-Member $record "StringData" "GetProperty" @(2)).Split("|")[-1]
    $names[$key] = $name
}

$view = Invoke-Member $database "OpenView" "InvokeMethod" @("SELECT ``Data`` FROM ``_Streams`` WHERE ``Name`` = 'MergeModule.CABinet'")
Invoke-Member $view "Execute" "InvokeMethod" $null | Out-Null
$record = Invoke-Member $view "Fetch" "InvokeMethod" $null
$size = Invoke-Member $record "DataSize" "GetProperty" @(1)
# msiReadStreamDirect: the stream's bytes as they are, two to a character.
$text = Invoke-Member $record "ReadStream" "InvokeMethod" @(1, $size, 3)
# Copied rather than encoded: an encoder would replace the unpaired surrogates binary data is full of.
$bytes = New-Object byte[] ($text.Length * 2)
[Buffer]::BlockCopy($text.ToCharArray(), 0, $bytes, 0, $bytes.Length)

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("msm-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force $scratch, $Destination | Out-Null
$cabinet = Join-Path $scratch "module.cab"
$stream = [IO.File]::Create($cabinet)
$stream.Write($bytes, 0, $size)
$stream.Close()
& expand.exe $cabinet -F:* $scratch | Out-Null
foreach ($file in Get-ChildItem $scratch -File) {
    if ($names.ContainsKey($file.Name)) { Move-Item -Force $file.FullName (Join-Path $Destination $names[$file.Name]) }
}
Remove-Item -Recurse -Force $scratch

# install.ps1 and `bloodtest update` on Windows, from files that lie here as those of a release do.
# usage: test/install.ps1 path\to\bloodtest.exe
param([Parameter(Mandatory)][string]$Bin)
$ErrorActionPreference = 'Stop'
$here = Split-Path $PSScriptRoot
$Bin = (Resolve-Path $Bin).Path
$dir = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
$script:wrong = 0
function Is($what, $want, $got) { if ("$want" -ceq "$got") { "ok    $what" } else { "WRONG $what" + ": expected '$want', got '$got'"; $script:wrong = 1 } }
function Says($what, $pattern, $text) { if ("$text" -match $pattern) { "ok    $what" } else { "WRONG $what" + ": no '$pattern' in '$text'"; $script:wrong = 1 } }
function Sums { $h = (Get-FileHash -Algorithm SHA256 "$dir\release\bloodtest-windows-x86_64.zip").Hash.ToLower(); Set-Content "$dir\release\SHA256SUMS" "$h  bloodtest-windows-x86_64.zip" }
try {
    $script = [IO.File]::ReadAllText("$here\install.ps1").Replace(([string][char]13 + [char]10), "`n")
    Is 'the program has the same script with it' $true ([IO.File]::ReadAllText("$here\src\update.blood").Replace(([string][char]13 + [char]10), "`n").Contains($script))
    New-Item -ItemType Directory "$dir\release", "$dir\own" | Out-Null
    Compress-Archive $Bin "$dir\release\bloodtest-windows-x86_64.zip"
    Sums
    $env:BLOODTEST_FROM = "$dir\release"
    $env:BLOODTEST_NO_PATH = '1'
    $env:BLOODTEST_DIR = "$dir\a folder\bin"
    $version = & $Bin --version
    foreach ($shell in 'powershell', 'pwsh') {
        $said = & $shell -NoProfile -ExecutionPolicy Bypass -File "$here\install.ps1" 2>&1 | Out-String
        Says "it installs with $shell" ("^" + [regex]::Escape($version) + ' is in ') $said
        Is 'it runs' $version (& "$env:BLOODTEST_DIR\bloodtest.exe" --version)
        Is 'nothing else is left there' 'bloodtest.exe' ((Get-ChildItem -Force $env:BLOODTEST_DIR).Name -join ' ')
    }
    Add-Content "$dir\release\bloodtest-windows-x86_64.zip" 'changed'
    Set-Content "$env:BLOODTEST_DIR\bloodtest.exe" 'old'
    $said = & pwsh -NoProfile -File "$here\install.ps1" 2>&1 | Out-String
    Says 'a changed file is refused' 'nothing was changed' $said
    Is 'and what was there stays' 'old' (Get-Content "$env:BLOODTEST_DIR\bloodtest.exe")
    Sums
    Remove-Item Env:BLOODTEST_DIR
    Copy-Item $Bin "$dir\own\bloodtest.exe"
    $said = & "$dir\own\bloodtest.exe" update 2>&1 | Out-String
    Says 'update leaves the newest as it is' 'is the newest' $said
    # Another one of the same version, which is told apart by its last byte.
    Remove-Item "$dir\release\bloodtest-windows-x86_64.zip"
    New-Item -ItemType Directory "$dir\new" | Out-Null
    Copy-Item $Bin "$dir\new\bloodtest.exe"
    Add-Content "$dir\new\bloodtest.exe" 'x'
    Compress-Archive "$dir\new\bloodtest.exe" "$dir\release\bloodtest-windows-x86_64.zip"
    Sums
    $env:BLOODTEST_VERSION = '999.0.0'
    $said = & "$dir\own\bloodtest.exe" update 2>&1 | Out-String
    Says 'update replaces the program that runs' 'is in ' $said
    Is 'which is the new one now' (Get-FileHash "$dir\new\bloodtest.exe").Hash (Get-FileHash "$dir\own\bloodtest.exe").Hash
} finally { Remove-Item -Recurse -Force $dir -ErrorAction SilentlyContinue }
exit $script:wrong

# On Windows: a test that hangs is stopped at its limit, and what bloodtest has started ends with it.
# usage: test/ends.ps1 path\to\bloodtest.exe
param([Parameter(Mandatory)][string]$Bin)
$ErrorActionPreference = 'Stop'
$Bin = (Resolve-Path $Bin).Path
$dir = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
$script:wrong = 0
function Is($what, $want, $got) { if ("$want" -ceq "$got") { "ok    $what" } else { "WRONG $what" + ": expected '$want', got '$got'"; $script:wrong = 1 } }
function Hanging { @(Get-CimInstance Win32_Process -Filter "Name = 'node.exe'" | Where-Object { $_.CommandLine -like '*hang.test.js*' }).Count }
New-Item -ItemType Directory $dir | Out-Null
Push-Location $dir
try {
    git init -q .
    Set-Content package.json '{"type":"module","scripts":{"test":"node --test"}}'
    Set-Content hang.test.js "import test from 'node:test'`ntest('hangs', async () => { await new Promise(r => setTimeout(r, 600000)) })"
    $from = Get-Date
    $said = & $Bin --timeout 3 2>&1 | Out-String
    Is 'a test that hangs fails' 1 $LASTEXITCODE
    Is 'and soon' $true (((Get-Date) - $from).TotalSeconds -lt 30)
    if ($said -notmatch 'longer|limit|took') { $said }
    Start-Sleep 1
    Is 'nothing of it goes on' 0 (Hanging)
    $p = Start-Process $Bin -PassThru -NoNewWindow -RedirectStandardOutput "$dir.log"
    foreach ($i in 1..100) { if (Hanging) { break }; Start-Sleep -Milliseconds 100 }
    Is 'it hangs again' $true ((Hanging) -gt 0)
    Stop-Process -Id $p.Id -Force
    Start-Sleep 2
    Is 'the tools end with bloodtest' 0 (Hanging)
} finally {
    Pop-Location
    Remove-Item -Recurse -Force $dir, "$dir.log" -ErrorAction SilentlyContinue
}
exit $script:wrong

# Installs bloodtest, or puts a newer one in its place:
#
#     irm https://raw.githubusercontent.com/steveyackey/bloodtest/main/install.ps1 | iex
#
# $env:BLOODTEST_DIR: the folder it goes to, %LOCALAPPDATA%\Programs\bloodtest unless said.
# $env:BLOODTEST_VERSION: such as 0.3.0, the newest unless said. $env:BLOODTEST_NO_PATH: leaves PATH alone.
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $repo = 'https://github.com/steveyackey/bloodtest/releases'
    $version = "$env:BLOODTEST_VERSION".TrimStart('v')
    # Where a test has put the files of a release.
    $from = "$env:BLOODTEST_FROM"
    if (-not $version -and -not $from) {
        $found = (Invoke-RestMethod 'https://api.github.com/repos/steveyackey/bloodtest/releases/latest' -UseBasicParsing).tag_name
        $version = $found.TrimStart('v')
    }
    $have = "$env:BLOODTEST_HAVE"
    if ($have -and (-not $version -or [version]$version -le [version]$have)) { Write-Output "bloodtest $have is the newest"; return }
    if ($env:BLOODTEST_CHECK) { Write-Output "bloodtest $version is there: bloodtest update"; return }
    if (-not $from) { $from = "$repo/download/v$version" }
    $dir = "$env:BLOODTEST_DIR"
    if (-not $dir) { $dir = Join-Path $env:LOCALAPPDATA 'Programs\bloodtest' }
    $dir = $dir.Replace('/', '\')
    New-Item -ItemType Directory -Force $dir | Out-Null
    $work = Join-Path $dir ('.bloodtest.' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $work | Out-Null
    try {
        $file = 'bloodtest-windows-x86_64.zip'
        foreach ($name in $file, 'SHA256SUMS') {
            if (Test-Path -LiteralPath $from) { Copy-Item -LiteralPath (Join-Path $from $name) $work } else { Invoke-WebRequest "$from/$name" -OutFile (Join-Path $work $name) -UseBasicParsing }
        }
        $line = Get-Content (Join-Path $work 'SHA256SUMS') | Where-Object { $_ -match ('^[0-9a-f]{64} [ *]' + [regex]::Escape($file) + '$') }
        if (-not $line) { throw "SHA256SUMS does not name $file" }
        $sum = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $work $file)).Hash
        if ($sum -ne "$line".Split(' ')[0]) { throw "$file is not what SHA256SUMS says, so nothing was changed" }
        Expand-Archive -LiteralPath (Join-Path $work $file) -DestinationPath (Join-Path $work 'new')
        $new = Join-Path $work 'new\bloodtest.exe'
        $said = & $new --version
        if ($LASTEXITCODE -ne 0) { throw 'it does not run here, so nothing was changed' }
        $to = Join-Path $dir 'bloodtest.exe'
        # A program that runs can be renamed, but neither written nor removed.
        Get-ChildItem -LiteralPath $dir -Filter 'bloodtest.exe.*.old' | Remove-Item -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $to) { Move-Item -LiteralPath $to ($to + '.' + [Guid]::NewGuid().ToString('N') + '.old') }
        Move-Item -LiteralPath $new $to
        Get-ChildItem -LiteralPath $dir -Filter 'bloodtest.exe.*.old' | Remove-Item -Force -ErrorAction SilentlyContinue
        Write-Output "$said is in $dir"
    } finally { Remove-Item -Recurse -Force -LiteralPath $work -ErrorAction SilentlyContinue }
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Write-Output 'It needs git, which is not here.' }
    if (-not $env:BLOODTEST_NO_PATH -and -not $have) {
        $own = [Environment]::GetEnvironmentVariable('Path', 'User')
        if (";$own;" -notlike "*;$dir;*") {
            [Environment]::SetEnvironmentVariable('Path', ("$own".TrimEnd(';') + ";$dir").TrimStart(';'), 'User')
            $env:Path = "$env:Path;$dir"
            Write-Output 'That folder is in PATH now, for windows that you open from here on.'
        }
    }
}

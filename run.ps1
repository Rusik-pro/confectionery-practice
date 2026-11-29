$ErrorActionPreference = 'Stop'
$python = (Get-Command python.exe -ErrorAction SilentlyContinue | Where-Object Source -NotLike '*WindowsApps*' | Select-Object -First 1).Source
if (!$python) { $python = 'C:\Program Files\PostgreSQL\18\pgAdmin 4\python\python.exe' }
if (!(Test-Path -LiteralPath $python)) { throw 'Python 3.10+ and SQLite 3.37+ required.' }
if (($args -contains 'java') -or ($args -contains 'test')) {
    $compiler = (Get-Command javac.exe -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (!$compiler -and $env:JAVA_HOME) { $compiler = Join-Path $env:JAVA_HOME 'bin\javac.exe' }
    if (!$compiler -or !(Test-Path $compiler)) {
        $compiler = Get-ChildItem "$env:USERPROFILE\.jdks\*\bin\javac.exe" -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
    }
    if (!$compiler) { throw 'JDK 17+ required.' }
    $env:PRACTICE_JAVA = Join-Path (Split-Path $compiler) 'java.exe'
    $classes = Join-Path $PSScriptRoot 'build'
    New-Item -ItemType Directory -Force $classes | Out-Null
    & $compiler -encoding UTF-8 -cp "$PSScriptRoot\lib\*" -d $classes "$PSScriptRoot\java\Planner.java" "$PSScriptRoot\java\StockStore.java" "$PSScriptRoot\java\WarehouseServer.java"
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
if ($args -contains 'test') {
    & $python "$PSScriptRoot\tests\verify.py"
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & $python "$PSScriptRoot\tests\web_acceptance.py"
} else {
    & $python "$PSScriptRoot\src\warehouse.py" @args
}
exit $LASTEXITCODE

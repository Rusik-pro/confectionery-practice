$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$compiler = if ($env:JAVA_HOME -and (Test-Path "$env:JAVA_HOME/bin/javac.exe")) {
    "$env:JAVA_HOME/bin/javac.exe"
} else { (Get-Command javac.exe -ErrorAction SilentlyContinue).Source }
if (!$compiler) { $compiler = Get-ChildItem "$env:USERPROFILE/.jdks/*/bin/javac.exe" | Select-Object -First 1 -ExpandProperty FullName }
if (!$compiler) { throw 'Install JDK 17+ or set JAVA_HOME.' }
New-Item -Force -Type Directory build | Out-Null
& $compiler -encoding UTF-8 -cp 'lib/*' -d build java/Planner.java java/StockStore.java java/WarehouseServer.java
if ($LASTEXITCODE) { exit $LASTEXITCODE }
& (Join-Path (Split-Path $compiler) 'java.exe') -cp 'build;lib/*' WarehouseServer @args
exit $LASTEXITCODE

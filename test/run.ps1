# run.ps1 - run vbl_auto.lua against the mock datamodel and assert behaviour.
#   .\run.ps1
# exit code 0 = all checks passed.

$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $here
$script = Join-Path $root "vbl_auto.lua"

$tools = Join-Path $env:TEMP "luau-cli"
$exe = Join-Path $tools "luau.exe"
if (-not (Test-Path $exe)) {
    New-Item -ItemType Directory -Force -Path $tools | Out-Null
    $zip = Join-Path $tools "luau.zip"
    Write-Host "[*] fetching luau CLI"
    Invoke-WebRequest -Uri "https://github.com/luau-lang/luau/releases/latest/download/luau-windows.zip" -OutFile $zip -UseBasicParsing
    Expand-Archive -Path $zip -DestinationPath $tools -Force
}

$files = @(
    (Join-Path $here "mock.lua"),
    (Join-Path $here "setup.lua"),
    $script,
    (Join-Path $here "drive.lua")
)
$text = ""
foreach ($f in $files) {
    $text += (Get-Content $f -Raw) + "`n`n"
}
$all = Join-Path $env:TEMP "vbl_auto_all.lua"
[System.IO.File]::WriteAllText($all, $text, (New-Object System.Text.UTF8Encoding($false)))

& $exe $all
exit $LASTEXITCODE

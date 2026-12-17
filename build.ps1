param([switch]$Smoke)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

if (Test-Path -LiteralPath '.tools\flutter\bin\flutter.bat') {
    $env:PATH = "$PSScriptRoot\.tools\flutter\bin;$env:PATH"
}
if ((rustc -vV) -match 'host: .*windows-gnu' -and (Test-Path 'C:\msys64\mingw64\bin')) {
    $env:PATH = "C:\msys64\mingw64\bin;$env:PATH"
}

flutter pub get --enforce-lockfile
if ($LASTEXITCODE -ne 0) { throw 'Flutter dependency resolution failed.' }

$previous = $env:POMODORO_SMOKE_BUILD
try {
    $env:POMODORO_SMOKE_BUILD = if ($Smoke) { '1' } else { '0' }
    $target = if ($Smoke) { 'target\smoke' } else { 'target' }
    cargo build --locked --release --target-dir $target
    if ($LASTEXITCODE -ne 0) { throw 'NativeShell build failed.' }
} finally {
    $env:POMODORO_SMOKE_BUILD = $previous
}

$source = Join-Path $target 'release'
$folder = if ($Smoke) { "target\test-$([guid]::NewGuid())" } else { 'dist\Pomodoro' }
New-Item -ItemType Directory -Force -Path $folder | Out-Null
# Materialize the engine symlink so the app runs without the SDK.
[IO.File]::Copy((Resolve-Path "$source\flutter_windows.dll").Path,
    (Join-Path (Resolve-Path $folder).Path 'flutter_windows.dll'), $true)
Copy-Item -LiteralPath "$source\pomodoro.exe", 'LICENSE' -Destination $folder -Force
Copy-Item -LiteralPath "$source\data" -Destination $folder -Recurse -Force

if ($Smoke) {
    $oldMode = $env:POMODORO_TEST_MODE
    try {
        $env:POMODORO_TEST_MODE = '1'
        $process = Start-Process -FilePath (Resolve-Path "$folder\pomodoro.exe").Path `
            -WorkingDirectory (Resolve-Path $folder).Path -WindowStyle Hidden -PassThru `
            -RedirectStandardError "$folder\stderr.log" -RedirectStandardOutput "$folder\stdout.log"
        if (-not $process.WaitForExit(25000)) {
            $process.Kill()
            throw "Smoke test timed out. See $folder."
        }
        $process.WaitForExit()
        Get-Content -LiteralPath "$folder\stdout.log", "$folder\stderr.log"
        if ($process.ExitCode -ne 0) { throw "Smoke test failed. See $folder." }
    } finally {
        $env:POMODORO_TEST_MODE = $oldMode
    }
} else {
    # Only bundle application files. Personal settings and records stay local.
    Compress-Archive -LiteralPath "$folder\pomodoro.exe", "$folder\flutter_windows.dll", `
        "$folder\data", "$folder\LICENSE" -DestinationPath 'dist\Pomodoro-windows-x64.zip' -Force
    Write-Output "$PSScriptRoot\dist\Pomodoro-windows-x64.zip"
}

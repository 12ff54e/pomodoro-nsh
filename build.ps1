param(
    [switch]$Smoke,
    [string]$Version
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

if (Test-Path -LiteralPath '.tools\flutter\bin\flutter.bat') {
    $env:PATH = "$PSScriptRoot\.tools\flutter\bin;$env:PATH"
}
if ((rustc -vV) -match 'host: .*windows-gnu' -and (Test-Path 'C:\msys64\mingw64\bin')) {
    $env:PATH = "C:\msys64\mingw64\bin;$env:PATH"
}

if (-not $Version) { $Version = (& .\scripts\version.ps1).Version }
flutter pub get --enforce-lockfile
if ($LASTEXITCODE -ne 0) { throw 'Flutter dependency resolution failed.' }

$previousSmoke = $env:POMODORO_SMOKE_BUILD
$previousVersion = $env:POMODORO_VERSION
$previousBundle = $env:POMODORO_BUNDLE
$target = if ($Smoke) { 'target\smoke' } else { 'target' }
$source = "$PSScriptRoot\$target\release"
try {
    $env:POMODORO_SMOKE_BUILD = if ($Smoke) { '1' } else { '0' }
    $env:POMODORO_VERSION = $Version
    cargo build --locked --release --target-dir $target --bin pomodoro
    if ($LASTEXITCODE -ne 0) { throw 'NativeShell build failed.' }

    # Read the DLL through NativeShell's symlink. Never package the dist
    # directory, which may contain settings and history from an earlier run.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $env:POMODORO_BUNDLE = "$source\pomodoro-runtime.zip"
    $stream = [IO.File]::Create($env:POMODORO_BUNDLE)
    try {
        $zip = [IO.Compression.ZipArchive]::new($stream, 'Create')
        try {
            $files = Get-Item -LiteralPath "$source\pomodoro.exe", "$source\flutter_windows.dll"
            $files += Get-ChildItem -LiteralPath "$source\data" -File -Recurse -Force
            foreach ($file in $files) {
                $name = $file.FullName.Substring($source.Length + 1).Replace('\', '/')
                [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $name) | Out-Null
            }
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, "$PSScriptRoot\LICENSE", 'LICENSE') | Out-Null
        } finally {
            $zip.Dispose()
        }
    } finally {
        $stream.Dispose()
    }

    cargo build --locked --release --target-dir $target --no-default-features --features portable --bin pomodoro-portable
    if ($LASTEXITCODE -ne 0) { throw 'Portable launcher build failed.' }
} finally {
    $env:POMODORO_SMOKE_BUILD = $previousSmoke
    $env:POMODORO_VERSION = $previousVersion
    $env:POMODORO_BUNDLE = $previousBundle
}

$folder = if ($Smoke) { "target\test-$([guid]::NewGuid())" } else { 'dist' }
New-Item -ItemType Directory -Force -Path $folder | Out-Null
$exe = "$PSScriptRoot\$folder\Pomodoro-windows-x64.exe"
Copy-Item -LiteralPath "$source\pomodoro-portable.exe" -Destination $exe -Force
if ((Get-Item -LiteralPath $exe).VersionInfo.ProductVersion -ne $Version) {
    throw "Expected Windows product version $Version."
}
$verify = Start-Process -FilePath $exe -ArgumentList '--verify' -PassThru -Wait -WindowStyle Hidden
if ($verify.ExitCode -ne 0) { throw 'Embedded runtime verification failed.' }
Write-Output "$exe ($Version)"
if (-not $Smoke) {
    $portableZip = "$PSScriptRoot\dist\Pomodoro-windows-x64.zip"
    Copy-Item -LiteralPath "$source\pomodoro-runtime.zip" -Destination $portableZip -Force
    Write-Output "$portableZip ($Version)"
}

if ($Smoke) {
    $oldMode = $env:POMODORO_TEST_MODE
    try {
        $env:POMODORO_TEST_MODE = '1'
        $process = Start-Process -FilePath $exe `
            -WorkingDirectory (Resolve-Path $folder).Path -WindowStyle Hidden -PassThru `
            -RedirectStandardError "$folder\stderr.log" -RedirectStandardOutput "$folder\stdout.log"
        if (-not $process.WaitForExit(25000)) {
            $process.Kill()
            throw "Smoke test timed out. See $folder."
        }
        $process.WaitForExit()
        Get-Content -LiteralPath "$folder\stdout.log", "$folder\stderr.log"
        if ($process.ExitCode -ne 0) { throw "Smoke test failed. See $folder." }
        foreach ($file in 'pomodoro.json', 'pomodoro_record.json') {
            if (-not (Test-Path -LiteralPath "$folder\$file")) { throw "Missing $file beside portable EXE." }
        }
    } finally {
        $env:POMODORO_TEST_MODE = $oldMode
    }
}

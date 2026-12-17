# The manifests set the minimum release. A new commit after a release
# advances the patch automatically. Rerunning that release keeps its tag.
$ErrorActionPreference = 'Stop'
$stable = '(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)'
$root = Split-Path -Parent $PSScriptRoot

function Get-AndroidVersionCode([version]$Version) {
    if ($Version.Major -gt 2099 -or $Version.Minor -gt 999 -or $Version.Build -gt 999) {
        throw "Cannot encode $Version as an Android versionCode. Bump the next component."
    }
    return $Version.Major * 1000000 + $Version.Minor * 1000 + $Version.Build
}

$cargo = Get-Content -LiteralPath "$root/Cargo.toml" -Raw
if ($cargo -notmatch ('(?m)^version = "(' + $stable + ')"\r?$')) {
    throw 'Expected a stable MAJOR.MINOR.PATCH in Cargo.toml.'
}
$version = [version]$Matches[1]
$code = Get-AndroidVersionCode $version
$pubspec = Get-Content -LiteralPath "$root/pubspec.yaml"
if ($pubspec -notcontains "version: $version+$code") {
    throw "Expected version: $version+$code in pubspec.yaml."
}

$tagged = $false
if (Test-Path -LiteralPath "$root/.git") {
    $tags = git -C $root tag --list 'v*' --merged HEAD --sort=-version:refname
    if ($LASTEXITCODE) { throw 'Could not read release tags.' }
    $here = git -C $root tag --points-at HEAD
    if ($LASTEXITCODE) { throw 'Could not read tags on HEAD.' }
    foreach ($tag in $tags) {
        if ($tag -cnotmatch ('^v' + $stable + '$')) { continue }
        $latest = [version]$tag.Substring(1)
        if ($here -contains $tag) {
            $version = $latest
            $tagged = $true
        } elseif ($latest -ge $version) {
            $version = [version]::new($latest.Major, $latest.Minor, ($latest.Build + 1))
        }
        break
    }
}
[pscustomobject]@{
    Version = $version.ToString()
    Code = Get-AndroidVersionCode $version
    Tagged = $tagged
}

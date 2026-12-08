[CmdletBinding()]
param(
    [string]$BuildDirectory,
    [string]$OutputDirectory,
    [string]$VsPath,
    [string]$SdkVersion
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'WindowsToolchain.ps1')

$project = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (!$BuildDirectory) { $BuildDirectory = Join-Path $project 'build/windows-x64-release' }
if (!$OutputDirectory) { $OutputDirectory = Join-Path $project 'dist' }
$build = (Resolve-Path -LiteralPath $BuildDirectory).Path
$cache = Read-CMakeCache (Join-Path $build 'CMakeCache.txt')
if ($cache['CMAKE_BUILD_TYPE'] -notin @('Release', 'RelWithDebInfo')) {
    throw 'Package a Release or RelWithDebInfo configuration.'
}
if ($cache['VCPKG_TARGET_TRIPLET'] -ne 'x64-windows') { throw 'The portable Windows package requires x64-windows.' }
if (!(Test-Path -LiteralPath (Join-Path $build 'AnimePlayer.exe'))) { throw 'Build AnimePlayer before packaging.' }
$qt = (Resolve-Path -LiteralPath (Join-Path $cache['Qt6_DIR'] '../../..')).Path
$ports = Join-Path $cache['VCPKG_INSTALLED_DIR'] 'x64-windows'
$version = $cache['CMAKE_PROJECT_VERSION']
if ($version -notmatch '^\d+(\.\d+)+$') { throw 'Could not identify the project version from CMake.' }

$destination = (New-Item -ItemType Directory -Force -Path $OutputDirectory).FullName
$name = "AnimePlayer-$version-windows-x64"
$stage = Join-Path $destination $name
$archive = Join-Path $destination "$name.zip"
if ((Test-Path -LiteralPath $stage) -or (Test-Path -LiteralPath $archive)) {
    throw "The package destination already exists. Pass a new OutputDirectory or move the previous package."
}
$stage = (New-Item -ItemType Directory -Path $stage).FullName
$visualStudio = Find-VisualStudio $VsPath
$cmake = Find-NativeBuildTool $visualStudio 'cmake.exe' 'CMake/bin/cmake.exe'

$previous = Enter-NativeToolchain $visualStudio $build $SdkVersion
$oldPath = $env:Path
try {
    $env:Path = (Join-Path $qt 'bin') + ';' + (Join-Path $ports 'bin') + ';' + $oldPath
    Invoke-NativeTool $cmake @('--install', $build, '--prefix', $stage, '--config', $cache['CMAKE_BUILD_TYPE'])
    $windowsLibraries = Join-Path $ports 'bin'
    if (!(Test-Path -LiteralPath $windowsLibraries -PathType Container)) {
        throw 'The vcpkg release runtime directory is missing.'
    }
    Get-ChildItem -LiteralPath $windowsLibraries -Filter '*.dll' -File |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $stage }
    $deploy = Join-Path $qt 'bin/windeployqt.exe'
    Invoke-NativeTool $deploy @(
        '--release', '--no-compiler-runtime', '--no-translations',
        '--qmldir', (Join-Path $project 'ui'),
        '--dir', $stage, (Join-Path $stage 'AnimePlayer.exe')
    )

    $redistRoot = Join-Path $visualStudio 'VC/Redist/MSVC'
    $runtimeDirectory = Get-ChildItem -LiteralPath $redistRoot -Directory |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
        Sort-Object { [version]$_.Name } -Descending |
        ForEach-Object {
            $x64 = Join-Path $_.FullName 'x64'
            if (Test-Path -LiteralPath $x64 -PathType Container) {
                Get-ChildItem -LiteralPath $x64 -Filter 'Microsoft.VC*.CRT' -Directory
            }
        } | Select-Object -First 1
    if (!$runtimeDirectory) { throw 'The x64 Visual C++ app-local runtime files were not found.' }
    Get-ChildItem -LiteralPath $runtimeDirectory.FullName -Filter '*.dll' -File |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $stage }

    foreach ($required in @('Qt6Core.dll', 'Qt6Quick.dll', 'msvcp140.dll', 'vcruntime140.dll', 'platforms/qwindows.dll', 'sqldrivers/qsqlite.dll')) {
        if (!(Test-Path -LiteralPath (Join-Path $stage $required))) {
            throw "Package is missing the required runtime file $required."
        }
    }
    $licenses = (New-Item -ItemType Directory -Path (Join-Path $stage 'licenses')).FullName
    Get-ChildItem -LiteralPath (Join-Path $ports 'share') -Directory | ForEach-Object {
        $notice = Join-Path $_.FullName 'copyright'
        if (Test-Path -LiteralPath $notice -PathType Leaf) {
            Copy-Item -LiteralPath $notice -Destination (Join-Path $licenses ($_.Name + '.txt'))
        }
    }
    foreach ($document in @('LICENSE', 'docs/第三方依赖与分发.md', 'docs/Windows构建与部署.md')) {
        $source = Join-Path $project $document
        if (Test-Path -LiteralPath $source -PathType Leaf) { Copy-Item -LiteralPath $source -Destination $stage }
    }
    Compress-Archive -LiteralPath $stage -DestinationPath $archive -CompressionLevel Optimal
    $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $name.zip" | Set-Content -LiteralPath "$archive.sha256" -Encoding ascii
    Write-Output $archive
} finally {
    $env:Path = $oldPath
    Exit-NativeToolchain $previous
}

[CmdletBinding()]
param(
    [ValidateSet('Release', 'RelWithDebInfo', 'Debug')]
    [string]$Configuration = 'Release',
    [string]$QtRoot,
    [string]$MpvRoot,
    [string]$VcpkgRoot,
    [string]$VcpkgInstalled,
    [string]$VsPath,
    [string]$SdkVersion,
    [string]$BuildDirectory,
    [ValidateRange(1, 32)]
    [int]$Jobs = [Math]::Min(8, [Environment]::ProcessorCount),
    [switch]$ConfigureOnly,
    [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'WindowsToolchain.ps1')

$project = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (!$QtRoot) { $QtRoot = Join-Path $project '.deps/qt/6.8.3/msvc2022_64' }
if (!$MpvRoot) { $MpvRoot = Join-Path $project '.deps/mpv' }
if (!$VcpkgRoot) { $VcpkgRoot = Join-Path $project '.deps/vcpkg' }
if (!$VcpkgInstalled) { $VcpkgInstalled = Join-Path $project '.deps/vcpkg-installed' }
if (!$BuildDirectory) { $BuildDirectory = Join-Path $project ("build/windows-x64-" + $Configuration.ToLowerInvariant()) }

$qtConfig = Join-Path $QtRoot 'lib/cmake/Qt6/Qt6Config.cmake'
$qmlConfig = Join-Path $QtRoot 'lib/cmake/Qt6Quick/Qt6QuickConfig.cmake'
if (!(Test-Path -LiteralPath $qtConfig) -or !(Test-Path -LiteralPath $qmlConfig)) {
    throw 'Install the complete Qt 6.8.3 MSVC 2022 x64 desktop package, including Qt Quick.'
}
if (!(Test-Path -LiteralPath (Join-Path $MpvRoot 'include/mpv/client.h'))) {
    throw 'The libmpv development package must include include/mpv/client.h.'
}
$toolchain = Join-Path $VcpkgRoot 'scripts/buildsystems/vcpkg.cmake'
if (!(Test-Path -LiteralPath $toolchain)) { throw 'The vcpkg checkout or toolchain file was not found.' }
if (!(Test-Path -LiteralPath (Join-Path $VcpkgInstalled 'x64-windows/include/libtorrent/session.hpp'))) {
    throw 'Install the project manifest into the selected vcpkg installation directory first.'
}

$QtRoot = (Resolve-Path -LiteralPath $QtRoot).Path
$MpvRoot = (Resolve-Path -LiteralPath $MpvRoot).Path
$VcpkgInstalled = (Resolve-Path -LiteralPath $VcpkgInstalled).Path
$toolchain = (Resolve-Path -LiteralPath $toolchain).Path
$build = (New-Item -ItemType Directory -Force -Path $BuildDirectory).FullName
$visualStudio = Find-VisualStudio $VsPath
$cmake = Find-NativeBuildTool $visualStudio 'cmake.exe' 'CMake/bin/cmake.exe'
$ninja = Find-NativeBuildTool $visualStudio 'ninja.exe' 'Ninja/ninja.exe'
$ctest = Join-Path (Split-Path -Parent $cmake) 'ctest.exe'

$previous = Enter-NativeToolchain $visualStudio $build $SdkVersion
$oldPath = $env:Path
try {
    $variant = if ($Configuration -eq 'Debug') { 'debug/bin' } else { 'bin' }
    $runtime = Join-Path $VcpkgInstalled "x64-windows/$variant"
    $env:Path = (Join-Path $QtRoot 'bin') + ';' + $runtime + ';' + $oldPath
    Invoke-NativeTool $cmake @(
        '-S', $project, '-B', $build, '-G', 'Ninja',
        "-DCMAKE_MAKE_PROGRAM:FILEPATH=$($ninja.Replace('\','/'))",
        "-DCMAKE_BUILD_TYPE:STRING=$Configuration",
        "-DCMAKE_TOOLCHAIN_FILE:FILEPATH=$($toolchain.Replace('\','/'))",
        "-DQt6_DIR:PATH=$($QtRoot.Replace('\','/'))/lib/cmake/Qt6",
        "-DMPV_ROOT:PATH=$($MpvRoot.Replace('\','/'))",
        "-DVCPKG_INSTALLED_DIR:PATH=$($VcpkgInstalled.Replace('\','/'))",
        '-DVCPKG_TARGET_TRIPLET:STRING=x64-windows',
        '-DVCPKG_MANIFEST_INSTALL:BOOL=OFF',
        '-DANIMEPLAYER_TESTS:BOOL=ON'
    )
    if ($ConfigureOnly) { return }
    Invoke-NativeTool $cmake @('--build', $build, '--parallel', "$Jobs")
    if (!$SkipTests) {
        Invoke-NativeTool $ctest @('--test-dir', $build, '--output-on-failure', '--no-tests=error')
    }
    Write-Output (Join-Path $build 'AnimePlayer.exe')
} finally {
    $env:Path = $oldPath
    Exit-NativeToolchain $previous
}

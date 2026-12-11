[CmdletBinding()]
param(
    [string]$BuildDirectory,
    [string]$OutputDirectory,
    [string]$VsPath,
    [string]$SdkVersion,
    [ValidateSet('Zip', '7z')]
    [string]$ArchiveFormat = 'Zip'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'WindowsToolchain.ps1')

$project = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (!$BuildDirectory) { $BuildDirectory = Join-Path $project 'build/windows-x64-release' }
if (!$OutputDirectory) { $OutputDirectory = Join-Path $project 'dist/release' }
$build = (Resolve-Path -LiteralPath $BuildDirectory).Path
$cache = Read-CMakeCache (Join-Path $build 'CMakeCache.txt')
if ($cache['CMAKE_BUILD_TYPE'] -notin @('Release', 'RelWithDebInfo')) {
    throw 'Package a Release or RelWithDebInfo configuration.'
}
if (!(Test-Path -LiteralPath (Join-Path $build 'AnimePlayer.exe'))) { throw 'Build AnimePlayer before packaging.' }
$qt = (Resolve-Path -LiteralPath (Join-Path $cache['Qt6_DIR'] '../../..')).Path
$ports = $null
if ($cache['VCPKG_INSTALLED_DIR']) {
    if ($cache['VCPKG_TARGET_TRIPLET'] -ne 'x64-windows') { throw 'The portable Windows package requires x64-windows.' }
    $ports = Join-Path $cache['VCPKG_INSTALLED_DIR'] 'x64-windows'
    $runtimeDirectories = @(Join-Path $ports 'bin')
} else {
    $native = (Resolve-Path -LiteralPath (Join-Path $cache['LibtorrentRasterbar_DIR'] '../../..')).Path
    $runtimeDirectories = @(Join-Path $native 'bin')
    foreach ($prefix in ($cache['CMAKE_PREFIX_PATH'] -split ';')) {
        if ($prefix) { $runtimeDirectories += Join-Path $prefix 'bin' }
    }
}
$version = $cache['CMAKE_PROJECT_VERSION']
if ($version -notmatch '^\d+(\.\d+)+$') { throw 'Could not identify the project version from CMake.' }

$destination = (New-Item -ItemType Directory -Force -Path $OutputDirectory).FullName
$name = "AnimePlayer-$version-windows-x64"
$archiveName = "$name.$($ArchiveFormat.ToLowerInvariant())"
$archive = Join-Path $destination $archiveName
if ((Test-Path -LiteralPath $archive) -or (Test-Path -LiteralPath "$archive.sha256")) {
    throw "The package destination already exists. Pass a new OutputDirectory or move the previous package."
}
$visualStudio = Find-VisualStudio $VsPath
$cmake = Find-NativeBuildTool $visualStudio 'cmake.exe' 'CMake/bin/cmake.exe'

$previous = Enter-NativeToolchain $visualStudio $build $SdkVersion
$oldPath = $env:Path
$stagingRoot = $null
try {
    $stagingRoot = (New-Item -ItemType Directory -Path (Join-Path $build "package-$([guid]::NewGuid().ToString('N'))")).FullName
    $portable = (New-Item -ItemType Directory -Path (Join-Path $stagingRoot $name)).FullName
    $stage = (New-Item -ItemType Directory -Path (Join-Path $portable 'Anime Player')).FullName
    New-Item -ItemType Directory -Path (Join-Path $portable 'Local Data') | Out-Null
    New-Item -ItemType File -Path (Join-Path $stage 'portable-root') | Out-Null
    $stagedArchive = Join-Path $stagingRoot $archiveName
    $env:Path = (Join-Path $qt 'bin') + ';' + ($runtimeDirectories -join ';') + ';' + $oldPath
    Invoke-NativeTool $cmake @('--install', $build, '--prefix', $stage, '--config', $cache['CMAKE_BUILD_TYPE'])
    $imports = [Collections.Generic.Queue[string]]::new()
    $imports.Enqueue((Join-Path $stage 'AnimePlayer.exe'))
    Get-ChildItem -LiteralPath $stage -Filter '*.dll' -File |
        ForEach-Object { $imports.Enqueue($_.FullName) }
    while ($imports.Count) {
        $binary = $imports.Dequeue()
        $dependencies = & dumpbin.exe /nologo /dependents $binary
        if ($LASTEXITCODE -ne 0) { throw "Could not inspect dependencies of $binary." }
        foreach ($line in $dependencies) {
            if ($line -notmatch '^\s+([a-zA-Z0-9_.+-]+\.dll)\s*$') { continue }
            $library = $Matches[1]
            $local = Join-Path $stage $library
            if (Test-Path -LiteralPath $local -PathType Leaf) { continue }
            foreach ($directory in $runtimeDirectories) {
                $candidate = Join-Path $directory $library
                if (!(Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
                Copy-Item -LiteralPath $candidate -Destination $local
                $imports.Enqueue($local)
                break
            }
        }
    }
    if (!(Get-ChildItem -LiteralPath $stage -Filter '*torrent*.dll' -File)) {
        throw 'The package is missing the libtorrent DLL.'
    }
    $deploy = Join-Path $qt 'bin/windeployqt.exe'
    # The Qt Quick and mpv renderers both use OpenGL. Keep Qt's software OpenGL fallback.
    Invoke-NativeTool $deploy @(
        '--release', '--no-compiler-runtime', '--no-translations', '--verbose', '0',
        '--no-system-dxc-compiler',
        '--qmldir', (Join-Path $project 'ui'),
        '--dir', $stage, (Join-Path $stage 'AnimePlayer.exe')
    )
    # Release builds use SQLite and do not enable QML debugging. Qt's dependency
    # scan can still deploy these plugins, so filter the staged files explicitly.
    foreach ($plugin in @('qsqlmimer.dll', 'qsqlodbc.dll', 'qsqlpsql.dll')) {
        $path = Join-Path $stage "sqldrivers/$plugin"
        if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path }
    }
    $tooling = Join-Path $stage 'qmltooling'
    if (Test-Path -LiteralPath $tooling -PathType Container) {
        Get-ChildItem -LiteralPath $tooling -Filter 'qmldbg_*.dll' -File | ForEach-Object {
            Remove-Item -LiteralPath $_.FullName
        }
    }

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
    if ($ports) {
        Get-ChildItem -LiteralPath (Join-Path $ports 'share') -Directory | ForEach-Object {
            $notice = Join-Path $_.FullName 'copyright'
            if (Test-Path -LiteralPath $notice -PathType Leaf) {
                Copy-Item -LiteralPath $notice -Destination (Join-Path $licenses ($_.Name + '.txt'))
            }
        }
    } else {
        $notices = Join-Path $native 'share/AnimePlayerNotices'
        if (Test-Path -LiteralPath $notices -PathType Container) {
            Get-ChildItem -LiteralPath $notices -Filter '*.txt' -File |
                ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $licenses }
        }
    }
    $license = Join-Path $project 'LICENSE'
    if (Test-Path -LiteralPath $license -PathType Leaf) { Copy-Item -LiteralPath $license -Destination $stage }
    $documentation = New-Item -ItemType Directory -Path (Join-Path $stage 'docs')
    Get-ChildItem -LiteralPath (Join-Path $project 'docs') -Filter '*.md' -File |
        Where-Object { $_.Name -ne 'session.md' } |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $documentation.FullName }
    if ($ArchiveFormat -eq '7z') {
        $tar = Join-Path $env:SystemRoot 'System32/tar.exe'
        if (!(Test-Path -LiteralPath $tar -PathType Leaf)) { throw 'Windows tar.exe is required to create a 7z package.' }
        Invoke-NativeTool $tar @('--format', '7zip', '--options', '7zip:compression=lzma2,7zip:compression-level=7',
            '-c', '-f', $stagedArchive, '-C', $stagingRoot, $name)
    } else {
        [IO.Compression.ZipFile]::CreateFromDirectory($portable, $stagedArchive,
            [IO.Compression.CompressionLevel]::SmallestSize, $true)
    }
    $hash = (Get-FileHash -LiteralPath $stagedArchive -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $archiveName" | Set-Content -LiteralPath "$stagedArchive.sha256" -Encoding ascii
    [IO.File]::Move($stagedArchive, $archive)
    [IO.File]::Move("$stagedArchive.sha256", "$archive.sha256")
    Write-Output $archive
} finally {
    $env:Path = $oldPath
    Exit-NativeToolchain $previous
    if ($stagingRoot -and (Test-Path -LiteralPath $stagingRoot -PathType Container)) {
        $resolved = Get-Item -LiteralPath $stagingRoot
        if ($resolved.Parent.FullName -ne $build -or $resolved.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {
            throw "Unexpected package staging path: $stagingRoot"
        }
        Remove-Item -LiteralPath $resolved.FullName -Recurse -Force
    }
}

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$DependencyPrefix,
    [string]$VsPath,
    [string]$SdkVersion,
    [string]$OutputDirectory,
    [ValidateRange(1, 32)]
    [int]$Jobs = [Math]::Min(8, [Environment]::ProcessorCount)
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'WindowsToolchain.ps1')

$project = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (!$OutputDirectory) { $OutputDirectory = Join-Path $project '.deps/standalone' }
$output = (New-Item -ItemType Directory -Force -Path $OutputDirectory).FullName
$prefix = (Resolve-Path -LiteralPath $DependencyPrefix).Path.Replace('\','/')

$archives = @(
    @{
        Name = 'libtorrent.tar.gz'
        Url = 'https://codeload.github.com/arvidn/libtorrent/tar.gz/refs/tags/v2.1.3'
        Sha512 = 'a4bd10db8d3b23609329bd473543e8e6175dcfdf45083a12e3b42c9ff10d59d1939cb91e8bf680f58bb9d90cb366d5bb9f3cbf1a6a0675d0fc1b9d46ac0f815b'
    },
    @{
        Name = 'try_signal.tar.gz'
        Url = 'https://codeload.github.com/arvidn/try_signal/tar.gz/105cce59972f925a33aa6b1c3109e4cd3caf583d'
        Sha512 = '4a0090755831e0e4a1930817345fa5934144421d9a9d710fe8ed3712233fa2fa037fc0e0d4f88b7cc8fb1bc05fe2d55372af1ff47d6fbf5208e03f45f2a424e4'
    }
)
foreach ($archive in $archives) {
    $path = Join-Path $output $archive.Name
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) {
        Invoke-NativeTool curl.exe @('--fail', '--location', '--retry', '2', '--output', "$path.part", $archive.Url)
        Move-Item -LiteralPath "$path.part" -Destination $path
    }
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA512).Hash.ToLowerInvariant() -ne $archive.Sha512) {
        throw "Checksum mismatch for $path."
    }
}
$source = (New-Item -ItemType Directory -Force -Path (Join-Path $output 'src')).FullName
$trySignal = (New-Item -ItemType Directory -Force -Path (Join-Path $source 'deps/try_signal')).FullName
Invoke-NativeTool tar.exe @('-xzf', (Join-Path $output 'libtorrent.tar.gz'), '-C', $source, '--strip-components', '1')
Invoke-NativeTool tar.exe @('-xzf', (Join-Path $output 'try_signal.tar.gz'), '-C', $trySignal, '--strip-components', '1')

$vs = Find-VisualStudio $VsPath
$cmake = Find-NativeBuildTool $vs 'cmake.exe' 'CMake/bin/cmake.exe'
$ninja = Find-NativeBuildTool $vs 'ninja.exe' 'Ninja/ninja.exe'
$build = Join-Path $output 'build'
$installed = Join-Path $output 'x64-windows'
$previous = Enter-NativeToolchain $vs $output $SdkVersion
try {
    Invoke-NativeTool $cmake @(
        '-S', $source, '-B', $build, '-G', 'Ninja', '-Wno-dev',
        "-DCMAKE_MAKE_PROGRAM:FILEPATH=$($ninja.Replace('\','/'))",
        '-DCMAKE_BUILD_TYPE=Release', '-DBUILD_SHARED_LIBS=ON',
        '-Dwebtorrent=OFF', '-Dbuild_examples=OFF', '-Dbuild_tests=OFF', '-Dbuild_tools=OFF',
        '-Dpython-bindings=OFF', "-DCMAKE_PREFIX_PATH:STRING=$prefix",
        "-DOPENSSL_ROOT_DIR:PATH=$prefix", '-DCMAKE_CXX_FLAGS_RELEASE=/O1 /DNDEBUG'
    )
    Invoke-NativeTool $cmake @('--build', $build, '--parallel', "$Jobs")
    Invoke-NativeTool $cmake @('--install', $build, '--prefix', $installed)
    $notices = (New-Item -ItemType Directory -Force -Path (Join-Path $installed 'share/AnimePlayerNotices')).FullName
    Copy-Item -LiteralPath (Join-Path $source 'LICENSE') -Destination (Join-Path $notices 'libtorrent.txt')
    Copy-Item -LiteralPath (Join-Path $trySignal 'LICENSE') -Destination (Join-Path $notices 'try_signal.txt')
    Write-Output $installed
} finally {
    Exit-NativeToolchain $previous
}

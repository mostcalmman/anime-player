Set-StrictMode -Version Latest

function Find-VisualStudio([string]$RequestedPath) {
    if ($RequestedPath) {
        return (Resolve-Path -LiteralPath $RequestedPath).Path
    }
    $locator = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (!(Test-Path -LiteralPath $locator -PathType Leaf)) {
        throw 'Visual Studio Installer and the Desktop development with C++ workload are required.'
    }
    $install = & $locator -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (!$install) { throw 'A Visual Studio installation with the C++ desktop workload was not found.' }
    return $install
}

function Find-NativeBuildTool([string]$VisualStudio, [string]$Name, [string]$BundledPath) {
    $bundled = Join-Path $VisualStudio "Common7\IDE\CommonExtensions\Microsoft\CMake\$BundledPath"
    if (Test-Path -LiteralPath $bundled -PathType Leaf) { return $bundled }
    $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue
    if (!$command) { throw "$Name was not found. Install the C++ CMake tools for Windows Visual Studio component." }
    return $command.Source
}

function Enter-NativeToolchain([string]$VisualStudio, [string]$ScratchPath, [string]$SdkVersion) {
    $vcvars = Join-Path $VisualStudio 'VC\Auxiliary\Build\vcvarsall.bat'
    if (!(Test-Path -LiteralPath $vcvars -PathType Leaf)) { throw 'vcvarsall.bat was not found.' }
    if ($vcvars -match '["%!\r\n]') { throw 'The Visual Studio path contains CMD metacharacters.' }
    if ($SdkVersion -and $SdkVersion -notmatch '^10\.0\.\d+\.\d+$') {
        throw 'SdkVersion must be a full Windows SDK version such as 10.0.26100.0.'
    }
    $bootstrap = Join-Path $ScratchPath ('msvc-' + [Guid]::NewGuid().ToString('N') + '.cmd')
    $marker = '__ANIMEPLAYER_MSVC_ENVIRONMENT__'
    try {
        @(
            '@echo off'
            'set VSLANG=1033'
            "call `"$vcvars`" x64 $SdkVersion -vcvars_ver=14.44"
            'if errorlevel 1 exit /b 1'
            "echo $marker"
            'set'
        ) | Set-Content -LiteralPath $bootstrap -Encoding ascii
        Push-Location -LiteralPath $ScratchPath
        try {
            $lines = & $env:ComSpec /d /c (Split-Path -Leaf $bootstrap)
            $status = $LASTEXITCODE
        } finally {
            Pop-Location
        }
        if ($status -ne 0 -or $lines -notcontains $marker) {
            throw 'MSVC initialization failed. Install the MSVC v143 14.44 x64/x86 build tools and a Windows SDK.'
        }
        $existing = @{}
        $read = $false
        foreach ($line in $lines) {
            if ($line -eq $marker) { $read = $true; continue }
            if (!$read -or $line -notmatch '^([^=]+)=(.*)$') { continue }
            $key = $Matches[1]
            $value = $Matches[2]
            $previous = [Environment]::GetEnvironmentVariable($key, 'Process')
            if ($previous -eq $value) { continue }
            $existing[$key] = $previous
            [Environment]::SetEnvironmentVariable($key, $value, 'Process')
        }
        return $existing
    } finally {
        Remove-Item -LiteralPath $bootstrap -Force -ErrorAction SilentlyContinue
    }
}

function Exit-NativeToolchain([hashtable]$Previous) {
    foreach ($key in $Previous.Keys) {
        [Environment]::SetEnvironmentVariable($key, $Previous[$key], 'Process')
    }
}

function Invoke-NativeTool([string]$Executable, [string[]]$Arguments) {
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$([IO.Path]::GetFileName($Executable)) failed with exit code $LASTEXITCODE." }
}

function Read-CMakeCache([string]$Path) {
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { throw "CMake cache not found at $Path." }
    $entries = @{}
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -match '^([^#/:][^:]*):[^=]+=(.*)$') { $entries[$Matches[1]] = $Matches[2] }
    }
    return $entries
}

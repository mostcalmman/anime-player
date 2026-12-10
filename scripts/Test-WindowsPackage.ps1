[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$PackageDirectory,
    [string]$MediaFile,
    [switch]$Catalog,
    [switch]$Discovery
)

$ErrorActionPreference = 'Stop'
if (($Catalog -and $MediaFile) -or ($Discovery -and ($Catalog -or $MediaFile))) {
    throw 'Select one of Catalog, Discovery or MediaFile.'
}
$package = (Resolve-Path -LiteralPath $PackageDirectory).Path
$exe = Join-Path $package 'AnimePlayer.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) {
    $nested = Join-Path $package 'Anime Player'
    $exe = Join-Path $nested 'AnimePlayer.exe'
    if (Test-Path -LiteralPath $exe -PathType Leaf) { $package = $nested }
}
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw "AnimePlayer.exe was not found at $package." }

$info = [Diagnostics.ProcessStartInfo]::new()
$info.FileName = $exe
$info.WorkingDirectory = $package
$info.UseShellExecute = $false
$info.RedirectStandardError = $true
$info.RedirectStandardOutput = $true
$info.StandardErrorEncoding = [Text.Encoding]::UTF8
$info.StandardOutputEncoding = [Text.Encoding]::UTF8
$info.Environment['QT_FORCE_STDERR_LOGGING'] = '1'
if ($Discovery) { $info.ArgumentList.Add('--smoke-discovery') }
elseif ($Catalog) { $info.ArgumentList.Add('--smoke-catalog') }
else { $info.ArgumentList.Add('--smoke-test') }
if ($MediaFile) {
    $info.ArgumentList.Add('--smoke-video')
    $info.ArgumentList.Add((Resolve-Path -LiteralPath $MediaFile).Path)
}
$info.Environment['PATH'] = (Join-Path $env:SystemRoot 'System32') + ';' + $env:SystemRoot
foreach ($key in @('QT_PLUGIN_PATH', 'QT_QPA_PLATFORM_PLUGIN_PATH', 'QML2_IMPORT_PATH', 'QML_IMPORT_PATH', 'QT_QPA_PLATFORM', 'QSG_RHI_BACKEND', 'QT_OPENGL', 'QT_QUICK_BACKEND')) {
    $info.Environment.Remove($key) | Out-Null
}

$process = [Diagnostics.Process]::Start($info)
try {
    $output = $process.StandardOutput.ReadToEndAsync()
    $errors = $process.StandardError.ReadToEndAsync()
    if (!$process.WaitForExit(25000)) {
        $process.Kill()
        $process.WaitForExit()
        throw 'The package smoke test did not exit within 25 seconds.'
    }
    if ($output.Result) { Write-Output $output.Result }
    if ($errors.Result) { Write-Verbose $errors.Result }
    if ($process.ExitCode -ne 0) { throw "Package smoke test failed ($($process.ExitCode)). $($errors.Result)" }
    Write-Output 'Packaged Windows application passed the smoke test.'
} finally {
    $process.Dispose()
}

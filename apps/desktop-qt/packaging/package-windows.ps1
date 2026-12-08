param(
    [switch]$SkipBuild,
    [switch]$SkipPortableZip,
    [string]$LibmpvDll
)

$ErrorActionPreference = 'Stop'

$packagingDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$desktopQtDir = Split-Path -Parent $packagingDir
$repoRoot = Split-Path -Parent (Split-Path -Parent $desktopQtDir)
$buildDir = Join-Path $desktopQtDir 'build'
$stageDir = Join-Path $buildDir ('stage-' + [Guid]::NewGuid().ToString('N'))
$distDir = Join-Path $repoRoot 'dist'
$cmakeFile = Join-Path $desktopQtDir 'CMakeLists.txt'

# Parse version from CMakeLists.txt
$cmakeText = Get-Content -Raw -Encoding UTF8 $cmakeFile
if ($cmakeText -notmatch 'project\s*\(\s*irisonic_qt\s+VERSION\s+(\d+)\.(\d+)\.(\d+)') {
    throw "Could not parse PROJECT_VERSION from $cmakeFile"
}
$verMajor = $Matches[1]
$verMinor = $Matches[2]
$verPatch = $Matches[3]
$verPre = ''
if ($cmakeText -match 'set\s*\(\s*IRISONIC_VERSION_PRERELEASE\s+"([^"]*)"') {
    $verPre = $Matches[1]
}
$verBuild = '0'
if ($cmakeText -match 'set\s*\(\s*IRISONIC_VERSION_BUILD\s+(\d+)') {
    $verBuild = $Matches[1]
}
$appVersion = if ($verPre) { "$verMajor.$verMinor.$verPatch-$verPre" } else { "$verMajor.$verMinor.$verPatch" }
$numericVersion = "$verMajor.$verMinor.$verPatch.$verBuild"
Write-Output "Packaging Irisonic Desktop v$appVersion (numeric $numericVersion)"

# Locate toolchain
$vsCmd = 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat'
$cmakeToolsDir = 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake'
$cmakeExe = Join-Path $cmakeToolsDir 'CMake\bin\cmake.exe'
$ninjaExe = Join-Path $cmakeToolsDir 'Ninja\ninja.exe'
$qtDir = 'D:\Dev\SDKs\Qt\6.8.3\msvc2022_64'
$qtBin = Join-Path $qtDir 'bin'
$windeployqt = Join-Path $qtBin 'windeployqt.exe'

$isccCandidates = @(
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
    'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
    'C:\Program Files\Inno Setup 6\ISCC.exe'
)
$iscc = $isccCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) {
    throw 'Inno Setup 6 (ISCC.exe) not found. Install via: winget install --id JRSoftware.InnoSetup --scope user'
}
if (-not (Test-Path $windeployqt)) {
    throw "windeployqt.exe not found at $windeployqt"
}

if (-not $SkipBuild) {
    $configureArgs = "-S `"$desktopQtDir`" -B `"$buildDir`" `"-DCMAKE_PREFIX_PATH=$qtDir`" `"-DIRISONIC_VERSION_PRERELEASE=$verPre`" -DIRISONIC_VERSION_BUILD=$verBuild"
    if (-not (Test-Path (Join-Path $buildDir 'CMakeCache.txt'))) {
        $configureArgs += " -G Ninja `"-DCMAKE_MAKE_PROGRAM:FILEPATH=$ninjaExe`" -DCMAKE_BUILD_TYPE=Release"
    }
    if ($LibmpvDll) {
        $LibmpvDll = (Resolve-Path -LiteralPath $LibmpvDll).ProviderPath
        $configureArgs += " `"-DIRISONIC_LIBMPV_DLL:FILEPATH=$LibmpvDll`""
    }
    Get-Process -Name 'irisonic_qt' -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Milliseconds 500
    $buildCmd = "call `"$vsCmd`" >nul && `"$cmakeExe`" $configureArgs && `"$cmakeExe`" --build `"$buildDir`" --config Release -j"
    cmd.exe /c $buildCmd
    if ($LASTEXITCODE -ne 0) {
        throw "CMake build failed with exit code $LASTEXITCODE"
    }
}

# Reject a stale binary before touching the staging directory (also with -SkipBuild).
$runtimeDir = $buildDir
if (Test-Path (Join-Path $buildDir 'Release\irisonic_qt.exe')) {
    $runtimeDir = Join-Path $buildDir 'Release'
}
$exePath = Join-Path $runtimeDir 'irisonic_qt.exe'
$versionInfo = (Get-Item -LiteralPath $exePath -ErrorAction Stop).VersionInfo
$embeddedNumeric = "$($versionInfo.ProductMajorPart).$($versionInfo.ProductMinorPart).$($versionInfo.ProductBuildPart).$($versionInfo.ProductPrivatePart)"
if ($versionInfo.ProductVersion -ne $appVersion -or $embeddedNumeric -ne $numericVersion) {
    throw "Executable version $($versionInfo.ProductVersion) ($embeddedNumeric) does not match package version $appVersion ($numericVersion). Rebuild before packaging."
}

# A running app may still be using files staged for an older build.
New-Item -ItemType Directory -Path $stageDir | Out-Null
Write-Output "Staging runtime in $stageDir"
New-Item -ItemType Directory -Path $distDir -Force | Out-Null

# Copy primary executable, libmpv, and app assets
Copy-Item -LiteralPath $exePath -Destination $stageDir
Copy-Item -LiteralPath (Join-Path $runtimeDir 'irisonic-update-helper.exe') -Destination $stageDir
Copy-Item -Path (Join-Path $runtimeDir 'libmpv-2.dll') -Destination $stageDir
Copy-Item -Path (Join-Path $runtimeDir 'assets') -Destination (Join-Path $stageDir 'assets') -Recurse

# Run windeployqt into clean stage directory
$qmlDir = Join-Path $desktopQtDir 'qml'
& $windeployqt --release --qmldir $qmlDir --no-translations --no-compiler-runtime (Join-Path $stageDir 'irisonic_qt.exe')
if ($LASTEXITCODE -ne 0) {
    throw "windeployqt failed with exit code $LASTEXITCODE"
}

# Ensure Qt6WebSockets.dll is present (windeployqt occasionally skips non-QML linked Qt modules)
$wsDll = Join-Path $qtBin 'Qt6WebSockets.dll'
if ((Test-Path $wsDll) -and (-not (Test-Path (Join-Path $stageDir 'Qt6WebSockets.dll')))) {
    Copy-Item -Path $wsDll -Destination $stageDir
}

# Bundle MSVC 14.3 x64 CRT DLLs so app launches on fresh Windows without VC++ Redistributable
$crtDir = Get-ChildItem 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Redist\MSVC' -Directory -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending |
    ForEach-Object { Join-Path $_.FullName 'x64\Microsoft.VC143.CRT' } |
    Where-Object { Test-Path $_ } |
    Select-Object -First 1
if (-not $crtDir) {
    throw 'Could not locate MSVC x64 CRT redistributable directory'
}
foreach ($dll in @('vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll', 'concrt140.dll')) {
    $srcDll = Join-Path $crtDir $dll
    if (Test-Path $srcDll) {
        Copy-Item -Path $srcDll -Destination $stageDir -Force
    }
}

# Verify critical staged files
$required = @(
    'irisonic_qt.exe',
    'irisonic-update-helper.exe',
    'libmpv-2.dll',
    'Qt6Core.dll',
    'Qt6Quick.dll',
    'Qt6WebSockets.dll',
    'Qt6Widgets.dll',
    'vcruntime140.dll',
    'msvcp140.dll',
    'assets\sdk\music-sdk-bundle.js',
    'assets\sdk\user-api-preload.js',
    'assets\irisonic.ico',
    'assets\brand_icon_dark_256.png',
    'assets\brand_icon_light_256.png'
)
foreach ($rel in $required) {
    if (-not (Test-Path (Join-Path $stageDir $rel))) {
        throw "Missing required staged runtime file: $rel"
    }
}

# Verify embedded PE version metadata
$vi = (Get-Item (Join-Path $stageDir 'irisonic_qt.exe')).VersionInfo
Write-Output ("EXE_VERSION_INFO: FileVersion={0} ProductVersion={1} ProductName={2}" -f $vi.FileVersion, $vi.ProductVersion, $vi.ProductName)

# Build Inno Setup installer
$issFile = Join-Path $packagingDir 'irisonic.iss'
& $iscc "/DMyAppVersion=$appVersion" "/DMyAppNumericVersion=$numericVersion" "/DMyStageDir=$stageDir" "/DMyOutputDir=$distDir" $issFile
if ($LASTEXITCODE -ne 0) {
    throw "ISCC failed with exit code $LASTEXITCODE"
}

# Build portable ZIP
if (-not $SkipPortableZip) {
    $zipPath = Join-Path $distDir "irisonic-v$appVersion-win-x64-portable.zip"
    if (Test-Path $zipPath) { Remove-Item -Force $zipPath }
    Compress-Archive -Path (Join-Path $stageDir '*') -DestinationPath $zipPath -CompressionLevel Optimal
}

Write-Output '=== Packaged Artifacts in dist/ ==='
Get-ChildItem $distDir -Filter "irisonic-v$appVersion-win-x64*" |
    Sort-Object Name |
    Format-Table Name, @{n='SizeMB';e={'{0:N2}' -f ($_.Length / 1MB)}}, LastWriteTime -AutoSize

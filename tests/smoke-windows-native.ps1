# Uses the Native AOT ghul.exe as a Windows user with neither .NET nor
# Node.js does first: Node fetched by ghul, a new project made, built with the
# wasm-built compiler and run, and its first test run. Every step runs in a
# fresh profile with a PATH of Windows, Git and the tool's own directory.
#
#   tests/smoke-windows-native.ps1 -Executable <path to ghul.exe>
#   tests/smoke-windows-native.ps1 -Installer <path to install.ps1> [-Version <tag>]
#
# With -Installer, install.ps1 is run in the same fresh profile and installs
# the published release, the latest or the one -Version names, which is then
# used.
param(
    [string] $Executable,
    [string] $Installer,
    [string] $Version
)

$ErrorActionPreference = 'Stop'

if (-not $Executable -and -not $Installer) {
    [Console]::Error.WriteLine('usage: smoke-windows-native.ps1 -Executable <ghul.exe> | -Installer <install.ps1>')
    exit 2
}

$base = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { [System.IO.Path]::GetTempPath() }
$scratch = Join-Path $base ('ghul-smoke-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$profile_ = Join-Path $scratch 'profile'
$local = Join-Path $profile_ 'AppData\Local'
$work = Join-Path $scratch 'work'

foreach ($directory in $local, (Join-Path $profile_ 'AppData\Roaming'), (Join-Path $profile_ 'Temp'), $work) {
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
}

$systemRoot = $env:SystemRoot
$powershell = Join-Path $systemRoot 'System32\WindowsPowerShell\v1.0'
$git = Join-Path $env:ProgramFiles 'Git\cmd'
$tool = Join-Path $local 'ghul'

function Run([string] $file, [string[]] $arguments, [string] $directory) {
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $file
    foreach ($argument in $arguments) { $start.ArgumentList.Add($argument) }
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.WorkingDirectory = $directory

    $start.Environment.Clear()
    $start.Environment['SystemRoot'] = $systemRoot
    $start.Environment['SYSTEMDRIVE'] = $env:SystemDrive
    $start.Environment['OS'] = 'Windows_NT'
    $start.Environment['PATH'] = "$tool;$systemRoot\System32;$systemRoot;$powershell;$git"
    $start.Environment['PATHEXT'] = $env:PATHEXT
    $start.Environment['COMSPEC'] = $env:COMSPEC
    $start.Environment['USERPROFILE'] = $profile_
    $start.Environment['HOME'] = $profile_
    $start.Environment['LOCALAPPDATA'] = $local
    $start.Environment['APPDATA'] = Join-Path $profile_ 'AppData\Roaming'
    $start.Environment['TEMP'] = Join-Path $profile_ 'Temp'
    $start.Environment['TMP'] = Join-Path $profile_ 'Temp'

    $process = [System.Diagnostics.Process]::Start($start)
    $out = $process.StandardOutput.ReadToEndAsync()
    $err = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()

    return @{ Code = $process.ExitCode; Out = $out.Result; Err = $err.Result }
}

function Step([string] $label, [string] $file, [string[]] $arguments, [string] $directory) {
    Write-Host "== $label"
    $result = Run $file $arguments $directory

    if ($result.Out) { Write-Host $result.Out }
    if ($result.Err) { Write-Host $result.Err }

    if ($result.Code -ne 0) {
        [Console]::Error.WriteLine("smoke: '$label' failed with exit code $($result.Code)")
        exit 1
    }

    return $result
}

foreach ($hidden in 'dotnet', 'node') {
    $found = Run 'cmd.exe' @('/c', "where $hidden") $scratch

    if ($found.Code -eq 0) {
        [Console]::Error.WriteLine("smoke: $hidden is on the clean PATH: $($found.Out)")
        exit 1
    }
}

if ($Installer) {
    $installArguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Resolve-Path $Installer).Path)
    if ($Version) { $installArguments += @('--version', $Version) }

    Step 'install the published release' (Join-Path $powershell 'powershell.exe') $installArguments $work | Out-Null
} else {
    New-Item -ItemType Directory -Path $tool -Force | Out-Null
    Copy-Item -LiteralPath $Executable -Destination (Join-Path $tool 'ghul.exe')
}

$ghul = Join-Path $tool 'ghul.exe'

if (-not (Test-Path $ghul)) {
    [Console]::Error.WriteLine("smoke: no ghul.exe at $ghul")
    exit 1
}

Step 'ghul version' $ghul @('version') $work | Out-Null
Step 'ghul install node' $ghul @('install', 'node') $work | Out-Null
Step 'ghul new hello' $ghul @('new', 'hello') $work | Out-Null

$project = Join-Path $work 'hello'
$ran = Step 'ghul run --target wasm' $ghul @('run', '--target', 'wasm') $project

if ($ran.Out -notmatch 'hello') {
    [Console]::Error.WriteLine("smoke: the program printed '$($ran.Out)'")
    exit 1
}

$tested = Step 'ghul test --target wasm' $ghul @('test', '--target', 'wasm') $project

if ($tested.Out -notmatch 'ok 1 - ') {
    [Console]::Error.WriteLine("smoke: ghul test ran no test: '$($tested.Out)'")
    exit 1
}

if ("$($ran.Err)$($tested.Err)" -match 'warn:') {
    [Console]::Error.WriteLine('smoke: a build printed a warning')
    exit 1
}

Write-Host 'smoke: ghul installs, builds, runs and tests on Windows with no .NET and no Node.js on the PATH'

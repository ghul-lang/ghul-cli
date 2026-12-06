# Investigation only: runs a Native AOT ghul.exe on Windows with no .NET and
# no Node on the PATH, and reports every step rather than stopping at the
# first failure.
#
#   tests/investigate/platform.ps1 <path to ghul.exe>
param([Parameter(Mandatory = $true)] [string] $Binary)

$ErrorActionPreference = 'Continue'

$scratch = Join-Path $env:RUNNER_TEMP ("inv-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$home_ = Join-Path $scratch 'home'
$bin = Join-Path $home_ 'bin'
New-Item -ItemType Directory -Path $bin -Force | Out-Null
foreach ($d in 'AppData\Local', 'AppData\Roaming', 'Temp') { New-Item -ItemType Directory -Path (Join-Path $home_ $d) -Force | Out-Null }
Copy-Item $Binary (Join-Path $bin 'ghul.exe')

$systemRoot = $env:SystemRoot
$git = Join-Path $env:ProgramFiles 'Git\cmd'
$cleanPath = "$bin;$systemRoot\System32;$systemRoot;$systemRoot\System32\WindowsPowerShell\v1.0;$git"
$results = New-Object System.Collections.Generic.List[string]

function Run([string] $file, [string[]] $arguments, [string] $directory, [bool] $clean = $true) {
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $file
    foreach ($argument in $arguments) { $start.ArgumentList.Add($argument) }
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.WorkingDirectory = $directory
    if ($clean) {
        $start.Environment.Clear()
        $start.Environment['SystemRoot'] = $systemRoot
        $start.Environment['SYSTEMDRIVE'] = $env:SystemDrive
        $start.Environment['OS'] = 'Windows_NT'
        $start.Environment['PATH'] = $cleanPath
        $start.Environment['PATHEXT'] = $env:PATHEXT
        $start.Environment['COMSPEC'] = $env:COMSPEC
    } else {
        $start.Environment['PATH'] = "$bin;$env:PATH"
    }
    $start.Environment['USERPROFILE'] = $home_
    $start.Environment['LOCALAPPDATA'] = Join-Path $home_ 'AppData\Local'
    $start.Environment['APPDATA'] = Join-Path $home_ 'AppData\Roaming'
    $start.Environment['TEMP'] = Join-Path $home_ 'Temp'
    $start.Environment['TMP'] = Join-Path $home_ 'Temp'
    $start.Environment['HOME'] = $home_

    $process = [System.Diagnostics.Process]::Start($start)
    $out = $process.StandardOutput.ReadToEndAsync()
    $err = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    return @{ Code = $process.ExitCode; Out = $out.Result; Err = $err.Result }
}

function Step([string] $label, [string[]] $arguments, [string] $directory, [bool] $clean = $true) {
    Write-Host "::group::$label"
    Write-Host "+ ghul $($arguments -join ' ') (in $directory)"
    $r = Run (Join-Path $bin 'ghul.exe') $arguments $directory $clean
    Write-Host $r.Out
    Write-Host $r.Err
    Write-Host "exit $($r.Code)"
    Write-Host '::endgroup::'
    $results.Add("$($r.Code)`t$label")
    return $r
}

foreach ($hidden in 'dotnet', 'node') {
    $found = Run 'cmd.exe' @('/c', "where $hidden") $scratch
    if ($found.Code -eq 0) { Write-Host "WARNING: $hidden is on the clean PATH: $($found.Out)" }
}

Step 'version' @('--version') $scratch | Out-Null
Step 'install node' @('install', 'node') $scratch | Out-Null
Step 'ghul version' @('version') $scratch | Out-Null

$work = Join-Path $scratch 'work'
New-Item -ItemType Directory -Path $work | Out-Null
Step 'new' @('new', 'hello') $work | Out-Null
$project = Join-Path $work 'hello'
Step 'project show' @('project', 'show') $project | Out-Null
Step 'project compiler' @('project', 'compiler') $project | Out-Null
Step 'build wasm' @('build', '--target', 'wasm') $project | Out-Null
Write-Host '::group::out tree'; Get-ChildItem -Recurse $project | Where-Object { $_.FullName -notmatch '\\.git\\' } | Select-Object -First 60 | ForEach-Object { $_.FullName }; Write-Host '::endgroup::'
Step 'run wasm' @('run', '--target', 'wasm') $project | Out-Null
Step 'test wasm (ghul-testing source library)' @('test', '--target', 'wasm') $project | Out-Null

Write-Host '::group::dotnet target, with .NET on the PATH'
$dn = Join-Path $scratch 'dn'
New-Item -ItemType Directory -Path $dn | Out-Null
Step 'dotnet: new' @('new', 'dn', '--target', 'dotnet') $dn $false | Out-Null
Step 'dotnet: run' @('run', '--target', 'dotnet') (Join-Path $dn 'dn') $false | Out-Null
Write-Host '::endgroup::'

Write-Host '=== summary ==='
$results | ForEach-Object { Write-Host $_ }
exit 0

<#
.SYNOPSIS
  Command-line build of D365 F&O models (xppc) or of a Visual Studio project (devenv, the real VS build).

.DESCRIPTION
  Works on UDE and on classic dev VMs / cloud-hosted environments; paths are detected by d365-env.ps1.
  For each model: optional LabelC, then xppc. Binaries go to <Metadata>\<Model>\bin, logs to
  <Metadata>\<Model>\BuildModelResult.log / .xml (the files VS writes).
  Referenced custom models with no compiled DLL are built first, in dependency order.

  Every error is printed as one line:
      ERROR <Model> | <object xml file> | <dynamics:// path> | (line,col) | <message>
  Line/column are relative to the method source when the path ends in /Method/<name>.

  -Project <.sln or .rnrproj>: rebuilds that project with devenv.com /Rebuild, the same build as
  "Rebuild" in Visual Studio, which also makes new classes known to the running application.
  Diagnostics come from <Metadata>\<Package>\BuildProjectResult.xml (the file VS writes).
  The package comes from the project's <Model>. Use -Project for anything that must run in the application:
  classes built only with -Model (xppc) are not loaded by the AOS ("The specified class ... does not exist").
  Before building, an xppcAgent started before the descriptor last changed is stopped (stale model references),
  and compiled metadata/netmodules of objects whose source XML was deleted are removed (run iisreset afterwards).
  devenv runs detached from the caller's handles and is stopped once its log shows "Rebuild completed", so the
  script does not hang when the build starts a new xppcAgent.
  After building, DynamicsAxBatch is started if it is stopped.

  Exit code: 0 = no errors, 1 = build errors, 2 = tool or usage failure.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\d365-build.ps1 -Model MyModel
.EXAMPLE
  .\d365-build.ps1 -Project C:\Users\me\source\repos\Repo\Projects\XX_OL_123_Task.sln
.EXAMPLE
  .\d365-build.ps1 -Model MyModel,MyOtherModel -Labels -WithReferences
.EXAMPLE
  .\d365-build.ps1 -Model MyModel -MetadataPath C:\repos\App\Metadata -FrameworkPath C:\AosService\PackagesLocalDirectory
#>
[CmdletBinding(DefaultParameterSetName = 'Model')]
param(
    [Parameter(Mandatory = $true, ParameterSetName = 'Model')][string[]]$Model,     # package (folder) names under the metadata path
    [Parameter(Mandatory = $true, ParameterSetName = 'Project')][string]$Project,   # .sln or .rnrproj to rebuild with devenv
    [switch]$Labels,                                  # also compile labels (needed after label changes)
    [switch]$WithReferences,                          # rebuild every referenced custom package, not only those without a DLL
    [switch]$ShowWarnings,
    [string]$MetadataPath,                            # override: custom metadata root
    [string]$FrameworkPath,                           # override: standard PackagesLocalDirectory
    [string]$XppConfigName                            # UDE: pick a specific XPPConfig json
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'd365-env.ps1')
try { $d365 = Get-D365Environment -MetadataPath $MetadataPath -FrameworkPath $FrameworkPath -XppConfigName $XppConfigName }
catch { Write-Host $_.Exception.Message; exit 2 }

$md     = $d365.MetadataPath
$xppc   = Join-Path $d365.BinPath 'xppc.exe'
$labelc = Join-Path $d365.BinPath 'LabelC.exe'
if (-not (Test-Path $xppc)) { Write-Host "MISSING: $xppc"; exit 2 }
Write-Host "Environment: $($d365.Mode) ($($d365.Source))"
Write-Host "Metadata:    $md"
Write-Host "Framework:   $($d365.FrameworkPath)"

$typeFolder = @{ Macro = 'AxMacroDictionary' }

# Prints one line per error (and warning with -ShowWarnings) from a VS/xppc diagnostics xml; returns the error count.
function Write-Diagnostics([string]$m, [string]$pkgDir, [string]$xml, [int]$code, $console, $elapsed, [string]$log) {
    [xml]$diag = Get-Content $xml -Raw
    $items  = @($diag.Diagnostics.Items.Diagnostic | Where-Object { $_ })
    $errors = @($items | Where-Object { $_.Severity -in 'Error', 'Fatal' })
    $warns  = @($items | Where-Object { $_.Severity -eq 'Warning' })
    $count  = $errors.Count
    if ($code -ne 0 -and $count -eq 0) {
        Write-Host "[$m] exited $code with no errors in the xml log:"; $console | Select-Object -Last 20 | Write-Host; $count++
    }
    Write-Host ("[{0}] exit {1}, {2} error(s), {3} warning(s), {4:mm\:ss}  log: {5}" -f $m, $code, $errors.Count, $warns.Count, $elapsed, $log)

    $show = $errors; if ($ShowWarnings) { $show += $warns }
    foreach ($e in $show) {
        $file = ''
        if ($e.Path -match '^dynamics://([^/]+)/([^/]+)') {
            $folder = if ($typeFolder.ContainsKey($matches[1])) { $typeFolder[$matches[1]] } else { 'Ax' + $matches[1] }
            $hit = Get-ChildItem $pkgDir -Directory | ForEach-Object { Join-Path $_.FullName "$folder\$($matches[2]).xml" } |
                   Where-Object { Test-Path $_ } | Select-Object -First 1
            if ($hit) { $file = $hit }
        }
        $sev = if ($e.Severity -eq 'Warning') { 'WARN ' } else { 'ERROR' }
        Write-Host ("{0} {1} | {2} | {3} | ({4},{5}) | {6}" -f $sev, $m, $file, $e.Path, $e.Line, $e.Column, ($e.Message -replace '\s+', ' '))
    }
    return $count
}

if ($PSCmdlet.ParameterSetName -eq 'Project') {
    if (-not (Test-Path $Project)) { Write-Host "MISSING: $Project"; exit 2 }
    $Project = (Resolve-Path $Project).Path
    $proj = $Project
    if ($Project -like '*.sln') {
        $rel = Select-String -Path $Project -Pattern '"([^"]+\.rnrproj)"' | Select-Object -First 1
        if (-not $rel) { Write-Host "No .rnrproj in $Project"; exit 2 }
        $proj = Join-Path (Split-Path $Project) $rel.Matches[0].Groups[1].Value
        if (-not (Test-Path $proj)) { Write-Host "MISSING project in solution: $proj"; exit 2 }
    }
    $pkg = ([xml](Get-Content $proj -Raw)).Project.PropertyGroup | ForEach-Object { $_.Model } | Where-Object { $_ } | Select-Object -First 1
    $pkgDir = Join-Path $md $pkg
    if (-not $pkg -or -not (Test-Path (Join-Path $pkgDir 'Descriptor'))) { Write-Host "UNKNOWN MODEL '$pkg' in $proj"; exit 2 }

    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $devenv = if (Test-Path $vswhere) { & $vswhere -latest -property productPath } else { $null }
    if ($devenv) { $devenv = $devenv -replace 'devenv\.exe$', 'devenv.com' }
    if (-not $devenv -or -not (Test-Path $devenv)) { Write-Host 'MISSING: devenv.com (Visual Studio)'; exit 2 }

    # An open Visual Studio starts xppcAgent, which caches model descriptors. When the descriptor changed after
    # the agent started (e.g. a new ModuleReference), builds fail with "A reference to ... is required".
    # Stopping the agent is safe: the next build (or the open VS) starts a fresh one.
    $descriptor = Get-ChildItem (Join-Path $pkgDir 'Descriptor') -Filter *.xml | Select-Object -First 1
    Get-Process 'xppcAgent*' -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -lt $descriptor.LastWriteTime } | ForEach-Object {
        Write-Host "Stopping $($_.ProcessName) (pid $($_.Id)): started before the $pkg descriptor changed."
        Stop-Process -Id $_.Id -Force
    }

    # An object whose source XML was deleted outside VS keeps its compiled metadata (XppMetadata) and netmodule.
    # The project build does not remove them, so e.g. a deleted CoC class stays registered and still runs (or breaks
    # the class it extends). Remove orphans of every model in this package before building; then stop xppcAgent,
    # which caches the removed files ("Could not find file ...netmodule").
    $orphans = 0
    Get-ChildItem (Join-Path $pkgDir 'XppMetadata') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $modelName = $_.Name
        Get-ChildItem $_.FullName -Directory -Filter 'Ax*' | ForEach-Object {
            $axType = $_.Name
            Get-ChildItem $_.FullName -Filter *.xml | Where-Object { -not (Test-Path (Join-Path $pkgDir "$modelName\$axType\$($_.Name)")) } | ForEach-Object {
                $name = $_.BaseName
                Write-Host "Removing orphan compiled object $axType\$name (source deleted). Run iisreset after the build."
                Remove-Item $_.FullName -Force
                $orphans++
                Get-ChildItem (Join-Path $pkgDir 'bin') -Filter "Dynamics.AX.$pkg.*.$name.*" -ErrorAction SilentlyContinue |
                    Where-Object { $_.Extension -in '.netmodule', '.pdb' } | Remove-Item -Force -ErrorAction SilentlyContinue
            }
        }
    }
    if ($orphans) { Get-Process 'xppcAgent*' -ErrorAction SilentlyContinue | Stop-Process -Force }

    $log = Join-Path $pkgDir 'BuildProjectResult.devenv.log'
    $xml = Join-Path $pkgDir 'BuildProjectResult.xml'
    Remove-Item $log, $xml -ErrorAction SilentlyContinue
    Write-Host "Project:     $Project  (model $pkg)"
    Write-Host "[$pkg] devenv /Rebuild ..."
    $sw = [Diagnostics.Stopwatch]::StartNew()
    # Started through ShellExecute (no redirection, hidden window) so devenv inherits none of this script's handles:
    # a freshly started xppcAgent outlives the build and would keep the caller's output pipe open (the caller hangs).
    # devenv.com itself can also stay open after the build when it started a new xppcAgent: the build is over once the
    # log shows "Rebuild completed", so stop devenv.com after a short grace period and take the result from the log.
    $p = Start-Process -FilePath $devenv -ArgumentList "`"$Project`" /Rebuild `"Debug|Any CPU`" /Out `"$log`"" -PassThru -WindowStyle Hidden
    $doneAt = $null
    while (-not $p.WaitForExit(5000)) {
        if (-not $doneAt -and (Test-Path $log) -and (Select-String -Path $log -Pattern '^========== Rebuild completed' -Quiet)) { $doneAt = Get-Date }
        if ($doneAt -and ((Get-Date) - $doneAt).TotalSeconds -gt 30) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; break }
    }
    $console = if (Test-Path $log) { Get-Content $log } else { @() }
    $summary = $console | Select-String -Pattern 'Rebuild All: (\d+) succeeded, (\d+) failed' | Select-Object -Last 1
    $code = if ($p.HasExited -and -not $doneAt) { $p.ExitCode } elseif ($summary -and [int]$summary.Matches[0].Groups[2].Value -eq 0) { 0 } else { 1 }
    if (-not (Test-Path $xml)) { Write-Host "[$pkg] devenv exited $code and VS wrote no BuildProjectResult.xml:"; $console | Select-Object -Last 20 | Write-Host; exit 2 }
    $n = Write-Diagnostics $pkg $pkgDir $xml $code $console $sw.Elapsed $log

    # The VS build can leave the batch service stopped; asynchronous postings (e.g. transfer to GL) then never run.
    $batch = Get-Service DynamicsAxBatch -ErrorAction SilentlyContinue
    if ($batch -and $batch.Status -ne 'Running') {
        Write-Host 'Starting DynamicsAxBatch (it was stopped).'
        try { Start-Service DynamicsAxBatch -ErrorAction Stop } catch { Write-Host "Could not start DynamicsAxBatch: $($_.Exception.Message)" }
    }

    if ($n -gt 0) { Write-Host "BUILD FAILED: $n error(s)"; exit 1 }
    Write-Host 'BUILD SUCCEEDED'
    exit 0
}

# Build order: referenced custom packages first (depth-first, each once).
$order = New-Object System.Collections.Generic.List[string]
$visiting = @{}
function Add-WithRefs([string]$pkg) {
    if ($order.Contains($pkg) -or $visiting[$pkg]) { return }
    $visiting[$pkg] = $true
    foreach ($r in Get-D365PackageReferences $md $pkg) {
        if (-not (Test-Path (Join-Path $md "$r\Descriptor"))) { continue }       # lives in the framework folder only
        if (-not (Test-D365CustomPackage $md $r)) { continue }                   # standard Microsoft package
        $dll = Join-Path $md "$r\bin\Dynamics.AX.$r.dll"
        if ($WithReferences -or -not (Test-Path $dll)) { Add-WithRefs $r }
    }
    $order.Add($pkg)
}
foreach ($m in $Model) {
    if (-not (Test-Path (Join-Path $md "$m\Descriptor"))) { Write-Host "UNKNOWN MODEL: no $md\$m\Descriptor"; exit 2 }
    Add-WithRefs $m
}
Write-Host "Build order: $($order -join ' -> ')"

$refArgs = $d365.ReferencePaths | ForEach-Object { "-referenceFolder=$_" }
$totalErrors = 0

foreach ($m in $order) {
    $pkgDir = Join-Path $md $m
    $out    = Join-Path $pkgDir 'bin'
    $log    = Join-Path $pkgDir 'BuildModelResult.log'
    $xml    = Join-Path $pkgDir 'BuildModelResult.xml'
    New-Item -ItemType Directory -Force $out | Out-Null
    $sw = [Diagnostics.Stopwatch]::StartNew()

    if ($Labels) {
        Write-Host "[$m] LabelC ..."
        $errLog = Join-Path $pkgDir 'LabelC.err.log'
        Remove-Item $errLog -ErrorAction SilentlyContinue
        & $labelc -metadata="$md" -output="$out" -modelmodule="$m" -outlog="$pkgDir\LabelC.log" -errlog="$errLog" | Out-Null
        if ($LASTEXITCODE -ne 0 -or ((Test-Path $errLog) -and (Get-Item $errLog).Length -gt 0)) {
            Write-Host "[$m] LABEL ERRORS (exit $LASTEXITCODE):"; if (Test-Path $errLog) { Get-Content $errLog | Write-Host }
            $totalErrors++
        }
    }

    $xargs = @("-metadata=$md", "-compilermetadata=$($d365.FrameworkPath)", "-modelmodule=$m", "-output=$out",
               "-log=$log", "-xmllog=$xml") + $refArgs
    Remove-Item $log, $xml -ErrorAction SilentlyContinue
    Write-Host "[$m] xppc ..."
    $console = & $xppc @xargs 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    if (-not (Test-Path $xml)) { Write-Host "[$m] xppc exited $code and wrote no xml log:"; $console | Write-Host; exit 2 }

    $totalErrors += Write-Diagnostics $m $pkgDir $xml $code $console $sw.Elapsed $log
}

if ($totalErrors -gt 0) { Write-Host "BUILD FAILED: $totalErrors error(s)"; exit 1 }
Write-Host 'BUILD SUCCEEDED'
exit 0

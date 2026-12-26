<#
.SYNOPSIS
  The one way to run this project's tests, screenshots and benchmarks: silent, and
  never takes over the screen, keyboard or mouse (issues #59, #60, #61).

.DESCRIPTION
  With no switch: unit tests, every autotest part three times and --continue-check, all with
  --headless --audio-driver Dummy (no window, no sound), stopping at the first failure.
  The map layout is baked (lower_east_side/data), so every autotest must print the
  same PLACES line; the script fails if two runs disagree.

  -Screenshot and -Bench need the GPU renderer, so they open a window, but a quiet
  one: --audio-driver Dummy, a temporary lower_east_side/override.cfg that creates the
  window without focus (removed afterwards, also on failure or Ctrl+C), a start
  position in the bottom-right corner, and the game itself (scripts/quiet_run.gd)
  moves the window off every screen on its first frame and never captures the mouse.

  Each run has a temporary user folder of its own (APPDATA, or XDG_DATA_HOME on Linux,
  set for Godot only), removed afterwards. The real one is never written to: a run fails
  if a file at its top level changed meanwhile.

  Godot: $env:GODOT if set, else godot on PATH. Exits non-zero on any failure.

.EXAMPLE
  ./tools/test.ps1
  ./tools/test.ps1 -Unit
  ./tools/test.ps1 -Autotest -Runs 3
  ./tools/test.ps1 -Autotest -Part core   # one part (PARTS in scripts/debug/autotest.gd), not all
  ./tools/test.ps1 -Continue
  ./tools/test.ps1 -Autotest -Runs 1 -Seed 12345   # replay the weather, alarms and fence item a failed run printed
  ./tools/test.ps1 -Screenshot shots/out.png -Pose street -Time dusk [-Rain] [-RainAmount 0.5]
  ./tools/test.ps1 -Screenshot shots/keys_small.png -Pose pause_keys -Size 1280x720   # a smaller window
  ./tools/test.ps1 -Bench [-Pose street] [-Time night]
  ./tools/test.ps1 -Bench -Settled -Pose drive   # waits 15 s and times 15 s, to compare builds
  ./tools/test.ps1 -Autotest -Runs 1 -Unbaked [-WorldSeed 2]   # draw the layout from the map instead of the baked files; also for -Continue, -Screenshot and -Bench
  ./tools/test.ps1 -BakeWorld   # add places that aren't baked yet to data/places.json, and zones for ground that has none to data/zones.json (scripts/debug/bake.gd); never changes what is there
  ./tools/test.ps1 -Glare shots/glare   # looks down long streets at night, writes the pictures there and fails if there is a ball of white light in one (scripts/debug/glare.gd)
  ./tools/test.ps1 -Balance   # the economy by numbers (scripts/debug/balance.gd), headless
#>
[CmdletBinding()]
param(
	[switch]$Unit,
	[switch]$Autotest,
	[string]$Part,
	[ValidateRange(1, 1000)][int]$Runs = 3,
	[switch]$Continue,
	[string]$Screenshot,
	[switch]$Bench,
	[switch]$Settled,
	[string]$Glare,
	[switch]$Balance,
	[switch]$BakeWorld,
	[switch]$Unbaked,
	[string]$Pose,
	[ValidateSet('', 'day', 'dusk', 'night')][string]$Time = '',
	[switch]$Rain,
	[double]$RainAmount = -1,
	[long]$Seed = -1,
	[ValidatePattern('^(\d+x\d+)?$')][string]$Size = '',
	[ValidateRange(-1, [long]::MaxValue)][long]$WorldSeed = -1,
	[int]$TimeoutSec = 300
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$project = Join-Path $repo 'lower_east_side'
$override = Join-Path $project 'override.cfg'
$godot = if ($env:GODOT) { $env:GODOT } else { 'godot' }
$marker = '; written by tools/test.ps1, removed when the run ends'
$script:placesLines = @()  # every PLACES line the autotests printed, to check the layout never changes

## Every Godot run gets its own empty user folder (user://), so no test reads or writes
## the owner's saves and settings, and none sees what the run before it left behind.
if ($IsMacOS) { throw 'test.ps1 does not support macOS' }
$dataVar = if ($IsWindows) { 'APPDATA' } else { 'XDG_DATA_HOME' }
# The folder Godot uses when this script doesn't redirect it. On Windows it comes from the
# system, not $env:APPDATA, which the caller may have pointed elsewhere. On Linux .NET
# follows XDG_DATA_HOME, else ~/.local/share, as Godot does; DoNotVerify because it
# otherwise returns '' while that folder doesn't exist yet.
$userRoot = if ($IsWindows) { [Environment]::GetFolderPath('ApplicationData') }
	else { [Environment]::GetFolderPath('LocalApplicationData', 'DoNotVerify') }
if (-not $userRoot) { throw 'cannot tell where the real Godot user folder is, so cannot check that a run leaves it alone' }
$realUser = Join-Path $userRoot "$(if ($IsWindows) { 'Godot' } else { 'godot' })/app_userdata/Lower East Side Slice"

## Size, time and hash of each file directly in $Folder, by name. Only reads, and
## shares the files, so a game the owner has open can still save.
function Get-FolderState([string]$Folder) {
	$state = @{}
	foreach ($file in @(Get-ChildItem -LiteralPath $Folder -File -Force -ErrorAction SilentlyContinue)) {
		$hash = 'unreadable'
		try {
			$stream = [IO.File]::Open($file.FullName, 'Open', 'Read', 'ReadWrite, Delete')
			try { $hash = (Get-FileHash -InputStream $stream).Hash } finally { $stream.Dispose() }
		} catch { }  # locked or just replaced: its size and time still count
		$state[$file.Name] = "$($file.Length) $($file.LastWriteTimeUtc.Ticks) $hash"
	}
	return $state
}

## The names of the files that were added, removed or changed between two states.
function Compare-FolderState([hashtable]$Before, [hashtable]$After) {
	return @(@($Before.Keys) + @($After.Keys) | Sort-Object -Unique | Where-Object { $Before[$_] -ne $After[$_] })
}

## Removes the user folder made for one run, waiting a little for Godot to let go of it.
function Remove-UserFolder([string]$Folder) {
	for ($i = 0; $i -lt 10 -and (Test-Path -LiteralPath $Folder); $i++) {
		if ($i) { Start-Sleep -Milliseconds 200 }
		Remove-Item -LiteralPath $Folder -Recurse -Force -ErrorAction SilentlyContinue
	}
	if (Test-Path -LiteralPath $Folder) { Write-Warning "could not remove the temporary user folder $Folder" }
}

## Runs Godot with a timeout. Prints the lines matching $Show; on failure, every
## FAIL line and the end of the log, then throws.
function Invoke-Godot([string[]]$GodotArgs, [string]$Label, [string]$Show) {
	Write-Host "==> $Label" -ForegroundColor Cyan
	$out = [IO.Path]::GetTempFileName()
	$err = [IO.Path]::GetTempFileName()
	$p = $null
	$userData = Join-Path ([IO.Path]::GetTempPath()) "les_test_user_$([guid]::NewGuid().ToString('N'))"
	$realBefore = Get-FolderState $realUser
	try {
		New-Item -ItemType Directory -Path $userData | Out-Null
		# Start-Process joins the arguments with spaces, so quote any that hold one.
		$quoted = $GodotArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }
		$start = @{ FilePath = $godot; ArgumentList = $quoted; PassThru = $true
			RedirectStandardOutput = $out; RedirectStandardError = $err; WorkingDirectory = $repo }
		# No console window either; the game window is handled by override.cfg and quiet_run.gd.
		$start.WindowStyle = 'Hidden'
		# Only Godot sees the changed variable: the caller's value is back once it has started.
		$callerData = [Environment]::GetEnvironmentVariable($dataVar)
		try {
			[Environment]::SetEnvironmentVariable($dataVar, $userData)
			$p = Start-Process @start
		} finally {
			# SetEnvironmentVariable would turn a null into '', set but empty.
			if ($null -eq $callerData) { Remove-Item "Env:$dataVar" -ErrorAction SilentlyContinue }
			else { [Environment]::SetEnvironmentVariable($dataVar, $callerData) }
		}
		$null = $p.Handle  # keeps ExitCode readable after the process ends
		if (-not $p.WaitForExit($TimeoutSec * 1000)) {
			& taskkill /PID $p.Id /T /F *> $null
			Get-Content $out, $err | Select-Object -Last 40 | Write-Host
			throw "$Label timed out after $TimeoutSec s and was killed"
		}
		$p.WaitForExit()
		$code = $p.ExitCode
		$log = @(Get-Content $out) + @(Get-Content $err)
		$log | Where-Object { $_ -match $Show } | Write-Host
		$script:placesLines += @($log | Where-Object { $_ -match '^PLACES ' })
		if ($code -ne 0) {
			$log | Where-Object { $_ -match '^(AUTOTEST FAIL|FAIL:)' } | Write-Host -ForegroundColor Red
			$log | Select-Object -Last 40 | Write-Host
			throw "$Label failed with exit code $code"
		}
	} finally {
		# Also on Ctrl+C: don't leave Godot running.
		if ($p -and -not $p.HasExited) { & taskkill /PID $p.Id /T /F *> $null }
		Remove-Item $out, $err -ErrorAction SilentlyContinue
		Remove-UserFolder $userData
		$changed = Compare-FolderState $realBefore (Get-FolderState $realUser)
		if ($changed) {
			# Printed here too, so a run that failed for another reason still says so.
			$note = "the real user folder changed during ${Label}: $($changed -join ', ') in $realUser (if nobody played the game meanwhile, a test wrote there)"
			Write-Host $note -ForegroundColor Red
		}
	}
	if ($changed) { throw $note }
}

function Invoke-Headless([string[]]$GodotArgs, [string]$Label, [string]$Show = '^(AUTOTEST|CONTINUE_CHECK) (PASSED|FAILED)|^RUN new seed=|^PLACES |^WARNING: the drive ') {
	Invoke-Godot (@('--headless', '--audio-driver', 'Dummy', '--path', $project) + $GodotArgs) $Label $Show
}

## A quiet window for GPU runs: created without focus, in the bottom-right corner of
## the primary screen; the game moves it off every screen on its first frame.
function Invoke-Windowed([string[]]$UserArgs, [string]$Label) {
	if ((Test-Path $override) -and -not ((Get-Content $override -Raw) -like "$marker*")) {
		throw "$override exists and was not written by this script; move it away first"
	}
	Add-Type -AssemblyName System.Windows.Forms
	$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
	$pos = "$($wa.Right - 1),$($wa.Bottom - 1)"  # Godot clamps this to the corner
	try {
		Set-Content -Path $override -Encoding utf8 -Value @($marker, '[display]', 'window/size/no_focus=true')
		# Starts at 160x90, so at most a small corner shows; the game grows it to 1600x900 off-screen.
		Invoke-Godot (@('--audio-driver', 'Dummy', '--windowed', '--resolution', '160x90', '--position', $pos, '--path', $project, '--') + $UserArgs) $Label '^(BENCH|STARTUP|POSE|GLARE) '
	} finally {
		Remove-Item $override -ErrorAction SilentlyContinue
	}
}

function Get-PoseArgs {
	$a = @()
	if ($Pose) { $a += "--pose=$Pose" }
	if ($Time) { $a += "--time=$Time" }
	if ($RainAmount -ge 0) { $a += "--rain=$RainAmount" } elseif ($Rain) { $a += '--rain' }
	if ($Seed -ge 0) { $a += "--seed=$Seed" }
	if ($Size) { $a += "--window-size=$Size" }  # the game's window size instead of 1600x900
	return $a + @(Get-LayoutArgs)
}


## -Seed N replays one run's seed: the autotest and continue check print the seed they
## used ("RUN new seed=...") so a failure can be run again with the same weather, car
## alarms and fence item (#96). The map layout is baked and needs no seed.
function Get-SeedArgs {
	$a = @()
	if ($Seed -ge 0) { $a += "--seed=$Seed" }
	return $a + @(Get-LayoutArgs)
}

## -Unbaked and -WorldSeed N try the game on another layout: drawn from the map, not read
## from the baked files.
function Get-LayoutArgs {
	$a = @()
	if ($Unbaked) { $a += '--unbaked' }
	if ($WorldSeed -ge 0) { $a += "--world-seed=$WorldSeed" }
	return $a
}

## The autotest's parts, in order, read from the script that runs them.
function Get-AutotestParts {
	$source = Get-Content (Join-Path $project 'scripts/debug/autotest.gd') -Raw
	if ($source -notmatch '(?m)^const PARTS: Array\[String\] = \[(.+)\]') { throw 'no one-line PARTS list in scripts/debug/autotest.gd' }
	return @([regex]::Matches($Matches[1], '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
}

if ($Settled -and -not $Bench) { throw '-Settled needs -Bench' }
if ($Part -and -not $Autotest) { throw '-Part needs -Autotest' }
if ($BakeWorld -and ($Unbaked -or $WorldSeed -ge 0)) { throw '-BakeWorld bakes the real layout, so not with -Unbaked or -WorldSeed' }
$version = (& $godot --version 2>$null | Select-Object -Last 1)
if (-not $version) { throw "Godot not found: set `$env:GODOT or put godot on PATH" }
Write-Host "Godot $version"
if (-not (Test-Path (Join-Path $project '.godot'))) {
	Invoke-Headless @('--import') 'import (first run)' '^$^'
}

$all = -not ($Unit -or $Autotest -or $Continue -or $Screenshot -or $Bench -or $Glare -or $Balance -or $BakeWorld)
try {
	if ($BakeWorld) { Invoke-Headless @('--', '--bake-world') 'bake the layout' '^BAKE ' }
	if ($Unit -or $all) { Invoke-Headless @('--script', 'res://tests/run_tests.gd') 'unit tests' '^(TESTS|TIMES) ' }
	if ($Autotest -or $all) {
		$parts = if ($Part) { @($Part) } else { Get-AutotestParts }  # the game itself refuses an unknown part
		for ($i = 1; $i -le $Runs; $i++) {
			foreach ($name in $parts) { Invoke-Headless (@('--', "--autotest=$name") + (Get-SeedArgs)) "autotest $name $i/$Runs" }
		}
		if (@($script:placesLines | Select-Object -Unique).Count -gt 1) {
			throw "the map layout changed between autotest runs (PLACES lines differ)"
		}
	}
	if ($Continue -or $all) { Invoke-Headless (@('--', '--continue-check') + (Get-SeedArgs)) 'continue check' }
	if ($Screenshot) {
		$shot = if ([IO.Path]::IsPathRooted($Screenshot)) { $Screenshot } else { Join-Path (Get-Location) $Screenshot }
		$shot = [IO.Path]::GetFullPath($shot)
		New-Item -ItemType Directory -Force -Path (Split-Path -Parent $shot) | Out-Null
		Remove-Item $shot -ErrorAction SilentlyContinue
		Invoke-Windowed (@("--screenshot=$($shot -replace '\\', '/')") + (Get-PoseArgs)) "screenshot $shot"
		if (-not (Test-Path $shot)) { throw "the screenshot was not written: $shot" }
		Write-Host "saved $shot"
	}
	if ($Bench) { Invoke-Windowed (@($(if ($Settled) { '--bench=settled' } else { '--bench' })) + (Get-PoseArgs)) 'bench' }
	if ($Glare) {
		$folder = if ([IO.Path]::IsPathRooted($Glare)) { $Glare } else { Join-Path (Get-Location) $Glare }
		$folder = [IO.Path]::GetFullPath($folder)
		New-Item -ItemType Directory -Force -Path $folder | Out-Null
		if (-not $Time) { $Time = 'night' }
		Invoke-Windowed (@("--glare=$($folder -replace '\\', '/')") + (Get-PoseArgs)) 'glare'
	}
	if ($Balance) { Invoke-Headless @('--', '--balance') 'balance' '^BALANCE ' }
} catch {
	Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
	exit 1
}
Write-Host 'ALL OK' -ForegroundColor Green
exit 0

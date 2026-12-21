<#
.SYNOPSIS
  The one way to run this project's tests, screenshots and benchmarks: silent, and
  never takes over the screen, keyboard or mouse (issues #59, #60, #61).

.DESCRIPTION
  With no switch: unit tests, --autotest three times and --continue-check, all with
  --headless --audio-driver Dummy (no window, no sound), stopping at the first failure.
  The map layout is fixed (scripts/world/world.gd), so every autotest must print the
  same PLACES line; the script fails if two runs disagree.

  -Screenshot and -Bench need the GPU renderer, so they open a window, but a quiet
  one: --audio-driver Dummy, a temporary lower_east_side/override.cfg that creates the
  window without focus (removed afterwards, also on failure or Ctrl+C), a start
  position in the bottom-right corner, and the game itself (scripts/quiet_run.gd)
  moves the window off every screen on its first frame and never captures the mouse.

  Godot: $env:GODOT if set, else godot on PATH. Exits non-zero on any failure.

.EXAMPLE
  ./tools/test.ps1
  ./tools/test.ps1 -Unit
  ./tools/test.ps1 -Autotest -Runs 3
  ./tools/test.ps1 -Continue
  ./tools/test.ps1 -Autotest -Runs 1 -Seed 12345   # replay the weather, alarms and fence item a failed run printed
  ./tools/test.ps1 -Screenshot shots/out.png -Pose street -Time dusk [-Rain] [-RainAmount 0.5]
  ./tools/test.ps1 -Screenshot shots/keys_small.png -Pose pause_keys -Size 1280x720   # a smaller window
  ./tools/test.ps1 -Bench [-Pose street] [-Time night]
  ./tools/test.ps1 -Balance   # the economy by numbers (scripts/debug/balance.gd), headless
#>
[CmdletBinding()]
param(
	[switch]$Unit,
	[switch]$Autotest,
	[int]$Runs = 3,
	[switch]$Continue,
	[string]$Screenshot,
	[switch]$Bench,
	[switch]$Balance,
	[string]$Pose,
	[ValidateSet('', 'day', 'dusk', 'night')][string]$Time = '',
	[switch]$Rain,
	[double]$RainAmount = -1,
	[long]$Seed = -1,
	[ValidatePattern('^(\d+x\d+)?$')][string]$Size = '',
	[int]$TimeoutSec = 300
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$project = Join-Path $repo 'lower_east_side'
$override = Join-Path $project 'override.cfg'
$godot = if ($env:GODOT) { $env:GODOT } else { 'godot' }
$marker = '; written by tools/test.ps1, removed when the run ends'
$script:placesLines = @()  # every PLACES line the autotests printed, to check the layout never changes

## Runs Godot with a timeout. Prints the lines matching $Show; on failure, every
## FAIL line and the end of the log, then throws.
function Invoke-Godot([string[]]$GodotArgs, [string]$Label, [string]$Show) {
	Write-Host "==> $Label" -ForegroundColor Cyan
	$out = [IO.Path]::GetTempFileName()
	$err = [IO.Path]::GetTempFileName()
	$p = $null
	try {
		# Start-Process joins the arguments with spaces, so quote any that hold one.
		$quoted = $GodotArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }
		$start = @{ FilePath = $godot; ArgumentList = $quoted; PassThru = $true
			RedirectStandardOutput = $out; RedirectStandardError = $err; WorkingDirectory = $repo }
		# No console window either; the game window is handled by override.cfg and quiet_run.gd.
		$start.WindowStyle = 'Hidden'
		$p = Start-Process @start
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
	}
}

function Invoke-Headless([string[]]$GodotArgs, [string]$Label, [string]$Show = '^(AUTOTEST|CONTINUE_CHECK) (PASSED|FAILED)|^RUN new seed=|^PLACES ') {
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
		Invoke-Godot (@('--audio-driver', 'Dummy', '--windowed', '--resolution', '160x90', '--position', $pos, '--path', $project, '--') + $UserArgs) $Label '^BENCH '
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
	return $a
}

## -Seed N replays one run's seed: the autotest and continue check print the seed they
## used ("RUN new seed=...") so a failure can be run again with the same weather, car
## alarms and fence item (#96). The map layout is fixed and needs no seed.
function Get-SeedArgs {
	if ($Seed -ge 0) { return @("--seed=$Seed") }
	return @()
}

$version = (& $godot --version 2>$null | Select-Object -Last 1)
if (-not $version) { throw "Godot not found: set `$env:GODOT or put godot on PATH" }
Write-Host "Godot $version"
if (-not (Test-Path (Join-Path $project '.godot'))) {
	Invoke-Headless @('--import') 'import (first run)' '^$^'
}

$all = -not ($Unit -or $Autotest -or $Continue -or $Screenshot -or $Bench -or $Balance)
try {
	if ($Unit -or $all) { Invoke-Headless @('--script', 'res://tests/run_tests.gd') 'unit tests' '^TESTS ' }
	if ($Autotest -or $all) {
		for ($i = 1; $i -le $Runs; $i++) { Invoke-Headless (@('--', '--autotest') + (Get-SeedArgs)) "autotest $i/$Runs" }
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
	if ($Bench) { Invoke-Windowed (@('--bench') + (Get-PoseArgs)) 'bench' }
	if ($Balance) { Invoke-Headless @('--', '--balance') 'balance' '^BALANCE ' }
} catch {
	Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
	exit 1
}
Write-Host 'ALL OK' -ForegroundColor Green
exit 0

<#
.SYNOPSIS
  Prepares a numbered release and makes the Windows build. It never commits, pushes, tags
  or publishes: it says what to do next. docs/releasing.md has the whole way.

.DESCRIPTION
  The version is application/config/version in lower_east_side/project.godot. The title
  screen shows it, and the Windows exe gets it as its file and product version.

  -Prepare sets a new version and moves the changelog's Unreleased entries under it. It
  wants main, clean and the same as on GitHub, and a version higher than the last one.

  -Build exports the last commit (not the files as they lie there) with the pinned Godot
  and its export templates, which it downloads once into build/godot and checks against
  their SHA512. It adds the licenses, checks what is in the pack, starts the exe with an
  empty user folder and makes a zip. Everything lands in build/, which git ignores.

.EXAMPLE
  ./tools/release.ps1 -Prepare 0.2.0
  ./tools/release.ps1 -Build
  ./tools/release.ps1 -Build -NoZip           # what GitHub does: build, check, keep nothing
  ./tools/release.ps1 -Build -Shots shots/exe # also start it in a quiet window and keep pictures (needs a graphics card)
  ./tools/release.ps1 -VerifyTag v0.2.0       # does this tag fit the version and the changelog?
  ./tools/release.ps1 -Notes 0.2.0            # that version's part of the changelog
#>
[CmdletBinding(DefaultParameterSetName = 'Help')]
param(
	[Parameter(Mandatory, ParameterSetName = 'Prepare')][string]$Prepare,
	[Parameter(Mandatory, ParameterSetName = 'Build')][switch]$Build,
	[Parameter(ParameterSetName = 'Build')][switch]$NoZip,
	[Parameter(ParameterSetName = 'Build')][string]$Shots,
	[Parameter(Mandatory, ParameterSetName = 'VerifyTag')][string]$VerifyTag,
	[Parameter(Mandatory, ParameterSetName = 'Notes')][string]$Notes
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$repo = Split-Path -Parent $PSScriptRoot
$projectFile = Join-Path $repo 'lower_east_side/project.godot'
$changelogFile = Join-Path $repo 'CHANGELOG.md'
$buildDir = Join-Path $repo 'build'
$exeName = 'LowerEastSide.exe'

# The Godot a release is made with. The checksums come from the release's SHA512-SUMS.txt;
# change them together with the version, and the version in .github/workflows/tests.yml too.
$godotVersion = '4.7.1'
$godotFiles = @{
	"Godot_v$godotVersion-stable_win64.exe.zip" = 'a6b02c527c18ba9936e63562032701432b2dc57d98d6483ceaccb00fe14af16af5773ae8a55e7b4d614edf121c4d9e420d870f804edb1dac16362298a01ce6c4'
	"Godot_v$godotVersion-stable_export_templates.tpz" = 'afcc83d8d3d298038f19c58744a0d660fa75dd4baa33cb55d1011bb2565a2a8c2381728924564cb909e37c205a23f21b521b23bd057993afd43ae4da0b2f9d47'
}

## Runs git in the repo and gives its lines; throws if it fails.
function Invoke-Git {
	$out = & git -C $repo @args
	if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed" }
	return $out
}

## "1.2.3" as a [version], or a reason why not. No suffixes: Windows wants numbers in an
## exe's version, and each of them below 65536.
function ConvertTo-Version([string]$Text) {
	if ($Text -cnotmatch '\A(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})\z') {
		throw "'$Text' is not a version like 0.2.0 (three whole numbers, without a v or a suffix)"
	}
	$version = [version]$Text
	if (@($version.Major, $version.Minor, $version.Build) -gt 65535) { throw "'$Text' has a number over 65535" }
	return $version
}

function Get-ProjectVersion {
	if ([IO.File]::ReadAllText($projectFile) -notmatch '(?m)^config/version="([^"]*)"') { throw 'no config/version in project.godot' }
	$text = $Matches[1]
	$null = ConvertTo-Version $text
	return $text
}

## The changelog's text under one heading ("Unreleased" or a version), without the heading.
function Get-ChangelogEntry([string]$Name) {
	$log = [IO.File]::ReadAllText($changelogFile) -replace "`r`n", "`n"
	$date = if ($Name -eq 'Unreleased') { '' } else { ' - [0-9]{4}-[0-9]{2}-[0-9]{2}' }
	$found = [regex]::Match($log, "(?ms)^## \[$([regex]::Escape($Name))\]$date *\n(.*?)(?=^## \[|\z)")
	if (-not $found.Success) { throw "CHANGELOG.md has no '## [$Name]$(if ($date) { ' - date' })' heading" }
	$text = $found.Groups[1].Value.Trim()
	if (-not $text) { throw "CHANGELOG.md has nothing under [$Name]" }
	return $text
}

function Invoke-Prepare([string]$New) {
	$newVersion = ConvertTo-Version $New
	$branch = Invoke-Git rev-parse --abbrev-ref HEAD
	if ($branch -ne 'main') { throw "this is the branch '$branch'; a release is prepared on main" }
	$dirty = @(Invoke-Git status --porcelain)
	if ($dirty) { throw "there are uncommitted changes:`n$($dirty -join "`n")" }
	# Only reads from GitHub: nothing here is fetched or changed.
	$remote = @(Invoke-Git ls-remote origin refs/heads/main 'refs/tags/v*')
	$there = ($remote | Where-Object { $_ -match "`trefs/heads/main$" }) -split "`t" | Select-Object -First 1
	if ($there -ne (Invoke-Git rev-parse HEAD)) { throw 'main is not the same as on GitHub; pull or push first' }
	$old = Get-ProjectVersion
	$highest = [version]$old
	foreach ($line in $remote) {
		if ($line -match '\trefs/tags/v(\d+\.\d+\.\d+)$' -and [version]$Matches[1] -gt $highest) { $highest = [version]$Matches[1] }
	}
	if ($newVersion -le $highest) { throw "$New is not higher than $highest, the last version" }
	$null = Get-ChangelogEntry 'Unreleased'  # throws if there is nothing to release

	$project = [IO.File]::ReadAllText($projectFile)
	$log = [IO.File]::ReadAllText($changelogFile)
	$date = (Get-Date).ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture)
	$eol = if ($log.Contains("`r`n")) { "`r`n" } else { "`n" }
	$project = [regex]::new('(?m)^config/version="[^"]*"').Replace($project, "config/version=`"$New`"", 1)
	$log = [regex]::new('(?m)^## \[Unreleased\] *\r?$\n?').Replace($log, "## [Unreleased]$eol$eol## [$New] - $date$eol", 1)
	[IO.File]::WriteAllText($projectFile, $project)
	[IO.File]::WriteAllText($changelogFile, $log)
	$null = Get-ChangelogEntry $New
	Write-Host "Set the version from $old to $New, in project.godot and CHANGELOG.md. Nothing is committed." -ForegroundColor Green
	Write-Host @"

Next, by hand (docs/releasing.md):
  git diff
  git add lower_east_side/project.godot CHANGELOG.md
  git commit -m "Version $New"
  ./tools/release.ps1 -Build
  git push origin main
  (wait until the tests have passed)
  git tag -a v$New -m "Version $New"
  git push origin v$New
The last one starts the release.
"@
}

## Checks a tag against the project's version and the changelog; gives the version.
function Test-Tag([string]$Tag) {
	$version = Get-ProjectVersion
	if ($Tag -cne "v$version") { throw "the tag '$Tag' doesn't fit the project's version, which wants v$version" }
	$null = Get-ChangelogEntry $version
	return $version
}

# ---------------------------------------------------------------- the build

function Remove-Folder([string]$Folder) {
	for ($i = 0; $i -lt 20 -and (Test-Path -LiteralPath $Folder); $i++) {
		if ($i) { Start-Sleep -Milliseconds 250 }  # Windows may hold a file a moment longer
		Remove-Item -LiteralPath $Folder -Recurse -Force -ErrorAction SilentlyContinue
	}
	if (Test-Path -LiteralPath $Folder) { throw "could not remove $Folder" }
}

## The pinned Godot and its Windows template, downloaded and checked the first time.
## Gives the editor's path; the templates lie in the user folder it is run with.
function Get-Godot([string]$UserData) {
	$home_ = Join-Path $buildDir "godot/$godotVersion"
	$editor = Join-Path $home_ "Godot_v$godotVersion-stable_win64_console.exe"
	$templates = Join-Path $home_ 'templates'
	if (-not (Test-Path (Join-Path $templates 'done'))) {
		$new = "$home_.new"
		Remove-Folder $new
		New-Item -ItemType Directory -Force -Path $new, (Join-Path $new 'templates') | Out-Null
		foreach ($name in $godotFiles.Keys) {
			Write-Host "==> download $name" -ForegroundColor Cyan
			$file = Join-Path $new $name
			& curl.exe -sSfL --retry 3 -o $file "https://github.com/godotengine/godot/releases/download/$godotVersion-stable/$name"
			if ($LASTEXITCODE -ne 0) { throw "could not download $name" }
			if ((Get-FileHash -Algorithm SHA512 -LiteralPath $file).Hash -ne $godotFiles[$name]) { throw "$name doesn't have the expected SHA512" }
			$zip = [IO.Compression.ZipFile]::OpenRead($file)
			try {
				foreach ($entry in $zip.Entries) {
					$to = if ($entry.FullName -cmatch '\AGodot_v[^/\\]+\.exe\z') { $new }
						elseif ($entry.FullName -cin @('templates/version.txt', 'templates/windows_release_x86_64.exe')) { Join-Path $new 'templates' }
					if ($to) { [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $to $entry.Name)) }
				}
			} finally { $zip.Dispose() }
			Remove-Item -LiteralPath $file
		}
		New-Item -ItemType File -Path (Join-Path $new 'templates/done') | Out-Null
		Remove-Folder $home_
		Move-Item -LiteralPath $new -Destination $home_
	}
	$place = Join-Path $UserData "Godot/export_templates/$((Get-Content (Join-Path $templates 'version.txt') -Raw).Trim())"
	New-Item -ItemType Directory -Force -Path $place | Out-Null
	Copy-Item (Join-Path $templates '*') $place
	return $editor
}

## Runs an exe silently with $UserData in place of the real user folder, prints the lines
## matching $Show, and throws if it fails, hangs, logs an error or never prints $Needs.
function Invoke-Quiet([string]$Exe, [string[]]$Arguments, [string]$Label, [string]$UserData, [string]$Show = '^$^', [string]$Needs = '', [int]$TimeoutSec = 600) {
	Write-Host "==> $Label" -ForegroundColor Cyan
	$out = [IO.Path]::GetTempFileName()
	$err = [IO.Path]::GetTempFileName()
	$mine = $env:APPDATA
	$p = $null
	try {
		$quoted = $Arguments | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }
		try {
			$env:APPDATA = $UserData
			$p = Start-Process -FilePath $Exe -ArgumentList $quoted -PassThru -WindowStyle Hidden -WorkingDirectory (Split-Path -Parent $Exe) `
				-RedirectStandardOutput $out -RedirectStandardError $err
		} finally { $env:APPDATA = $mine }
		$null = $p.Handle  # keeps ExitCode readable after the process ends
		$ended = $p.WaitForExit($TimeoutSec * 1000)
		if ($ended) { $p.WaitForExit() } else { & taskkill /PID $p.Id /T /F *> $null; $null = $p.WaitForExit(5000) }
		$log = @(Get-Content $out) + @(Get-Content $err)
		$log | Where-Object { $_ -match $Show } | Write-Host
		# The engine now and then lists a few resources as still in use while it shuts down, after
		# everything has run. That says nothing about the game, so it is shown but is no failure.
		$leftover = '^ERROR: \d+ resources still in use at exit'
		$log | Where-Object { $_ -match $leftover } | Write-Host
		$errors = @($log | Where-Object { $_ -match '^\s*(SCRIPT ERROR|SHADER ERROR|USER ERROR|ERROR|Parse Error)\b' -and $_ -notmatch $leftover })
		if (-not $ended -or $p.ExitCode -ne 0 -or $errors) {
			$log | Select-Object -Last 60 | Write-Host
			if (-not $ended) { throw [TimeoutException]::new("$Label took over $TimeoutSec s") }
			throw "$Label $(if ($errors) { "logged $($errors.Count) error(s), first: $($errors[0])" } else { "failed with exit code $($p.ExitCode)" })"
		}
		if ($Needs -and $Needs -cnotin $log) { throw "$Label ended without '$Needs'" }
	} finally {
		if ($p -and -not $p.HasExited) { & taskkill /PID $p.Id /T /F *> $null }  # also on Ctrl+C
		Remove-Item $out, $err -ErrorAction SilentlyContinue
	}
}

## Imports the project. Godot froze in an import once, so a try that runs out of time is made
## once more, from a clean .godot; an import that ends with an error fails at once.
function Invoke-Import([string]$Godot, [string]$Project, [string]$UserData, [int]$TimeoutSec = 600) {
	$arguments = @('--headless', '--audio-driver', 'Dummy', '--path', $Project, '--import')
	try { Invoke-Quiet $Godot $arguments 'import' $UserData -TimeoutSec $TimeoutSec }
	catch [TimeoutException] {
		Write-Warning "$($_.Exception.Message); trying once more from a clean .godot"
		Remove-Folder (Join-Path $Project '.godot')
		Invoke-Quiet $Godot $arguments 'import, second try' $UserData -TimeoutSec $TimeoutSec
	}
}

## What the repo has for the game must be in the pack, and nothing else.
function Test-PackList([string]$ListFile) {
	$packed = [Collections.Generic.HashSet[string]]::new([string[]]@(Get-Content $ListFile | ForEach-Object { $_ -replace '^res://', '' }))
	$left_out = '^(tests/|scripts/debug/|README\.md$|data/README\.txt$|export_presets\.cfg$|project\.godot$)|\.uid$'
	$known = [Collections.Generic.HashSet[string]]::new()
	$missing = @()
	foreach ($path in @(Invoke-Git -c core.quotepath=off ls-tree -r --name-only HEAD:lower_east_side)) {
		$null = $known.Add($path)
		if ($path -match $left_out) { continue }
		# Imported files are in the pack as their .import, scripts and scenes as a .remap.
		if (-not (@($path, "$path.import", "$path.remap") | Where-Object { $packed.Contains($_) })) { $missing += $path }
	}
	$extra = @($packed | Where-Object { $_ -notmatch '^(\.godot/|project\.binary$)' } | Where-Object {
		$source = $_ -replace '\.(remap|import)$', '' -replace '\.gdc$', '.gd'
		$source -match $left_out -or -not $known.Contains($source) })
	if ($missing) { throw "not in the pack: $($missing -join ', ')" }
	if ($extra) { throw "in the pack, but shouldn't be: $($extra -join ', ')" }
	Write-Host "the pack has everything the game needs and nothing else ($($packed.Count) files)"
}

## Copies the build to a folder of its own and starts it there with an empty user folder.
function Test-Build([string]$Game, [string]$Version, [string]$Pictures) {
	$scratch = Join-Path ([IO.Path]::GetTempPath()) "les_release_$([guid]::NewGuid().ToString('N'))"
	$list = Join-Path $buildDir 'pack.txt'
	Remove-Item -LiteralPath $list -ErrorAction SilentlyContinue
	try {
		$copy = Join-Path $scratch 'game'
		New-Item -ItemType Directory -Path $scratch, (Join-Path $scratch 'user') | Out-Null
		Copy-Item -Recurse -LiteralPath $Game -Destination $copy
		Copy-Item (Join-Path $PSScriptRoot 'release_check.gd') $scratch
		$check = (Join-Path $scratch 'release_check.gd') -replace '\\', '/'
		[IO.File]::WriteAllText((Join-Path $copy 'override.cfg'), "[autoload]`nReleaseCheck=`"*$check`"`n[display]`nwindow/size/no_focus=true`n")
		$env:LES_CHECK_LIST = $list -replace '\\', '/'
		$exe = Join-Path $copy $exeName
		Invoke-Quiet $exe @('--headless') 'start the exported game' (Join-Path $scratch 'user') '^CHECK ' 'CHECK OK' 300
		if ($Pictures) {
			$env:LES_CHECK_SHOTS = $Pictures -replace '\\', '/'
			Add-Type -AssemblyName System.Windows.Forms
			$area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
			New-Item -ItemType Directory -Path (Join-Path $scratch 'user2') | Out-Null
			Invoke-Quiet $exe @('--audio-driver', 'Dummy', '--windowed', '--resolution', '160x90', '--position', "$($area.Right - 1),$($area.Bottom - 1)") `
				'start it in a window, for pictures' (Join-Path $scratch 'user2') '^CHECK ' 'CHECK OK' 300
		}
	} finally {
		Remove-Item Env:LES_CHECK_LIST, Env:LES_CHECK_SHOTS -ErrorAction SilentlyContinue
		Remove-Folder $scratch
	}
	Test-PackList $list
	$info = [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $Game $exeName))
	Write-Host "the exe says: file version $($info.FileVersion), product version $($info.ProductVersion), $($info.ProductName), $($info.LegalCopyright)"
	foreach ($said in @($info.FileVersion, $info.ProductVersion)) {
		if ($said -notin @($Version, "$Version.0")) { throw "the exe's version is '$said', not $Version" }
	}
}

function Invoke-Build {
	if (-not $IsWindows) { throw 'the Windows build is made and tried on Windows' }
	$version = Get-ProjectVersion
	$commit = Invoke-Git rev-parse --short HEAD
	if (@(Invoke-Git status --porcelain)) { Write-Warning "there are uncommitted changes; the build is made from the last commit ($commit) without them" }
	$pictures = ''
	if ($Shots) {
		$pictures = [IO.Path]::GetFullPath($Shots, (Get-Location).Path)
		New-Item -ItemType Directory -Force -Path $pictures | Out-Null
	}
	Write-Host "version $version, commit $commit"
	$stage = Join-Path $buildDir 'stage'
	$userData = Join-Path $buildDir 'user'
	$name = "LowerEastSide-$version-windows"
	$game = Join-Path $buildDir $name
	$zip = "$game.zip"
	foreach ($folder in @($stage, $userData, $game)) { Remove-Folder $folder }
	Remove-Item -LiteralPath $zip -ErrorAction SilentlyContinue
	New-Item -ItemType Directory -Force -Path $stage, $userData, $game | Out-Null
	try {
		$godot = Get-Godot $userData
		$source = Join-Path $buildDir 'source.zip'
		$null = Invoke-Git -c core.autocrlf=false archive --format=zip -o $source HEAD lower_east_side LICENSE
		[IO.Compression.ZipFile]::ExtractToDirectory($source, $stage)
		Remove-Item -LiteralPath $source
		$project = Join-Path $stage 'lower_east_side'
		# The committed version, in case the file here has another.
		if ([IO.File]::ReadAllText((Join-Path $project 'project.godot')) -notmatch "(?m)^config/version=`"$([regex]::Escape($version))`"") { throw 'the version in project.godot is not committed' }
		$quiet = @('--headless', '--audio-driver', 'Dummy', '--path', $project)
		Invoke-Import $godot $project $userData
		Invoke-Quiet $godot ($quiet + @('--export-release', 'Windows', (Join-Path $game $exeName))) 'export' $userData
		if (-not (Test-Path (Join-Path $game $exeName))) { throw 'the export wrote no exe' }

		# The licenses, as files a player can open: the pack isn't one.
		$licenses = Join-Path $game 'licenses'
		New-Item -ItemType Directory -Path $licenses | Out-Null
		Copy-Item (Join-Path $stage 'LICENSE') (Join-Path $licenses 'LICENSE.txt')
		Copy-Item (Join-Path $project 'assets/CREDITS.md') (Join-Path $licenses 'CREDITS.txt')
		foreach ($text in @('LICENSE-APACHE-2.0.txt', 'assets/people/LICENSE-Rocketbox.txt', 'assets/fonts/OFL-LeagueGothic.txt', 'assets/fonts/OFL-AtkinsonHyperlegible.txt')) {
			Copy-Item (Join-Path $project $text) $licenses
		}
		$notices = Join-Path $licenses 'LICENSE-Godot.txt'
		Invoke-Quiet $godot @('--headless', '--audio-driver', 'Dummy', '--script', (Join-Path $PSScriptRoot 'godot_notices.gd'), '--', $notices) "Godot's notices" $userData
		if (-not (Select-String -LiteralPath $notices -SimpleMatch 'Permission is hereby granted' -Quiet)) { throw "Godot's license is missing" }

		Test-Build $game $version $pictures
		Get-ChildItem -Recurse -File $game | ForEach-Object { '{0,10:N1} MB  {1}' -f ($_.Length / 1MB), $_.FullName.Substring($game.Length + 1) } | Write-Host
		if ($NoZip) { return }
		[IO.Compression.ZipFile]::CreateFromDirectory($game, $zip, 'Optimal', $true)
		Write-Host ("made build/$name.zip, {0:N1} MB. Keep it to yourself: the build is not published on GitHub." -f ((Get-Item $zip).Length / 1MB)) -ForegroundColor Green
	} finally {
		Remove-Folder $stage
		Remove-Folder $userData
		if ($NoZip) { Remove-Folder $game }
	}
}

try {
	Add-Type -AssemblyName System.IO.Compression.ZipFile
	switch ($PSCmdlet.ParameterSetName) {
		'Prepare' { Invoke-Prepare $Prepare }
		'Build' { Invoke-Build }
		'VerifyTag' { Write-Output (Test-Tag $VerifyTag) }
		'Notes' { $null = ConvertTo-Version $Notes; Write-Output (Get-ChangelogEntry $Notes) }
		default { Get-Help $PSCommandPath }
	}
} catch {
	Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
	exit 1
}
exit 0

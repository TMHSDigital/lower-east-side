<#
.SYNOPSIS
  The last step of .github/workflows/release.yml: creates the release on GitHub, with notes
  and no files. Only that workflow runs it; docs/releasing.md has the whole way.

.DESCRIPTION
  First it asks GitHub whether $Ref is still on the commit that was checked out and tested.

  -Rehearse goes the same way without creating anything, before the long jobs start: the same
  lookups, notes and options, against the real GitHub. The release is then asked for under a
  tag that doesn't exist, which --verify-tag refuses before anything is created. The job
  that rehearses can only read, so it couldn't create one either.

  Needs GH_TOKEN and GH_REPO.
#>
[CmdletBinding()]
param(
	[Parameter(Mandatory)][string]$Version,
	[Parameter(Mandatory)][string]$Ref,  # refs/tags/v0.2.0; a dry run has refs/heads/main
	[switch]$Rehearse
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false  # exit codes are looked at here

## The commit a ref is on at GitHub. It takes the full name: the short tags/NAME finds
## lightweight tags only, and a release's tag is an annotated one.
function Get-RemoteCommit([string]$FullRef) {
	if ($FullRef -notlike 'refs/*') { throw "'$FullRef' is not a full name like refs/tags/v0.2.0" }
	$sha = gh api "repos/$env:GH_REPO/commits/$FullRef" --jq .sha
	if ($LASTEXITCODE -ne 0 -or "$sha" -notmatch '\A[0-9a-f]{40}\z') {
		throw "the lookup of $FullRef on GitHub failed (gh ended with $LASTEXITCODE and said: $sha). This doesn't mean that it has moved."
	}
	return $sha
}

function Get-LocalCommit([string]$Name) {
	$sha = git rev-parse --verify "$Name^{commit}"
	if ($LASTEXITCODE -ne 0) { throw "git doesn't know $Name" }
	return $sha
}

$file = ''
try {
	if (-not $Rehearse -and $Ref -notlike 'refs/tags/v*') { throw "a release needs a tag, not $Ref" }
	$tested = Get-LocalCommit 'HEAD'
	$now = Get-RemoteCommit $Ref
	if ($now -eq $tested) { Write-Host "$Ref is on $now, the commit that was checked out." }
	elseif ($Ref -like 'refs/tags/*') { throw "$Ref has moved since the checks: it was on $tested and is on $now now" }
	else { Write-Host "::notice::$Ref has gone on to $now since this dry run started with $tested." }

	if ($Rehearse) {
		# A dry run has no tag of its own, so the last release's tag is looked up as well.
		$last = git for-each-ref --sort=-version:refname --count=1 '--format=%(refname)' 'refs/tags/v*'
		if ($last) {
			$there = Get-RemoteCommit $last
			if ($there -ne (Get-LocalCommit $last)) { throw "$last is on $there at GitHub, but not here" }
			Write-Host "$last is on $there, here and at GitHub."
		} else { Write-Host '::notice::There is no release tag yet to look up.' }
	}

	$notes = & (Join-Path $PSScriptRoot 'release.ps1') -Notes $Version
	if ($LASTEXITCODE -ne 0) { throw "no notes for $Version" }
	$file = [IO.Path]::GetTempFileName()
	Set-Content -LiteralPath $file $notes
	$options = @('--verify-tag', '--title', "Lower East Side $Version", '--notes-file', $file)
	if ($Version.StartsWith('0.')) { $options += '--prerelease' }
	if ($Rehearse) {
		$nowhere = 'v0.0.0-rehearsal'
		$said = (gh release create $nowhere @options 2>&1 | Out-String).Trim()
		if ($LASTEXITCODE -eq 0 -or $said -notlike "*tag $nowhere doesn't exist in the repo*--verify-tag*") {
			throw "the rehearsal should have stopped at the missing tag, but gh ended with $LASTEXITCODE and said: $said"
		}
		Write-Host "Rehearsed 'gh release create' with $($options -join ' '): gh took the notes and the options, and stopped at the made-up tag. Nothing was created."
	} else {
		gh release create ($Ref -replace '^refs/tags/', '') @options
		if ($LASTEXITCODE -ne 0) { throw "gh release create ended with $LASTEXITCODE" }
	}
} catch {
	Write-Host "::error::$($_.Exception.Message)"
	exit 1
} finally {
	if ($file) { Remove-Item -LiteralPath $file }
}
exit 0

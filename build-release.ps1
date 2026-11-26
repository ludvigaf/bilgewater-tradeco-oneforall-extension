<#
.SYNOPSIS
  Packages the extension for players and, with -Publish, releases it on GitHub.

.DESCRIPTION
  Packages the folder this script is in (the live addon folder): the .toc and every
  file it loads, plus LICENSE if there is one, inside a folder called
  BilgewaterTradeCo_OneForAllExtension, zipped as
  BilgewaterTradeCo_OneForAllExtension_v<version>.zip, where <version> is the .toc's
  "## Version:". Docs, git files and this script are left out. Zip entries use forward
  slashes, so the zip unpacks straight into Interface\AddOns.

  The zip goes in the repo folder's Releases folder, which git ignores.

.PARAMETER Publish
  Also create the GitHub release: tag v<version> on the repo's main branch, the
  release named after the zip (without .zip), with the zip attached. Its notes are
  Releases\changelog_v<version>.md when that exists, otherwise GitHub's generated notes.
  Refuses before touching GitHub unless the repo folder is committed and pushed, holds
  exactly the live folder's files, and has no release or tag of that version yet.

.PARAMETER Force
  Replace a zip of the same version that already exists.

.PARAMETER List
  Only list what would be packaged.

.EXAMPLE
  .\build-release.ps1 -List
  .\build-release.ps1
  .\build-release.ps1 -Publish
#>
param(
  [switch]$Publish,
  [switch]$Force,
  [switch]$List,
  [string]$RepoDir = "D:\Projects\AddOns\BilgewaterTradeCo_OneForAllExtension",
  [string]$GitHubRepo = "ludvigaf/bilgewater-tradeco-oneforall-extension"
)

$ErrorActionPreference = "Stop"
$AddonName = "BilgewaterTradeCo_OneForAllExtension"
$Source = $PSScriptRoot
$ReleasesDir = Join-Path $RepoDir "Releases"

# The version, from the .toc.
$toc = Join-Path $Source "$AddonName.toc"
if (-not (Test-Path $toc)) { throw "No $AddonName.toc in $Source." }
$tocLines = Get-Content $toc
$versionLine = $tocLines | Where-Object { $_ -match '^##\s*Version:\s*(.+)$' } | Select-Object -First 1
if (-not $versionLine) { throw "The .toc has no '## Version:' line." }
$version = ($versionLine -replace '^##\s*Version:\s*', '').Trim()
if ($version -notmatch '^\d+(\.\d+){1,3}$') { throw "The .toc version '$version' doesn't look like a version number." }
$tag = "v$version"
$zipName = "{0}_v{1}.zip" -f $AddonName, $version
$releaseName = [IO.Path]::GetFileNameWithoutExtension($zipName)

# What goes in: the .toc, every file it loads, and LICENSE.
$relatives = @("$AddonName.toc")
$relatives += $tocLines | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" -and -not $_.StartsWith("#") }
if (Test-Path (Join-Path $Source "LICENSE")) { $relatives += "LICENSE" }
$files = foreach ($rel in $relatives) {
  $path = Join-Path $Source $rel
  if (-not (Test-Path $path -PathType Leaf)) { throw "The .toc lists $rel, which isn't in $Source." }
  [pscustomobject]@{ Path = (Resolve-Path $path).Path; Entry = "$AddonName/" + $rel.Replace('\', '/') }
}
$unlisted = Get-ChildItem $Source -Filter *.lua -Recurse -File | Where-Object {
  $rel = $_.FullName.Substring($Source.Length).TrimStart('\').Replace('\', '/')
  -not ($files.Entry -contains "$AddonName/$rel")
}
foreach ($f in $unlisted) { Write-Warning "$($f.Name) isn't in the .toc, so it isn't packaged." }

Write-Host "$AddonName ${tag}: $($files.Count) files"
if ($List) { $files | ForEach-Object { Write-Host "  $($_.Entry)" }; return }

# Publishing checks, before anything is built or sent.
function Invoke-Git { & git -C $RepoDir @args; if ($LASTEXITCODE -ne 0) { throw "git $args failed." } }
if ($Publish) {
  if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw "The GitHub CLI (gh) isn't installed or on PATH." }
  if (Invoke-Git status --porcelain) { throw "The repo folder has uncommitted changes. Mirror, commit and push first." }
  $diff = robocopy $Source $RepoDir /MIR /XD .git Releases /L /NJH /NJS /NDL /NP
  if (($diff | Where-Object { $_.Trim() }).Count -gt 0) { throw "The repo folder doesn't match the live folder. Mirror and commit first:`n$($diff -join "`n")" }
  Invoke-Git fetch origin --tags --quiet
  if ((Invoke-Git rev-parse HEAD) -ne (Invoke-Git rev-parse origin/main)) { throw "main isn't pushed (HEAD differs from origin/main). Push first." }
  if (Invoke-Git tag --list $tag) { throw "Tag $tag already exists. Raise the version in the .toc." }
  & gh release view $tag --repo $GitHubRepo *> $null
  if ($LASTEXITCODE -eq 0) { throw "GitHub already has a release $tag. Raise the version in the .toc." }
}

# Build the zip.
if (-not (Test-Path $ReleasesDir)) { New-Item -ItemType Directory -Path $ReleasesDir | Out-Null }
$zipPath = Join-Path $ReleasesDir $zipName
if ((Test-Path $zipPath) -and -not $Force) {
  if (-not $Publish) { throw "$zipName already exists. Raise the version, or use -Force to replace it." }
  Write-Host "Using the zip already built: $zipPath"
} else {
  if (Test-Path $zipPath) { Remove-Item $zipPath }
  Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
  $zip = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
  try {
    foreach ($f in $files) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.Path, $f.Entry, [IO.Compression.CompressionLevel]::Optimal) }
  } finally { $zip.Dispose() }
  Write-Host "Built $zipPath"
}

if (-not $Publish) { return }

# Create the release; gh makes the tag on main.
$changelog = Join-Path $ReleasesDir "changelog_v$version.md"
$ghArgs = @("release", "create", $tag, $zipPath, "--repo", $GitHubRepo, "--target", "main", "--title", $releaseName)
if (Test-Path $changelog) { $ghArgs += @("--notes-file", $changelog) } else { $ghArgs += "--generate-notes" }
& gh @ghArgs
if ($LASTEXITCODE -ne 0) { throw "gh release create failed." }
Invoke-Git fetch origin --tags --quiet
Write-Host "Released $releaseName ($tag) on $GitHubRepo."

#!/usr/bin/env pwsh

[CmdletBinding()]
param(
    [Parameter(Position = 0, ValueFromRemainingArguments)]
    [string[]]$Package,

    [string]$Name
)

$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot

function Resolve-Package {
    param([string]$Value)

    $item = Get-Item -LiteralPath $Value
    if (-not $item.PSIsContainer) {
        if ($item.Name -ne 'package.json') {
            throw "'$Value': package must be a directory or package.json file"
        }
        $item = $item.Directory
    }

    $manifestPath = Join-Path $item.FullName 'package.json'
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw "'$($item.FullName)': missing package.json"
    }

    return [PSCustomObject]@{
        Directory = $item
        Manifest = $manifestPath
    }
}

function Get-PackageSources {
    param([PSCustomObject]$SkillPackage)

    $manifest = Get-Content -LiteralPath $SkillPackage.Manifest -Raw | ConvertFrom-Json
    $manifestProperties = @($manifest.PSObject.Properties.Name)
    if ('config' -notin $manifestProperties -or
        'sources' -notin @($manifest.config.PSObject.Properties.Name)) {
        return
    }

    $sources = @($manifest.config.sources)
    if ($sources.Count -eq 0) {
        return
    }
    foreach ($source in $sources) {
        if ($source -isnot [string] -or [string]::IsNullOrWhiteSpace($source)) {
            throw "'$($SkillPackage.Manifest)': every config.sources entry must be a non-empty string"
        }
        if ([Uri]::IsWellFormedUriString($source, [UriKind]::Absolute) -eq $false) {
            throw "'$($SkillPackage.Manifest)': source '$source' is not an absolute URI"
        }
    }

    return $sources
}

function Get-RemoteSkills {
    param(
        [string]$Source
    )

    $sourceUri = [Uri]$Source
    if ($sourceUri.Host -ne 'github.com') {
        throw "Cannot list unsupported external source '$Source'; expected a GitHub URL"
    }

    $segments = @($sourceUri.AbsolutePath.Trim('/') -split '/')
    if ($segments.Count -lt 2) {
        throw "Cannot parse GitHub repository from '$Source'"
    }
    $owner = $segments[0]
    $repository = [IO.Path]::GetFileNameWithoutExtension($segments[1])
    $headers = @{ 'User-Agent' = 'nesso-ai-skill-lister' }
    $repositoryApi = "https://api.github.com/repos/$owner/$repository"
    $repositoryInfo = Invoke-RestMethod -Uri $repositoryApi -Headers $headers
    $defaultBranch = $repositoryInfo.default_branch
    $treeApi = "$repositoryApi/git/trees/$($defaultBranch)?recursive=1"
    $tree = Invoke-RestMethod -Uri $treeApi -Headers $headers

    if ($tree.truncated) {
        throw "The GitHub tree for '$Source' is truncated and cannot be listed completely"
    }

    $skillFiles = @(
        $tree.tree |
            Where-Object { $_.type -eq 'blob' } |
            Where-Object { [IO.Path]::GetFileName($_.path) -eq 'SKILL.md' } |
            Where-Object { [IO.Path]::GetDirectoryName($_.path) } |
            Select-Object -ExpandProperty path
    )

    return [PSCustomObject]@{
        Owner = $owner
        Repository = $repository
        Branch = $defaultBranch
        SkillFiles = $skillFiles
    }
}

function Get-RemoteSkillMetadata {
    param(
        [string]$Owner,
        [string]$Repository,
        [string]$Branch,
        [string]$SkillFile
    )

    $rawUri = "https://raw.githubusercontent.com/$Owner/$Repository/$Branch/$SkillFile"
    $content = Invoke-WebRequest -Uri $rawUri -Headers @{ 'User-Agent' = 'nesso-ai-skill-lister' }
    $lines = @($content.Content -split "\r?\n")
    if ($lines.Count -eq 0 -or $lines[0].Trim() -ne '---') {
        throw "'$SkillFile': SKILL.md must begin with YAML frontmatter"
    }

    $closingIndex = -1
    for ($index = 1; $index -lt $lines.Count; $index++) {
        if ($lines[$index].Trim() -eq '---') {
            $closingIndex = $index
            break
        }
    }
    if ($closingIndex -lt 0) {
        throw "'$SkillFile': YAML frontmatter is not closed"
    }

    $frontmatter = if ($closingIndex -gt 1) {
        $lines[1..($closingIndex - 1)]
    }
    else {
        @()
    }
    $name = Read-FrontmatterValue $frontmatter 'name'
    $description = Read-FrontmatterValue $frontmatter 'description'
    if ([string]::IsNullOrWhiteSpace($name)) {
        throw "'$SkillFile': frontmatter must contain exactly one name"
    }
    if ([string]::IsNullOrWhiteSpace($description)) {
        throw "'$SkillFile': frontmatter must contain exactly one non-empty description"
    }

    return [PSCustomObject]@{
        Name = $name
        Description = $description
    }
}

function Read-FrontmatterValue {
    param(
        [string[]]$Frontmatter,
        [string]$Field
    )

    if ($Frontmatter.Count -eq 0) {
        return
    }

    $matchingIndexes = @(
        0..($Frontmatter.Count - 1) |
            Where-Object { $Frontmatter[$_] -match ('^' + [regex]::Escape($Field) + ':\s*') }
    )
    if ($matchingIndexes.Count -ne 1) {
        return
    }

    $fieldIndex = $matchingIndexes[0]
    if ($Frontmatter[$fieldIndex] -notmatch ('^' + [regex]::Escape($Field) + ':\s*(.*?)\s*$')) {
        return
    }
    $inlineValue = $Matches[1].Trim()

    if ($inlineValue -notmatch '^[>|][+-]?\d*$') {
        return $inlineValue.Trim('"', "'")
    }

    $blockLines = @()
    for ($index = $fieldIndex + 1; $index -lt $Frontmatter.Count; $index++) {
        $line = $Frontmatter[$index]
        if ($line -and $line -notmatch '^\s') {
            break
        }
        $blockLines += $line.Trim()
    }

    if ($inlineValue.StartsWith('|')) {
        return $blockLines -join "`n"
    }
    return (($blockLines -join ' ') -replace '\s+', ' ').Trim()
}

try {
    $packages = if ($Package) {
        @(
            $Package |
                ForEach-Object { $_ -split ',' } |
                ForEach-Object { $_.Trim() } |
                Where-Object { $_ } |
                ForEach-Object { Resolve-Package $_ }
        )
    }
    else {
        @(
            Get-ChildItem -LiteralPath $repositoryRoot -Directory |
                Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'package.json') -PathType Leaf } |
                ForEach-Object { Resolve-Package $_.FullName }
        )
    }

    $results = @(
        foreach ($skillPackage in $packages) {
            foreach ($source in (Get-PackageSources $skillPackage)) {
                $remoteSkills = Get-RemoteSkills $source
                foreach ($skillFile in $remoteSkills.SkillFiles) {
                    $skillPath = [IO.Path]::GetDirectoryName($skillFile).Replace(
                        [IO.Path]::DirectorySeparatorChar,
                        '/'
                    )
                    $result = [ordered]@{
                        Package = $skillPackage.Directory.Name
                        Source = $source
                        Skill = ($skillPath -split '/')[-1]
                        Path = $skillPath
                        URL = (
                            "https://raw.githubusercontent.com/{0}/{1}/{2}/{3}" -f
                            $remoteSkills.Owner,
                            $remoteSkills.Repository,
                            $remoteSkills.Branch,
                            $skillFile
                        )
                    }
                    if ($Name) {
                        $metadata = Get-RemoteSkillMetadata `
                            $remoteSkills.Owner `
                            $remoteSkills.Repository `
                            $remoteSkills.Branch `
                            $skillFile
                        if ($metadata.Name -ne $Name) {
                            continue
                        }
                        $result.Skill = $metadata.Name
                        $result.Description = $metadata.Description
                    }
                    [PSCustomObject]$result
                }
            }
        }
    )

    if ($results.Count -eq 0) {
        Write-Host 'No external skills found.'
        return
    }

    $sortedResults = @($results | Sort-Object Package, Source, Path)
    if ($Name) {
        $sortedResults | Format-List Package, Skill, URL, Description
        return
    }
    $sortedResults | Format-Table Package, Skill, Path -AutoSize -Wrap
}
catch {
    Write-Error $_.Exception.Message
    exit 1
}

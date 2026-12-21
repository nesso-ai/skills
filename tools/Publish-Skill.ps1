#!/usr/bin/env pwsh

[CmdletBinding()]
param(
    [Parameter(Position = 0, ValueFromRemainingArguments)]
    [string[]]$Package,

    [switch]$Force,

    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$deployedRoot = Join-Path $repositoryRoot 'skills'
$skillNamePattern = '^[a-z0-9]+(?:-[a-z0-9]+)*$'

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

function Read-PublishSkills {
    param([PSCustomObject]$SkillPackage)

    $manifest = Get-Content -LiteralPath $SkillPackage.Manifest -Raw | ConvertFrom-Json
    $properties = @($manifest.PSObject.Properties.Name)
    if ('publishConfig' -notin $properties) {
        throw "'$($SkillPackage.Manifest)': missing publishConfig"
    }
    if ('skills' -notin @($manifest.publishConfig.PSObject.Properties.Name)) {
        throw "'$($SkillPackage.Manifest)': missing publishConfig.skills"
    }
    if ($manifest.publishConfig.skills -is [string]) {
        throw "'$($SkillPackage.Manifest)': publishConfig.skills must be an array"
    }

    $configuredSkills = @($manifest.publishConfig.skills)
    foreach ($configuredSkill in $configuredSkills) {
        if ($configuredSkill -isnot [string] -or [string]::IsNullOrWhiteSpace($configuredSkill)) {
            throw "'$($SkillPackage.Manifest)': every publishConfig.skills entry must be a non-empty string"
        }
    }

    return [PSCustomObject]@{
        Skills = $configuredSkills
        Sources = @(Read-PackageSources $manifest $SkillPackage.Manifest)
    }
}

function Read-PackageSources {
    param(
        [PSCustomObject]$Manifest,
        [string]$ManifestPath
    )

    if ('config' -notin @($Manifest.PSObject.Properties.Name) -or
        'sources' -notin @($Manifest.config.PSObject.Properties.Name)) {
        return
    }

    $sources = @($Manifest.config.sources)
    foreach ($source in $sources) {
        if ($source -isnot [string] -or
            [string]::IsNullOrWhiteSpace($source) -or
            -not [Uri]::IsWellFormedUriString($source, [UriKind]::Absolute)) {
            throw "'${ManifestPath}': every config.sources entry must be an absolute URI"
        }
    }

    return $sources
}

function Read-RemoteFrontmatterName {
    param(
        [string]$SkillUrl,
        [string]$SkillFile
    )

    $content = Invoke-WebRequest -Uri $SkillUrl -Headers @{ 'User-Agent' = 'nesso-ai-skill-publisher' }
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

    $names = @(
        $lines[1..($closingIndex - 1)] |
            ForEach-Object {
                if ($_ -match '^name:\s*(.+?)\s*$') {
                    $Matches[1].Trim().Trim('"', "'")
                }
            }
    )
    if ($names.Count -ne 1) {
        throw "'$SkillFile': frontmatter must contain exactly one name"
    }
    return $names[0]
}

function ConvertTo-RawUri {
    param(
        [string]$Owner,
        [string]$Repository,
        [string]$Branch,
        [string]$Path
    )

    $encodedPath = ($Path -split '/' | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
    return "https://raw.githubusercontent.com/$Owner/$Repository/$Branch/$encodedPath"
}

function Resolve-RemoteSkillSource {
    param(
        [string]$Name,
        [string[]]$Sources,
        [string]$TemporaryRoot
    )

    $matches = @()
    foreach ($source in $Sources) {
        $sourceUri = [Uri]$source
        if ($sourceUri.Host -ne 'github.com') {
            throw "Cannot publish unsupported external source '$source'; expected a GitHub URL"
        }
        $segments = @($sourceUri.AbsolutePath.Trim('/') -split '/')
        if ($segments.Count -lt 2) {
            throw "Cannot parse GitHub repository from '$source'"
        }

        $owner = $segments[0]
        $repository = [IO.Path]::GetFileNameWithoutExtension($segments[1])
        $headers = @{ 'User-Agent' = 'nesso-ai-skill-publisher' }
        $repositoryApi = "https://api.github.com/repos/$owner/$repository"
        $repositoryInfo = Invoke-RestMethod -Uri $repositoryApi -Headers $headers
        $branch = $repositoryInfo.default_branch
        $tree = Invoke-RestMethod -Uri (
            "$repositoryApi/git/trees/$($branch)?recursive=1"
        ) -Headers $headers
        if ($tree.truncated) {
            throw "The GitHub tree for '$source' is truncated and cannot be published safely"
        }

        $skillFiles = @(
            $tree.tree |
                Where-Object { $_.type -eq 'blob' } |
                Where-Object { [IO.Path]::GetFileName($_.path) -eq 'SKILL.md' } |
                Select-Object -ExpandProperty path
        )
        $pathMatches = @(
            $skillFiles |
                Where-Object {
                    [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($_)) -eq $Name
                }
        )
        $candidates = if ($pathMatches.Count -gt 0) { $pathMatches } else { $skillFiles }
        foreach ($skillFile in $candidates) {
            $rawUri = ConvertTo-RawUri $owner $repository $branch $skillFile
            $remoteName = Read-RemoteFrontmatterName $rawUri $skillFile
            if ($remoteName -eq $Name) {
                $matches += [PSCustomObject]@{
                    Source = $source
                    Owner = $owner
                    Repository = $repository
                    Branch = $branch
                    Tree = $tree.tree
                    SkillFile = $skillFile
                }
            }
        }
    }

    if ($matches.Count -ne 1) {
        throw "Remote skill '$Name' matched $($matches.Count) sources; expected exactly one"
    }

    $match = $matches[0]
    $skillPrefix = [IO.Path]::GetDirectoryName($match.SkillFile).Replace(
        [IO.Path]::DirectorySeparatorChar,
        '/'
    )
    $destination = Join-Path $TemporaryRoot (
        "$Name-" + [Guid]::NewGuid().ToString('N')
    )
    New-Item -ItemType Directory -Path $destination | Out-Null
    $skillBlobs = @(
        $match.Tree |
            Where-Object {
                $_.type -eq 'blob' -and
                ($_.path -eq $skillPrefix -or $_.path.StartsWith("$skillPrefix/"))
            }
    )
    foreach ($blob in $skillBlobs) {
        if ($blob.mode -eq '120000') {
            throw "Remote skill '$Name' contains a symbolic link at '$($blob.path)'"
        }
        $relativePath = $blob.path.Substring($skillPrefix.Length).TrimStart('/')
        $target = Join-Path $destination ($relativePath -replace '/', [IO.Path]::DirectorySeparatorChar)
        $targetDirectory = Split-Path -Parent $target
        if (-not (Test-Path -LiteralPath $targetDirectory -PathType Container)) {
            New-Item -ItemType Directory -Path $targetDirectory -Force | Out-Null
        }
        $rawUri = ConvertTo-RawUri $match.Owner $match.Repository $match.Branch $blob.path
        Invoke-WebRequest -Uri $rawUri -OutFile $target `
            -Headers @{ 'User-Agent' = 'nesso-ai-skill-publisher' }
    }

    return Get-Item -LiteralPath $destination
}

function Resolve-SkillSource {
    param(
        [string]$Value,
        [IO.DirectoryInfo]$PackageDirectory,
        [string[]]$Sources,
        [string]$TemporaryRoot
    )

    $packageRoot = [IO.Path]::GetFullPath(
        $PackageDirectory.FullName
    ).TrimEnd([IO.Path]::DirectorySeparatorChar)
    $packagePrefix = $packageRoot + [IO.Path]::DirectorySeparatorChar
    $sourcePath = [IO.Path]::GetFullPath((Join-Path $PackageDirectory.FullName $Value))
    if (
        $sourcePath -ne $packageRoot -and
        -not $sourcePath.StartsWith($packagePrefix, [StringComparison]::OrdinalIgnoreCase)
    ) {
        throw "'$($PackageDirectory.FullName)': publishConfig.skills entry '$Value' escapes the package"
    }

    if (-not (Test-Path -LiteralPath $sourcePath) -and $Sources.Count -gt 0) {
        return Resolve-RemoteSkillSource $Value $Sources $TemporaryRoot
    }

    $item = Get-Item -LiteralPath $sourcePath
    if (-not $item.PSIsContainer) {
        if ($item.Name -ne 'SKILL.md') {
            throw "'$Value': source file must be named SKILL.md"
        }
        $item = $item.Directory
    }
    if (-not (Test-Path -LiteralPath (Join-Path $item.FullName 'SKILL.md') -PathType Leaf)) {
        throw "'$Value': missing SKILL.md"
    }
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "'$Value': symbolic links cannot be published"
    }

    $resolvedDeployedRoot = [IO.Path]::GetFullPath($deployedRoot)
    $resolvedSource = [IO.Path]::GetFullPath($item.FullName)
    $deployedPrefix = $resolvedDeployedRoot.TrimEnd([IO.Path]::DirectorySeparatorChar) +
        [IO.Path]::DirectorySeparatorChar
    if (
        $resolvedSource -eq $resolvedDeployedRoot -or
        $resolvedSource.StartsWith($deployedPrefix, [StringComparison]::OrdinalIgnoreCase)
    ) {
        throw "'$Value': skills/ contains deployed content, not a working source"
    }

    $links = Get-ChildItem -LiteralPath $resolvedSource -Force -Recurse |
        Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }
    if ($links) {
        throw "'$($links[0].FullName)': symbolic links cannot be published"
    }

    return Get-Item -LiteralPath $resolvedSource
}

function Read-SkillName {
    param([IO.DirectoryInfo]$SkillSource)

    $skillFile = Join-Path $SkillSource.FullName 'SKILL.md'
    $lines = Get-Content -LiteralPath $skillFile
    if ($lines.Count -eq 0 -or $lines[0].Trim() -ne '---') {
        throw "'${skillFile}': SKILL.md must begin with YAML frontmatter"
    }

    $closingIndex = -1
    for ($index = 1; $index -lt $lines.Count; $index++) {
        if ($lines[$index].Trim() -eq '---') {
            $closingIndex = $index
            break
        }
    }
    if ($closingIndex -lt 0) {
        throw "'${skillFile}': YAML frontmatter is not closed"
    }

    $metadata = if ($closingIndex -gt 1) {
        $lines[1..($closingIndex - 1)]
    }
    else {
        @()
    }
    $names = @(
        $metadata |
            ForEach-Object {
                if ($_ -match '^name:\s*([^#\s][^#]*?)\s*(?:#.*)?$') {
                    $Matches[1].Trim().Trim('"', "'")
                }
            }
    )
    $descriptions = @(
        $metadata |
            Where-Object { $_ -match '^description:\s*\S' }
    )
    if ($names.Count -ne 1) {
        throw "'${skillFile}': frontmatter must contain exactly one name"
    }
    if ($descriptions.Count -ne 1) {
        throw "'${skillFile}': frontmatter must contain exactly one non-empty description"
    }
    if ($names[0] -notmatch $skillNamePattern) {
        throw "'${skillFile}': skill name must contain lowercase letters, numbers, and hyphens"
    }

    return $names[0]
}

function Publish-Deployment {
    param(
        [PSCustomObject[]]$Publications
    )

    $temporaryRoot = Join-Path $repositoryRoot ('.skills-publish-' +
        [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temporaryRoot | Out-Null
    $stagedRoot = Join-Path $temporaryRoot 'next'
    $backup = Join-Path $temporaryRoot 'previous'
    New-Item -ItemType Directory -Path $stagedRoot | Out-Null
    $deployedMoved = $false

    try {
        foreach ($publication in $Publications) {
            $stagedSkill = Join-Path $stagedRoot (Split-Path -Leaf $publication.Destination)
            New-Item -ItemType Directory -Path $stagedSkill | Out-Null
            $sourceItems = @(Get-ChildItem -LiteralPath $publication.Source.FullName -Force)
            foreach ($sourceItem in $sourceItems) {
                Copy-Item -LiteralPath $sourceItem.FullName -Destination $stagedSkill -Recurse -Force
            }
        }

        if ($Publications.Count -eq 0) {
            New-Item -ItemType File -Path (Join-Path $stagedRoot '.gitkeep') | Out-Null
        }
        if (Test-Path -LiteralPath $deployedRoot) {
            Move-Item -LiteralPath $deployedRoot -Destination $backup
            $deployedMoved = $true
        }
        try {
            Move-Item -LiteralPath $stagedRoot -Destination $deployedRoot
        }
        catch {
            if ($deployedMoved) {
                Move-Item -LiteralPath $backup -Destination $deployedRoot
            }
            throw
        }
    }
    finally {
        if (Test-Path -LiteralPath $temporaryRoot) {
            Remove-Item -LiteralPath $temporaryRoot -Recurse -Force
        }
    }
}

try {
    $publications = @()
    $destinations = @{}
    $temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) (
        'publish-skills-' + [Guid]::NewGuid().ToString('N')
    )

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

    foreach ($skillPackage in $packages) {
        $configuration = Read-PublishSkills $skillPackage
        foreach ($configuredSkill in $configuration.Skills) {
            if (-not (Test-Path -LiteralPath $temporaryRoot)) {
                New-Item -ItemType Directory -Path $temporaryRoot | Out-Null
            }
            $skillSource = Resolve-SkillSource `
                $configuredSkill `
                $skillPackage.Directory `
                $configuration.Sources `
                $temporaryRoot
            $name = Read-SkillName $skillSource
            $destination = Join-Path $deployedRoot $name

            if ($destinations.ContainsKey($destination)) {
                throw "'$($skillSource.FullName)' and '$($destinations[$destination])' both publish as '$destination'"
            }
            $destinations[$destination] = $skillSource.FullName
            $publications += [PSCustomObject]@{
                Source = $skillSource
                Destination = $destination
            }
        }
    }

    foreach ($publication in $publications) {
        $action = if ($DryRun) { 'Would publish' } else { 'Publishing' }
        Write-Host "$action $($publication.Source.FullName) -> $($publication.Destination)"
    }

    if ($DryRun) {
        Write-Host "Validated $($publications.Count) skill(s); no files changed."
    }
    else {
        Publish-Deployment $publications
        Write-Host "Published $($publications.Count) skill(s)."
    }
}
catch {
    Write-Error $_.Exception.Message
    exit 1
}
finally {
    if ($temporaryRoot -and (Test-Path -LiteralPath $temporaryRoot)) {
        Remove-Item -LiteralPath $temporaryRoot -Recurse -Force
    }
}

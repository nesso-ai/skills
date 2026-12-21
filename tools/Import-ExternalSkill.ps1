#!/usr/bin/env pwsh

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Package,

    [Parameter(Mandatory)]
    [string]$Name,

    [string]$Destination,

    [switch]$Force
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
    if ('config' -notin @($manifest.PSObject.Properties.Name) -or
        'sources' -notin @($manifest.config.PSObject.Properties.Name)) {
        throw "'$($SkillPackage.Manifest)': config.sources is required to import external skills"
    }

    $sources = @($manifest.config.sources)
    foreach ($source in $sources) {
        if ($source -isnot [string] -or
            [string]::IsNullOrWhiteSpace($source) -or
            -not [Uri]::IsWellFormedUriString($source, [UriKind]::Absolute)) {
            throw "'$($SkillPackage.Manifest)': every config.sources entry must be an absolute URI"
        }
    }
    return $sources
}

function Read-FrontmatterValue {
    param(
        [string]$Content,
        [string]$Field
    )

    $lines = @($Content -split "\r?\n")
    if ($lines.Count -eq 0 -or $lines[0].Trim() -ne '---') {
        return
    }
    $closingIndex = -1
    for ($index = 1; $index -lt $lines.Count; $index++) {
        if ($lines[$index].Trim() -eq '---') {
            $closingIndex = $index
            break
        }
    }
    if ($closingIndex -lt 0) {
        return
    }

    $values = @(
        $lines[1..($closingIndex - 1)] |
            ForEach-Object {
                if ($_ -match ('^' + [regex]::Escape($Field) + ':\s*(.+?)\s*$')) {
                    $Matches[1].Trim().Trim('"', "'")
                }
            }
    )
    if ($values.Count -eq 1) {
        return $values[0]
    }
}

function Find-RemoteSkill {
    param(
        [string[]]$Sources,
        [string]$RequestedName
    )

    $matches = @()
    foreach ($source in $Sources) {
        $sourceUri = [Uri]$source
        if ($sourceUri.Host -ne 'github.com') {
            throw "Cannot import unsupported external source '$source'; expected a GitHub URL"
        }
        $segments = @($sourceUri.AbsolutePath.Trim('/') -split '/')
        if ($segments.Count -lt 2) {
            throw "Cannot parse GitHub repository from '$source'"
        }

        $owner = $segments[0]
        $repository = [IO.Path]::GetFileNameWithoutExtension($segments[1])
        $headers = @{ 'User-Agent' = 'nesso-ai-skill-importer' }
        $repositoryApi = "https://api.github.com/repos/$owner/$repository"
        $repositoryInfo = Invoke-RestMethod -Uri $repositoryApi -Headers $headers
        $branch = $repositoryInfo.default_branch
        $tree = Invoke-RestMethod -Uri (
            "$repositoryApi/git/trees/$($branch)?recursive=1"
        ) -Headers $headers
        if ($tree.truncated) {
            throw "The GitHub tree for '$source' is truncated and cannot be imported safely"
        }

        $skillFiles = @(
            $tree.tree |
                Where-Object { $_.type -eq 'blob' } |
                Where-Object { [IO.Path]::GetFileName($_.path) -eq 'SKILL.md' } |
                Select-Object -ExpandProperty path
        )
        foreach ($skillFile in $skillFiles) {
            $skillDirectoryName = [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($skillFile))
            if ($skillDirectoryName -ne $RequestedName) {
                continue
            }
            $encodedPath = ($skillFile -split '/' | ForEach-Object {
                    [Uri]::EscapeDataString($_)
                }) -join '/'
            $rawUri = "https://raw.githubusercontent.com/$owner/$repository/$branch/$encodedPath"
            $content = (Invoke-WebRequest -Uri $rawUri -Headers $headers).Content
            $frontmatterName = Read-FrontmatterValue $content 'name'
            if ($frontmatterName -eq $RequestedName) {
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
        throw "Remote skill '$RequestedName' matched $($matches.Count) sources; expected exactly one"
    }
    return $matches[0]
}

function Download-Skill {
    param(
        [PSCustomObject]$RemoteSkill,
        [string]$TargetDirectory
    )

    $skillPrefix = [IO.Path]::GetDirectoryName($RemoteSkill.SkillFile).Replace(
        [IO.Path]::DirectorySeparatorChar,
        '/'
    )
    $blobs = @(
        $RemoteSkill.Tree |
            Where-Object {
                $_.type -eq 'blob' -and
                $_.path.StartsWith("$skillPrefix/")
            }
    )
    $headers = @{ 'User-Agent' = 'nesso-ai-skill-importer' }
    foreach ($blob in $blobs) {
        if ($blob.mode -eq '120000') {
            throw "Remote skill contains a symbolic link at '$($blob.path)'"
        }
        $relativePath = $blob.path.Substring($skillPrefix.Length).TrimStart('/')
        $target = Join-Path $TargetDirectory (
            $relativePath -replace '/', [IO.Path]::DirectorySeparatorChar
        )
        $parent = Split-Path -Parent $target
        if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        $encodedPath = ($blob.path -split '/' | ForEach-Object {
                [Uri]::EscapeDataString($_)
            }) -join '/'
        $rawUri = "https://raw.githubusercontent.com/$($RemoteSkill.Owner)/$($RemoteSkill.Repository)/$($RemoteSkill.Branch)/$encodedPath"
        Invoke-WebRequest -Uri $rawUri -Headers $headers -OutFile $target
    }
}

try {
    $skillPackage = Resolve-Package $Package
    $sources = @(Get-PackageSources $skillPackage)
    $remoteSkill = Find-RemoteSkill $sources $Name
    $targetRoot = if ($Destination) { $Destination } else { $skillPackage.Directory.FullName }
    $targetDirectory = Join-Path $targetRoot $Name

    if ((Test-Path -LiteralPath $targetDirectory) -and -not $Force) {
        throw "'${targetDirectory}': destination already exists; use -Force to replace it"
    }

    $temporaryDirectory = Join-Path ([IO.Path]::GetTempPath()) (
        'import-skill-' + [Guid]::NewGuid().ToString('N')
    )
    New-Item -ItemType Directory -Path $temporaryDirectory | Out-Null
    try {
        $staged = Join-Path $temporaryDirectory $Name
        New-Item -ItemType Directory -Path $staged | Out-Null
        Download-Skill $remoteSkill $staged

        if (-not (Test-Path -LiteralPath $targetRoot -PathType Container)) {
            New-Item -ItemType Directory -Path $targetRoot -Force | Out-Null
        }
        if (Test-Path -LiteralPath $targetDirectory) {
            Remove-Item -LiteralPath $targetDirectory -Recurse -Force
        }
        Move-Item -LiteralPath $staged -Destination $targetDirectory
    }
    finally {
        if (Test-Path -LiteralPath $temporaryDirectory) {
            Remove-Item -LiteralPath $temporaryDirectory -Recurse -Force
        }
    }

    Write-Host "Imported $Name from $($remoteSkill.Source) to $targetDirectory"
    Write-Host "Add '$Name' to publishConfig.skills only after reviewing and adapting it."
}
catch {
    Write-Error $_.Exception.Message
    exit 1
}

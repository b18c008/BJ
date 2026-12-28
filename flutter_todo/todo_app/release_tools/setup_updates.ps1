$ErrorActionPreference = 'Stop'
$Project = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $Project
$Flutter = 'C:\Users\user\develop\flutter\bin\flutter.bat'
function Run([string]$Exe, [string[]]$Arguments) {
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Exe failed ($LASTEXITCODE)" }
}
function Write-Utf8([string]$Path,[string]$Text) {
    [IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))
}
try {
    if (!(Test-Path $Flutter) -or !(Test-Path 'pubspec.yaml') -or !(Test-Path 'lib\main.dart')) {
        throw 'Wrong project folder or Flutter SDK missing.'
    }
    $MainPath = Join-Path $Project 'lib\main.dart'
    $Main = [IO.File]::ReadAllText($MainPath)
    if ($Main -notmatch 'class\s+JournalApp\b' -or $Main -notmatch 'class\s+Journal\b') {
        throw 'This patch expects the existing Bullet Journal JournalApp/Journal classes.'
    }
    # Supports both the original compact code and dart-formatted code.
    $Anchor = [regex]"AppBar\s*\(\s*title\s*:\s*const\s+Text\s*\(\s*'BULLET JOURNAL  •  個人子彈筆記'\s*,?\s*\)"
    if ($Main -notmatch 'BjUpdateButton\(' -and $Anchor.Matches($Main).Count -ne 1) {
        throw 'AppBar changed. Add the updater action manually as described in README.'
    }
    $BackupRoot = Join-Path $env:LOCALAPPDATA 'BJ_DeveloperBackups'
    New-Item -ItemType Directory -Force $BackupRoot | Out-Null
    $Backup = Join-Path $BackupRoot ('bj_update_backup_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    New-Item -ItemType Directory -Path $Backup | Out-Null
    Copy-Item 'lib' $Backup -Recurse
    Copy-Item 'pubspec.yaml' $Backup
    if (Test-Path 'pubspec.lock') { Copy-Item 'pubspec.lock' $Backup }
    if (Test-Path 'android') { Copy-Item 'android' $Backup -Recurse -Exclude '.gradle','local.properties','build' }
    if (Test-Path 'windows') { Copy-Item 'windows' $Backup -Recurse }
    Write-Host "Backup: $Backup"
    if (!(Test-Path 'android\app\src\main\AndroidManifest.xml')) {
        throw 'Android project missing. Restore the existing Android project first.'
    }
    $Activities = @(Get-ChildItem 'android\app\src\main\kotlin' -Filter 'MainActivity.kt' -Recurse)
    if ($Activities.Count -ne 1) { throw 'Expected exactly one Kotlin MainActivity.' }
    $Activity = $Activities[0].FullName
    $OldActivity = [IO.File]::ReadAllText($Activity)
    $PackageMatch = [regex]::Match($OldActivity,'(?m)^\s*package\s+([A-Za-z_][\w.]*)\s*$')
    if (!$PackageMatch.Success) { throw 'Cannot identify Android package.' }
    if ($OldActivity -notmatch 'BJ_UPDATE_CHANNEL_V1' -and
        $OldActivity -notmatch 'class\s+MainActivity\s*:\s*FlutterActivity\(\)\s*(\{\s*\})?\s*$') {
        throw 'MainActivity contains custom code. Merge the template manually; not overwriting it.'
    }
    $Gradle = Join-Path $Project 'android\app\build.gradle.kts'
    if (!(Test-Path $Gradle)) { throw 'Expected Kotlin build.gradle.kts.' }
    if (!(Test-Path 'windows\CMakeLists.txt')) {
        Run $Flutter @('create','--platforms=windows','.')
    }
    # Restore main code if the platform-generator touched it.
    Write-Utf8 $MainPath $Main
    Run $Flutter @('pub','add','crypto','path_provider')
    $UpdateDir = Join-Path $Project 'lib\bj_update'
    New-Item -ItemType Directory -Force $UpdateDir | Out-Null
    Get-ChildItem (Join-Path $PSScriptRoot 'lib') -Filter '*.dart.template' | ForEach-Object {
        Copy-Item $_.FullName (Join-Path $UpdateDir ($_.Name -replace '\.template$','')) -Force
    }
    $Button = Join-Path $UpdateDir 'update_button.dart'
    if ($Main -notmatch 'package:material_ui/material_ui.dart') {
        Write-Utf8 $Button (([IO.File]::ReadAllText($Button)).Replace('package:material_ui/material_ui.dart','package:flutter/material.dart'))
    }
    if ($Main -notmatch 'BjUpdateButton\(') {
        $Main = $Anchor.Replace($Main, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $m.Value + ', actions: const [BjUpdateButton()]' }, 1)
        $Main = "import 'bj_update/update_button.dart';" + [Environment]::NewLine + $Main
    }
    Write-Utf8 $MainPath $Main
    $Native = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'templates\MainActivity.kt.template'))
    Write-Utf8 $Activity ($Native.Replace('@@PACKAGE@@',$PackageMatch.Groups[1].Value))
    $GradleText = [IO.File]::ReadAllText($Gradle)
    if ($GradleText -notmatch 'androidx\.core:core:') {
        $GradleText += "`r`ndependencies { implementation(`"androidx.core:core:1.15.0`") }`r`n"
        Write-Utf8 $Gradle $GradleText
    }
    $ManifestPath = Join-Path $Project 'android\app\src\main\AndroidManifest.xml'
    [xml]$Xml = [IO.File]::ReadAllText($ManifestPath)
    $Ns = 'http://schemas.android.com/apk/res/android'
    $Root = $Xml.DocumentElement
    foreach ($Permission in @('android.permission.INTERNET','android.permission.REQUEST_INSTALL_PACKAGES')) {
        $Exists = @($Root.SelectNodes('uses-permission') | Where-Object { $_.GetAttribute('name',$Ns) -eq $Permission })
        if ($Exists.Count -eq 0) {
            $Node = $Xml.CreateElement('uses-permission')
            $Node.SetAttribute('name',$Ns,$Permission)
            [void]$Root.PrependChild($Node)
        }
    }
    $App = $Root.SelectSingleNode('application')
    $Authority = '${applicationId}.bj_updates'
    $Provider = @($App.SelectNodes('provider') | Where-Object { $_.GetAttribute('authorities',$Ns) -eq $Authority })
    if ($Provider.Count -eq 0) {
        $Node = $Xml.CreateElement('provider')
        $Node.SetAttribute('name',$Ns,($PackageMatch.Groups[1].Value + '.BjUpdateProvider'))
        $Node.SetAttribute('authorities',$Ns,$Authority)
        $Node.SetAttribute('exported',$Ns,'false')
        $Node.SetAttribute('grantUriPermissions',$Ns,'true')
        $Meta = $Xml.CreateElement('meta-data')
        $Meta.SetAttribute('name',$Ns,'android.support.FILE_PROVIDER_PATHS')
        $Meta.SetAttribute('resource',$Ns,'@xml/bj_update_paths')
        [void]$Node.AppendChild($Meta)
        [void]$App.AppendChild($Node)
    }
    $Xml.Save($ManifestPath)
    $XmlDir = Join-Path $Project 'android\app\src\main\res\xml'
    New-Item -ItemType Directory -Force $XmlDir | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'templates\bj_update_paths.xml') $XmlDir -Force
    # Keep stored data, app IDs, and the existing Android signing config.
    $IgnorePath = Join-Path $Project '.gitignore'
    $Ignore = if (Test-Path $IgnorePath) { [IO.File]::ReadAllText($IgnorePath) } else { '' }
    if ($Ignore -notmatch '(?m)^\# BJ update tooling$') {
        Write-Utf8 $IgnorePath ($Ignore + "`r`n# BJ update tooling`r`n/build/`r`n*.jks`r`n*.keystore`r`nkey.properties`r`n/local.properties`r`n/android/local.properties`r`n*.apk`r`n")
    }
    Run (Join-Path (Split-Path $Flutter -Parent) 'dart.bat') @('format','lib','test')
    Run $Flutter @('analyze','--no-fatal-infos','--no-fatal-warnings')
    Write-Host 'Setup complete. Run publish.bat when ready.' -ForegroundColor Green
    exit 0
} catch {
    Write-Host $_ -ForegroundColor Red
    Write-Host 'Setup stopped. Check the error and backup before retrying.'
    exit 1
}

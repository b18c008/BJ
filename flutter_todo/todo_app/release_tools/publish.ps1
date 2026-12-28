$ErrorActionPreference = 'Stop'
$Project = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $Project
$Repo = 'b18c008/BJ'
$Flutter = 'C:\Users\user\develop\flutter\bin\flutter.bat'
$Sdk = 'C:\Users\user\develop\Android\Sdk'
function Run([string]$Exe,[string[]]$Arguments) {
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Exe failed ($LASTEXITCODE)" }
}
function Capture([string]$Exe,[string[]]$Arguments) {
    $Output = & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Exe failed ($LASTEXITCODE)" }
    return ($Output -join "`n")
}
function Write-Utf8([string]$Path,[string]$Text) {
    [IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))
}
function Asset([string]$Path) {
    return @{name=(Split-Path $Path -Leaf);size=(Get-Item $Path).Length;sha256=(Get-FileHash $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
}
function ApkIdentity([string]$Path) {
    $Badging = Capture $Aapt @('dump','badging',$Path)
    $M = [regex]::Match($Badging,"package: name='([^']+)' versionCode='(\d+)'")
    if (!$M.Success) { throw "Cannot read APK identity: $Path" }
    $Sign = Capture $ApkSigner @('verify','--print-certs',$Path)
    $Fingerprints = @([regex]::Matches($Sign,'(?im)^Signer #\d+ certificate SHA-256 digest:\s*([a-f0-9]{64})\s*$'))
    if ($Fingerprints.Count -ne 1) { throw 'Expected exactly one verified Android signer.' }
    return @{package=$M.Groups[1].Value;build=[int]$M.Groups[2].Value;signer=$Fingerprints[0].Groups[1].Value.ToLowerInvariant()}
}
$OriginalSpec = $null
$Committed = $false
$DraftCreated = $false
$Tag = ''
try {
    if (!(Test-Path 'lib\bj_update\update_button.dart') -or !(Test-Path 'windows\CMakeLists.txt') -or ((Get-Content 'lib\main.dart' -Raw) -notmatch 'BjUpdateButton\(')) {
        throw 'Run setup_updates.bat first.'
    }
    if (!(Test-Path $Flutter)) { throw 'Flutter SDK not found.' }
    $Gh = (Get-Command gh.exe -ErrorAction Stop).Source
    $Git = (Get-Command git.exe -ErrorAction Stop).Source
    $Iscc = @(
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 7\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 7\ISCC.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 7\ISCC.exe')
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (!$Iscc) {
        $Found = Get-Command ISCC.exe -ErrorAction SilentlyContinue
        if ($Found) { $Iscc = $Found.Source }
    }
    if (!$Iscc) { throw 'Inno Setup ISCC.exe not found. Install it first or add its directory to PATH.' }
    if ($env:ANDROID_HOME) { $Sdk = $env:ANDROID_HOME }
    $Aapt = Join-Path $Sdk 'build-tools\36.0.0\aapt.exe'
    $ApkSigner = Join-Path $Sdk 'build-tools\36.0.0\apksigner.bat'
    if (!(Test-Path $Aapt) -or !(Test-Path $ApkSigner)) { throw 'Android Build-Tools 36.0.0 missing.' }
    $Remote = Capture $Git @('remote','get-url','origin')
    if ($Remote -notmatch '^(https://github\.com/|git@github\.com:)b18c008/BJ(?:\.git)?/?$') { throw 'origin must point to b18c008/BJ.' }
    if ((Capture $Git @('branch','--show-current')).Trim() -ne 'main') { throw 'Switch to main first.' }
    if ((Capture $Git @('diff','--cached','--name-only')).Trim()) { throw 'Commit or unstage existing staged changes first.' }
    Run $Gh @('auth','status','--hostname','github.com')
    if ((Capture $Gh @('repo','view',$Repo,'--json','visibility','--jq','.visibility')).Trim() -ne 'PUBLIC') {
        throw 'Updater requires a public BJ release repository; refusing to publish from a private repo.'
    }
    Run $Git @('fetch','origin','main','--tags')
    $Behind = (Capture $Git @('rev-list','--count','HEAD..origin/main')).Trim()
    if ($Behind -ne '0') { throw 'Local main is behind remote. Pull/merge first.' }
    $Root = (Capture $Git @('rev-parse','--show-toplevel')).Trim()
    $OriginalSpec = [IO.File]::ReadAllText((Join-Path $Project 'pubspec.yaml'))
    $VersionMatch = [regex]::Match($OriginalSpec,'(?m)^version:[ \t]*(\d+\.\d+\.\d+)\+(\d+)[ \t]*\r?$')
    if (!$VersionMatch.Success) { throw 'pubspec.yaml needs version: X.Y.Z+BUILD' }
    $CurrentVersion = [version]$VersionMatch.Groups[1].Value
    $CurrentBuild = [int]$VersionMatch.Groups[2].Value
    $Reference = $null
    $LatestVersion = $CurrentVersion
    $Releases = ConvertFrom-Json (Capture $Gh @('release','list','--repo',$Repo,'--limit','100','--json','tagName,isLatest,isDraft,isPrerelease'))
    $Latest = @($Releases | Where-Object { $_.isLatest -and !$_.isDraft -and !$_.isPrerelease }) | Select-Object -First 1
    if ($Latest) {
        $Meta = ConvertFrom-Json (Capture $Gh @('release','view',$Latest.tagName,'--repo',$Repo,'--json','assets'))
        if (@($Meta.assets | Where-Object {$_.name -eq 'update.json'}).Count -eq 1) {
            $Temp = Join-Path ([IO.Path]::GetTempPath()) ('bj_prev_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory $Temp | Out-Null
            try {
                Run $Gh @('release','download',$Latest.tagName,'--repo',$Repo,'--pattern','update.json','--dir',$Temp)
                $Prev = Get-Content (Join-Path $Temp 'update.json') -Raw | ConvertFrom-Json
                if ($Prev.schema -ne 1 -or !$Prev.androidPackage -or !$Prev.androidSigner -or !$Prev.build) { throw 'Latest update.json is invalid.' }
                $Reference = @{package=[string]$Prev.androidPackage;signer=[string]$Prev.androidSigner;build=[int]$Prev.build}
                if ([version]$Prev.version -gt $LatestVersion) { $LatestVersion = [version]$Prev.version }
            } finally { Remove-Item $Temp -Recurse -Force }
        }
    }
    if (!$Reference) {
        $OldApk = Join-Path $Root 'APK\BulletJournal-V1.0.2.apk'
        if (!(Test-Path $OldApk)) {
            $OldApk = Read-Host 'Path to ORIGINAL previously published APK (required to preserve installs)'
            $OldApk = $OldApk.Trim('"')
        }
        if (!(Test-Path -LiteralPath $OldApk -PathType Leaf)) { throw 'Original APK missing; cannot verify continuity.' }
        $Reference = ApkIdentity $OldApk
        if ($Reference.signer -notmatch '^[a-f0-9]{64}$') { throw 'Could not establish Android signer.' }
    }
    if ($LatestVersion -lt [version]'1.0.2') { $LatestVersion = [version]'1.0.2' }
    $DefaultVersion = "$($LatestVersion.Major).$($LatestVersion.Minor).$($LatestVersion.Build + 1)"
    $Version = Read-Host "New version [default $DefaultVersion]"
    if (!$Version) { $Version = $DefaultVersion }
    if ($Version -notmatch '^\d+\.\d+\.\d+$' -or [version]$Version -le $LatestVersion) { throw 'Version must increase (X.Y.Z).' }
    $Build = [Math]::Max($CurrentBuild,[int]$Reference.build) + 1
    if ($Build -gt 65535) { throw 'Build number exceeds the Windows 16-bit version field.' }
    if (@($Version.Split('.') | Where-Object { [int]$_ -gt 65535 }).Count -gt 0) { throw 'Windows version component exceeds 65535.' }
    $Tag = "v$Version"
    if (@($Releases | Where-Object {$_.tagName -eq $Tag}).Count -gt 0) { throw 'Release tag already exists; use another version.' }
    if ((Capture $Git @('tag','--list',$Tag)).Trim()) { throw 'Git tag already exists; choose another version.' }
    $Out = Join-Path $Project "build\bj_release\$Tag"
    if (Test-Path $Out) { throw "Output already exists: $Out; move old output before retrying." }
    Write-Host "Release: $Tag / build $Build / $Repo"
    Write-Host "Android identity to preserve: $($Reference.package) / $($Reference.signer)"
    Write-Host 'This will build both platforms, commit project files, push main, and publish a PUBLIC release.'
    if ((Read-Host 'Type YES to proceed') -cne 'YES') { throw 'Cancelled.' }
    $SpecPath = Join-Path $Project 'pubspec.yaml'
    $NewSpec = [regex]::Replace($OriginalSpec,'(?m)^version:[ \t]*\d+\.\d+\.\d+\+\d+[ \t]*(?=\r?$)',"version: $Version+$Build")
    if ($NewSpec -eq $OriginalSpec) { throw 'Could not update pubspec version.' }
    Write-Utf8 $SpecPath $NewSpec
    Run $Flutter @('pub','get')
    Run $Flutter @('analyze','--no-fatal-infos','--no-fatal-warnings')
    Run $Flutter @('test')
    $Defines = @("--dart-define=BJ_VERSION=$Version","--dart-define=BJ_BUILD=$Build","--build-name=$Version","--build-number=$Build")
    Run $Flutter (@('build','windows','--release') + $Defines)
    $Win = Join-Path $Project 'build\windows\x64\runner\Release'
    if (!(Test-Path (Join-Path $Win 'flutter_windows.dll')) -or !(Test-Path (Join-Path $Win 'data'))) { throw 'Windows release DLL/data missing.' }
    $Executables = @(Get-ChildItem $Win -Filter '*.exe' -File)
    if ($Executables.Count -ne 1) { throw 'Expected one Windows application EXE.' }
    $ExeName = $Executables[0].Name
    Run $Flutter (@('build','apk','--release') + $Defines)
    $Apk = Join-Path $Project 'build\app\outputs\flutter-apk\app-release.apk'
    $Id = ApkIdentity $Apk
    if ($Id.package -cne $Reference.package -or $Id.signer -cne $Reference.signer) {
        throw 'APK package/signing certificate changed. Original users cannot update; restore original signing config/key.'
    }
    if ($Id.build -ne $Build -or $Build -le $Reference.build) { throw 'APK versionCode mismatch.' }
    $Out = Join-Path $Project "build\bj_release\$Tag"
    if (Test-Path $Out) { throw "Output already exists: $Out; move old output before retrying." }
    New-Item -ItemType Directory $Out | Out-Null
    $Bundle = Join-Path $Out 'win_bundle'
    Copy-Item $Win $Bundle -Recurse
    # Includes app-local Microsoft redistributable DLLs (from authorized VS redist directory).
    $VsWhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (!(Test-Path $VsWhere)) { throw 'vswhere.exe not found; Visual Studio C++ workload required.' }
    $Vs = Capture $VsWhere @('-latest','-prerelease','-products','*','-requires','Microsoft.VisualStudio.Component.VC.Tools.x86.x64','-property','installationPath')
    $Vs = $Vs.Trim()
    if (!$Vs) { throw 'Visual Studio C++ workload not found.' }
    $Redist = Join-Path $Vs 'VC\Redist\MSVC'
    $Crt = Get-ChildItem $Redist -Directory -Recurse -Filter 'Microsoft.VC*.CRT' |
        Where-Object { $_.Parent.Name -eq 'x64' -and $_.FullName -notmatch 'debug_nonredist' } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (!$Crt) { throw 'VS x64 redistributable CRT directory missing.' }
    Copy-Item (Join-Path $Crt.FullName '*.dll') $Bundle -Force
    foreach ($Name in @('msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll','flutter_windows.dll')) {
        if (!(Test-Path (Join-Path $Bundle $Name))) { throw "Missing DLL: $Name" }
    }
    # Keep the full Flutter output, including data and plugin DLLs.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $Zip = Join-Path $Out 'BulletJournal-Windows-Portable.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($Bundle,$Zip,[IO.Compression.CompressionLevel]::Optimal,$false)
    $Iss = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'templates\installer.iss'))
    $IssPath = Join-Path $Out 'installer.iss'
    Write-Utf8 $IssPath ($Iss.Replace('@@VERSION@@',$Version).Replace('@@EXE@@',$ExeName))
    Run $Iscc @($IssPath)
    $Setup = Join-Path $Out 'BulletJournal-Windows-Setup.exe'
    $Android = Join-Path $Out 'BulletJournal-Android.apk'
    if (!(Test-Path $Setup)) { throw 'Installer output missing.' }
    Copy-Item $Apk $Android
    $Manifest = Join-Path $Out 'update.json'
    $Doc = @{schema=1;version=$Version;build=$Build;androidPackage=$Id.package;androidSigner=$Id.signer;
        files=@{windows=(Asset $Setup);android=(Asset $Android);portable=(Asset $Zip)}}
    Write-Utf8 $Manifest ($Doc | ConvertTo-Json -Depth 5)
    Write-Host "Builds ready: $Out" -ForegroundColor Green
    # Only commit project source/config paths, not caches, APKs, downloaded installers, or SDKs.
    Run $Git @('add','--','lib','test','android','windows','pubspec.yaml','pubspec.lock','.gitignore','release_tools')
    $Staged = Capture $Git @('diff','--cached','--name-only')
    if ($Staged -match '(?im)(^|/)(key\.properties|local\.properties|\.env(?:\.[^/]+)?|[^/]+\.(?:jks|keystore|pfx|p12|pem|apk|aab))$') {
        throw 'Potential protected/signing file staged; review git status and unstage it before retry.'
    }
    Run $Git @('diff','--cached','--stat')
    Write-Host 'Review the source changes above. The release is public; do not publish secrets.'
    if ((Read-Host 'Type YES to commit, push and publish') -cne 'YES') { throw 'Cancelled before publishing.' }
    if ($Staged.Trim()) { Run $Git @('commit','-m',"Release Bullet Journal $Tag ($Build)") }
    $Committed = $true
    Run $Git @('push','origin','main')
    $Commit = (Capture $Git @('rev-parse','HEAD')).Trim()
    # Upload all assets to a draft before exposing the latest version to clients.
    Run $Gh @('release','create',$Tag,$Setup,$Zip,$Android,$Manifest,'--repo',$Repo,'--target',$Commit,'--draft','--title',"Bullet Journal $Tag",'--notes',"Windows + Android release. Build $Build.")
    $DraftCreated = $true
    $Assets = ConvertFrom-Json (Capture $Gh @('release','view',$Tag,'--repo',$Repo,'--json','assets,isDraft'))
    foreach ($File in @($Setup,$Zip,$Android,$Manifest)) {
        $N = Split-Path $File -Leaf
        $Matches = @($Assets.assets | Where-Object { $_.name -eq $N -and $_.size -eq (Get-Item $File).Length })
        if ($Matches.Count -ne 1) { throw "Release asset missing/wrong size: $N" }
    }
    Run $Gh @('release','edit',$Tag,'--repo',$Repo,'--draft=false','--latest')
    Write-Host "Published: https://github.com/$Repo/releases/tag/$Tag" -ForegroundColor Green
    Write-Host "Local files: $Out"
    exit 0
} catch {
    Write-Host $_ -ForegroundColor Red
    # Do not automatically roll back committed or staged changes, delete drafts, or force push.
    if ($DraftCreated) { Write-Host "Inspect the draft $Tag on GitHub Releases; it may be recoverable." }
    if (!$Committed) {
        Write-Host 'No source commit confirmed. Review git status and pubspec.yaml before retrying.'
    }
    Write-Host 'Publication stopped. No success claim; inspect the output and GitHub release state.'
    exit 1
}

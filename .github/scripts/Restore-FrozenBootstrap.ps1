[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$SourceRoot,[Parameter(Mandatory=$true)][string]$ExpectedRepository)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$Workspace=[IO.Path]::GetFullPath($SourceRoot)
$manifestPath=Join-Path $Workspace 'etc/security/signing/frozen-bootstrap.json'
if(!(Test-Path -LiteralPath $manifestPath -PathType Leaf)){throw 'Frozen Bootstrap manifest missing from pinned Workspace'}
$manifest=Get-Content -LiteralPath $manifestPath -Raw|ConvertFrom-Json
$deliveryCommit=[string]$manifest.delivery_commit
$sourceWorkspaceSha=[string]$manifest.source_workspace_sha
$expectedExeSha='841713d8e6484840fa85e470859c21a9bbb783075930941dbabbd2e3328fc388'
$expectedExeSize=[int64]221496
$assetTag='kyron-frozen-bootstrap-841713d8e648'
$assetName='kyron-frozen-bootstrap-841713d8e648.zip'
$expectedAssetSha='fa5c479c5a1d2daac5e24e235fd983aaefeb3707cd9367729a40fb0355c0f717'
$expectedAssetSize=[int64]110652
if($ExpectedRepository -cne 'pvtkyron/Workspace'){throw 'Frozen Bootstrap asset repository differs from the pinned private Workspace repository'}
if($deliveryCommit.Length -ne 40 -or $sourceWorkspaceSha -cne $deliveryCommit){throw 'Frozen Bootstrap source provenance pin is invalid'}
if(([string]$manifest.artifact_sha256).ToLowerInvariant() -cne $expectedExeSha -or [int64]$manifest.signed_size -ne $expectedExeSize){throw 'Frozen Bootstrap executable pin differs from the approved frozen manifest'}
$gitApplication=(Get-Command git -CommandType Application -ErrorAction Stop|Select-Object -First 1).Source
$checkoutHeaders=@(& $gitApplication -C $Workspace config --includes --get-all http.https://github.com/.extraheader)
if($LASTEXITCODE -ne 0 -or $checkoutHeaders.Count -ne 1){throw 'Authenticated frozen Bootstrap checkout header unavailable'}
$authorizationMatch=[regex]::Match([string]$checkoutHeaders[0],'(?i)^AUTHORIZATION:\s*(?<value>basic [A-Za-z0-9+/=]+)$')
if(!$authorizationMatch.Success){throw 'Authenticated frozen Bootstrap checkout header rejected'}
$authorization=$authorizationMatch.Groups['value'].Value
Write-Host "::add-mask::$authorization"
$apiHeaders=@{Authorization=$authorization;Accept='application/vnd.github+json';'X-GitHub-Api-Version'='2022-11-28'}
$base='https://api.github.com/repos/'+$ExpectedRepository
try{$tagRef=Invoke-RestMethod -Uri ($base+'/git/ref/tags/'+$assetTag) -Headers $apiHeaders}catch{throw 'Unable to read private frozen Bootstrap tag metadata'}
if(([string]$tagRef.object.sha).Trim() -cne $deliveryCommit){throw 'Frozen Bootstrap tag does not point to the pinned delivery source commit'}
try{$releaseRows=Invoke-RestMethod -Uri ($base+'/releases?per_page=100') -Headers $apiHeaders}catch{throw 'Unable to read private frozen Bootstrap release metadata'}
if($releaseRows -isnot [array]){throw 'Frozen Bootstrap release catalog must be a JSON array'}
$release=@(@($releaseRows)|Where-Object tag_name -eq $assetTag)
if($release.Count -ne 1 -or !$release[0].draft -or !$release[0].prerelease){throw 'Pinned frozen Bootstrap private draft release is missing or has unexpected state'}
$asset=@($release[0].assets|Where-Object name -eq $assetName)
if($asset.Count -ne 1 -or [int64]$asset[0].size -ne $expectedAssetSize -or [string]$asset[0].digest -cne ('sha256:'+$expectedAssetSha)){throw 'Frozen Bootstrap release asset digest or size pin mismatch'}
$runSuffix=if($env:GITHUB_RUN_ID){$env:GITHUB_RUN_ID}else{[guid]::NewGuid().ToString('N')}
$downloadRoot=Join-Path ([IO.Path]::GetTempPath()) ('kyron-frozen-bootstrap-'+$runSuffix)
New-Item -ItemType Directory -Force -Path $downloadRoot|Out-Null
$zip=Join-Path $downloadRoot $assetName
$downloadHeaders=@{Authorization=$authorization;Accept='application/octet-stream';'X-GitHub-Api-Version'='2022-11-28'}
try{Invoke-WebRequest -Uri ($base+'/releases/assets/'+$asset[0].id) -Headers $downloadHeaders -OutFile $zip}catch{throw 'Unable to download pinned private frozen Bootstrap delivery'}
if(!(Test-Path -LiteralPath $zip -PathType Leaf)){throw 'Downloaded frozen Bootstrap archive missing'}
$zipHash=(Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
if($zipHash -cne $expectedAssetSha -or [int64](Get-Item -LiteralPath $zip).Length -ne $expectedAssetSize){throw 'Downloaded frozen Bootstrap archive hash or size mismatch'}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive=[IO.Compression.ZipFile]::OpenRead($zip)
try{
    $entries=@($archive.Entries|Where-Object{!$_.FullName.EndsWith('/')}|ForEach-Object{$_.FullName.Replace('\','/')}|Sort-Object)
    $expected=@('Distribution/client-apps/Bootstrap.exe','Distribution/client-apps/Bootstrap.release.json','Distribution/release-state/bootstrap-delivery-v1.json'|Sort-Object)
    if($entries.Count -ne 3 -or ($entries -join '|') -cne ($expected -join '|')){throw 'Frozen Bootstrap archive contains unexpected paths or Git objects'}
}finally{$archive.Dispose()}
$extractRoot=Join-Path $downloadRoot 'extract'
Expand-Archive -LiteralPath $zip -DestinationPath $extractRoot -Force
$stagedRoot=Join-Path $extractRoot 'Distribution'
$stagedExe=Join-Path $stagedRoot 'client-apps/Bootstrap.exe'
$stagedReport=Join-Path $stagedRoot 'client-apps/Bootstrap.release.json'
$stagedDelivery=Join-Path $stagedRoot 'release-state/bootstrap-delivery-v1.json'
foreach($path in @($stagedExe,$stagedReport,$stagedDelivery)){if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw "Frozen Bootstrap archive is missing required file: $path"}}
$exeHash=(Get-FileHash -LiteralPath $stagedExe -Algorithm SHA256).Hash.ToLowerInvariant()
$exeSize=[int64](Get-Item -LiteralPath $stagedExe).Length
if($exeHash -cne $expectedExeSha -or $exeSize -ne $expectedExeSize){throw 'Frozen Bootstrap executable differs from its pinned signed identity'}
$report=Get-Content -LiteralPath $stagedReport -Raw|ConvertFrom-Json
$delivery=Get-Content -LiteralPath $stagedDelivery -Raw|ConvertFrom-Json
if(([string]$report.sha256).ToLowerInvariant() -cne $exeHash -or [int64]$report.signed_size -ne $exeSize){throw 'Frozen Bootstrap release report identity mismatch'}
if(([string]$delivery.workspace_sha).ToLowerInvariant() -cne $sourceWorkspaceSha.ToLowerInvariant() -or ([string]$delivery.exe_sha256).ToLowerInvariant() -cne $exeHash){throw 'Frozen Bootstrap delivery provenance mismatch'}
$pantry=Join-Path $Workspace 'etc/Distribution'
$restoreFiles=@(
    @{Source=$stagedExe;Destination=(Join-Path $pantry 'client-apps/Bootstrap.exe')},
    @{Source=$stagedReport;Destination=(Join-Path $pantry 'client-apps/Bootstrap.release.json')},
    @{Source=$stagedDelivery;Destination=(Join-Path $pantry 'release-state/bootstrap-delivery-v1.json')}
)
foreach($file in $restoreFiles){
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $file.Destination)|Out-Null
    Copy-Item -LiteralPath $file.Source -Destination $file.Destination -Force
}
$assert=Join-Path $Workspace 'etc/publishing/Assert-FrozenBootstrap.ps1'
if(!(Test-Path -LiteralPath $assert -PathType Leaf)){throw 'Canonical frozen Bootstrap assertion script missing'}
& $assert -PantryPath $pantry
if(!$?){throw 'Restored frozen Bootstrap failed canonical signature and provenance verification'}
Write-Host "[WORKSPACE/BOOTSTRAP/RESTORE][OK] tag=$assetTag exe=$exeHash archive=$zipHash" -ForegroundColor Green

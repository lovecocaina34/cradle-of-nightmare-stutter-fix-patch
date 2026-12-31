# SPDX-License-Identifier: GPL-2.0-only
# Prepare the authorized, strictly scoped restoration bundle.
[CmdletBinding()]
param([string]$PatchRoot,[string]$DepotRoot,[switch]$VerifyOnly)
$ErrorActionPreference='Stop'
$names=@('Items','Armors','MapInfos','Map039','Map254','Map450','Map453')
$sprite='乐晴-蕾克.png'
$expected=@($names|ForEach-Object {"Data/$_.rvdata2"})+@("Graphics/Characters/$sprite")
if($DepotRoot){
 # Retained for local development with the player's own historical depot.
 $inputRoot=(Resolve-Path -LiteralPath $DepotRoot).Path
}else{
 $inputRoot=Join-Path $PSScriptRoot 'restored-content'
 $metadata=Join-Path $inputRoot 'bundle.json'
 if(!(Test-Path -LiteralPath $metadata -PathType Leaf)){throw 'Restoration bundle missing. Re-download the complete patch archive.'}
 $manifest=Get-Content -LiteralPath $metadata -Raw -Encoding utf8|ConvertFrom-Json
 if($manifest.sourceManifest -ne '4209558294980981136' -or @($manifest.files).Count -ne $expected.Count){throw 'Unexpected restoration bundle manifest.'}
 foreach($rel in $expected){
  $records=@($manifest.files|Where-Object path -ceq $rel)
  if($records.Count -ne 1){throw "Incorrect restoration manifest entry: $rel"}
  $f=Join-Path $inputRoot $rel
  if(!(Test-Path -LiteralPath $f -PathType Leaf)){throw "Missing restoration asset: $rel"}
  $rec=$records[0]
  if((Get-Item -LiteralPath $f).Length -ne $rec.bytes -or (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ine $rec.sha256){throw "Restoration asset checksum failed: $rel"}
 }
}
foreach($rel in $expected){if(!(Test-Path -LiteralPath (Join-Path $inputRoot $rel) -PathType Leaf)){throw "Missing restoration asset: $rel"}}
if($VerifyOnly){Write-Host 'Restoration inputs verified.';return}
if(!$PatchRoot){throw 'PatchRoot is required to provision restoration files.'}
$patch=(Resolve-Path -LiteralPath $PatchRoot).Path
$src=Join-Path $inputRoot "Graphics\Characters\$sprite"
foreach($lang in @('en_us','zh_cn')){
 $folder=Join-Path $patch $lang
 if(!(Test-Path -LiteralPath (Join-Path $folder 'Data\Scripts.rvdata2') -PathType Leaf)){throw "Not a patch installation: $folder"}
 if(!(Test-Path -LiteralPath (Join-Path $folder 'mkxp.json') -PathType Leaf)){throw "Not a mkxp-z installation: $folder"}
 $dest=Join-Path $folder "Graphics\Characters\$sprite"
 if(Test-Path -LiteralPath $dest){
  if((Get-FileHash -LiteralPath $dest).Hash -ne (Get-FileHash -LiteralPath $src).Hash){throw "Refusing to overwrite different sprite: $dest"}
 }
}
$source=Join-Path $patch 'RestoredContent\Source'
New-Item -ItemType Directory -Path $source -Force|Out-Null
foreach($name in $names){
 $sourceFile=Join-Path $inputRoot "Data\$name.rvdata2"
 $target=Join-Path $source "$name.rvdata2"
 Copy-Item -LiteralPath $sourceFile -Destination $target -Force
 if((Get-FileHash -LiteralPath $sourceFile).Hash -ne (Get-FileHash -LiteralPath $target).Hash){throw "Restoration data verification failed: $name"}
}
foreach($lang in @('en_us','zh_cn')){
 $dest=Join-Path $patch "$lang\Graphics\Characters\$sprite"
 if(!(Test-Path -LiteralPath $dest)){Copy-Item -LiteralPath $src -Destination $dest}
}
$notice=Join-Path $PSScriptRoot 'restored-content\ASSET-NOTICE.md'
if(Test-Path -LiteralPath $notice){Copy-Item -LiteralPath $notice -Destination (Join-Path $patch 'RestoredContent\ASSET-NOTICE.md') -Force}
Write-Host 'Restored content prepared. F1 on the title screen is the only activation step.'

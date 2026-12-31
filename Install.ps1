# SPDX-License-Identifier: GPL-2.0-only
# Locally reconstructs the patch using the user's installed Steam files and an unmodified, bundled mkxp-z build.
[CmdletBinding()]
param(
 [string]$GameRoot,
 [string]$MkxpRoot,
 [string]$Destination,
 [string]$FfmpegPath,
 [string]$RestoredDepotRoot,
 [switch]$VerifyOnly,
 [switch]$AllowUntestedRuntime,
 [switch]$SkipAudioFix,
 [switch]$SkipLatencyFix,
 [switch]$FreshSaves,
 [switch]$DisableExperimentalFixes,
 [switch]$EnableLightDiagnostics,
 [switch]$EnableDiagnostics,
 [switch]$Interactive,
 [switch]$NoShortcut
)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSVersion.Major -lt 7){throw 'PowerShell 7 is required. Double-click Install.cmd instead.'}
$runtimeHash='233170C03B2C3B3E31B644ECFBE1A528E9A956BB6A82D283899D7E45FCD10695'
$specs=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'script-edits.json') -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
$latency=@(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'audio-latency-targets.json') -Raw -Encoding utf8 | ConvertFrom-Json)
function Hash-Bytes([byte[]]$b){[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($b))}
function Read-Archive([byte[]]$Bytes) {
[Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)
$script:b=$Bytes;$script:pos=2
function Read-Len {
  $v=[int]$script:b[$script:pos]; $script:pos++
  if($v -eq 0){return 0}
  if($v -gt 4 -and $v -lt 128){return ($v-5)}
  if($v -le 4){$r=0; for($i=0;$i -lt $v;$i++){$r=$r -bor ([int64]$script:b[$script:pos] -shl (8*$i));$script:pos++};return $r}
  throw "Unexpected length $v at $script:pos"
}
function Read-Tag([int]$tag){if($script:b[$script:pos] -ne $tag){throw "Expected tag $tag, found $($script:b[$script:pos]) at $script:pos"};$script:pos++}
function Read-String {
  $wrap=$script:b[$script:pos] -eq 73;if($wrap){$script:pos++}
  Read-Tag 34;$start=$script:pos;$len=Read-Len;$offset=$script:pos
  $result=[byte[]]::new($len);[Array]::Copy($script:b,$script:pos,$result,0,$len);$script:pos+=$len
  if($wrap){
    $attrs=Read-Len
    for($j=0;$j -lt $attrs;$j++){
      if($script:b[$script:pos] -eq 58){$script:pos++;$n=Read-Len;$script:pos+=$n}
      elseif($script:b[$script:pos] -eq 59){$script:pos++;$null=Read-Len}
      else{throw "Unknown attr at $script:pos"}
      if($script:b[$script:pos] -in 84,70,48){$script:pos++}else{throw "Unknown attr value at $script:pos"}
    }
  }
  [pscustomobject]@{Bytes=$result;LengthPosition=$start;Offset=$offset;Length=$len}
}
Read-Tag 91;$count=Read-Len
for($k=0;$k -lt $count;$k++){
  Read-Tag 91;$n=Read-Len; if($n -ne 3){throw "Bad entry size $n"};Read-Tag 105;$id=Read-Len
  $nameBytes=(Read-String).Bytes;$compressed=Read-String
  $ms=[IO.MemoryStream]::new($compressed.Bytes);$zs=[IO.Compression.ZLibStream]::new($ms,[IO.Compression.CompressionMode]::Decompress);$out=[IO.MemoryStream]::new();$zs.CopyTo($out);$zs.Dispose();$raw=$out.ToArray();$out.Dispose()
  $utf=[Text.UTF8Encoding]::new($false,$true);$sjis=[Text.Encoding]::GetEncoding(932)
  try {$name=$utf.GetString($nameBytes)}catch{$name=$sjis.GetString($nameBytes)}
  try {$code=$utf.GetString($raw);$encoding='utf8'}catch{$code=$sjis.GetString($raw);$encoding='sjis'}
  [pscustomobject]@{Index=$k;Id=$id;Name=$name;Code=$code;Encoding=$encoding;Raw=$raw;LengthPosition=$compressed.LengthPosition;Offset=$compressed.Offset;CompressedLength=$compressed.Length}
}

}
function Marshal-Length([int]$v){
 if($v -eq 0){return ,([byte[]]@(0))}; if($v -lt 123){return ,([byte[]]@($v+5))}
 $b=[Collections.Generic.List[byte]]::new();while($v -gt 0){$b.Add([byte]($v -band 255));$v=$v -shr 8};return ,([byte[]](@($b.Count)+$b.ToArray()))
}
function Compress-Raw([byte[]]$raw){
 $ms=[IO.MemoryStream]::new();$z=[IO.Compression.ZLibStream]::new($ms,[IO.Compression.CompressionLevel]::Optimal,$true)
 try{$z.Write($raw,0,$raw.Length)}finally{$z.Dispose()};$result=$ms.ToArray();$ms.Dispose();return ,$result
}
function Patch-Archive([byte[]]$original,$spec){
 $entries=@(Read-Archive $original);if($entries.Count -ne $spec.count){throw 'Unexpected archive entry count'}
 $out=[IO.MemoryStream]::new();$cursor=0
 foreach($change in $spec.changes){
  $e=$entries[[int]$change.index];if((Hash-Bytes $e.Raw) -ne $change.originalSha256){throw "Script $($change.index) does not match"}
  $body=[IO.MemoryStream]::new();$at=0
  foreach($edit in $change.edits){$offset=[int]$edit.offset;$remove=[int]$edit.remove;$insert=[Text.Encoding]::UTF8.GetBytes([string]$edit.insert);if($offset -lt $at -or $offset+$remove -gt $e.Raw.Length){throw 'Invalid edit range'};$body.Write($e.Raw,$at,$offset-$at);$body.Write($insert,0,$insert.Length);$at=$offset+$remove}
  $body.Write($e.Raw,$at,$e.Raw.Length-$at);$new=$body.ToArray();$body.Dispose()
  if((Hash-Bytes $new) -ne $change.patchedSha256){throw "Patched script $($change.index) failed verification"}
  $out.Write($original,$cursor,$e.LengthPosition-$cursor);$compressed=Compress-Raw $new;$length=Marshal-Length $compressed.Length;$out.Write($length,0,$length.Length);$out.Write($compressed,0,$compressed.Length);$cursor=$e.Offset+$e.CompressedLength
 }
 $out.Write($original,$cursor,$original.Length-$cursor);$result=$out.ToArray();$out.Dispose()
 $verified=@(Read-Archive $result);$modified=@()
 for($i=0;$i -lt $entries.Count;$i++){
  if($entries[$i].Id -ne $verified[$i].Id -or $entries[$i].Name -ne $verified[$i].Name){throw 'Script metadata changed'}
  if((Hash-Bytes $entries[$i].Raw) -ne (Hash-Bytes $verified[$i].Raw)){$modified+=$i}
 }
 if(($modified -join ',') -ne ($spec.changes.index -join ',')){throw "Unexpected modifications: $modified"}
 return ,$result
}
function Resolve-Dir([string]$p){$item=Get-Item -LiteralPath $p;if(!$item.PSIsContainer){throw "Not a directory: $p"};$item.FullName}
function Is-Within([string]$child,[string]$parent){$c=[IO.Path]::GetFullPath($child).TrimEnd('\','/');$p=[IO.Path]::GetFullPath($parent).TrimEnd('\','/');$c.Equals($p,[StringComparison]::OrdinalIgnoreCase) -or $c.StartsWith($p+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)}
# Only one kind of nested destination is permitted: a separate, direct SmoothPatch child.
function Is-SteamPatchDestination([string]$destination,[string]$gameRoot){
 $full=[IO.Path]::GetFullPath($destination).TrimEnd('\','/')
 $parent=Split-Path -Parent $full
 return $parent.Equals($gameRoot.TrimEnd('\','/'),[StringComparison]::OrdinalIgnoreCase) -and (Split-Path -Leaf $full) -match '^SmoothPatch(?:-\d{8}-\d{6})?$'
}
function Test-AccessDenied($failure){
 $exception=$failure.Exception
 while($exception){
  if($exception -is [UnauthorizedAccessException] -or $exception -is [Security.SecurityException]){return $true}
  $exception=$exception.InnerException
 }
 return $failure.CategoryInfo.Category -eq [System.Management.Automation.ErrorCategory]::PermissionDenied
}
function Assert-NoReparseAncestors([string]$path){
 $item=Get-Item -LiteralPath $path -Force
 while($item){
  if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Refusing elevated folder creation through a reparse point: $($item.FullName)"}
  $item=$item.Parent
 }
}
function New-ElevatedPatchFolder([string]$destination,[string]$gameRoot){
 # The elevated process only reserves one NEW folder and grants the original user Modify there.
 # The installer, FFmpeg, launcher, shortcut and game all continue as the original non-elevated user.
 if(!(Is-SteamPatchDestination $destination $gameRoot) -or (Test-Path -LiteralPath $destination)){throw 'Administrator helper requires a new direct SmoothPatch child.'}
 Assert-NoReparseAncestors $gameRoot
 $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
 $payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((@{destination=$destination;parent=$gameRoot;sid=$sid}|ConvertTo-Json -Compress)))
 $body=@"
`$ErrorActionPreference='Stop'
`$data=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$payload'))|ConvertFrom-Json
`$dest=[IO.Path]::GetFullPath([string]`$data.destination).TrimEnd('\','/')
`$parent=[IO.Path]::GetFullPath([string]`$data.parent).TrimEnd('\','/')
if((Split-Path -Parent `$dest) -ne `$parent -or (Split-Path -Leaf `$dest) -notmatch '^SmoothPatch(?:-\d{8}-\d{6})?$' -or (Test-Path -LiteralPath `$dest)){throw 'Invalid or existing patch destination.'}
`$item=Get-Item -LiteralPath `$parent -Force
while(`$item){if(`$item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Reparse points are not supported for elevated folder creation.'};`$item=`$item.Parent}
`$sid=[Security.Principal.SecurityIdentifier]::new([string]`$data.sid)
`$created=New-Item -ItemType Directory -Path `$dest -ErrorAction Stop
if(!`$created.PSIsContainer -or (`$created.Attributes -band [IO.FileAttributes]::ReparsePoint) -or `$created.FullName -ne `$dest -or @(Get-ChildItem -LiteralPath `$dest -Force).Count){throw 'The new patch directory was not empty and safe.'}
`$acl=Get-Acl -LiteralPath `$dest
`$rule=[Security.AccessControl.FileSystemAccessRule]::new(`$sid,[Security.AccessControl.FileSystemRights]::Modify,([Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit),[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
`$acl.AddAccessRule(`$rule)
Set-Acl -LiteralPath `$dest -AclObject `$acl
"@
 $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($body))
 $powershell=Join-Path $PSHOME 'pwsh.exe'
 try{$process=Start-Process -FilePath $powershell -ArgumentList @('-NoLogo','-NoProfile','-NonInteractive','-EncodedCommand',$encoded) -Verb RunAs -Wait -PassThru -WindowStyle Hidden}
 catch{throw 'Administrator permission was declined or unavailable. Rerun Setup as a normal user and choose a writable custom destination.'}
 if($process.ExitCode -ne 0 -or !(Test-Path -LiteralPath $destination -PathType Container)){throw 'Administrator folder creation failed. Any reserved folder is not a completed installation. Choose a writable destination and rerun Setup.'}
}
function New-InstallDirectory([string]$destination,[string]$gameRoot){
 if(Test-Path -LiteralPath $destination){throw 'Destination already exists. No existing installation will be overwritten.'}
 try{New-Item -ItemType Directory -Path $destination -ErrorAction Stop|Out-Null}
 catch{
  if(!(Test-AccessDenied $_)){throw}
  if(!$Interactive -or !(Is-SteamPatchDestination $destination $gameRoot) -or (Test-Path -LiteralPath $destination)){throw 'Cannot write to the destination. Use a writable -Destination folder or launch the interactive installer.'}
  Write-Host 'Windows requires permission to create the new SmoothPatch folder. Setup will request administrator permission for folder creation only.' -ForegroundColor Yellow
  $permission=Read-Host 'Allow the administrator folder-creation prompt? [Y/n]'
  if($permission -notin '','y','Y'){throw 'Setup cancelled. No game files modified. Use a writable custom destination if preferred.'}
  New-ElevatedPatchFolder $destination $gameRoot
 }
 $item=Get-Item -LiteralPath $destination -Force
 if(!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.FullName -ne $destination -or @(Get-ChildItem -LiteralPath $destination -Force).Count){throw 'The new patch destination is not an empty ordinary folder.'}
 # Confirm the ORIGINAL user can write inside it before the full copy begins.
 $probe=Join-Path $destination ('.write-test-'+[Guid]::NewGuid().ToString('N'))
 try{
  $stream=[IO.File]::Open($probe,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
  try{$stream.WriteByte(0)}finally{$stream.Dispose()}
  Remove-Item -LiteralPath $probe -ErrorAction Stop
 }catch{throw 'The game would not have write access to the new folder. Use a writable custom destination. The original game has not been changed.'}
}
function Read-WaveFormat([string]$Path){
 $s=[IO.File]::OpenRead($Path);$r=[IO.BinaryReader]::new($s)
 try {
  if([Text.Encoding]::ASCII.GetString($r.ReadBytes(4)) -ne 'RIFF'){return};$null=$r.ReadUInt32();if([Text.Encoding]::ASCII.GetString($r.ReadBytes(4)) -ne 'WAVE'){return}
  $format=$null;$dataOffset=-1L;$dataBytes=0L
  while($s.Position+8 -le $s.Length){
   $tag=[Text.Encoding]::ASCII.GetString($r.ReadBytes(4));$size=[long]$r.ReadUInt32();$start=$s.Position;$end=$start+$size
   if($end -gt $s.Length){throw "Truncated WAV chunk in $Path"}
   if($tag -eq 'fmt ' -and $size -ge 16 -and !$format){
    $fmt=$r.ReadUInt16();$channels=$r.ReadUInt16();$rate=$r.ReadUInt32();$null=$r.ReadUInt32();$block=$r.ReadUInt16();$bits=$r.ReadUInt16();$isPcm=$fmt -eq 1
    if($fmt -eq 65534 -and $size -ge 40){
     $extra=$r.ReadUInt16();$valid=$r.ReadUInt16();$null=$r.ReadUInt32();$subtype=[Guid]::new($r.ReadBytes(16))
     $isPcm=$extra -ge 22 -and $valid -gt 0 -and $valid -le $bits -and $subtype -eq [Guid]'00000001-0000-0010-8000-00aa00389b71'
    }
    $format=[pscustomobject]@{Format=$fmt;IsPcm=$isPcm;Channels=$channels;Rate=$rate;Bits=$bits;Block=$block}
   }elseif($tag -eq 'data' -and $dataOffset -lt 0){$dataOffset=$start;$dataBytes=$size}
   $s.Position=$end+($size%2)
  }
  if($format){$format|Add-Member -NotePropertyName DataOffset -NotePropertyValue $dataOffset;$format|Add-Member -NotePropertyName DataBytes -NotePropertyValue $dataBytes;return $format}
 }finally{$r.Dispose();$s.Dispose()}
}
function Convert-WavePcm16([string]$Source,[string]$Output){
 # Convert signed, little-endian integer PCM by retaining its most significant 16 bits.
 # This preserves every frame, channel and sample rate; no resampling or external programs.
 $before=Read-WaveFormat $Source
 if(!$before -or !$before.IsPcm -or $before.Bits -notin 24,32 -or $before.Channels -lt 1 -or $before.Rate -lt 1 -or $before.DataOffset -lt 0){throw "Unsupported PCM WAV: $Source"}
 $stride=[int]($before.Bits/8);$block16=[int]$before.Channels*2
 if($before.Block -ne $stride*$before.Channels -or $before.DataBytes%$before.Block -ne 0 -or $before.DataBytes -gt [int]::MaxValue){throw "Invalid WAV frame layout: $Source"}
 $length16=[int]($before.DataBytes/$stride*2)
 $s=[IO.File]::OpenRead($Source);$reader=[IO.BinaryReader]::new($s)
 try{$s.Position=$before.DataOffset;$inputBytes=$reader.ReadBytes([int]$before.DataBytes);if($inputBytes.Length -ne $before.DataBytes){throw "Truncated PCM samples: $Source"}}finally{$reader.Dispose();$s.Dispose()}
 $pcm=[byte[]]::new($length16);$j=0
 for($i=$stride-2;$i -lt $inputBytes.Length;$i+=$stride){$pcm[$j]=$inputBytes[$i];$pcm[$j+1]=$inputBytes[$i+1];$j+=2}
 $s=[IO.File]::Open($Output,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write);$writer=[IO.BinaryWriter]::new($s)
 try{
  $writer.Write([Text.Encoding]::ASCII.GetBytes('RIFF'));$writer.Write([uint32](36+$length16));$writer.Write([Text.Encoding]::ASCII.GetBytes('WAVE'))
  $writer.Write([Text.Encoding]::ASCII.GetBytes('fmt '));$writer.Write([uint32]16);$writer.Write([uint16]1);$writer.Write([uint16]$before.Channels);$writer.Write([uint32]$before.Rate);$writer.Write([uint32]($before.Rate*$block16));$writer.Write([uint16]$block16);$writer.Write([uint16]16)
  $writer.Write([Text.Encoding]::ASCII.GetBytes('data'));$writer.Write([uint32]$length16);$writer.Write($pcm)
 }finally{$writer.Dispose();$s.Dispose()}
 $after=Read-WaveFormat $Output
 if(!$after -or !$after.IsPcm -or $after.Format -ne 1 -or $after.Bits -ne 16 -or $after.Channels -ne $before.Channels -or $after.Rate -ne $before.Rate -or $after.Block -ne $block16 -or $after.DataBytes -ne $length16 -or $after.DataBytes/$after.Block -ne $before.DataBytes/$before.Block){throw "Unexpected PCM conversion: $Source"}
}

function Select-Folder([string]$description){
 Add-Type -AssemblyName System.Windows.Forms
 $dialog=[Windows.Forms.FolderBrowserDialog]::new()
 $dialog.Description=$description
 $dialog.UseDescriptionForTitle=$true
 try {if($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK){throw 'Setup cancelled. No game files modified.'}; return $dialog.SelectedPath}
 finally{$dialog.Dispose()}
}
function Find-Game{
 $steamRoots=@()
 foreach($key in 'HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam'){
  $p=Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
  if($p){$steamRoots+=@($p.SteamPath,$p.InstallPath)|Where-Object {$_}}
 }
 if(${env:ProgramFiles(x86)}){$steamRoots+=(Join-Path ${env:ProgramFiles(x86)} 'Steam')}
 $libraries=@()
 foreach($steam in ($steamRoots|Select-Object -Unique)){
  if(!(Test-Path -LiteralPath $steam -PathType Container)){continue}
  $libraries+=$steam
  $file=Join-Path $steam 'steamapps\libraryfolders.vdf'
  if(Test-Path -LiteralPath $file){
   foreach($m in [regex]::Matches((Get-Content -LiteralPath $file -Raw),'(?im)^\s*"path"\s*"([^"]+)"')){$libraries+=$m.Groups[1].Value.Replace('\\','\')}
  }
 }
 foreach($library in ($libraries|Select-Object -Unique)){
  $apps=Join-Path $library 'steamapps'
  $folder='CRADLE OF NIGHTMARE'
  $manifest=Join-Path $apps 'appmanifest_3469850.acf'
  if(Test-Path -LiteralPath $manifest){$m=[regex]::Match((Get-Content -LiteralPath $manifest -Raw),'(?im)^\s*"installdir"\s*"([^"]+)"');if($m.Success -and $m.Groups[1].Value -notmatch '[\\/:]'){$folder=$m.Groups[1].Value}}
  $candidate=Join-Path $apps ('common\'+$folder)
  if(Test-Path -LiteralPath (Join-Path $candidate 'en_us\Data\Scripts.rvdata2')){return $candidate}
 }
}
function Find-Runtime([string]$folder){
 if(Test-Path -LiteralPath (Join-Path $folder 'mkxp-z.i686.exe')){return $folder}
 $hits=@(Get-ChildItem -LiteralPath $folder -Filter 'mkxp-z.i686.exe' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue)
 if($hits.Count -eq 1){return $hits[0].DirectoryName}
 throw 'Select the extracted 32-bit mkxp-z folder (the one containing mkxp-z.i686.exe, stdlib, and scripts).'
}
function Resolve-Ffmpeg([string]$explicit){
 if($explicit){$f=Get-Item -LiteralPath $explicit;if($f.Name -ne 'ffmpeg.exe' -or $f.PSIsContainer){throw 'Select ffmpeg.exe, not its folder.'};return $f.FullName}
 $cmd=Get-Command ffmpeg.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
 if($cmd){return $cmd.Source}
 $link=Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffmpeg.exe'
 if(Test-Path -LiteralPath $link -PathType Leaf){return $link}
}
function Get-Ffmpeg{
 $f=Resolve-Ffmpeg $FfmpegPath
 if($f){return $f}
 if(!$Interactive){throw 'FFmpeg is needed for the 48 audio-loading fixes. Install it or use -FfmpegPath; -SkipLatencyFix installs without those fixes.'}
 Write-Host ''
 Write-Host 'FFmpeg is needed to fix compressed sound-effect loading delays. The built-in WAV compatibility fix does not need it.'
 Write-Host '  1. Install FFmpeg with Windows Package Manager (recommended)'
 Write-Host '  2. Choose an existing ffmpeg.exe'
 Write-Host '  3. Continue without the 48 compressed-audio optimizations'
 $choice=Read-Host 'Choose 1, 2 or 3 [1]'
 switch($choice){
 {$_ -in '','1'} {
   if(!(Get-Command winget.exe -ErrorAction SilentlyContinue)){throw 'Windows Package Manager is unavailable. Install FFmpeg separately from https://ffmpeg.org/download.html and rerun Setup, or choose option 3.'}
   & winget.exe install --id Gyan.FFmpeg --exact --source winget
   if($LASTEXITCODE -ne 0){throw 'FFmpeg installation was unsuccessful. Rerun Setup and choose an existing ffmpeg.exe or skip its optional optimizations.'}
   $env:Path=[Environment]::GetEnvironmentVariable('Path','Machine')+';'+[Environment]::GetEnvironmentVariable('Path','User')+';'+$env:Path
   $f=Resolve-Ffmpeg ''
   if(!$f){throw 'FFmpeg installed, but the current session cannot find it. Close Setup and double-click Install.cmd again.'}
   return $f
 }
 '2' {
   Add-Type -AssemblyName System.Windows.Forms
   $dlg=[Windows.Forms.OpenFileDialog]::new();$dlg.Title='Select ffmpeg.exe';$dlg.Filter='FFmpeg executable (ffmpeg.exe)|ffmpeg.exe';$dlg.CheckFileExists=$true
   try{if($dlg.ShowDialog() -ne [Windows.Forms.DialogResult]::OK){throw 'Setup cancelled.'};return (Resolve-Ffmpeg $dlg.FileName)}finally{$dlg.Dispose()}
 }
 '3' {return $null}
 default{throw 'Invalid selection. Setup cancelled.'}
 }
}
function Write-PcmWave([string]$output,[byte[]]$pcm,[int]$rate,[int]$channels){
 $length=$pcm.Length;$block=$channels*2
 if($length -le 0 -or $length%$block -ne 0){throw 'Invalid decoded PCM sample layout.'}
 $stream=[IO.File]::Open($output,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
 $w=[IO.BinaryWriter]::new($stream)
 try{
  $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF'));$w.Write([uint32](36+$length));$w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt '));$w.Write([uint32]16);$w.Write([uint16]1);$w.Write([uint16]$channels);$w.Write([uint32]$rate);$w.Write([uint32]($rate*$block));$w.Write([uint16]$block);$w.Write([uint16]16);$w.Write([Text.Encoding]::ASCII.GetBytes('data'));$w.Write([uint32]$length);$w.Write($pcm)
 }finally{$w.Dispose();$stream.Dispose()}
 $fmt=Read-WaveFormat $output
 if(!$fmt -or !$fmt.IsPcm -or $fmt.Bits -ne 16 -or $fmt.Rate -ne $rate -or $fmt.Channels -ne $channels -or $fmt.DataBytes -ne $length){throw 'PCM WAV validation failed.'}
}
function Convert-LatencyAudio([string]$exe,[string]$target,$item){
 $source=Join-Path $target $item.sourceAsset;$output=Join-Path $target $item.targetAsset
 if((Get-FileHash -LiteralPath $source).Hash -ne $item.sourceSHA256 -or (Test-Path -LiteralPath $output)){throw "Unexpected source or target sound: $($item.sourceAsset)"}
 $raw=$output+'.tmp-pcm'
 & $exe -hide_banner -loglevel error -nostdin -n -i $source -map '0:a:0' -c:a pcm_s16le -f s16le $raw
 if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $raw)){throw "FFmpeg could not decode $($item.sourceAsset)"}
 $pcm=[IO.File]::ReadAllBytes($raw)
 if($pcm.Length -ne $item.pcmBytes){throw "Unexpected decoded frame count for $($item.sourceAsset). Nothing was installed."}
 Write-PcmWave $output $pcm $item.sourceRate $item.sourceChannels
 # Only remove the exact source and temp files inside the staged copy; originals are untouched.
 Remove-Item -LiteralPath $raw,$source
}
function Update-AudioPathCache([string]$target){
 $file=Join-Path $target '.online_path_cache';if(!(Test-Path -LiteralPath $file)){return}
 $text=[IO.File]::ReadAllText($file)
 foreach($item in $latency){
  $old=$item.sourceAsset;$stem=$old.Substring(0,$old.LastIndexOf('.'))
  $text=[regex]::Replace($text,'(?m)^'+[regex]::Escape($stem+';'+$old)+'(?=\r?$)',($stem+';'+$item.targetAsset))
 }
 [IO.File]::WriteAllText($file,$text,[Text.UTF8Encoding]::new($false))
}
function New-AudioInventory([string]$target){
 $probe=Get-Command ffprobe.exe -CommandType Application -ErrorAction SilentlyContinue|Select-Object -First 1
 if(!$probe){Write-Host 'Audio profiler enabled without optional duration metadata (ffprobe not found).';return}
 $out=Join-Path $target 'diagnostics\audio-assets.tsv';New-Item -ItemType Directory -Path (Split-Path -Parent $out) -Force|Out-Null
 $writer=[IO.StreamWriter]::new($out,$false,[Text.UTF8Encoding]::new($false))
 try{
  $writer.WriteLine("asset`tstatus`tduration_s`tcodec`tsample_rate`tchannels`tbytes`tloop_start`tloop_length`tloop_end")
  foreach($file in (Get-ChildItem -LiteralPath (Join-Path $target 'Audio') -File -Recurse|Where-Object Extension -in '.ogg','.mp3','.wav','.m4a','.flac')){
   $relative=[IO.Path]::GetRelativePath($target,$file.FullName).Replace('\','/')
   try{
    $j=(& $probe.Source -v error -select_streams a:0 -show_entries 'stream=codec_name,sample_rate,channels:stream_tags=LOOPSTART,LOOPLENGTH,LOOPEND:format=duration:format_tags=LOOPSTART,LOOPLENGTH,LOOPEND' -of json $file.FullName 2>$null|Out-String|ConvertFrom-Json)
    if($LASTEXITCODE -ne 0 -or !$j.streams){throw 'probe failed'};$s=$j.streams[0];$tags=if($s.tags){$s.tags}else{$j.format.tags}
    $writer.WriteLine((@($relative,'ok',$j.format.duration,$s.codec_name,$s.sample_rate,$s.channels,$file.Length,$tags.LOOPSTART,$tags.LOOPLENGTH,$tags.LOOPEND) -join "`t"))
   }catch{$writer.WriteLine((@($relative,'unreadable','','','','',$file.Length,'','','') -join "`t"))}
  }
 }finally{$writer.Dispose()}
}
function Compile-Launcher([string]$target){
 $csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
 if(!(Test-Path -LiteralPath $csc)){$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'}
 if(!(Test-Path -LiteralPath $csc)){throw 'Windows .NET Framework compiler was not found. This launcher requires .NET Framework 4.x.'}
 $out=Join-Path $target 'CradleLanguageLauncher.exe'
 & $csc /nologo /codepage:65001 /target:winexe /platform:anycpu "/out:$out" /reference:System.Windows.Forms.dll /reference:System.Drawing.dll (Join-Path $PSScriptRoot 'CradleLanguageLauncher.cs')
 if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $out)){throw 'Could not compile the language launcher.'}
 $p=Start-Process -FilePath $out -ArgumentList '--validate' -Wait -PassThru -WindowStyle Hidden
 if($p.ExitCode -ne 0){throw 'Language launcher could not validate both editions.'}
}

# Only the stock, digest-verified binary ZIP is bundled. Game assets are copied from Steam locally.
$bundleDir=Join-Path $PSScriptRoot 'vendor\mkxp-z'
$runtimeTemp=$null
$runtimeTempParent=$null
$usingBundledRuntime=$false
try {
Write-Host ''
Write-Host '  CRADLE OF NIGHTMARE - SMOOTH PATCH SETUP' -ForegroundColor Cyan
Write-Host '  Original game files will not be modified.'
if(!$GameRoot){
 $GameRoot=Find-Game
 if(!$GameRoot){if(!$Interactive){throw 'Game not automatically found. Specify -GameRoot.'};Write-Host 'Steam installation not found. Choose the original CRADLE OF NIGHTMARE folder.';$GameRoot=Select-Folder 'Select your original CRADLE OF NIGHTMARE folder'}
}
$game=Resolve-Dir $GameRoot
if((Split-Path -Leaf $game) -in 'en_us','zh_cn'){$game=Split-Path -Parent $game}
Write-Host "Steam game: $game"
if(!$MkxpRoot){
 $bundleArchive=Join-Path $bundleDir 'mkxp-z.windows.cross.i686.dev-a8f9d9e.zip'
 $bundleHash='D258080B0929FD2F0BEBB2374832C581A245576F7A036524A1135ECFB13EB63D'
 if(!(Test-Path -LiteralPath $bundleArchive -PathType Leaf)){throw 'Bundled mkxp-z is missing. Extract the complete patch ZIP from Releases (not the source-only archive).'}
 if((Get-FileHash -LiteralPath $bundleArchive -Algorithm SHA256).Hash -ne $bundleHash){throw 'Bundled mkxp-z archive failed its SHA-256 integrity check. Download the patch again; no game files were changed.'}
 $runtimeTempParent=Resolve-Dir ([IO.Path]::GetTempPath())
 $tempName='CradleSmooth-mkxp-'+[Guid]::NewGuid().ToString('N')
 $runtimeTemp=Join-Path $runtimeTempParent $tempName
 if((Test-Path -LiteralPath $runtimeTemp) -or !(Is-Within $runtimeTemp $runtimeTempParent)){throw 'Invalid temporary runtime folder.'}
 New-Item -ItemType Directory -Path $runtimeTemp | Out-Null
 Write-Host 'mkxp-z:     bundled Windows i686 build verified; extracting...'
 Expand-Archive -LiteralPath $bundleArchive -DestinationPath $runtimeTemp
 $MkxpRoot=$runtimeTemp
 $usingBundledRuntime=$true
}
$runtime=Resolve-Dir (Find-Runtime (Resolve-Dir $MkxpRoot));$exe=Join-Path $runtime 'mkxp-z.i686.exe'
if(!$usingBundledRuntime){Write-Host "mkxp-z:     custom runtime $runtime"}
foreach($f in @('mkxp-z.i686.exe','stdlib','scripts\preload\ruby_classic_wrap.rb','scripts\preload\mkxp_wrap.rb','scripts\preload\win32_wrap.rb')){if(!(Test-Path -LiteralPath (Join-Path $runtime $f))){throw "Incomplete mkxp-z extraction: missing $f"}}
if((Get-FileHash -LiteralPath $exe).Hash -ne $runtimeHash -and !$AllowUntestedRuntime){throw 'Unrecognized mkxp-z executable. Use the bundled tested 32-bit build, or explicitly opt into an untested runtime.'}
$rawExe=[IO.File]::ReadAllBytes($exe);$pe=[BitConverter]::ToInt32($rawExe,60)
if($pe -lt 0 -or $pe+6 -gt $rawExe.Length -or [BitConverter]::ToUInt16($rawExe,$pe+4) -ne 0x14c){throw 'A 32-bit Windows mkxp-z executable is required.'}
$editions=@('en_us','zh_cn');$verified=@{}
foreach($lang in $editions){
 $folder=Join-Path $game $lang;$spec=$specs[$lang]
 foreach($file in 'Data\Scripts.rvdata2','Audio\SE','Game.ini','steam_api.dll'){if(!(Test-Path -LiteralPath (Join-Path $folder $file))){throw "Missing original $lang file: $file"}}
 $archive=Join-Path $folder 'Data\Scripts.rvdata2'
 if((Get-FileHash -LiteralPath $archive).Hash -ne $spec.archiveSha256){throw "Unsupported $lang game version. Use the original Steam v3.0.0 files. Nothing has been changed."}
 $patched=Patch-Archive ([IO.File]::ReadAllBytes($archive)) $spec
 $audio=@(Get-ChildItem -LiteralPath (Join-Path $folder 'Audio\SE') -File -Recurse -Filter '*.wav'|Where-Object {$f=Read-WaveFormat $_.FullName;$f -and $f.IsPcm -and $f.Bits -in 24,32})
 if(!$SkipAudioFix -and !$SkipLatencyFix){
  foreach($item in $latency){
   if($item.sourceAsset -notmatch '^Audio/SE/[^/\\]+\.(ogg|mp3)$' -or $item.targetAsset -ne ($item.sourceAsset -replace '\.[^.]+$','.wav')){throw 'Invalid latency target manifest.'}
   $source=Join-Path $folder $item.sourceAsset
   if(!(Test-Path -LiteralPath $source) -or (Get-FileHash -LiteralPath $source).Hash -ne $item.sourceSHA256 -or (Test-Path -LiteralPath (Join-Path $folder $item.targetAsset))){throw "Unexpected $lang sound: $($item.sourceAsset). Nothing has been changed."}
  }
 }
 $verified[$lang]=@{archive=$patched;audio=$audio;source=$folder}
 if(!$SkipAudioFix -and !$SkipLatencyFix){Write-Host "Verified $lang ($($spec.count) scripts, $($audio.Count) high-bit WAVs, $($latency.Count) latency targets)."}else{Write-Host "Verified $lang ($($spec.count) scripts, $($audio.Count) high-bit WAVs; latency targets skipped)."}
}
& (Join-Path $PSScriptRoot 'Provision-RestoredContent.ps1') -DepotRoot $RestoredDepotRoot -VerifyOnly
if($VerifyOnly){Write-Host 'Verification passed. No game files written.';return}
if(!$Destination){
 $Destination=Join-Path $game 'SmoothPatch'
 if($Interactive){
  Write-Host "Default patch folder: $Destination"
  $where=Read-Host 'Press Enter to use this location, or C to choose another parent folder'
  if($where -eq 'c'){$Destination=Join-Path (Select-Folder 'Choose a parent folder for SmoothPatch') 'SmoothPatch'}
  elseif($where -ne ''){throw 'Setup cancelled. No game files modified.'}
 }
}
$dest=[IO.Path]::GetFullPath($Destination).TrimEnd('\','/')
if($Interactive -and (Test-Path -LiteralPath $dest)){
 $dest=$dest+'-'+(Get-Date -Format 'yyyyMMdd-HHmmss')
 Write-Host 'An older install exists. Setup will use a new folder and preserve it.'
}
if(((Is-Within $dest $game) -and !(Is-SteamPatchDestination $dest $game)) -or (Is-Within $game $dest) -or (Is-Within $dest $runtime) -or (Is-Within $runtime $dest) -or (Is-Within $dest $PSScriptRoot) -or (Is-Within $PSScriptRoot $dest)){throw 'Choose the direct SmoothPatch child of the original game, or a separate folder that does not overlap the game, runtime or patch download.'}
if(Test-Path -LiteralPath $dest){throw 'Destination already exists. Choose a new folder to protect the previous patch and saves.'}
# Include both language copies, runtime and audio conversion overhead.
$driveRoot=[IO.Path]::GetPathRoot($dest)
if($driveRoot -match '^[A-Za-z]:\\$'){
 $drive=[IO.DriveInfo]::new($driveRoot)
 if($drive.AvailableFreeSpace -lt 4GB){throw 'Not enough free disk space. Free at least 4 GiB (5 GB recommended) on the installation drive, then rerun setup.'}
}
$running=@(Get-Process -Name Game -ErrorAction SilentlyContinue|Where-Object {$_.Path -and (Is-Within $_.Path $game)})
if($running.Count){throw 'Close the original game before installing so saves can be copied safely.'}
$ffmpeg=$null
if(!$SkipAudioFix -and !$SkipLatencyFix){$ffmpeg=Get-Ffmpeg;if(!$ffmpeg){$SkipLatencyFix=$true}}
Write-Host ''
Write-Host "Install to: $dest"
Write-Host 'Both English and Simplified Chinese will share the copied Save folder.'
Write-Host 'IMPORTANT: Patched saves are separate. Use F7 Export for vanilla-compatible copies in the original Steam Cloud folder; back up the patch Save and Mods folders before uninstalling.' -ForegroundColor Yellow
if($SkipAudioFix){Write-Host 'WARNING: All audio fixes disabled.'}elseif($SkipLatencyFix){Write-Host 'High-bit WAV compatibility fix enabled; compressed-audio latency fix skipped.'}else{Write-Host 'All audio fixes enabled (including 48 slow-loading sound effects per language).'}
if($Interactive){
 $answer=Read-Host 'Press Enter to install, or type N to cancel'
 if($answer -match '^[nN]'){throw 'Setup cancelled. Nothing was installed.'}
}
$parent=Split-Path -Parent $dest
if(!(Test-Path -LiteralPath $parent)){New-Item -ItemType Directory -Path $parent -Force|Out-Null}
$parent=Resolve-Dir $parent
New-InstallDirectory $dest $game
$stage=Join-Path $dest ('.CradleSmooth-installing-'+[Guid]::NewGuid().ToString('N'))
if(!(Is-Within $stage $dest) -or (Test-Path -LiteralPath $stage)){throw 'Invalid staging path.'}
New-Item -ItemType Directory -Path $stage|Out-Null
try{
 foreach($lang in $editions){
  $record=$verified[$lang];$source=$record.source;$target=Join-Path $stage $lang
  New-Item -ItemType Directory -Path $target|Out-Null
  Write-Host "Copying $lang ..."
  Get-ChildItem -LiteralPath $source -Directory -Force|Where-Object Name -ne 'Save'|ForEach-Object{
   if($_.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Unexpected reparse point in game: $($_.FullName)"}
   Copy-Item -LiteralPath $_.FullName -Destination $target -Recurse -Force
  }
  foreach($name in @('Game.ini','Game.ico','Game.rvproj2','gamepad.json','patches.json','Roboto-Regular.ttf','steam_api.dll','System.rvdata2','.online_path_cache','.nomedia','.noscan','.nosearch')){$file=Join-Path $source $name;if(Test-Path -LiteralPath $file){Copy-Item -LiteralPath $file -Destination $target}}
  Copy-Item -LiteralPath $exe -Destination (Join-Path $target 'Game.exe')
  Copy-Item -LiteralPath (Join-Path $runtime 'stdlib') -Destination $target -Recurse
  Copy-Item -LiteralPath (Join-Path $runtime 'scripts') -Destination $target -Recurse -Force
  if(Test-Path -LiteralPath (Join-Path $runtime 'LICENSE.txt')){Copy-Item -LiteralPath (Join-Path $runtime 'LICENSE.txt') -Destination (Join-Path $target 'mkxp-z-LICENSE.txt')}
  [IO.File]::WriteAllBytes((Join-Path $target 'Data\Scripts.rvdata2'),$record.archive)
  Set-Content -LiteralPath (Join-Path $target 'steam_appid.txt') -Value '3469850' -Encoding ascii
  Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'patch-hooks') -File -Filter '*.rb' | ForEach-Object{Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $target 'scripts\preload') -Force}
  $post=@('scripts/preload/cradle_steam_probe.rb','scripts/preload/cradle_performance.rb')
  $mode='both'
  if($DisableExperimentalFixes){$mode='steps'}else{$post+=@('scripts/preload/cradle_animation_cleanup.rb')}
  $post+=@('scripts/preload/cradle_runtime_diagnostics.rb','scripts/preload/cradle_language_picker.rb','scripts/preload/cradle_mod_loader.rb','scripts/preload/cradle_mute.rb','scripts/preload/cradle_save_transfer.rb','scripts/preload/cradle_skill_favorites.rb','scripts/preload/cradle_item_sort.rb','scripts/preload/cradle_restored_content.rb','scripts/preload/cradle_title_controls.rb','scripts/preload/cradle_settings_hub.rb')
  $config=@{syncToRefreshrate=$false;preloadScript=@('scripts/preload/cradle_diagnostic.rb','scripts/preload/ruby_classic_wrap.rb','scripts/preload/mkxp_wrap.rb','scripts/preload/win32_wrap.rb');anyAltToggleFS=$true;enableReset=$false;enableSettings=$false;displayFPS=$true;rgssVersion=3;useScriptNames=$true;fixedFramerate=0;dataPathApp='mkxp-steam';dataPathOrg='CradleSmoothPatch';execName='Game';vsync=$true;gameFolder='.';postloadScript=$post;renderer=4;windowTitle='Cradle of Nightmare - Smooth Patch';frameSkip=$false;smoothScaling=2;smoothScalingDown=1;bitmapSmoothScaling=1;bitmapSmoothScalingDown=1}
  Set-Content -LiteralPath (Join-Path $target 'cradle-performance-mode.txt') -Value $mode -Encoding ascii
  $config|ConvertTo-Json -Depth 10|Set-Content -LiteralPath (Join-Path $target 'mkxp.json') -Encoding utf8NoBOM
  if(!$DisableExperimentalFixes){Set-Content -LiteralPath (Join-Path $target 'cradle-resource-cleanup.txt') -Value @('event_registry','map_banner','disposed_cache','enemy_gauge') -Encoding ascii; Set-Content -LiteralPath (Join-Path $target 'cradle-allocation-fix.txt') -Value 'enabled' -Encoding ascii; Set-Content -LiteralPath (Join-Path $target 'cradle-event-fastpath.txt') -Value 'enabled' -Encoding ascii}
  if($EnableLightDiagnostics -and !$EnableDiagnostics){New-Item -ItemType Directory -Path (Join-Path $target 'diagnostics') -Force | Out-Null;foreach($flag in 'cradle-profile-lite.txt','cradle-profile-native-memory.txt'){Set-Content -LiteralPath (Join-Path $target $flag) -Value 'enabled' -Encoding ascii}}
  if($EnableDiagnostics){foreach($flag in 'cradle-profile-enabled.txt','cradle-audio-profile-enabled.txt','cradle-heap-study.txt'){Set-Content -LiteralPath (Join-Path $target $flag) -Value 'enabled' -Encoding ascii}}
  if(!$SkipAudioFix){
   Write-Host "Normalizing $($record.audio.Count) high-bit WAVs..."
   foreach($audio in $record.audio){$relative=[IO.Path]::GetRelativePath($source,$audio.FullName);$file=Join-Path $target $relative;$pcm="$file.pcm16.wav";Convert-WavePcm16 $file $pcm;Move-Item -LiteralPath $pcm -Destination $file -Force}
   if(!$SkipLatencyFix){
    Write-Host "Optimizing $($latency.Count) compressed sound effects..."
    foreach($item in $latency){Convert-LatencyAudio $ffmpeg $target $item}
    Update-AudioPathCache $target
   }
  }
  if($EnableDiagnostics){Write-Host 'Building optional audio diagnostics inventory...';New-AudioInventory $target}
 }
 # Always prepare the bundled restoration inputs, without enabling them.
 & (Join-Path $PSScriptRoot 'Provision-RestoredContent.ps1') -PatchRoot $stage -DepotRoot $RestoredDepotRoot
 # Shared data-only mods, never copied from or applied to the original game.
 $mods=Join-Path $stage 'Mods'
 New-Item -ItemType Directory -Path $mods -Force | Out-Null
 Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'MODS.md') -Destination (Join-Path $mods 'README.md')
 $save=Join-Path $game 'Save'
 if(!$FreshSaves -and (Test-Path -LiteralPath $save)){Copy-Item -LiteralPath $save -Destination $stage -Recurse}else{New-Item -ItemType Directory -Path (Join-Path $stage 'Save')|Out-Null}
 # Keep the exact runtime license, notices, and corresponding-source directions with the installed copy.
 if($usingBundledRuntime){
  $licenseDir=Join-Path $stage 'Third-party\mkxp-z'
  New-Item -ItemType Directory -Path $licenseDir -Force | Out-Null
  Get-ChildItem -LiteralPath $bundleDir -Force | Where-Object {$_.Name -ne 'mkxp-z.windows.cross.i686.dev-a8f9d9e.zip'} | ForEach-Object {Copy-Item -LiteralPath $_.FullName -Destination $licenseDir -Recurse -Force}
 }
 Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'LICENSE') -Destination (Join-Path $stage 'Patch-LICENSE.txt')
 Write-Host 'Creating and checking the language launcher...'
 Compile-Launcher $stage
 $launch='"'+(Join-Path $dest 'CradleLanguageLauncher.exe')+'" %command%'
 Set-Content -LiteralPath (Join-Path $stage 'Steam Launch Option.txt') -Value $launch -Encoding utf8NoBOM
 Set-Content -LiteralPath (Join-Path $stage 'INSTALLATION.txt') -Value @('Smooth Patch is installed.','Steam > game Properties > General > Launch Options: paste the contents of Steam Launch Option.txt.','Enable the Steam Overlay and press Play. Select English or Chinese.','F1 opens controls and settings; restoration is optional from the title screen; Alt+Enter toggles fullscreen; F8 toggles game audio mute; F7 opens Save Transfer; F6 toggles skill favourites; Tab switches item sorting in Items and Equip.','Original Steam game and saves were not modified. This copy has its own shared Save folder.','To undo, clear Steam Launch Options and return to Steam Play. Back up this Save folder, Mods, and RestoredContent before deleting the patch or uninstalling the Steam game. Use F7 Export for vanilla-compatible copies in the original Steam Cloud folder.') -Encoding utf8NoBOM
 $record=[ordered]@{version='2.4-preview';restoredContentBundleVersion=1;modLoaderSchema=1;saveTransferVersion=1;skillFavoritesVersion=1;itemSortVersion=1;bundledRuntime=$usingBundledRuntime;source=$game;runtimeSha256=(Get-FileHash -LiteralPath $exe).Hash;editions=$editions;highBitWavFix=(!$SkipAudioFix);compressedAudioFix=(!$SkipAudioFix -and !$SkipLatencyFix);diagnostics=[bool]$EnableDiagnostics;lightDiagnostics=([bool]$EnableLightDiagnostics -and !$EnableDiagnostics);eventFastpath=(!$DisableExperimentalFixes);experimental=(!$DisableExperimentalFixes)}
 $record|ConvertTo-Json -Depth 4|Set-Content (Join-Path $stage 'install-manifest.json') -Encoding utf8NoBOM
 if(!(Is-Within $stage $dest) -or !(Is-Within $dest $parent) -or (Resolve-Dir $stage) -ne $stage -or (Resolve-Dir $dest) -ne $dest -or ((Get-Item -LiteralPath $dest).Attributes -band [IO.FileAttributes]::ReparsePoint) -or ((Get-Item -LiteralPath $stage).Attributes -band [IO.FileAttributes]::ReparsePoint) -or @(Get-ChildItem -LiteralPath $dest -Force|Where-Object FullName -ne $stage).Count){throw 'Install destination changed unexpectedly.'}
 # The reserved destination may be under a protected Steam library. Promote only
 # the new staged files as the original user; never replace an existing install.
 $children=@(Get-ChildItem -LiteralPath $stage -Force|Sort-Object @{Expression={if($_.Name -eq 'install-manifest.json'){2}elseif($_.Name -eq 'CradleLanguageLauncher.exe'){1}else{0}}})
 foreach($child in $children){$target=Join-Path $dest $child.Name;if(Test-Path -LiteralPath $target){throw 'Unexpected file in reserved destination.'};Move-Item -LiteralPath $child.FullName -Destination $target -ErrorAction Stop}
 Remove-Item -LiteralPath $stage -ErrorAction Stop
}catch{
 Write-Host "Setup failed. Your original Steam game is untouched. The incomplete staging folder is: $stage" -ForegroundColor Yellow
 throw
}
if(!$NoShortcut){
 try{
  $wsh=New-Object -ComObject WScript.Shell
  $desktop=[Environment]::GetFolderPath('Desktop')
  $shortcutPath=Join-Path $desktop 'Cradle of Nightmare - Smooth Patch.lnk'
  if($Interactive -or !(Test-Path -LiteralPath $shortcutPath)){
   $lnk=$wsh.CreateShortcut($shortcutPath);$lnk.TargetPath=Join-Path $dest 'CradleLanguageLauncher.exe';$lnk.WorkingDirectory=$dest;$lnk.IconLocation=(Join-Path $dest 'en_us\Game.ico');$lnk.Save()
  }
 }catch{Write-Warning "Couldn't create desktop shortcut: $($_.Exception.Message)"}
}
Write-Host ''
Write-Host 'INSTALLED SUCCESSFULLY' -ForegroundColor Green
Write-Host "Installed at: $dest"
Write-Host 'Steam > game Properties > General > Launch Options. Paste this line, then press Play:'
Write-Host $launch -ForegroundColor Cyan
Write-Host 'Select English or Chinese. F1 opens controls and settings; restoration is optional from the title screen; Alt+Enter toggles fullscreen; F8 toggles game audio mute; F7 opens Save Transfer; F6 toggles skill favourites; Tab switches item sorting in Items and Equip.'
if($Interactive){try{Set-Clipboard -Value $launch;Write-Host 'The launch option has been copied to your clipboard.'}catch{Write-Host "The launch option is also saved in Steam Launch Option.txt."}}



} finally {
 # Delete only the fresh temporary runtime created by this invocation, never a user-selected folder.
 if($runtimeTemp -and $runtimeTempParent -and (Test-Path -LiteralPath $runtimeTemp)){
  $resolved=Resolve-Dir $runtimeTemp
  $expected=Join-Path $runtimeTempParent (Split-Path -Leaf $runtimeTemp)
  if($resolved -eq $expected -and (Split-Path -Leaf $resolved) -match '^CradleSmooth-mkxp-[0-9a-f]{32}$' -and (Is-Within $resolved $runtimeTempParent) -and !((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint)){
   try{Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction Stop}catch{Write-Warning "Unable to clean temporary mkxp-z folder: $resolved"}
  }else{Write-Warning "Unexpected runtime temp path; not removing it."}
 }
}

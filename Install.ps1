# SPDX-License-Identifier: GPL-2.0-only
# Unofficial local compatibility patch. No game or engine files are distributed.
[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$GameRoot,
 [Parameter(Mandatory)][string]$MkxpRoot,
 [string]$Destination,
 [switch]$VerifyOnly,
 [switch]$AllowUntestedRuntime,
 [switch]$SkipAudioFix,
 [switch]$FreshSaves,
 [switch]$DisableExperimentalFixes
)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSVersion.Major -lt 7){throw 'PowerShell 7 (pwsh) is required.'}
$gameHash='87F622F241E532B536387CADAFD53CFCBB7085732B13B57DB4627C0E2A13CF52'
$runtimeHash='233170C03B2C3B3E31B644ECFBE1A528E9A956BB6A82D283899D7E45FCD10695'
$changes=@'
[
  {
    "index": 140,
    "originalSha256": "AD85CE13A30D96A1BB472660B465E0D45BB96BFE5B2C1F00FCAD78E7EEC6BDF9",
    "patchedSha256": "1D32C8219AD266DB70F9FB3A4E57C8DC4A035D74564CA2CD4072516EC45E9E72",
    "edits": [
      {
        "offset": 3040,
        "remove": 16,
        "insert": "[rect[0], 1].max, [rect[1], 1].max"
      }
    ]
  },
  {
    "index": 226,
    "originalSha256": "4F9D813AC207CDA327990C5A68A65F6CCB430500BE8AE1F13C4A4E9CFB1AB802",
    "patchedSha256": "44B1A4BF7F38BE6003CA6F3EB8AE96879E2DC9ECA32D3030FD9E825B309A2C21",
    "edits": [
      {
        "offset": 11949,
        "remove": 0,
        "insert": "  def cradle_unshadowed_graphic\r\n    @bitmap[@char.direction]\r\n  end\r\n"
      },
      {
        "offset": 19790,
        "remove": 28,
        "insert": "|| sy > 487 || sx + w < 0 ||"
      },
      {
        "offset": 26598,
        "remove": 0,
        "insert": "  # Local rendering optimization: retain the original light and shadow appearance.\r\n  # Based on the performance investigation in Grokitach's CoN Android Port (GPL-2.0).\r\n"
      },
      {
        "offset": 26623,
        "remove": 71,
        "insert": "surface = $game_map.light_surface\r\n    return if surface.nil? || surface.disposed? || surface.opacity == 0\r\n    bmp = surface.bitmap\r\n    bmp.clear\r\n    bm"
      },
      {
        "offset": 26820,
        "remove": 159,
        "insert": "lantern = $game_map.lantern\r\n    return unless lantern.visible\r\n    x = lantern.x\r\n    y = lantern.y\r\n    r = "
      },
      {
        "offset": 27044,
        "remove": 308,
        "insert": "shadows = $game_map.surfaces.select { |s| s.visible?(sx,sy) && s.within?(x,x+dr,y,y+dr) }\r\n    if shadows.empty?\r\n      bmp.blt(lantern.sx,lantern.sy,lantern.cradle_unshadowed_graphic,Rect.new(0,0,dr,dr),lantern.opacity)\r\n    else\r\n      @btr = lantern.get_graphic\r\n      begin\r\n        shadows.each { |s| s.render_shadow(x,y,sx,sy,r,@btr) }\r\n        bmp.blt(lantern.sx,lantern.sy,@btr,Rect.new(0,0,dr,dr),lantern.opacity)\r\n      ensure\r\n        @btr.dispose if @btr && !@btr.disposed?\r\n        @btr = nil\r\n      end\r\n    end"
      }
    ]
  },
  {
    "index": 323,
    "originalSha256": "EDC3D8B1B399A4888E1D8772BBC012C5408A1B12E2C5C457D6C0F711415F5E68",
    "patchedSha256": "4931C58BE37B2BAF16D63C3DCB17C1371FE1A4F5AADFF8102483CAEE9DA37BD5",
    "edits": [
      {
        "offset": 2366,
        "remove": 0,
        "insert": "    unless visible\r\n      @cradle_hud_key = nil\r\n      return\r\n    end\r\n    key = [contents.object_id, $game_variables[23], $game_variables[293]]\r\n    return if @cradle_hud_key == key\r\n    @cradle_hud_key = key\r\n"
      }
    ]
  },
  {
    "index": 360,
    "originalSha256": "691F53086F674BC6E4A13BB1C712A4542C866C14A08FDB3674BBF93FF3B2586B",
    "patchedSha256": "884F9A02DBD4A40377BEE9F0CE4BC07888116D7B702FEC64753B19CFED2D97BC",
    "edits": [
      {
        "offset": 2,
        "remove": 7824,
        "insert": "Local mkxp-z compatibility: native runtime handles fullscreen and window sizing.\n"
      }
    ]
  },
  {
    "index": 406,
    "originalSha256": "53675A71F0CD52034661B1B5B5E0A0A52F717D50782383B88B29F1F4D668DBC3",
    "patchedSha256": "B86A5100BBAC31B4B991495FA9D59851BC0EA25C6F0F473AFF9C104B2A2D9D60",
    "edits": [
      {
        "offset": 241,
        "remove": 113,
        "insert": "\n    true"
      }
    ]
  },
  {
    "index": 408,
    "originalSha256": "E5F1183A695748A1AE047AB5EC2FA44313E2F1E3D04FE97323FFA45C5F177A8E",
    "patchedSha256": "041C7E14F63825DC6A380E7AE387E0A342581E76495FF5BBADC221D9470B39AD",
    "edits": [
      {
        "offset": 1,
        "remove": 848,
        "insert": " Local mkxp-z compatibility: configuration disables F12 reset; no RGSS-specific DLL hook.\n"
      }
    ]
  }
]
'@ | ConvertFrom-Json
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
function Patch-Archive([byte[]]$original){
 $entries=@(Read-Archive $original);if($entries.Count -ne 413){throw 'Unexpected archive entry count'}
 $out=[IO.MemoryStream]::new();$cursor=0
 foreach($change in $changes){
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
 if(($modified -join ',') -ne '140,226,323,360,406,408'){throw "Unexpected modifications: $modified"}
 return ,$result
}
function Resolve-Dir([string]$p){$item=Get-Item -LiteralPath $p;if(!$item.PSIsContainer){throw "Not a directory: $p"};$item.FullName}
function Is-Within([string]$child,[string]$parent){$c=[IO.Path]::GetFullPath($child).TrimEnd('\','/');$p=[IO.Path]::GetFullPath($parent).TrimEnd('\','/');$c.Equals($p,[StringComparison]::OrdinalIgnoreCase) -or $c.StartsWith($p+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)}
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
$game=Resolve-Dir $GameRoot
if(!(Test-Path -LiteralPath (Join-Path $game 'Data\Scripts.rvdata2'))){$game=Resolve-Dir (Join-Path $game 'en_us')};$gameParent=Split-Path -Parent $game
$runtime=Resolve-Dir $MkxpRoot;$exe=Join-Path $runtime 'mkxp-z.i686.exe';$archive=Join-Path $game 'Data\Scripts.rvdata2'
foreach($f in @('Game.ini','steam_api.dll','Audio\SE','Data\Scripts.rvdata2')){if(!(Test-Path -LiteralPath (Join-Path $game $f))){throw "Missing original game file: $f"}}
foreach($f in @('mkxp-z.i686.exe','stdlib','scripts\preload\ruby_classic_wrap.rb','scripts\preload\mkxp_wrap.rb','scripts\preload\win32_wrap.rb')){if(!(Test-Path -LiteralPath (Join-Path $runtime $f))){throw "Incomplete i686 mkxp-z extraction: $f"}}
if((Get-FileHash -LiteralPath $archive).Hash -ne $gameHash){throw 'Unsupported script archive. This patch is pinned to English Steam v3.0.0. No files were modified.'}
if((Get-FileHash -LiteralPath $exe).Hash -ne $runtimeHash -and !$AllowUntestedRuntime){throw 'Unrecognized mkxp-z build. Download the tested i686 build or explicitly pass -AllowUntestedRuntime.'}
$rawExe=[IO.File]::ReadAllBytes($exe);$pe=[BitConverter]::ToInt32($rawExe,60);if($pe -lt 0 -or $pe+6 -gt $rawExe.Length -or [BitConverter]::ToUInt16($rawExe,$pe+4) -ne 0x14c){throw 'A 32-bit Windows mkxp-z executable is required.'}
$patched=Patch-Archive ([IO.File]::ReadAllBytes($archive))
$audio=@(Get-ChildItem -LiteralPath (Join-Path $game 'Audio\SE') -File -Recurse -Filter '*.wav'|Where-Object {$f=Read-WaveFormat $_.FullName;$f -and $f.IsPcm -and $f.Bits -in 24,32})
Write-Host "Verified 413 scripts; six expected modifications. Patched archive SHA256: $(Hash-Bytes $patched)"
Write-Host "24/32-bit WAV sound effects found: $($audio.Count)"
if($VerifyOnly){Write-Host 'Verification complete: no game files written.';return}
if([string]::IsNullOrWhiteSpace($Destination)){throw 'Specify a new separate Destination directory.'};$dest=[IO.Path]::GetFullPath($Destination)
if((Is-Within $dest $gameParent) -or (Is-Within $gameParent $dest) -or (Is-Within $dest $runtime) -or (Is-Within $runtime $dest)){throw 'Destination must be outside and separate from game and runtime directories.'}
if(Test-Path -LiteralPath $dest){throw 'Destination already exists. Choose a new directory; nothing will be overwritten.'}
$target=Join-Path $dest 'en_us';New-Item -ItemType Directory -Path $target -Force|Out-Null
Write-Host 'Copying your local game into a separate directory...'
Get-ChildItem -LiteralPath $game -Directory -Force|ForEach-Object {Copy-Item -LiteralPath $_.FullName -Destination $target -Recurse}
foreach($name in @('Game.ini','Game.ico','Game.rvproj2','gamepad.json','patches.json','Roboto-Regular.ttf','steam_api.dll','System.rvdata2','.online_path_cache','.nomedia','.noscan','.nosearch')){$file=Join-Path $game $name;if(Test-Path -LiteralPath $file){Copy-Item -LiteralPath $file -Destination $target}}
$save=Join-Path $gameParent 'Save';if(!$FreshSaves -and (Test-Path -LiteralPath $save)){Copy-Item -LiteralPath $save -Destination $dest -Recurse}else{New-Item -ItemType Directory -Path (Join-Path $dest 'Save')|Out-Null}
Copy-Item -LiteralPath $exe -Destination (Join-Path $target 'Game.exe');Copy-Item -LiteralPath (Join-Path $runtime 'stdlib') -Destination $target -Recurse;Copy-Item -LiteralPath (Join-Path $runtime 'scripts') -Destination $target -Recurse -Force
if(Test-Path -LiteralPath (Join-Path $runtime 'LICENSE.txt')){Copy-Item -LiteralPath (Join-Path $runtime 'LICENSE.txt') -Destination (Join-Path $target 'mkxp-z-LICENSE.txt')}
[IO.File]::WriteAllBytes((Join-Path $target 'Data\Scripts.rvdata2'),$patched);Set-Content -LiteralPath (Join-Path $target 'steam_appid.txt') -Value '3469850' -Encoding ascii
@'
# Local, lifecycle-only performance patch for the two animation reference tables.
# Keep the original disposal logic and remove only already-disposed, zero-count keys.
module CradleAnimationCleanup
  @disabled = {}

  class ProbeBitmap
    def initialize(disposed)
      @disposed = disposed
    end
    def disposed?
      @disposed
    end
  end

  def self.prune(table, first, second)
    [first, second].each do |bitmap|
      next unless bitmap && table[bitmap] == 0 && bitmap.disposed?
      table.delete(bitmap)
    end
  end

  def self.cleanup(owner, first, second)
    return unless first || second
    return if @disabled[owner]
    prune(owner.class_variable_get(:@@_reference_count), first, second)
  rescue StandardError => error
    # Only a failure in this optional cleanup is handled; the original method's
    # exceptions still propagate normally. Disable the patch for this class if needed.
    @disabled[owner] = true
    CradleDiagnostic.log("animation cleanup disabled for #{owner}: #{error.class}: #{error.message}")
  end

  module BaseHook
    def dispose_animation(*args, &block)
      first = @ani_bitmap1
      second = @ani_bitmap2
      result = super(*args, &block)
      CradleAnimationCleanup.cleanup(Sprite_Base, first, second)
      result
    end
  end

  module PictureHook
    def dispose_animation(*args, &block)
      first = @ani_bitmap1
      second = @ani_bitmap2
      result = super(*args, &block)
      CradleAnimationCleanup.cleanup(Sprite_Picture, first, second)
      result
    end
  end

  def self.self_test
    finished = ProbeBitmap.new(true)
    shared = ProbeBitmap.new(false)
    zero_but_live = ProbeBitmap.new(false)
    unrelated = ProbeBitmap.new(true)
    table = { finished => 0, shared => 2, zero_but_live => 0, unrelated => 0 }
    prune(table, finished, shared)
    prune(table, zero_but_live, nil)
    prune(table, finished, finished)
    raise 'disposed zero-count key retained' if table.key?(finished)
    raise 'live/shared/unrelated key was changed' unless table == { shared => 2, zero_but_live => 0, unrelated => 0 }
    CradleDiagnostic.log('animation cleanup self-test passed (only disposed zero-count entries removed)')
  end

  def self.install(owner, hook)
    return if owner.ancestors.include?(hook)
    unless owner.class_variable_defined?(:@@_reference_count) && owner.class_variable_get(:@@_reference_count).is_a?(Hash)
      CradleDiagnostic.log("animation cleanup skipped: #{owner} reference table unavailable")
      return
    end
    if owner.private_method_defined?(:dispose_animation)
      hook.send(:private, :dispose_animation)
    elsif owner.protected_method_defined?(:dispose_animation)
      hook.send(:protected, :dispose_animation)
    elsif !owner.public_method_defined?(:dispose_animation)
      CradleDiagnostic.log("animation cleanup skipped: #{owner} disposal method unavailable")
      return
    end
    owner.prepend(hook)
    CradleDiagnostic.log("animation cleanup installed for #{owner}")
  end
end

begin
  CradleAnimationCleanup.self_test
  CradleAnimationCleanup.install(Sprite_Base, CradleAnimationCleanup::BaseHook) if defined?(Sprite_Base)
  CradleAnimationCleanup.install(Sprite_Picture, CradleAnimationCleanup::PictureHook) if defined?(Sprite_Picture)
rescue StandardError => error
  CradleDiagnostic.log("animation cleanup startup error: #{error.class}: #{error.message}")
end
'@ | Set-Content -LiteralPath (Join-Path $target 'scripts\preload\cradle_animation_cleanup.rb') -Encoding utf8NoBOM

@'
# Native engine diagnostic; no changes to game data.
module CradleDiagnostic
  PATH = File.expand_path("mkxp-test.log", Dir.pwd)
  def self.log(msg)
    File.open(PATH, "a") { |f| f.puts("[#{Time.now}] #{msg}") }
  rescue StandardError
  end
end
CradleDiagnostic.log("preload Ruby=#{RUBY_VERSION} platform=#{RUBY_PLATFORM} cwd=#{Dir.pwd}")
CradleDiagnostic.log("Steam App ID=#{ENV['SteamAppId']} dll=#{File.file?('steam_api.dll')}")
at_exit do
  error = $!
  CradleDiagnostic.log("exit #{error.class}: #{error.message}") if error
  CradleDiagnostic.log(error.backtrace.first(8).join(" | ")) if error && error.backtrace
end
'@ | Set-Content -LiteralPath (Join-Path $target 'scripts\preload\cradle_diagnostic.rb') -Encoding utf8NoBOM

@'
# Optional local performance fixes, kept outside the original script archive.
module CradlePerformance
  MODE_PATH = File.expand_path('cradle-performance-mode.txt', Dir.pwd)
  PROFILE_PATH = File.expand_path('cradle-profile-enabled.txt', Dir.pwd)
  MODE = (File.read(MODE_PATH).strip rescue 'baseline')
  def self.log(message)
    CradleDiagnostic.log("performance: #{message}")
  end
  def self.install
    log("mode=#{MODE}")
    if %w[steps both].include?(MODE) && defined?(Game_Party)
      unless Game_Party.method_defined?(:steps=)
        Game_Party.class_eval { attr_writer :steps }
      end
      # Validate with an isolated object, never the current party/save.
      probe = Game_Party.allocate
      probe.steps = 60
      raise 'step writer validation failed' unless probe.steps == 60
      log('step writer validated on isolated object')
    end
    if %w[sprites both].include?(MODE) && defined?(Theo::AntiLag) && Theo::AntiLag.const_defined?(:Optimize_Sprite, false)
      # Only visual off-screen updates. Do not change event simulation or collision.
      Theo::AntiLag.send(:remove_const, :Optimize_Sprite)
      Theo::AntiLag.const_set(:Optimize_Sprite, true)
      log("sprite culling enabled=#{Theo::AntiLag::Optimize_Sprite}")
    end
  rescue StandardError => error
    log("installation failed: #{error.class}: #{error.message}")
    raise
  end
  module FrameProbe
    def update(*args)
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      if @cradle_last_tick
        dt = (now - @cradle_last_tick) * 1000.0
        @cradle_sample ||= []
        @cradle_sample << dt
        if @cradle_sample.length >= 600
          a = @cradle_sample.sort
          map_id = defined?($game_map) && $game_map ? $game_map.map_id : nil
          scene = defined?(SceneManager) && SceneManager.scene ? SceneManager.scene.class : nil
          mean = a.sum / a.length
          CradlePerformance.log(format('profile scene=%s map=%s fps=%.2f p50=%.2fms p95=%.2fms p99=%.2fms max=%.2fms >25ms=%d >50ms=%d', scene, map_id, 1000.0 / mean, a[299], a[569], a[593], a[-1], a.count { |v| v > 25 }, a.count { |v| v > 50 }))
          @cradle_sample.clear
        end
      end
      @cradle_last_tick = now
      super(*args)
    end
  end
end
CradlePerformance.install
if File.file?(CradlePerformance::PROFILE_PATH)
  Graphics.singleton_class.prepend(CradlePerformance::FrameProbe)
  CradlePerformance.log('optional frame interval probe enabled')
end
'@ | Set-Content -LiteralPath (Join-Path $target 'scripts\preload\cradle_performance.rb') -Encoding utf8NoBOM

@'
# Read-only Steam check; never awards, clears, or modifies achievements.
CradleDiagnostic.log("postload reached: game scripts loaded")
begin
  if defined?(SteamUserStatsLite)
    steam = SteamUserStatsLite.instance
    CradleDiagnostic.log("Steam script initialized=#{steam.initted?}")
    if steam.initted?
      CradleDiagnostic.log("Steam license recognized=#{steam.is_subscribed.inspect}")
      CradleDiagnostic.log("Steam achievement count=#{steam.get_num_achievements.inspect}")
    end
  else
    CradleDiagnostic.log("Steam class unavailable")
  end
rescue StandardError => e
  CradleDiagnostic.log("Steam probe exception #{e.class}: #{e.message}")
end
# Record the underlying bitmap exception rather than suppressing it.
class Bitmap
  alias cradle_probe_original_skip_init pre_skip_init
  def pre_skip_init(*args)
    cradle_probe_original_skip_init(*args)
  rescue StandardError => e
    CradleDiagnostic.log("bitmap failure args=#{args.inspect} #{e.class}: #{e.message} stack=#{e.backtrace.first(10).join(' | ')}")
    raise
  end
end
'@ | Set-Content -LiteralPath (Join-Path $target 'scripts\preload\cradle_steam_probe.rb') -Encoding utf8NoBOM
$config=@{syncToRefreshrate=$false;preloadScript=@('scripts/preload/cradle_diagnostic.rb','scripts/preload/ruby_classic_wrap.rb','scripts/preload/mkxp_wrap.rb','scripts/preload/win32_wrap.rb');anyAltToggleFS=$true;enableReset=$false;displayFPS=$true;rgssVersion=3;useScriptNames=$true;fixedFramerate=0;dataPathApp='mkxp-steam';dataPathOrg='CradleSmoothPatch';execName='Game';vsync=$true;gameFolder='.';postloadScript=@('scripts/preload/cradle_steam_probe.rb','scripts/preload/cradle_performance.rb');renderer=4;windowTitle='Cradle of Nightmare - Smooth Patch';frameSkip=$false;smoothScaling=2;smoothScalingDown=1;bitmapSmoothScaling=1;bitmapSmoothScalingDown=1}
$mode='both';if($DisableExperimentalFixes){$mode='steps'}else{$config.postloadScript+=@('scripts/preload/cradle_animation_cleanup.rb')};Set-Content -LiteralPath (Join-Path $target 'cradle-performance-mode.txt') -Value $mode -Encoding ascii;$config|ConvertTo-Json -Depth 10|Set-Content -LiteralPath (Join-Path $target 'mkxp.json') -Encoding utf8NoBOM
if(!$SkipAudioFix){foreach($source in $audio){$relative=[IO.Path]::GetRelativePath($game,$source.FullName);$file=Join-Path $target $relative;$pcm="$file.pcm16.wav";Write-Host "Normalizing $relative";Convert-WavePcm16 $file $pcm;Move-Item -LiteralPath $pcm -Destination $file -Force};Write-Host "Normalized $($audio.Count) WAV sound effects using built-in PCM conversion."}
Write-Host "Installed into: $target"
Write-Host 'In Steam > Cradle of Nightmare > Properties > General > Launch Options, paste:'
Write-Host ('"'+(Join-Path $target 'Game.exe')+'" %command%')
Write-Host 'Launch using the Steam Play button. Clear the launch option to return to the original game.'


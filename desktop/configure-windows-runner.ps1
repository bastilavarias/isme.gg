$ErrorActionPreference = 'Stop'
$runner = Join-Path $PSScriptRoot 'windows\runner'
$main = Join-Path $runner 'main.cpp'
if (!(Test-Path -LiteralPath $main -PathType Leaf)) { throw 'Generated Windows runner missing.' }
# Only alter generated, Git-ignored runner resources.
$source = Get-Content -LiteralPath $main -Raw
$updated = $source.Replace('L"ismegg_desktop"', 'L"isme.gg"')
if ($updated -ne $source) { [IO.File]::WriteAllText($main,$updated) }

# Reuse isme.gg's existing mascot PNG as a Windows PNG-compressed ICO.
$brand = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'lib\brand_mark.dart') -Raw
$match = [regex]::Match($brand,"base64Decode\('([A-Za-z0-9+/=]+)'\)")
if (!$match.Success) { throw 'Bundled app artwork missing.' }
$png = [Convert]::FromBase64String($match.Groups[1].Value)
$width = [int]$png[19]
$height = [int]$png[23]
if ($width -lt 1 -or $height -lt 1 -or $png[16] -ne 0 -or $png[17] -ne 0 -or $png[18] -ne 0 -or
    $png[20] -ne 0 -or $png[21] -ne 0 -or $png[22] -ne 0) { throw 'Unexpected icon dimensions.' }
$stream = [IO.MemoryStream]::new()
$writer = [IO.BinaryWriter]::new($stream)
try {
    $writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]1)
    $writer.Write([byte]$width); $writer.Write([byte]$height); $writer.Write([byte]0); $writer.Write([byte]0)
    $writer.Write([uint16]1); $writer.Write([uint16]32)
    $writer.Write([uint32]$png.Length); $writer.Write([uint32]22); $writer.Write([byte[]]$png)
    $writer.Flush()
    $icon = Join-Path $runner 'resources\app_icon.ico'
    [IO.File]::WriteAllBytes($icon,$stream.ToArray())
} finally { $writer.Dispose(); $stream.Dispose() }

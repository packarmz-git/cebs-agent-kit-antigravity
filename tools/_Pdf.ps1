# _Pdf.ps1 - pure .NET PDF text extractor for PowerShell 5.1 (no installs). Dot-source: . "$PSScriptRoot\_Pdf.ps1"
# Handles: classic xref and object streams (/ObjStm), FlateDecode, page tree + inherited resources,
# fonts with /ToUnicode CMaps (bfchar/bfrange, 1- or 2-byte codes, Identity-H/Type0), WinAnsi literal strings,
# Tj TJ ' " operators, line breaks from Td/TD/T*/Tm, Form XObjects (Do). Output has "=== Page N ===" markers.
# Not handled: scanned/image-only pages (no OCR), encrypted PDFs, LZW/ASCII85 filters, Type3 glyph names.
Set-StrictMode -Version 2
Add-Type -AssemblyName System.IO.Compression

$script:PdfLatin = [System.Text.Encoding]::GetEncoding(28591)
$script:RxTok = New-Object System.Text.RegularExpressions.Regex(
    '\((?:\\.|[^\\()]|\((?:\\.|[^\\()]|\((?:\\.|[^\\()])*\))*\))*\)|<<|>>|<[0-9A-Fa-f\s]*>|\[|\]|/[^\s/\[\]()<>{}%]*|[-+]?(?:\d+\.?\d*|\.\d+)|[A-Za-z_*''"][A-Za-z0-9_*]*|%[^\r\n]*',
    [System.Text.RegularExpressions.RegexOptions]::Compiled)
# WinAnsi 0x80-0x9F -> Unicode
$script:WinAnsi = @{ 0x80 = 0x20AC; 0x82 = 0x201A; 0x83 = 0x0192; 0x84 = 0x201E; 0x85 = 0x2026; 0x86 = 0x2020; 0x87 = 0x2021; 0x88 = 0x02C6; 0x89 = 0x2030; 0x8A = 0x0160; 0x8B = 0x2039; 0x8C = 0x0152; 0x8E = 0x017D; 0x91 = 0x2018; 0x92 = 0x2019; 0x93 = 0x201C; 0x94 = 0x201D; 0x95 = 0x2022; 0x96 = 0x2013; 0x97 = 0x2014; 0x98 = 0x02DC; 0x99 = 0x2122; 0x9A = 0x0161; 0x9B = 0x203A; 0x9C = 0x0153; 0x9E = 0x017E; 0x9F = 0x0178 }

function Pdf-Inflate([byte[]]$buf) {
    if ($buf.Length -lt 3) { return $null }
    $off = 0; if (($buf[0] -band 0x0F) -eq 8) { $off = 2 }   # zlib header
    $cnt = $buf.Length - $off
    $ms = New-Object System.IO.MemoryStream -ArgumentList $buf, $off, $cnt
    $ds = New-Object System.IO.Compression.DeflateStream($ms, [System.IO.Compression.CompressionMode]::Decompress)
    $out = New-Object System.IO.MemoryStream
    $tmp = New-Object byte[] 65536
    try { while (($n = $ds.Read($tmp, 0, $tmp.Length)) -gt 0) { $out.Write($tmp, 0, $n) } } catch { if ($out.Length -eq 0) { return $null } }
    finally { $ds.Dispose() }
    return $out.ToArray()
}

function Pdf-Ref([string]$dict, [string]$key) {
    $m = [regex]::Match($dict, '/' + $key + '\s+(\d+)\s+\d+\s+R')
    if ($m.Success) { return [int]$m.Groups[1].Value }
    return -1
}

function New-PdfDoc([string]$path) {
    $bytes = [System.IO.File]::ReadAllBytes($path)
    $raw = $script:PdfLatin.GetString($bytes)
    $doc = @{ raw = $raw; objs = @{}; streams = @{}; cmaps = @{}; fontInfo = @{} }
    if ($raw -match '/Encrypt\s+\d+\s+\d+\s+R') { $doc.encrypted = $true } else { $doc.encrypted = $false }
    $rxObj = New-Object System.Text.RegularExpressions.Regex('(?<![\d])(\d+)\s+(\d+)\s+obj\b')
    $ms = $rxObj.Matches($raw)
    for ($i = 0; $i -lt $ms.Count; $i++) {
        $m = $ms[$i]; $num = [int]$m.Groups[1].Value
        $start = $m.Index + $m.Length
        $end = $raw.IndexOf('endobj', $start); if ($end -lt 0) { $end = $raw.Length }
        $body = $raw.Substring($start, $end - $start)
        $si = $body.IndexOf('stream')
        if ($si -ge 0 -and $body.Substring(0, $si) -match '>>\s*$') {
            $dict = $body.Substring(0, $si)
            $ds = $si + 6; if ($body[$ds] -eq "`r") { $ds++ }; if ($ds -lt $body.Length -and $body[$ds] -eq "`n") { $ds++ }
            $len = -1; $lm = [regex]::Match($dict, '/Length\s+(\d+)(?![\d\s]*\d\s+R)'); if ($lm.Success) { $len = [int]$lm.Groups[1].Value }
            $es = $body.LastIndexOf('endstream')
            if ($len -lt 0 -or $ds + $len -gt $body.Length) { $len = $es - $ds; if ($len -lt 0) { $len = 0 } }
            $doc.objs[$num] = $dict
            $doc.streams[$num] = @{ dict = $dict; data = $body.Substring($ds, $len) }
        } else { $doc.objs[$num] = $body }
    }
    # object streams
    foreach ($k in @($doc.streams.Keys)) {
        $s = $doc.streams[$k]
        if ($s.dict -notmatch '/Type\s*/ObjStm') { continue }
        $dec = Pdf-StreamText $doc $k; if (-not $dec) { continue }
        $n = 0; $first = 0
        if ($s.dict -match '/N\s+(\d+)') { $n = [int]$Matches[1] }
        if ($s.dict -match '/First\s+(\d+)') { $first = [int]$Matches[1] }
        $hdr = @([regex]::Matches($dec.Substring(0, [Math]::Min($first, $dec.Length)), '\d+') | ForEach-Object { [int]$_.Value })
        for ($j = 0; $j -lt $n -and (2 * $j + 1) -lt $hdr.Count; $j++) {
            $on = $hdr[2 * $j]; $oo = $first + $hdr[2 * $j + 1]
            $oe = $dec.Length; if ((2 * $j + 3) -lt $hdr.Count) { $oe = $first + $hdr[2 * $j + 3] }
            if ($oo -lt $dec.Length -and -not $doc.objs.ContainsKey($on)) { $doc.objs[$on] = $dec.Substring($oo, [Math]::Max(0, [Math]::Min($oe, $dec.Length) - $oo)) }
        }
    }
    return $doc
}

function Pdf-StreamText($doc, [int]$num) {
    if (-not $doc.streams.ContainsKey($num)) { return $null }
    $s = $doc.streams[$num]
    if ($s.ContainsKey('dec')) { return $s.dec }
    $buf = $script:PdfLatin.GetBytes($s.data)
    $res = $null
    if ($s.dict -match '/Filter\s*\[?\s*/FlateDecode\s*\]?' ) { $b = Pdf-Inflate $buf; if ($b) { $res = $script:PdfLatin.GetString($b) } }
    elseif ($s.dict -notmatch '/Filter') { $res = $s.data }
    $s.dec = $res
    return $res
}

function Pdf-Obj($doc, [int]$num) { if ($doc.objs.ContainsKey($num)) { return [string]$doc.objs[$num] }; return '' }

function Pdf-SubDict([string]$text, [string]$key) {
    # returns the inline << >> dict value of /key, or '' ; caller resolves references
    $i = [regex]::Match($text, '/' + $key + '\s*<<')
    if (-not $i.Success) { return '' }
    $p = $i.Index + $i.Length - 2; $depth = 0
    for ($q = $p; $q -lt $text.Length - 1; $q++) {
        if ($text[$q] -eq '<' -and $text[$q + 1] -eq '<') { $depth++; $q++ ; continue }
        if ($text[$q] -eq '>' -and $text[$q + 1] -eq '>') { $depth--; $q++; if ($depth -eq 0) { return $text.Substring($p, $q - $p + 1) } }
    }
    return ''
}

function Pdf-DictOrRef($doc, [string]$text, [string]$key) {
    $d = Pdf-SubDict $text $key
    if ($d) { return $d }
    $r = Pdf-Ref $text $key
    if ($r -ge 0) { return (Pdf-Obj $doc $r) }
    return ''
}

function Pdf-HexBytes([string]$h) {
    $h = ($h -replace '[^0-9A-Fa-f]', ''); if ($h.Length % 2) { $h += '0' }
    $b = New-Object byte[] ($h.Length / 2)
    for ($i = 0; $i -lt $b.Length; $i++) { $b[$i] = [Convert]::ToByte($h.Substring(2 * $i, 2), 16) }
    return ,$b
}
function Pdf-HexUnicode([string]$h) {
    $b = Pdf-HexBytes $h
    if ($b.Length -ge 2) { return [System.Text.Encoding]::BigEndianUnicode.GetString($b) }
    if ($b.Length -eq 1) { return [string][char]$b[0] }
    return ''
}

function Pdf-ParseCMap([string]$t) {
    $map = @{}; $bytesPer = 1
    $cs = [regex]::Match($t, 'begincodespacerange\s*<([0-9A-Fa-f]+)>')
    if ($cs.Success) { $bytesPer = [Math]::Max(1, [int]($cs.Groups[1].Value.Length / 2)) }
    foreach ($blk in [regex]::Matches($t, 'beginbfchar(.*?)endbfchar', 'Singleline')) {
        foreach ($m in [regex]::Matches($blk.Groups[1].Value, '<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]*)>')) { $map[[Convert]::ToInt32($m.Groups[1].Value, 16)] = (Pdf-HexUnicode $m.Groups[2].Value) }
    }
    foreach ($blk in [regex]::Matches($t, 'beginbfrange(.*?)endbfrange', 'Singleline')) {
        foreach ($m in [regex]::Matches($blk.Groups[1].Value, '<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*(<[0-9A-Fa-f]*>|\[[^\]]*\])')) {
            $lo = [Convert]::ToInt32($m.Groups[1].Value, 16); $hi = [Convert]::ToInt32($m.Groups[2].Value, 16)
            if ($hi - $lo -gt 65535) { continue }
            $v = $m.Groups[3].Value
            if ($v.StartsWith('[')) {
                $items = @([regex]::Matches($v, '<([0-9A-Fa-f]*)>') | ForEach-Object { $_.Groups[1].Value })
                for ($c = $lo; $c -le $hi -and ($c - $lo) -lt $items.Count; $c++) { $map[$c] = (Pdf-HexUnicode $items[$c - $lo]) }
            } else {
                $hx = $v.Trim('<', '>')
                $b = Pdf-HexBytes $hx
                if ($b.Length -lt 2) { $base = 0; if ($b.Length) { $base = $b[0] }; for ($c = $lo; $c -le $hi; $c++) { $map[$c] = [string][char]($base + $c - $lo) }; continue }
                $prefix = ''
                if ($b.Length -gt 2) { $prefix = [System.Text.Encoding]::BigEndianUnicode.GetString($b, 0, $b.Length - 2) }
                $last = ([int]$b[$b.Length - 2] -shl 8) -bor [int]$b[$b.Length - 1]
                for ($c = $lo; $c -le $hi; $c++) { $cp = $last + $c - $lo; if ($cp -le 0xFFFF) { $map[$c] = $prefix + [string][char]$cp } }
            }
        }
    }
    return @{ map = $map; bytes = $bytesPer }
}

function Pdf-ArrayOrRef($doc, [string]$text, [string]$key) {
    # value of /key as an array: inline [..] (nested once) or an indirect ref to an array object
    $m = [regex]::Match($text, '/' + $key + '\s*\[')
    if ($m.Success) {
        $depth = 0
        for ($q = $m.Index + $m.Length - 1; $q -lt $text.Length; $q++) {
            if ($text[$q] -eq '[') { $depth++ } elseif ($text[$q] -eq ']') { $depth--; if ($depth -eq 0) { return $text.Substring($m.Index + $m.Length - 1, $q - ($m.Index + $m.Length - 1) + 1) } }
        }
        return ''
    }
    $r = Pdf-Ref $text $key
    if ($r -ge 0) { return [string](Pdf-Obj $doc $r) }
    return ''
}

function Pdf-Advance([byte[]]$b, $fi) {
    # total advance in 1/1000 em for a shown string
    $n = 1; if ($fi -and $fi.two) { $n = 2 }
    if ($fi -and $fi.cmap) { $n = $fi.cmap.bytes }
    $sum = 0.0
    for ($i = 0; $i + $n - 1 -lt $b.Length; $i += $n) {
        $code = 0; for ($k = 0; $k -lt $n; $k++) { $code = ($code -shl 8) -bor [int]$b[$i + $k] }
        if ($fi -and $fi.w -and $fi.w.ContainsKey($code)) { $sum += $fi.w[$code] } elseif ($fi) { $sum += $fi.dw } else { $sum += 500 }
    }
    return $sum
}

function Pdf-FontInfo($doc, [int]$fontObj) {
    if ($doc.fontInfo.ContainsKey($fontObj)) { return $doc.fontInfo[$fontObj] }
    $fd = Pdf-Obj $doc $fontObj
    $info = @{ two = $false; cmap = $null }
    if ($fd -match '/Subtype\s*/Type0' -or $fd -match '/Encoding\s*/Identity-[HV]') { $info.two = $true }
    $tu = Pdf-Ref $fd 'ToUnicode'
    if ($tu -ge 0) { $ct = Pdf-StreamText $doc $tu; if ($ct) { $info.cmap = Pdf-ParseCMap $ct; if ($info.two -and $info.cmap.bytes -eq 1) { $info.cmap.bytes = 2 } } }
    # glyph widths (1/1000 em) for word-gap detection
    $info.w = @{}; $info.dw = 500
    $wd = $fd
    if ($info.two) {
        $dm = [regex]::Match($fd, '/DescendantFonts\s*(\[\s*(\d+)\s+\d+\s+R\s*\]|(\d+)\s+\d+\s+R)')
        if ($dm.Success) {
            $dn = $dm.Groups[2].Value; if (-not $dn) { $dn = $dm.Groups[3].Value }
            $dobj = Pdf-Obj $doc ([int]$dn)
            if ($dobj -match '^\s*\[\s*(\d+)\s+\d+\s+R') { $dobj = Pdf-Obj $doc ([int]$Matches[1]) }
            $wd = $dobj
        }
        $dwm = [regex]::Match($wd, '/DW\s+([\d.]+)'); if ($dwm.Success) { $info.dw = [double]$dwm.Groups[1].Value } else { $info.dw = 1000 }
        $wa = Pdf-ArrayOrRef $doc $wd 'W'
        if ($wa) {
            $tk = @([regex]::Matches($wa, '\[|\]|[-+]?[\d.]+') | ForEach-Object { $_.Value })
            $i = 0
            while ($i -lt $tk.Count) {
                if ($tk[$i] -eq '[' -or $tk[$i] -eq ']') { $i++; continue }
                $c1 = [int][double]$tk[$i]
                if ($i + 1 -lt $tk.Count -and $tk[$i + 1] -eq '[') {
                    $i += 2; $cc = $c1
                    while ($i -lt $tk.Count -and $tk[$i] -ne ']') { $info.w[$cc] = [double]$tk[$i]; $cc++; $i++ }
                    $i++
                } elseif ($i + 2 -lt $tk.Count) {
                    $c2 = [int][double]$tk[$i + 1]; $wv = [double]$tk[$i + 2]
                    if ($c2 - $c1 -lt 70000) { for ($cc = $c1; $cc -le $c2; $cc++) { $info.w[$cc] = $wv } }
                    $i += 3
                } else { break }
            }
        }
    } else {
        $fcm = [regex]::Match($fd, '/FirstChar\s+(\d+)')
        $wa = Pdf-ArrayOrRef $doc $fd 'Widths'
        if ($fcm.Success -and $wa) {
            $cc = [int]$fcm.Groups[1].Value
            foreach ($wm in [regex]::Matches($wa, '[-+]?[\d.]+')) { $info.w[$cc] = [double]$wm.Value; $cc++ }
        }
    }
    $doc.fontInfo[$fontObj] = $info
    return $info
}

function Pdf-StrBytes([string]$tok) {
    # literal (..) or hex <..> token -> byte[] (latin1 chars as bytes)
    if ($tok.StartsWith('<')) { return (Pdf-HexBytes $tok.Substring(1, $tok.Length - 2)) }
    $s = $tok.Substring(1, $tok.Length - 2)
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $s.Length; $i++) {
        $c = $s[$i]
        if ($c -ne '\') { [void]$sb.Append($c); continue }
        $i++; if ($i -ge $s.Length) { break }
        $e = $s[$i]
        switch -CaseSensitive ($e) {
            'n' { [void]$sb.Append("`n") } 'r' { [void]$sb.Append("`r") } 't' { [void]$sb.Append("`t") }
            'b' { } 'f' { }
            "`r" { if ($i + 1 -lt $s.Length -and $s[$i + 1] -eq "`n") { $i++ } }
            "`n" { }
            default {
                if ($e -ge '0' -and $e -le '7') {
                    $oct = [string]$e; while ($oct.Length -lt 3 -and $i + 1 -lt $s.Length -and $s[$i + 1] -ge '0' -and $s[$i + 1] -le '7') { $i++; $oct += $s[$i] }
                    [void]$sb.Append([char]([Convert]::ToInt32($oct, 8) -band 0xFF))
                } else { [void]$sb.Append($e) }
            }
        }
    }
    return ,($script:PdfLatin.GetBytes($sb.ToString()))
}

function Pdf-Decode([byte[]]$b, $fi) {
    $sb = New-Object System.Text.StringBuilder
    if ($fi -and $fi.cmap) {
        $n = $fi.cmap.bytes; $map = $fi.cmap.map
        for ($i = 0; $i + $n - 1 -lt $b.Length; $i += $n) {
            $code = 0; for ($k = 0; $k -lt $n; $k++) { $code = ($code -shl 8) -bor [int]$b[$i + $k] }
            if ($map.ContainsKey($code)) { [void]$sb.Append($map[$code]) } elseif ($n -eq 1 -and $code -ge 32) { [void]$sb.Append([char]$code) }
        }
        return $sb.ToString()
    }
    if ($fi -and $fi.two) { return '' }   # 2-byte font without ToUnicode: cannot decode
    foreach ($x in $b) { $c = [int]$x; if ($script:WinAnsi.ContainsKey($c)) { $c = $script:WinAnsi[$c] }; if ($c -ge 32 -or $c -eq 9) { [void]$sb.Append([char]$c) } elseif ($c -eq 10 -or $c -eq 13) { [void]$sb.Append(' ') } }
    return $sb.ToString()
}

function Pdf-ResFonts($doc, [string]$res) {
    $fonts = @{}
    $fd = Pdf-DictOrRef $doc $res 'Font'
    foreach ($m in [regex]::Matches($fd, '/([^\s/<>\[\]()]+)\s+(\d+)\s+\d+\s+R')) { $fonts[$m.Groups[1].Value] = [int]$m.Groups[2].Value }
    return $fonts
}
function Pdf-ResXObjects($doc, [string]$res) {
    $x = @{}
    $xd = Pdf-DictOrRef $doc $res 'XObject'
    foreach ($m in [regex]::Matches($xd, '/([^\s/<>\[\]()]+)\s+(\d+)\s+\d+\s+R')) { $x[$m.Groups[1].Value] = [int]$m.Groups[2].Value }
    return $x
}

function Pdf-Num([string]$t) {
    $v = 0.0
    if ([double]::TryParse($t, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
    return 0.0
}

function Pdf-RunContent($doc, [string]$content, [string]$res, $sb, [int]$depth) {
    $fonts = Pdf-ResFonts $doc $res
    $xobj = $null
    $ops = New-Object System.Collections.Generic.List[string]
    $fi = $null; $y = 0.0; $lastY = [double]::NaN; $lead = 0.0
    $fs = 10.0; $sc = 1.0; $lineX = 0.0; $curX = 0.0
    $inArr = $false; $arr = New-Object System.Collections.Generic.List[string]
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    foreach ($m in $script:RxTok.Matches($content)) {
        $t = $m.Value
        $c0 = $t[0]
        if ($c0 -eq '%') { continue }
        if ($t -eq '[') { $inArr = $true; $arr.Clear(); continue }
        if ($t -eq ']') { $inArr = $false; $ops.Add('__ARR__'); continue }
        if ($inArr) { $arr.Add($t); continue }
        if ($c0 -eq '(' -or ($c0 -eq '<' -and $t -ne '<<') -or $c0 -eq '/' -or $c0 -eq '-' -or $c0 -eq '+' -or $c0 -eq '.' -or [char]::IsDigit($c0) -or $t -eq '<<' -or $t -eq '>>') { $ops.Add($t); continue }
        $nOps = $ops.Count
        $gap = -1.0   # pending horizontal move in text space (for word-gap detection)
        switch -CaseSensitive ($t) {
            'BT' { $y = 0.0; $lineX = 0.0; $curX = 0.0; $sc = 1.0 }
            'Tf' { if ($nOps -ge 2) { $fn = $ops[$nOps - 2].TrimStart('/'); if ($fonts.ContainsKey($fn)) { $fi = Pdf-FontInfo $doc $fonts[$fn] } else { $fi = $null }; $fs = [Math]::Abs((Pdf-Num $ops[$nOps - 1])); if ($fs -eq 0) { $fs = 1.0 } } }
            'TL' { if ($nOps -ge 1) { $lead = (Pdf-Num $ops[$nOps - 1]) } }
            'Tm' {
                if ($nOps -ge 6) {
                    $sc = [Math]::Abs((Pdf-Num $ops[$nOps - 6])); if ($sc -eq 0) { $sc = 1.0 }
                    $nx = (Pdf-Num $ops[$nOps - 2]); $ny = (Pdf-Num $ops[$nOps - 1])
                    if (-not [double]::IsNaN($lastY) -and [Math]::Abs($ny - $lastY) -le 1.0) { $gap = $nx - $curX }
                    $y = $ny; $lineX = $nx; $curX = $nx
                }
            }
            'Td' {
                if ($nOps -ge 2) {
                    $ty = (Pdf-Num $ops[$nOps - 1]); $tx = (Pdf-Num $ops[$nOps - 2])
                    $nx = $lineX + $tx * $sc; $y += $ty * $sc
                    if ($ty -eq 0) { $gap = $nx - $curX }
                    $lineX = $nx; $curX = $nx
                }
            }
            'TD' { if ($nOps -ge 2) { $ty = (Pdf-Num $ops[$nOps - 1]); $tx = (Pdf-Num $ops[$nOps - 2]); $y += $ty * $sc; $lead = -$ty; $lineX += $tx * $sc; $curX = $lineX; if ($ty -eq 0) { $gap = 1e9 } } }
            'T*' { $y -= [Math]::Max(1.5, [Math]::Abs($lead)) * $sc; $curX = $lineX }
            default { }
        }
        if ($gap -ge 0 -and $gap -gt 0.18 * $fs * $sc -and $sb.Length -gt 0 -and $sb[$sb.Length - 1] -ne ' ' -and $sb[$sb.Length - 1] -ne "`n") { [void]$sb.Append(' ') }
        elseif ($gap -lt -1.0 * $fs * $sc -and $t -ne 'Tm' -and $sb.Length -gt 0 -and $sb[$sb.Length - 1] -ne ' ') { [void]$sb.Append(' ') }
        $shown = $null
        switch -CaseSensitive ($t) {
            'Tj' { if ($nOps -ge 1) { $bb = Pdf-StrBytes $ops[$nOps - 1]; $shown = Pdf-Decode $bb $fi; $curX += (Pdf-Advance $bb $fi) / 1000.0 * $fs * $sc } }
            "'" { $y -= [Math]::Max(1.5, [Math]::Abs($lead)) * $sc; $curX = $lineX; if ($nOps -ge 1) { $bb = Pdf-StrBytes $ops[$nOps - 1]; $shown = Pdf-Decode $bb $fi; $curX += (Pdf-Advance $bb $fi) / 1000.0 * $fs * $sc } }
            '"' { $y -= [Math]::Max(1.5, [Math]::Abs($lead)) * $sc; $curX = $lineX; if ($nOps -ge 1) { $bb = Pdf-StrBytes $ops[$nOps - 1]; $shown = Pdf-Decode $bb $fi; $curX += (Pdf-Advance $bb $fi) / 1000.0 * $fs * $sc } }
            'TJ' {
                $part = New-Object System.Text.StringBuilder
                foreach ($a in $arr) {
                    $a0 = $a[0]
                    if ($a0 -eq '(' -or $a0 -eq '<') { $bb = Pdf-StrBytes $a; [void]$part.Append((Pdf-Decode $bb $fi)); $curX += (Pdf-Advance $bb $fi) / 1000.0 * $fs * $sc }
                    else {
                        $v = 0.0
                        if ([double]::TryParse($a, [System.Globalization.NumberStyles]::Float, $inv, [ref]$v)) {
                            $curX -= $v / 1000.0 * $fs * $sc
                            if ($v -lt -180 -and $part.Length -gt 0 -and $part[$part.Length - 1] -ne ' ') { [void]$part.Append(' ') }
                        }
                    }
                }
                $shown = $part.ToString()
            }
            default { }
        }
        if ($shown) {
            if (-not [double]::IsNaN($lastY) -and [Math]::Abs($y - $lastY) -gt 1.0) { [void]$sb.Append("`n") }
            $lastY = $y; [void]$sb.Append($shown)
        }
        switch -CaseSensitive ($t) {
            'Do' {
                if ($depth -lt 3 -and $ops.Count -ge 1) {
                    if ($null -eq $xobj) { $xobj = Pdf-ResXObjects $doc $res }
                    $xn = $ops[$ops.Count - 1].TrimStart('/')
                    if ($xobj.ContainsKey($xn)) {
                        $xo = $xobj[$xn]
                        if ($doc.streams.ContainsKey($xo) -and $doc.streams[$xo].dict -match '/Subtype\s*/Form') {
                            $xc = Pdf-StreamText $doc $xo
                            $xres = Pdf-DictOrRef $doc $doc.streams[$xo].dict 'Resources'; if (-not $xres) { $xres = $res }
                            if ($xc) { [void]$sb.Append("`n"); Pdf-RunContent $doc $xc $xres $sb ($depth + 1); $lastY = [double]::NaN }
                        }
                    }
                }
            }
            default { }
        }
        $ops.Clear()
    }
}

function Get-PdfText([string]$path, [int]$maxPages = 2000) {
    # Returns @{ text; pages; chars; words; ok; reason }
    $doc = New-PdfDoc $path
    if ($doc.encrypted) { return @{ text = ''; pages = 0; chars = 0; ok = $false; reason = 'encrypted PDF' } }
    # page order: walk the page tree from the Catalog
    $pages = New-Object System.Collections.Generic.List[int]
    $root = -1
    foreach ($k in $doc.objs.Keys) { if ([string]$doc.objs[$k] -match '/Type\s*/Catalog') { $root = $k; break } }
    $visit = New-Object System.Collections.Generic.Stack[int]
    if ($root -ge 0) { $pr = Pdf-Ref (Pdf-Obj $doc $root) 'Pages'; if ($pr -ge 0) { $visit.Push($pr) } }
    $seen = @{}
    $order = New-Object System.Collections.Generic.List[int]
    function Walk([int]$n) {
        if ($seen.ContainsKey($n) -or $order.Count -ge $maxPages) { return }; $seen[$n] = 1
        $o = Pdf-Obj $doc $n
        if ($o -match '/Type\s*/Pages') {
            $km = [regex]::Match($o, '/Kids\s*\[([^\]]*)\]')
            foreach ($r in [regex]::Matches($km.Groups[1].Value, '(\d+)\s+\d+\s+R')) { Walk ([int]$r.Groups[1].Value) }
        } elseif ($o -match '/Type\s*/Page\b') { $order.Add($n) }
    }
    if ($visit.Count) { Walk $visit.Pop() }
    if ($order.Count -eq 0) { foreach ($k in ($doc.objs.Keys | Sort-Object)) { if ([string]$doc.objs[$k] -match '/Type\s*/Page\b') { $order.Add($k) } } }
    $sb = New-Object System.Text.StringBuilder
    $pn = 0
    foreach ($p in $order) {
        $pn++
        $po = Pdf-Obj $doc $p
        # inherited resources
        $res = Pdf-DictOrRef $doc $po 'Resources'
        $cur = $po; $lim = 0
        while (-not $res -and $lim -lt 20) { $par = Pdf-Ref $cur 'Parent'; if ($par -lt 0) { break }; $cur = Pdf-Obj $doc $par; $res = Pdf-DictOrRef $doc $cur 'Resources'; $lim++ }
        $cids = @()
        $cm = [regex]::Match($po, '/Contents\s*\[([^\]]*)\]')
        if ($cm.Success) { $cids = @([regex]::Matches($cm.Groups[1].Value, '(\d+)\s+\d+\s+R') | ForEach-Object { [int]$_.Groups[1].Value }) }
        else { $c1 = Pdf-Ref $po 'Contents'; if ($c1 -ge 0) { if ($doc.streams.ContainsKey($c1)) { $cids = @($c1) } else { $cids = @([regex]::Matches((Pdf-Obj $doc $c1), '(\d+)\s+\d+\s+R') | ForEach-Object { [int]$_.Groups[1].Value }) } } }
        $content = (@($cids | ForEach-Object { Pdf-StreamText $doc $_ } | Where-Object { $_ })) -join "`n"
        [void]$sb.Append("`n=== Page $pn ===`n")
        if ($content) { Pdf-RunContent $doc $content $res $sb 0 }
        [void]$sb.Append("`n")
    }
    $txt = $sb.ToString()
    $txt = [regex]::Replace($txt, '[ \t]+\n', "`n")
    $txt = [regex]::Replace($txt, '\n{3,}', "`n`n")
    $txt = [regex]::Replace($txt, '[\x00-\x08\x0B\x0C\x0E-\x1F]', '')
    $body = [regex]::Replace($txt, '=== Page \d+ ===', '')
    $nonWs = ([regex]::Replace($body, '\s', '')).Length
    $letters = ([regex]::Matches($body, '[A-Za-z]')).Count
    $words = ([regex]::Matches($body, '\b[A-Za-z]{3,}\b')).Count
    $ok = $true; $reason = 'ok'
    if ($nonWs -lt 100 -or $words -lt 20) { $ok = $false; $reason = "little or no text ($words words) - scanned/image PDF or unsupported font encoding" }
    elseif ($words * 4 -lt $letters * 0.25) { $ok = $false; $reason = "letter-spaced or fragmented text ($words words from $letters letters) - check the output or use Word/Node" }
    elseif ($letters -lt $nonWs * 0.45) { $ok = $false; $reason = ('garbled text ({0:P0} letters) - font without ToUnicode map' -f ($letters / [double]$nonWs)) }
    return @{ text = $txt.Trim() + "`n"; pages = $order.Count; chars = $body.Length; words = $words; ok = $ok; reason = $reason }
}

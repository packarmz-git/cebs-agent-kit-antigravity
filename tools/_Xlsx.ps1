<#
  _Xlsx.ps1 - minimal .xlsx reader / writer with no Excel, COM or module (Open XML in a zip).
  Dot-source it. Windows PowerShell 5.1 compatible. Values only (strings); the writer styles the header row
  (bold, grey, borders), wraps text, freezes the first row and adds a filter.
    Read-XlsxTable  <path>                      -> @{ ok; error; headers; rows (list of ordered hashtables); headerRow; sheetCount }
    Write-XlsxTable <path> <headers> <rows>     -> @{ ok; status ('OK'|'LOCKED'|'ERROR'); message }   (rows: list of hashtables / ordered)
#>
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function ConvertTo-XlsxColName([int]$index) {
    # 0 -> A, 25 -> Z, 26 -> AA
    $n = $index + 1
    $s = ''
    while ($n -gt 0) {
        $m = ($n - 1) % 26
        $s = [string][char](65 + $m) + $s
        $n = [int][math]::Floor(($n - 1) / 26)
    }
    return $s
}

function ConvertFrom-XlsxColName([string]$letters) {
    $n = 0
    foreach ($ch in $letters.ToUpperInvariant().ToCharArray()) { $n = $n * 26 + ([int][char]$ch - 64) }
    return ($n - 1)
}

function ConvertTo-XmlText([string]$s) {
    if ($null -eq $s) { return '' }
    # drop characters that are illegal in XML 1.0, then escape
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $s.ToCharArray()) {
        $c = [int]$ch
        if ($c -eq 9 -or $c -eq 10 -or $c -eq 13 -or ($c -ge 32 -and $c -le 55295) -or ($c -ge 57344 -and $c -le 65533)) { [void]$sb.Append($ch) }
        elseif ($c -ge 55296 -and $c -le 56319) { [void]$sb.Append($ch) }
        elseif ($c -ge 56320 -and $c -le 57343) { [void]$sb.Append($ch) }
    }
    return [System.Security.SecurityElement]::Escape($sb.ToString())
}

function Get-XlsxEntryText($zip, [string]$name) {
    $e = $zip.GetEntry($name)
    if (-not $e) { return $null }
    $sr = New-Object System.IO.StreamReader($e.Open(), (New-Object System.Text.UTF8Encoding($false)))
    try { return $sr.ReadToEnd() } finally { $sr.Dispose() }
}

function Read-XlsxTable {
    param([string]$Path, [string]$HeaderMarker = 'Backlog Number')
    $res = @{ ok = $false; error = ''; locked = $false; headers = @(); rows = (New-Object System.Collections.Generic.List[object]); headerRow = 0; sheetCount = 0 }
    $fs = $null; $zip = $null
    try {
        $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Read)
        $wbText = Get-XlsxEntryText $zip 'xl/workbook.xml'
        if (-not $wbText) { $res.error = 'not an xlsx (xl/workbook.xml missing)'; return $res }
        $wb = New-Object System.Xml.XmlDocument
        $wb.LoadXml($wbText)
        $sheets = @($wb.GetElementsByTagName('sheet'))
        $res.sheetCount = $sheets.Count
        if ($sheets.Count -lt 1) { $res.error = 'workbook has no sheets'; return $res }
        $rid = ''
        foreach ($a in $sheets[0].Attributes) { if ($a.LocalName -eq 'id') { $rid = $a.Value } }
        $target = 'worksheets/sheet1.xml'
        $relsText = Get-XlsxEntryText $zip 'xl/_rels/workbook.xml.rels'
        if ($relsText -and $rid) {
            $rd = New-Object System.Xml.XmlDocument
            $rd.LoadXml($relsText)
            foreach ($r in @($rd.GetElementsByTagName('Relationship'))) {
                if ($r.GetAttribute('Id') -eq $rid) { $target = $r.GetAttribute('Target') }
            }
        }
        $target = $target.TrimStart('/')
        if ($target -notlike 'xl/*') { $target = 'xl/' + $target }
        $shText = Get-XlsxEntryText $zip $target
        if (-not $shText) { $res.error = "sheet part $target missing"; return $res }
        $shared = New-Object System.Collections.Generic.List[string]
        $ssText = Get-XlsxEntryText $zip 'xl/sharedStrings.xml'
        if ($ssText) {
            $sd = New-Object System.Xml.XmlDocument
            $sd.LoadXml($ssText)
            foreach ($si in @($sd.GetElementsByTagName('si'))) {
                $sb = New-Object System.Text.StringBuilder
                foreach ($t in @($si.GetElementsByTagName('t'))) { [void]$sb.Append($t.InnerText) }
                $shared.Add($sb.ToString())
            }
        }
        $sx = New-Object System.Xml.XmlDocument
        $sx.LoadXml($shText)
        $grid = New-Object System.Collections.Generic.List[object]
        foreach ($row in @($sx.GetElementsByTagName('row'))) {
            $cells = @{}
            $maxc = -1
            foreach ($c in @($row.GetElementsByTagName('c'))) {
                $ref = $c.GetAttribute('r')
                $m = [regex]::Match($ref, '^([A-Za-z]+)(\d+)$')
                if (-not $m.Success) { continue }
                $ci = ConvertFrom-XlsxColName $m.Groups[1].Value
                $type = $c.GetAttribute('t')
                $val = ''
                if ($type -eq 'inlineStr') {
                    $sb = New-Object System.Text.StringBuilder
                    foreach ($t in @($c.GetElementsByTagName('t'))) { [void]$sb.Append($t.InnerText) }
                    $val = $sb.ToString()
                } else {
                    $vn = $c.GetElementsByTagName('v')
                    if ($vn.Count -gt 0) {
                        $val = $vn[0].InnerText
                        if ($type -eq 's') {
                            $ix = 0
                            if ([int]::TryParse($val, [ref]$ix) -and $ix -ge 0 -and $ix -lt $shared.Count) { $val = $shared[$ix] } else { $val = '' }
                        }
                    }
                }
                $cells[$ci] = $val
                if ($ci -gt $maxc) { $maxc = $ci }
            }
            $grid.Add(@{ n = [int]$row.GetAttribute('r'); cells = $cells; max = $maxc })
        }
        $hdr = $null
        $limit = [math]::Min(10, $grid.Count)
        for ($i = 0; $i -lt $limit; $i++) {
            foreach ($k in $grid[$i].cells.Keys) { if ([string]$grid[$i].cells[$k] -eq $HeaderMarker) { $hdr = $i } }
            if ($null -ne $hdr) { break }
        }
        if ($null -eq $hdr) {
            if ($grid.Count -eq 0) { $res.ok = $true; return $res }
            $res.error = "no header row containing '$HeaderMarker' in the first 10 rows"
            return $res
        }
        $hrow = $grid[$hdr]
        $headers = New-Object System.Collections.Generic.List[string]
        $colMap = @{}
        for ($c = 0; $c -le $hrow.max; $c++) {
            $h = ''
            if ($hrow.cells.ContainsKey($c)) { $h = ([string]$hrow.cells[$c]).Trim() }
            if ($h -and -not $colMap.ContainsKey($h)) { $colMap[$h] = $c; $headers.Add($h) }
        }
        $res.headers = $headers.ToArray()
        $res.headerRow = $hrow.n
        for ($i = $hdr + 1; $i -lt $grid.Count; $i++) {
            $r = $grid[$i]
            $h2 = [ordered]@{}
            $any = $false
            foreach ($h in $headers) {
                $v = ''
                if ($r.cells.ContainsKey($colMap[$h])) { $v = [string]$r.cells[$colMap[$h]] }
                $h2[$h] = $v
                if ($v -ne '') { $any = $true }
            }
            if ($any) { $res.rows.Add($h2) }
        }
        $res.ok = $true
        return $res
    } catch [System.IO.IOException] {
        $res.error = $_.Exception.Message
        if (-not ($_.Exception.Message -match '(?i)central directory|end of central|invalid|corrupt|signature')) { $res.locked = $true }
        return $res
    } catch {
        $res.error = $_.Exception.Message
        return $res
    } finally {
        if ($zip) { $zip.Dispose() }
        if ($fs) { $fs.Dispose() }
    }
}

function New-XlsxBytes([string[]]$Headers, $Rows, [string]$SheetName = 'Release') {
    $nCols = $Headers.Count
    $nRows = @($Rows).Count
    $widths = New-Object 'int[]' $nCols
    for ($c = 0; $c -lt $nCols; $c++) { $widths[$c] = [math]::Min(40, [math]::Max(12, $Headers[$c].Length + 2)) }
    foreach ($r in @($Rows)) {
        for ($c = 0; $c -lt $nCols; $c++) {
            $v = ''
            if ($r.Contains($Headers[$c])) { $v = [string]$r[$Headers[$c]] }
            $len = [math]::Min(60, $v.Length + 2)
            if ($len -gt $widths[$c]) { $widths[$c] = $len }
        }
    }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    [void]$sb.Append('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
    $lastRef = (ConvertTo-XlsxColName ($nCols - 1)) + [string]($nRows + 1)
    [void]$sb.Append('<dimension ref="A1:' + $lastRef + '"/>')
    [void]$sb.Append('<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/><selection pane="bottomLeft" activeCell="A2" sqref="A2"/></sheetView></sheetViews>')
    [void]$sb.Append('<sheetFormatPr defaultRowHeight="15"/>')
    [void]$sb.Append('<cols>')
    for ($c = 0; $c -lt $nCols; $c++) {
        [void]$sb.Append('<col min="' + ($c + 1) + '" max="' + ($c + 1) + '" width="' + $widths[$c] + '" customWidth="1"/>')
    }
    [void]$sb.Append('</cols><sheetData>')
    [void]$sb.Append('<row r="1">')
    for ($c = 0; $c -lt $nCols; $c++) {
        [void]$sb.Append('<c r="' + (ConvertTo-XlsxColName $c) + '1" s="1" t="inlineStr"><is><t xml:space="preserve">' + (ConvertTo-XmlText $Headers[$c]) + '</t></is></c>')
    }
    [void]$sb.Append('</row>')
    $rn = 2
    foreach ($r in @($Rows)) {
        [void]$sb.Append('<row r="' + $rn + '">')
        for ($c = 0; $c -lt $nCols; $c++) {
            $v = ''
            if ($r.Contains($Headers[$c])) { $v = [string]$r[$Headers[$c]] }
            $ref = (ConvertTo-XlsxColName $c) + $rn
            if ($v -eq '') { [void]$sb.Append('<c r="' + $ref + '" s="2"/>') }
            else { [void]$sb.Append('<c r="' + $ref + '" s="2" t="inlineStr"><is><t xml:space="preserve">' + (ConvertTo-XmlText $v) + '</t></is></c>') }
        }
        [void]$sb.Append('</row>')
        $rn++
    }
    [void]$sb.Append('</sheetData>')
    [void]$sb.Append('<autoFilter ref="A1:' + $lastRef + '"/>')
    [void]$sb.Append('</worksheet>')
    $sheetXml = $sb.ToString()

    $styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' +
        '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>' +
        '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFD9D9D9"/><bgColor indexed="64"/></patternFill></fill></fills>' +
        '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border><border><left style="thin"><color auto="1"/></left><right style="thin"><color auto="1"/></right><top style="thin"><color auto="1"/></top><bottom style="thin"><color auto="1"/></bottom><diagonal/></border></borders>' +
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>' +
        '<cellXfs count="3">' +
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>' +
        '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>' +
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>' +
        '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'
    $safeSheet = ConvertTo-XmlText $SheetName
    $parts = [ordered]@{
        '[Content_Types].xml' = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>'
        '_rels/.rels' = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'
        'xl/workbook.xml' = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="' + $safeSheet + '" sheetId="1" r:id="rId1"/></sheets></workbook>'
        'xl/_rels/workbook.xml.rels' = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'
        'xl/styles.xml' = $styles
        'xl/worksheets/sheet1.xml' = $sheetXml
    }
    $ms = New-Object System.IO.MemoryStream
    $zip = New-Object System.IO.Compression.ZipArchive($ms, [System.IO.Compression.ZipArchiveMode]::Create, $true)
    $enc = New-Object System.Text.UTF8Encoding($false)
    foreach ($k in $parts.Keys) {
        $e = $zip.CreateEntry($k)
        $st = $e.Open()
        $b = $enc.GetBytes([string]$parts[$k])
        $st.Write($b, 0, $b.Length)
        $st.Dispose()
    }
    $zip.Dispose()
    $bytes = $ms.ToArray()
    $ms.Dispose()
    return ,$bytes
}

function Write-XlsxTable {
    # Writes (creates or replaces the content of) one .xlsx. Never replaces a file another program has open:
    # tries to open it exclusively, retries, and reports LOCKED instead. Also treats an Excel ~$ owner file as a lock.
    param([string]$Path, [string[]]$Headers, $Rows, [string]$SheetName = 'Release', [int]$Retries = 3, [int]$WaitSec = 3)
    $res = @{ ok = $false; status = 'ERROR'; message = '' }
    try { $bytes = New-XlsxBytes $Headers $Rows $SheetName } catch { $res.message = 'could not build the workbook: ' + $_.Exception.Message; return $res }
    $dir = Split-Path -Parent $Path
    $leaf = Split-Path -Leaf $Path
    $ownerFile = Join-Path $dir ('~$' + $leaf)
    for ($try = 1; $try -le $Retries; $try++) {
        $locked = $false
        if (Test-Path -LiteralPath $ownerFile) { $locked = $true }
        $fs = $null
        if (-not $locked) {
            try {
                if (Test-Path -LiteralPath $Path) {
                    $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
                    $orig = New-Object 'byte[]' ([int]$fs.Length)
                    $null = $fs.Read($orig, 0, $orig.Length)
                    $fs.Position = 0
                    try {
                        $fs.SetLength(0)
                        $fs.Write($bytes, 0, $bytes.Length)
                        $fs.Flush()
                    } catch {
                        $fs.Position = 0
                        $fs.SetLength(0)
                        $fs.Write($orig, 0, $orig.Length)
                        $fs.Flush()
                        throw
                    }
                    $fs.Dispose()
                    $res.ok = $true; $res.status = 'OK'; $res.message = 'written'
                    return $res
                } else {
                    $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
                }
                $fs.Write($bytes, 0, $bytes.Length)
                $fs.Flush()
                $fs.Dispose()
                $res.ok = $true; $res.status = 'OK'; $res.message = 'written'
                return $res
            } catch [System.IO.IOException] {
                $locked = $true
                if ($fs) { try { $fs.Dispose() } catch { } }
            } catch {
                if ($fs) { try { $fs.Dispose() } catch { } }
                $res.message = $_.Exception.Message
                return $res
            }
        }
        if ($locked -and $try -lt $Retries) { Start-Sleep -Seconds $WaitSec }
    }
    $res.status = 'LOCKED'
    $res.message = 'the workbook is open in Excel or being synced; it was not changed'
    return $res
}

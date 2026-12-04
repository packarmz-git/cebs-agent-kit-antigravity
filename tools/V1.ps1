<#
.SYNOPSIS
  Terminal wrapper around tools\V1.psm1 so agents can call VersionOne with the auto-approved
  ".\tools\*.ps1" pattern. Read-only unless the user OKs a write (-Confirm).
.EXAMPLE
  .\tools\V1.ps1 Test-Auth
  .\tools\V1.ps1 Get-Item -Number B-1234567 [-Json]
  .\tools\V1.ps1 Get-Item -Number B-1234567 -XmlFile work\B-1234567\ac\v1.xml   (browser fallback)
  .\tools\V1.ps1 Get-Sprint [-Timebox "CEBS - CY26 - PI.05.01"] [-Team "..."]
  .\tools\V1.ps1 Find -Query "auto assign"
  .\tools\V1.ps1 Get-Meta -Asset Story -Find Accept
  .\tools\V1.ps1 To-WorkItem -Number B-1234567[,D-7654321,E-12345] [-NoSetCurrent]
        (ONLY for IDs the user named: work\<Team>\<PI>\Stories|Defects|Features\<ID>\. A story/defect with a parent feature also
         pulls the feature and EVERY child (all statuses): context-only sibling folders (own PI, no pipeline) and
         Features\E-x\feature-context.md; the named item is the active one. Re-run = refresh. -NoFeature skips the feature pull.
         Browser fallback: -XmlFile <item.xml> -FeatureXmlFile <feature.xml> -ChildXmlFile <children.xml>)
  .\tools\V1.ps1 Sync-Sprint [-Timebox "..."]      (LIST only - same as Get-OpenWork; never creates folders)
  .\tools\V1.ps1 Url -Number B-1234567             (print the REST URL Get-Item calls; E- = Epic)
  .\tools\V1.ps1 Repair-Config                     (Setup-Workspace.ps1 runs it: fixes v1AcFields.Epic)
  .\tools\V1.ps1 Attach-StoryDocs -Number B-1234567 -Kind design-plan
  .\tools\V1.ps1 Attach-StoryDocs -Number B-1234567 -Kind test-cases
  .\tools\V1.ps1 Attach-StoryDocs -Number B-1234567 -Kind code-review
        (when that artifact is written or revised: attach or replace it on the story; report the names;
         if a file is missing or upload fails, continue and report - no -Confirm)
  .\tools\V1.ps1 Add-Attachment -Number B-1234567 -Path work\...\dev\design-plan.md [-Name "Design plan"]
        (one file under the item folder; replaces the same Filename if it is already on the story)
  Team scope (per person, local\user.json - never committed):
  .\tools\V1.ps1 Get-UserSettings
  .\tools\V1.ps1 List-Teams [-Name pion]          (numbered list of active teams; Find-Team = same)
  .\tools\V1.ps1 Set-Team -Pick 2 [-Name pion]    (the number the user picked; or -Oid Team:123456; validated in V1, creates work\<Team>\)
  .\tools\V1.ps1 Get-CurrentIteration [-Team Team:123456]
  .\tools\V1.ps1 Get-OpenWork [-Type Story|Defect|Feature] [-AllOpen] [-Filter text] [-Max 25]
        (LIST only: numbered table #, ID, type, title, PI, status - first 25 + total count; the user replies with numbers/IDs -> To-WorkItem for those)
#>
param(
    [Parameter(Position = 0)][ValidateSet('Test-Auth', 'Get-Item', 'Get-Sprint', 'Find', 'Get-Meta', 'To-WorkItem', 'Sync-Sprint', 'Url', 'Set-Status', 'Add-Note', 'Add-Attachment', 'Attach-StoryDocs', 'Get-UserSettings', 'List-Teams', 'Find-Team', 'Set-Team', 'Get-CurrentIteration', 'Get-OpenWork', 'Repair-Config')][string]$Command = 'Test-Auth',
    [string]$Number, [string]$Team, [string]$Name, [string]$Oid, [string]$Scope, [ValidateSet('', 'Story', 'Defect', 'Feature')][string]$Type = '', [switch]$AllOpen, [string]$Timebox, [string]$Query, [string]$Asset = 'Story', [string]$Find = 'Accept', [string]$Path, [ValidateSet('', 'design-plan', 'test-cases', 'code-review')][string]$Kind = '',
    [string]$XmlFile, [string]$ChildXmlFile, [string]$FeatureXmlFile, [switch]$NoFeature, [switch]$NoChildren, [int]$Pick = 0, [string]$Filter, [string]$Status, [string]$Title, [string]$Text, [switch]$Json, [switch]$NoSetCurrent, [switch]$Confirm, [int]$Max = 25, [string]$Code, [string]$DisplayName
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'V1.psm1') -Force -DisableNameChecking
function Show-OpenWork($w, [int]$cap) {
    # Compact numbered list, max $cap rows (default 25) + total. Never creates folders.
    if ($cap -le 0 -or $cap -gt 25) { $cap = 25 }
    $items = @($w.items); $n = [Math]::Min($cap, $items.Count)
    Write-Output "# Open work - team $($w.team), $($w.sprint): showing $n of $($w.total) item(s)$(if ($w.total -gt $n) { ' - narrow with -Type / -Filter <text> / -Timebox' })"
    if ($n -eq 0) { return }
    Write-Output ('{0,3}  {1,-10} {2,-7} {3,-50} {4,-12} {5}' -f '#', 'ID', 'Type', 'Title', 'PI', 'Status')
    for ($i = 0; $i -lt $n; $i++) {
        $r = $items[$i]; $ti = [string]$r.title; if ($ti.Length -gt 50) { $ti = $ti.Substring(0, 47) + '...' }
        $pi = [string]$r.pi; if (-not $pi) { $pi = 'NoPI' }
        Write-Output ('{0,3}  {1,-10} {2,-7} {3,-50} {4,-12} {5}' -f ($i + 1), $r.number, $r.type, $ti, $pi, $r.status)
    }
    Write-Output 'No folders were created. Reply with the numbers or IDs to set up; then: tools\V1.ps1 To-WorkItem -Number <ID>[,<ID>...]'
}
try {
    switch ($Command) {
        'Test-Auth' { $r = Test-V1Auth; Write-Output "V1 auth: $($r.status) - $($r.detail)"; if ($r.status -ne 'ok') { exit 4 } }
        'Get-Item' {
            $i = Get-V1Item -Number $Number -XmlFile $XmlFile
            if ($Json) { Write-Output ($i | ConvertTo-Json -Depth 5) }
            else {
                Write-Output "# $($i.type) $($i.number): $($i.title)"
                Write-Output "Status: $($i.status)   Sprint: $($i.sprint)   Owner: $($i.owner)   Estimate: $($i.estimate)   Team: $($i.team)"
                Write-Output "URL: $($i.url)"
                Write-Output "`n## Description`n$($i.description -replace '<[^>]+>', ' ')"
                Write-Output "`n## Acceptance criteria ($($i.acField))`n$($i.acceptanceCriteria -replace '(?i)<\s*br\s*/?>|</(p|li|div)>', "`n" -replace '<[^>]+>', '')"
                Write-Output "`n## Linked`n$((@($i.links) + @($i.notes)) -join "`n")"
            }
        }
        'Get-Sprint' { $l = @(Get-V1Sprint -Team $Team -Timebox $Timebox -XmlFile $XmlFile); if ($Json) { Write-Output ($l | ConvertTo-Json -Depth 4) } else { Write-Output "# Sprint items: $($l.Count)"; $l | Format-Table number, type, status, estimate, title -AutoSize | Out-String -Width 220 | Write-Output } }
        'Find' { $l = @(Find-V1Items -Query $Query -Max $Max -XmlFile $XmlFile); $l | Format-Table number, type, status, sprint, title -AutoSize | Out-String -Width 220 | Write-Output }
        'Get-Meta' { Get-V1Meta -Asset $Asset -Find $Find -XmlFile $XmlFile | Write-Output }
        'To-WorkItem' {
            $ids = @($Number -split '[,; ]+' | Where-Object { $_ })
            if ($ids.Count -eq 0) { throw 'To-WorkItem needs -Number <ID>[,<ID>...] - only the IDs the user named.' }
            if ($ids.Count -gt 25) { throw "Refused: $($ids.Count) IDs at once. Folders are created only for the items the user picks (max 25 per call)." }
            foreach ($n in $ids) { [void](Export-V1ToWorkItem -Number $n -XmlFile $XmlFile -ChildXmlFile $ChildXmlFile -FeatureXmlFile $FeatureXmlFile -NoFeature:$NoFeature -NoChildren:$NoChildren -NoSetCurrent:($NoSetCurrent -or $ids.Count -gt 1)) }
        }
        'Sync-Sprint' {
            # 1.1.1: list only (it used to create a folder for every sprint item).
            $w = Get-V1OpenWork -Team $Team -Timebox $Timebox -Filter $Filter -XmlFile $XmlFile
            Show-OpenWork $w $Max
        }
        'Url' { Write-Output (Get-V1ItemUrl $Number) }
        'Repair-Config' { [void](Repair-V1Config) }
        'Get-UserSettings' {
            $u = Get-V1UserSettings
            if ($u.v1Team) { Write-Output "V1 team: $($u.v1Team.name) ($($u.v1Team.oid))" } else { Write-Output 'V1 team: not set (first run: List-Teams [-Name <part>] -> the user picks a number -> Set-Team -Pick <n>)' }
            if ($u.v1Scope) { Write-Output "V1 scope/project: $($u.v1Scope.name) ($($u.v1Scope.oid))" } else { Write-Output 'V1 scope/project: not set (optional)' }
            if ($u.v1Team) { $ut = Get-UserTeam; if ($u.teamDisplayName) { Write-Output "Team display name: $($u.teamDisplayName) (work folder: work\$($ut.folder)\)" } else { $pp = Get-TeamDisplayProposal $u.v1Team.name $u.teamCode; Write-Output "Team display name: not set (work folder: work\$($ut.folder)\)$(if ($pp -and $pp -ne $ut.folder -and $pp -ne $u.v1Team.name) { " - propose '$pp', confirm once with the user, then tools\V1.ps1 Set-Team -DisplayName '$pp'" })" } }
            if ($u.teamCode) { Write-Output "Team code: $($u.teamCode)" } else { Write-Output 'Team code: not set - ask the user for the team''s letter code (e.g. PP for Pega Pioneers), then tools\V1.ps1 Set-Team -Code PP' }
            if (-not $u.v1Team) { exit 5 }
        }
        { $_ -in @('List-Teams', 'Find-Team') } {
            $l = @(Find-V1Team -Name $Name -XmlFile $XmlFile)
            if ($Json) { Write-Output (ConvertTo-Json -InputObject $l -Depth 3) }
            elseif ($l.Count -eq 0) { Write-Output "No active V1 team$(if ($Name) { " matches '$Name'" }). Try a shorter part of the name."; exit 5 }
            else {
                $cap = [Math]::Min($Max, $l.Count)
                Write-Output "# Active V1 teams$(if ($Name) { " matching '$Name'" }): showing $cap of $($l.Count)$(if ($l.Count -gt $cap) { " - narrow with -Name <part>" })"
                for ($i = 0; $i -lt $cap; $i++) { Write-Output ('{0,3}. {1}  ({2})' -f ($i + 1), $l[$i].name, $l[$i].oid) }
                $nmArg = ''; if ($Name) { $nmArg = ' -Name "' + $Name + '"' }
                Write-Output "Reply with the number of your team. Then: tools\V1.ps1 Set-Team -Pick <n>$nmArg"
            }
        }
        'Set-Team' {
            if ($DisplayName -and $Pick -le 0 -and -not $Oid) {
                $r = Set-V1UserTeamDisplayName -Name $DisplayName
                Write-Output "Saved team display name '$($r.displayName)' to local\user.json (V1 name and oid unchanged). Work folder: $($r.folder)"
                foreach ($m in @($r.messages)) { if ($m -match '^WARNING: ') { Write-Warning $m.Substring(9) } else { Write-Output $m } }
                if (-not $Code) { break }
            }
            if ($Code -and $Pick -le 0 -and -not $Oid) { $tc = Set-V1UserTeamCode -Code $Code; Write-Output "Saved team code $tc to local\user.json (Product Name: EBS_${tc}_B1234567 * <version>)."; break }
            if ($Pick -gt 0) {
                $l = @(Find-V1Team -Name $Name -XmlFile $XmlFile)
                if ($Pick -gt $l.Count) { throw "No team number $Pick in the list ($($l.Count) team(s)). Re-run List-Teams with the same -Name." }
                $Oid = $l[$Pick - 1].oid; $Name = ''
            }
            if (-not $Oid) { throw 'Set-Team needs -Pick <n> (from List-Teams) or -Oid Team:nnnn.' }
            $r = Set-V1UserTeam -Oid $Oid -Name $Name -ScopeOid $Scope -XmlFile $XmlFile -Code $Code -DisplayName $DisplayName
            Write-Output "Saved your V1 team: $($r.name) ($($r.oid)) to local\user.json (yours only, not committed). Work folder: $($r.folder)"
            if ($r.teamCode) { Write-Output "Team code: $($r.teamCode)" } else { Write-Output "TEAM CODE MISSING: ask the user for the team's short letter code (e.g. PP for Pega Pioneers), then tools\V1.ps1 Set-Team -Code <XX>." }
            if (-not $r.displayName) { $pp = Get-TeamDisplayProposal $r.name $r.teamCode; if ($pp -and $pp -ne (Split-Path $r.folder -Leaf) -and $pp -ne $r.name) { Write-Output "TEAM DISPLAY NAME: propose '$pp' as the folder name. Confirm ONCE with the user, then: tools\V1.ps1 Set-Team -DisplayName '$pp'" } }
        }
        'Get-CurrentIteration' {
            $it = Get-V1CurrentIteration -Team $Team -XmlFile $XmlFile
            if ($Json) { Write-Output ($it | ConvertTo-Json) } else { Write-Output "Current sprint of $($it.team): $($it.name) ($($it.oid)) $($it.begin) .. $($it.end) - $($it.items) item(s)" }
        }
        'Get-OpenWork' {
            $w = Get-V1OpenWork -Team $Team -Type $Type -AllOpen:$AllOpen -Timebox $Timebox -Filter $Filter -XmlFile $XmlFile
            if ($Json) { Write-Output ($w | ConvertTo-Json -Depth 4) } else { Show-OpenWork $w $Max }
        }
        'Set-Status' { Write-Output (Set-V1Status -Number $Number -Status $Status -Confirm:$Confirm) }
        'Add-Note' { Write-Output (Add-V1Note -Number $Number -Title $(if ($Title) { $Title } else { 'CEBS Agent Kit note' }) -Text $Text -Confirm:$Confirm) }
        'Add-Attachment' {
            if (-not $Number) { throw 'Add-Attachment needs -Number <ID>.' }
            if (-not $Path) { throw 'Add-Attachment needs -Path <file> (a file under the item folder).' }
            $r = Add-V1Attachment -Number $Number -Path $Path -Name $Name
            Write-Output ("ATTACHED $($r.fileName) ($($r.oid)) as '$($r.name)' on $($r.number)")
        }
        'Attach-StoryDocs' {
            if (-not $Number) { throw 'Attach-StoryDocs needs -Number <ID>.' }
            Write-Output (Add-V1StoryDocs -Number $Number -Kind $Kind)
        }
    }
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 3
}

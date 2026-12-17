# Use only pure file helpers in a fresh test directory.
$RealRoot = $build
[void][IO.Directory]::CreateDirectory((Join-Path $RealRoot 'lists'))
foreach ($file in 'improved/common.ps1','improved/task.ps1') {
    $ast = [Management.Automation.Language.Parser]::ParseFile((Resolve-Path $file).Path,[ref]$null,[ref]$null)
    foreach ($fn in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $n.Name -in 'Set-UserList','Get-SiteDomain','Get-UserListSites'}, $true)) {
        . ([scriptblock]::Create($fn.Extent.Text))
    }
}
function Save-Settings($s) { $script:saved = $true }
. ./improved/snapshots.ps1
$s = @{ checkYouTube=$true; checkDiscord=$false; notices=$true; vpnPause=$false; netRemember=$true }
Set-UserList 'list-general-user.txt' @('first.test')
Set-UserList 'list-exclude-user.txt' @()
1..6 | ForEach-Object { Save-LocalSnapshot $s 'lists'; Start-Sleep -Milliseconds 20 }
$copies = @(Get-ChildItem $SnapshotDir -Filter *.json | Sort-Object Name)
if ($copies.Count -ne 5) { throw 'Retention failed' }
$s.checkYouTube = $false
Set-UserList 'list-general-user.txt' @('second.test')
Set-UserList 'list-exclude-user.txt' @('other.test')
Restore-LocalSnapshot $s $copies[0].Name
if (-not $saved -or -not $s.checkYouTube -or (Get-UserListSites 'list-general-user.txt') -ne 'first.test' -or
    @(Get-UserListSites 'list-exclude-user.txt').Count) { throw 'Restore failed' }
$bad = (Get-ChildItem $SnapshotDir -Filter *.json)[0]
[IO.File]::WriteAllText($bad.FullName,'{}')
$rejected = $false
try { Restore-LocalSnapshot $s $bad.Name } catch { $rejected = $true }
if (-not $rejected) { throw 'Invalid copy accepted' }
Write-Host 'OK snapshots: retention, restore, empty list, invalid input'

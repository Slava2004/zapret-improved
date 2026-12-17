# Локальные снимки. Не включают системные задачи, DNS, защиту и данные сетей.
$SnapshotDir = Join-Path $RealRoot 'settings-history'
$SnapshotKeys = @('checkYouTube','checkDiscord','vpnPause','notices','netRemember')

function Save-LocalSnapshot($s, $reason) {
    $values = [ordered]@{}
    foreach ($k in $SnapshotKeys) { $values[$k] = [bool]$s[$k] }
    $copy = [ordered]@{
        schema = 1
        reason = $reason
        settings = $values
        general = @(Get-UserListSites 'list-general-user.txt')
        exclude = @(Get-UserListSites 'list-exclude-user.txt')
    }
    [void][IO.Directory]::CreateDirectory($SnapshotDir)
    $path = Join-Path $SnapshotDir ((Get-Date).ToString('yyyyMMdd-HHmmss-fffffff') + '.json')
    $temp = $path + '.tmp'
    [IO.File]::WriteAllText($temp, ($copy | ConvertTo-Json -Depth 5), [Text.Encoding]::UTF8)
    [IO.File]::Move($temp, $path)
    Get-ChildItem -LiteralPath $SnapshotDir -File | Where-Object { $_.Name -match '^\d{8}-\d{6}-\d{7}\.json$' } |
        Sort-Object Name -Descending | Select-Object -Skip 5 | ForEach-Object { Remove-Item -LiteralPath $_.FullName -ErrorAction Stop }
}

function Restore-LocalSnapshot($s, [string]$name) {
    if ($name -notmatch '^\d{8}-\d{6}-\d{7}\.json$') { throw 'Неверное имя снимка' }
    $copy = [IO.File]::ReadAllText((Join-Path $SnapshotDir $name)) | ConvertFrom-Json
    if ($copy.schema -ne 1) { throw 'Неизвестный формат снимка' }
    foreach ($k in $SnapshotKeys) {
        if ($copy.settings.$k -isnot [bool]) { throw "Некорректная настройка $k" }
    }
    foreach ($key in 'general','exclude') {
        if ($copy.$key -isnot [array]) { throw 'Повреждён список сайтов' }
        foreach ($site in $copy.$key) {
            if ($site -isnot [string] -or -not $site -or (Get-SiteDomain $site) -ne $site) { throw 'Некорректный адрес в снимке' }
        }
    }
    Save-LocalSnapshot $s 'restore'
    Set-UserList 'list-general-user.txt' $copy.general
    Set-UserList 'list-exclude-user.txt' $copy.exclude
    foreach ($k in $SnapshotKeys) { $s[$k] = $copy.settings.$k }
    Save-Settings $s
}

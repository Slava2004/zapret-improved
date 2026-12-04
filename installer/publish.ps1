# Выпуск новой версии программы для самообновления.
# Собирает zapret-improved-update.zip из файлов программы (без сборки Flowseal, личных настроек и журнала)
# и выкладывает его релизом на GitHub. У всех, кому вы дали программу, она увидит новую версию и
# поставит её сама (ночью, если включено «Обновляться раз в день») или по кнопке в настройках.
# Запуск: «ВЫПУСТИТЬ ОБНОВЛЕНИЕ.bat» в этой папке.
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'improved\common.ps1')
function Say([string]$t, [string]$c = 'Gray') { Write-Host ('  ' + $t) -ForegroundColor $c }
function Done([int]$code) { Write-Host ''; [void](Read-Host '  Нажмите Enter, чтобы закрыть'); exit $code }
try { $Host.UI.RawUI.WindowTitle = 'Выпуск обновления: Улучшенный запрет' } catch {}

# папка программы закрыта от изменений без прав администратора, а сюда пишется архив и номер версии
if (-not (Test-Admin)) {
    try { Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath) -ErrorAction Stop }
    catch { Say 'Без прав администратора не получится: папка программы защищена от изменений.' 'Yellow'; Done 1 }
    exit
}

Write-Host ''
Say 'ВЫПУСК НОВОЙ ВЕРСИИ «УЛУЧШЕННОГО ЗАПРЕТА»' 'Cyan'
Write-Host ''

# 1. Куда выкладывать
$repo = Get-AppUpdateSource
if (-not $repo) {
    Say 'Нужен публичный репозиторий на GitHub, куда будут выкладываться версии.'
    Say 'Если его ещё нет: github.com → «New repository», любое имя (например zapret-improved), тип Public.'
    Write-Host ''
    $ans = (Read-Host '  Введите его в виде владелец/имя, например slava/zapret-improved').Trim()
    $ans = $ans -replace '^https?://github\.com/', '' -replace '\.git$', '' -replace '/$', ''
    if ($ans -notmatch '^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$') { Say 'Это не похоже на имя репозитория.' 'Red'; Done 1 }
    $repo = $ans
    $lines = @(Get-Content -LiteralPath $AppSourceFile -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\s*#' }) + $repo
    Set-Content -LiteralPath $AppSourceFile -Value $lines -Encoding UTF8
    Say ('Записал: обновления берутся из github.com/{0}' -f $repo) 'Green'
}
Say ('Репозиторий: github.com/{0}' -f $repo)
if (-not (Get-WebText ('https://api.github.com/repos/' + $repo) 20)) {
    Say 'GitHub не нашёл этот репозиторий (или он закрытый). Обновления работают только из публичного.' 'Yellow'
    Say ('Проверьте адрес: https://github.com/{0}' -f $repo) 'Yellow'
    try { Start-Process 'https://github.com/new' } catch {}
    Done 1
}

# 2. Номер версии
$cur = Get-AppVersion
$pub = $null
try { $pub = ((Get-WebText ('https://api.github.com/repos/{0}/releases/latest' -f $repo) 20) | ConvertFrom-Json).tag_name.TrimStart('v', 'V') } catch {}
Say ('Версия в этой папке: {0}' -f $cur)
Say ('Последняя выложенная: {0}' -f $(if ($pub) { $pub } else { 'ещё ничего не выложено' }))
$def = $cur
if ($pub -and (Compare-ZapretVersion $cur $pub) -le 0) {
    # эта версия уже выложена — предлагаем следующую
    $n = @($pub.Split('.') | ForEach-Object { [int]($_ -replace '\D', '') })
    while ($n.Count -lt 3) { $n += 0 }
    $n[2]++
    $def = $n -join '.'
}
$ver = (Read-Host ('  Номер новой версии (Enter — {0})' -f $def)).Trim().TrimStart('v', 'V')
if (-not $ver) { $ver = $def }
if (-not (Test-VersionString $ver)) { Say 'Номер версии — только цифры через точку, например 2.1.3.' 'Red'; Done 1 }
if ($pub -and (Compare-ZapretVersion $ver $pub) -le 0) { Say ('Новая версия должна быть больше {0}, иначе программы её не возьмут.' -f $pub) 'Red'; Done 1 }
if ($ver -ne $cur) { Set-Content -LiteralPath $AppVersionFile -Value $ver -Encoding ASCII }
$notes = (Read-Host '  Что нового, одной строкой (Enter — пропустить)').Trim()

# 3. Архив
$outDir = Join-Path $PSScriptRoot 'Output'
New-Item -ItemType Directory -Path $outDir -Force | Out-Null
$zip = Join-Path $outDir $AppUpdateAsset
Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
$files = @(Get-AppPackageFiles $root)
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$z = [IO.Compression.ZipFile]::Open($zip, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($rel in $files) {
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, (Join-Path $root $rel), $rel.Replace('\', '/'), [IO.Compression.CompressionLevel]::Optimal)
    }
} finally { $z.Dispose() }
# проверка тем же способом, каким архив будут распаковывать программы
$t = Join-Path $env:TEMP ('zapret-publish-' + [guid]::NewGuid().ToString('N'))
try {
    Expand-AppPackage $zip $t
    if ((Get-AppVersion $t) -ne $ver) { throw 'в архиве не тот номер версии' }
} catch { Say ('Архив получился неправильным: {0}' -f $_.Exception.Message) 'Red'; Done 1 }
finally { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
Say ('Архив готов: {0} файлов, {1:N0} КБ' -f $files.Count, ((Get-Item -LiteralPath $zip).Length / 1KB)) 'Green'

# 4. Выложить
$tag = 'v' + $ver
$title = 'Улучшенный запрет ' + $ver
if (-not $notes) { $notes = 'Новая версия программы.' }
$gh = Get-Command gh.exe -ErrorAction SilentlyContinue
if ($gh) { & $gh.Source auth status *> $null; if ($LASTEXITCODE -ne 0) { $gh = $null } }
if ($gh) {
    Say 'Выкладываю релиз через GitHub CLI...'
    & $gh.Source release create $tag $zip --repo $repo --title $title --notes $notes
    if ($LASTEXITCODE -eq 0) {
        Say ('Готово: версия {0} выложена. Программы увидят её при следующей проверке (до 12 часов).' -f $ver) 'Green'
        Done 0
    }
    Say 'GitHub CLI не смог выложить релиз — сделаем вручную.' 'Yellow'
}
Write-Host ''
Say 'Осталось выложить архив на GitHub (один раз руками, около минуты):' 'Cyan'
Say '  1. Сейчас откроется страница нового релиза — название и номер уже заполнены.'
Say ('  2. Перетащите в неё файл {0} (папка с ним тоже откроется).' -f $AppUpdateAsset)
Say '  3. Нажмите зелёную кнопку «Publish release».'
Say ('Номер версии (тег) должен быть ровно {0}.' -f $tag) 'DarkGray'
$u = 'https://github.com/{0}/releases/new?tag={1}&title={2}&body={3}' -f $repo, $tag, [uri]::EscapeDataString($title), [uri]::EscapeDataString($notes)
try { Start-Process $u } catch { Say $u }
try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $zip) } catch {}
Done 0

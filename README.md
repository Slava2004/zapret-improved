[![Улучшенный запрет 3.0 для Windows 10 и 11 x64](docs/images/cover.png)](https://github.com/Slava2004/zapret-improved/releases/latest)

<div align="center">

[![Версия](https://img.shields.io/github/v/release/Slava2004/zapret-improved?label=%D0%92%D0%B5%D1%80%D1%81%D0%B8%D1%8F&color=4285c5&style=flat-square&labelColor=203042)](https://github.com/Slava2004/zapret-improved/releases/latest)
[![Скачивания файлов всех релизов](https://img.shields.io/github/downloads/Slava2004/zapret-improved/total?label=%D0%A1%D0%BA%D0%B0%D1%87%D0%B8%D0%B2%D0%B0%D0%BD%D0%B8%D1%8F&color=2ebd89&style=flat-square&labelColor=203042)](https://github.com/Slava2004/zapret-improved/releases)
[![Звёзды на GitHub](https://img.shields.io/github/stars/Slava2004/zapret-improved?label=%D0%97%D0%B2%D1%91%D0%B7%D0%B4%D1%8B&color=e1a443&style=flat-square&labelColor=203042)](https://github.com/Slava2004/zapret-improved/stargazers)

**[↓ Скачать установщик для Windows x64](https://github.com/Slava2004/zapret-improved/releases/download/v3.0.0/zapret-improved-setup.exe)** &nbsp; · &nbsp; [Что нового](https://github.com/Slava2004/zapret-improved/releases/tag/v3.0.0) &nbsp; · &nbsp; [Все версии](https://github.com/Slava2004/zapret-improved/releases)

</div>

**Улучшенный запрет** — графическая оболочка для Zapret и TG WS Proxy. Выберите сервисы, которые не открываются, и программа подберёт стратегию для вашей сети. Из одной панели можно проверить YouTube, Discord и Telegram, приостановить обход или выяснить, когда начались сбои.

![Панель управления с кнопкой питания, состоянием сервисов и статистикой за неделю](docs/images/panel.png)

## Первый запуск

1. [Скачайте установщик 3.0](https://github.com/Slava2004/zapret-improved/releases/download/v3.0.0/zapret-improved-setup.exe) для **Windows 10 или 11 x64**. Для установки нужны права администратора и доступ к GitHub. ARM и 32-битные версии Windows не поддерживаются.
2. Запустите файл и нажмите **«Установить»**. Установщик загрузит компоненты и сверит контрольные суммы с опубликованными на GitHub.
3. Отметьте нужные сервисы и нажмите **«Начать»**. Когда подбор закончится, откройте нужный сайт или приложение и проверьте результат.

Уже пользуетесь версией 2.7? В настройках нажмите **«Проверить сейчас»**. В версии 3.0 обновления находятся в разделе **«Система»**. Архив `zapret-improved-update.zip` нужен встроенному обновлению.

> [!IMPORTANT]
> Если Windows или антивирус предупреждает об угрозе, остановите установку и проверьте источник файла и журнал защиты. В установщике 3.0 исключение папки из проверок Защитника по умолчанию выключено.

## Что видно в панели

| История проверок | Обновления и восстановление |
| :--- | :--- |
| [![История доступности по часам](docs/images/history.png)](docs/images/history.png) | [![Версии компонентов и предварительный просмотр снимка](docs/images/system.png)](docs/images/system.png) |
| Выберите сегодня, 7 или 30 дней. Цвет каждой ячейки показывает результат за час. Паузы и отсутствие интернета не снижают процент успешных проверок. | Сравните версии компонентов и посмотрите, какие параметры изменятся при восстановлении. Программа хранит пять последних снимков на компьютере. |

<details>
<summary><strong>Как выглядит сбой одного сервиса</strong></summary>

![Панель с предупреждением о сбое Discord](docs/images/discord.png)

Оранжевое кольцо и название сервиса показывают, где возникла проблема. Нажмите **«Проверить»**, чтобы повторить диагностику. Если проблема осталась, попробуйте **«Подобрать заново»**.

</details>

_На снимках показана версия 3.0 с тестовыми данными. Счётчик скачиваний учитывает файлы всех релизов, включая повторные загрузки и обновления._

## Частые вопросы

<details>
<summary><strong>Как временно отключить обход или совместить его с VPN?</strong></summary>

Нажмите **«Пауза на 30 минут»**. Чтобы вернуться раньше, нажмите **«Продолжить»**. Для автоматической паузы откройте **«Ещё настройки» → «Пауза, пока включён VPN»**.

</details>

<details>
<summary><strong>Что делать, если перестал открываться отдельный сайт?</strong></summary>

Введите адрес в поле на главной панели и нажмите **«Проверить сайт»**. Если сайт нужно всегда открывать напрямую, добавьте его в **«Ещё настройки» → «Мои сайты» → «Не трогать»** и сохраните списки.

</details>

<details>
<summary><strong>Как читать полоски за неделю?</strong></summary>

Каждая полоска охватывает шесть часов и показывает худший результат за это время. Зелёная означает успех, оранжевая — частичную доступность, красная — сбой. Серый цвет означает, что проверок не было. Процент рассчитывается по отдельным проверкам.

</details>

<details>
<summary><strong>Что вернётся при восстановлении снимка?</strong></summary>

В разделе **«Система»** выберите снимок и проверьте предварительный просмотр. Восстановление заменяет оба списка сайтов и пять параметров — YouTube, Discord, паузу с VPN, запоминание сетей и уведомления. Версии программ и системные настройки сохраняются.

</details>

<details>
<summary><strong>Как перенести настройки или поделиться ими?</strong></summary>

Для переноса на другой компьютер выберите **«Ещё настройки» → «Сохранить настройки в файл»**. На новом компьютере при первом запуске нажмите **«Перенести с другого компьютера»**. Чтобы передать другу выбранную стратегию, используйте **«Поделиться»** в настройках.

</details>

<details>
<summary><strong>Как удалить программу?</strong></summary>

Откройте **«Параметры Windows» → «Приложения»** или запустите **«УДАЛИТЬ ИЗ СИСТЕМЫ»** из папки программы.

</details>

## Разработка и обратная связь

- [Исходный код версии 3.0.0](https://github.com/Slava2004/zapret-improved/tree/v3.0.0) · [Автоматические проверки](https://github.com/Slava2004/zapret-improved/actions/runs/50143982826)
- [Сообщить о проблеме](https://github.com/Slava2004/zapret-improved/issues/new) — укажите версии Windows и программы, проблемный сервис и результат диагностики. Удалите личные данные из отчёта перед публикацией.
- В основе проекта — [zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) и [TG WS Proxy](https://github.com/Flowseal/tg-ws-proxy) от Flowseal.

[`zapret`](https://github.com/topics/zapret) [`windows`](https://github.com/topics/windows) [`youtube`](https://github.com/topics/youtube) [`discord`](https://github.com/topics/discord) [`telegram`](https://github.com/topics/telegram) [`dpi`](https://github.com/topics/dpi) [`winforms`](https://github.com/topics/winforms) [`csharp`](https://github.com/topics/csharp) [`powershell`](https://github.com/topics/powershell) [`network-diagnostics`](https://github.com/topics/network-diagnostics)

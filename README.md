<div align="center">

<img src="docs/media/icon.png" width="128" alt="Иконка КиноЗал: светлый экран с кнопкой воспроизведения и два ряда оранжевых кресел">

# КиноЗал

### Неофициальный клиент онлайн-кинотеатра для macOS

[![Версия](https://img.shields.io/github/v/release/RookMeister/kinozal?label=%D0%B2%D0%B5%D1%80%D1%81%D0%B8%D1%8F&color=FF7A00)](https://github.com/RookMeister/kinozal/releases/latest)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-111?logo=apple&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-Swift_6-F05138?logo=swift&logoColor=white)
[![Лицензия MIT](https://img.shields.io/badge/%D0%BB%D0%B8%D1%86%D0%B5%D0%BD%D0%B7%D0%B8%D1%8F-MIT-111)](LICENSE)

</div>

<p align="center">
  <img src="docs/media/home.jpg" width="100%" alt="Главная КиноЗал: боковая панель, баннер «Сейчас в тренде» и ряд «Далее»">
</p>

## Что это

КиноЗал — приложение для Mac к одному конкретному онлайн-кинотеатру: тому самому большому русскоязычному сайту с фильмами и сериалами, который многие годами открывают в браузере. Работает только с ним. Адрес вы вводите сами при первом запуске: если вы им пользуетесь, то знаете, о каком сайте речь. Приложение открывает его страницы, разбирает их и показывает в нативном интерфейсе macOS. Своего контента, серверов и встроенных адресов у него нет: всё, что вы видите, приходит с этого сайта и из вашего аккаунта на нём.

Проект основан на открытом коде [«КиноПохуй»](https://github.com/SashaEee/kinopohuy-macos). От него остались разбор сайта, плеер и загрузки, а интерфейс, списки и интеграция с MyShows сделаны заново.

- **Как в Apple TV.** Боковая панель, баннер со стрелками, ряд «Далее», серии плитками. Системный шрифт и акцентный цвет, светлая и тёмная тема.
- **Свои списки.** «Досмотреть» с сайта разложено на «Смотрю», «Буду смотреть», «Перестал смотреть» и «Просмотрен», любой тайтл можно перенести вручную.
- **MyShows.** Досмотренные серии и фильмы отмечаются в MyShows сами, если подключить токен.
- **Без телеметрии и трекеров.** Открытый код, собирается одной командой.

## Как это выглядит

<p align="center">
  <img src="docs/media/title.jpg" width="100%" alt="Страница сериала: обложка, рейтинги, описание, кнопка «Смотреть · 2 сезон, 6 серия», озвучки с долей зрителей и выбор сезона">
  <br><sub><b>Страница сериала.</b> Продолжение с нужной серии, озвучки с долей зрителей, сезоны и серии плитками.</sub>
</p>

<p align="center">
  <img src="docs/media/library.jpg" width="100%" alt="Список «Смотрю»: сетка постеров с текущей серией, приписками «Ещё 7 серий» и «След. 19 сезон» и фильтрами «Все», «Сериалы», «Фильмы»">
  <br><sub><b>Библиотека.</b> Что смотрите сейчас, с текущей серией и тем, сколько осталось.</sub>
</p>

## Возможности

<table>
<tr>
<td width="50%" valign="top">

**Боковая панель**
- Поиск, Главная, Каталог, Подборки, Новые серии.
- «Библиотека»: Смотрю, Буду смотреть, Перестал смотреть, Просмотрен (с количеством), Закладки.
- «На этом Mac»: Загрузки.
- Внизу аккаунт: ник и аватар с сайта, сколько дней осталось Premium.

</td>
<td width="50%" valign="top">

**Главная**
- «Далее»: что вы смотрите сейчас, с полоской прогресса.
- «Новые серии» по вашим сериалам, фильтр «Все / Мои».
- Ряды каталога, «Все» открывает полный список.

</td>
</tr>
<tr>
<td width="50%" valign="top">

**Страница фильма или сериала**
- Озвучки с долей зрителей, сезоны и серии плитками: просмотренные отмечены, у начатой прогресс.
- Расписание серий, трейлеры, актёры, комментарии, оценки IMDb и Кинопоиска.

</td>
<td width="50%" valign="top">

**Плеер**
- Экран паузы с названием, серией, озвучкой и описанием.
- Смена серии и озвучки на лету. Автопереход на следующую серию включается в настройках.
- Картинка в картинке, AirPlay, субтитры, качество, таймер сна.
- Клавиатура и медиаклавиши. Или внешний плеер: IINA, Infuse, mpv, VLC.

</td>
</tr>
<tr>
<td width="50%" valign="top">

**Списки «Досмотреть»**
- **Смотрю:** смотрели последние 60 дней или вышла новая серия.
- **Перестал смотреть:** больше 60 дней без просмотров, а непросмотренные серии остались.
- **Просмотрен:** отмечено на сайте или досмотрено всё, что вышло. Новая серия вернёт сериал в «Смотрю».
- **Буду смотреть:** добавлено, но не начато.
- На карточке «Ещё 7 серий» или «След. 4 сезон». «Перенести в…» в меню карточки кладёт тайтл в нужный список вручную.

</td>
<td width="50%" valign="top">

**Остальное**
- Профиль: Premium и до какого числа, сводка по спискам, статус MyShows, загрузки и история на этом Mac.
- Настройки в стиле Системных настроек, тема: Системная, Светлая или Тёмная.
- Загрузки для офлайна через встроенный aria2.

</td>
</tr>
</table>

## Установка

1. Скачайте [**KinoZal.dmg**](https://github.com/RookMeister/kinozal/releases/latest/download/KinoZal.dmg) из [последнего релиза](https://github.com/RookMeister/kinozal/releases/latest).
2. Откройте его и перетащите «КиноЗал» в «Программы».
3. При первом запуске macOS скажет, что не может проверить разработчика: откройте **Системные настройки → Конфиденциальность и безопасность** и нажмите **«Всё равно открыть»** рядом с «КиноЗал». Это нужно один раз. То же одной командой:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/КиноЗал.app"
   ```

Предупреждение появляется потому, что у сборки нет платной подписи Apple Developer ID. Проверить файл можно по суммам SHA-256 из `SHA256SUMS.txt` в каждом релизе, а сам код открыт.

### Сборка из исходников

```bash
git clone https://github.com/RookMeister/kinozal.git
cd kinozal
./build-mac.sh
```

Скрипт соберёт Release для этого Mac, установит `/Applications/КиноЗал.app` и запустит его. Нужны macOS 15.6 или новее и Xcode 26 или новее; готовое приложение работает на macOS 15 и новее. Аккаунт разработчика Apple не нужен.

Или откройте `VideoLib.xcodeproj` в Xcode, выберите схему `VideoLib` и нажмите Run. `VideoLib` — внутреннее имя проекта: файл приложения `KinoZal.app`, bundle id `com.kinozal.mac`.

### Первый запуск

1. Примите условия использования.
2. Введите адрес сайта и нажмите «Проверить». Подойдёт ссылка на любую страницу сайта: приложение возьмёт адрес из неё само. В приложение адрес не встроен.
3. По желанию войдите в аккаунт на сайте. Тогда появятся «Досмотреть», закладки, «Новые серии» и профиль.

Адрес можно сменить в **Настройки → Основное → Сайт**. Premium оформляется на самом сайте: приложение показывает только то, что доступно вашему аккаунту.

### MyShows

**Настройки → MyShows**: вставьте токен из MyShows («Профиль → История просмотров», нужна подписка PRO) и нажмите «Проверить». Серия или фильм засчитываются, когда досмотрены на 80% (титры считаются концом). Кнопка «Отметить просмотренным» тоже отправляет отметку в MyShows. Токен хранится в связке ключей и после сохранения нигде не показывается.

## Куда приложение ходит в сеть

- На сайт, адрес которого вы указали, и на серверы, с которых он отдаёт видео и картинки. Фоновые загрузки страниц (баннер, постеры новых серий) идут по одной, с паузой в несколько секунд. Профиль с ником и аватаром обновляется не чаще раза в день.
- На Rutube за трейлерами.
- На MyShows, только если вы подключили токен: туда уходит, какой тайтл и серию вы досмотрели.
- На GitHub, только если включены автообновления: за лентой новых версий.

Аналитики и сбора данных нет. История просмотров и настройки хранятся на этом Mac. Логин и пароль уходят только на сайт, приложение хранит лишь cookies сессии, как браузер.

## Отказ от ответственности

КиноЗал никак не связан ни с сайтом, к которому вы его подключаете, ни с его владельцами, ни с правообладателями фильмов. У проекта нет серверов: он ничего не хранит и не раздаёт, а работает как браузер с другим оформлением — запрашивает страницы, которые открываете вы, и сохраняет загрузки только на вашем Mac. Адреса сайта нет ни в коде, ни в репозитории. За то, что и где вы смотрите, отвечаете вы сами: соблюдайте законы своей страны и правила сайта. Приложение распространяется «как есть», без гарантий (см. [LICENSE](LICENSE)).

Ошибки и идеи — в [Issues](https://github.com/RookMeister/kinozal/issues/new/choose). Правообладателям: как связаться, написано в [SECURITY.md](SECURITY.md#правообладателям).

## Благодарности и лицензии

- КиноЗал распространяется под лицензией [MIT](LICENSE).
- Основан на открытом проекте [«КиноПохуй»](https://github.com/SashaEee/kinopohuy-macos) (© 2026 КиноПохуй contributors), который вырос из открытого кода voidboost (© 2025 voidboost). Оба уведомления об авторских правах сохранены в [LICENSE](LICENSE).
- [aria2](https://github.com/aria2/aria2) 1.37.0 — встроенный загрузчик, GNU GPL v2 или новее. Собирается из официального архива скриптом [`scripts/aria2/build.sh`](scripts/aria2/build.sh); архив с исходниками приложен к каждому релизу.
- Пакеты Swift: [The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture) и другие библиотеки Point-Free, [Alamofire](https://github.com/Alamofire/Alamofire), [Kingfisher](https://github.com/onevcat/Kingfisher), [GRDB](https://github.com/groue/GRDB.swift), [SQLiteData](https://github.com/pointfreeco/sqlite-data), [Sparkle](https://github.com/sparkle-project/Sparkle), [SwiftSoup](https://github.com/scinfu/SwiftSoup), [Pow](https://github.com/EmergeTools/Pow), [Defaults](https://github.com/sindresorhus/Defaults), [SwiftUI-Flow](https://github.com/tevelee/SwiftUI-Flow), [LRUCache](https://github.com/nicklockwood/LRUCache), [Swift Collections](https://github.com/apple/swift-collections), [Swift Algorithms](https://github.com/apple/swift-algorithms).

Полный список с версиями и текстами лицензий — в [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) и в самом приложении: **О программе → Лицензии**.

---

## English

**КиноЗал (KinoZal)** is a native macOS client (SwiftUI) for a Russian-language online cinema, styled after the Apple TV app: a sidebar, a hero banner, an «Up Next» row, its own player with a pause screen, picture-in-picture and AirPlay, watch lists (watching, plan to watch, dropped, watched), automatic MyShows scrobbling, offline downloads via aria2, light and dark themes and no telemetry. It is unofficial and hosts or distributes nothing: you enter the site address yourself. The interface is in Russian.

macOS 15+, Apple Silicon and Intel. [Download the DMG](https://github.com/RookMeister/kinozal/releases/latest/download/KinoZal.dmg) or build it with `./build-mac.sh`. The app isn't notarized: on first launch open System Settings → Privacy & Security → **Open Anyway**. MIT-licensed; a fork of [KinoPohuy](https://github.com/SashaEee/kinopohuy-macos), which grew from open-source code by voidboost.

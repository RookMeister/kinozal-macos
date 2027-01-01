# Как помочь проекту

Спасибо, что заглянули! Ошибки и идеи присылайте через [Issues](https://github.com/RookMeister/kinozal-macos/issues/new/choose), код — через pull request.

## Сборка

- Для сборки: macOS 15.6 или новее, Xcode 26 или новее (проверено на Xcode 27.2). Готовое приложение работает на macOS 15 и новее. Аккаунт разработчика Apple не нужен.
- Проект: `VideoLib.xcodeproj`, схема `VideoLib`. `VideoLib` — внутреннее имя, приложение называется «КиноЗал» (`KinoZal.app`, bundle id `com.kinozal.mac`).
- Из командной строки:

  ```bash
  ./build-mac.sh --no-launch   # Release для этого Mac, установка в /Applications/КиноЗал.app
  ```

  Или вручную, без подписи разработчика:

  ```bash
  xcodebuild -project VideoLib.xcodeproj -scheme VideoLib -configuration Debug \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
    -skipMacroValidation -skipPackagePluginValidation build
  ```

- `./build-mac.sh` ставит сборку вместо основного приложения, с его данными: сначала закройте его и сохраните копию данных.
- Тесты и сборка одной командой, без установки: `bash scripts/check.sh`. `check.sh` и `build-mac.sh` собирают из одной общей копии исходников (`~/Library/Developer/KinoZal-check-src`), поэтому повторная сборка быстрее, из какой бы папки её ни запустили. Они ждут друг друга: на одном Mac идёт одна сборка. По умолчанию это быстрая сборка Debug, а `bash scripts/check.sh --release` собирает Release, как для пользователей. Проверка Release запускается на GitHub при каждом пуше ветки ([.github/workflows/check.yml](.github/workflows/check.yml)).
- Разбор страниц сайта проверяется на выдуманных образцах (`scripts/tests/parsing`). Настоящие страницы, имена и адреса туда не добавляйте.
- При первом запуске приложение попросит адрес сайта. Он хранится только в настройках на вашем Mac.

## Как устроен код

- Swift 6, SwiftUI, [The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture).
- `VideoLib/Core` — общие вещи: адрес сайта, ссылки проекта (`AppLinks.swift`), загрузки, MyShows.
- `VideoLib/Data` — запросы к сайту (`Repositories`) и разбор его страниц, `VideoLib/Domain` — модели и сценарии (use cases).
- Общая история на нескольких устройствах идёт через папку на Яндекс Диске: `SyncJournal.swift` — правила, `HistorySync.swift` — сам обмен, `YandexDisk.swift` — вход и файлы, `HistoryFiles.swift` — их формат. Он общий с приложением для Apple TV и описан в [docs/history-files.md](docs/history-files.md). ClientID в код не попадает, его вводит пользователь.
- `VideoLib/Presentations` — экраны. Общий вид: `Presentations/Theme` (цвета `KP`, системный шрифт `KP.font`, размеры `KPMetrics`, кнопки и листы `KP…`).

## Правила

- **Никаких адресов сайта в коде, коммитах, скриншотах и Issues.** Адрес вводит пользователь, в репозитории его быть не должно. По умолчанию в коде стоит заглушка `https://example.invalid/`.
- Не добавляйте аналитику, трекеры и любой сбор данных.
- Тексты интерфейса — на русском. Новые экраны собирайте из компонентов `Presentations/Theme`, чтобы приложение выглядело цельно.
- Комментарии к коду короткие: что видит пользователь и почему так.
- Один pull request — одна задача. Перед отправкой убедитесь, что проект собирается без ошибок и новых предупреждений.
- Меняете зависимости — обновите [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Картинки для README и сайта

Снимки экрана не делаем: картинки в `docs/media` рисует код, фильмы и люди на них выдуманы. Изменился экран в приложении — поправьте его в `scripts/media/screens.js` и перерисуйте:

```bash
cd scripts/media
npm install
node render.js              # все картинки
node render.js home title   # только названные
```

Нужны Node.js и Playwright с Chromium (`npm install --no-save playwright && npx playwright install chromium`). Фильмы и постеры — в `scenes.js`, значки — в `icons.js`, размеры и цвета — в `style.css`, они взяты из `Presentations/Theme`. Настоящие названия, постеры и лица туда не добавляйте.

## Релизы

Релиз собирает и публикует GitHub Actions ([.github/workflows/release.yml](.github/workflows/release.yml)):

1. Мейнтейнер пишет `release-notes/ВЕРСИЯ.md` и коммитит его. Если в версии есть что показать, он обновляет и окно «Что нового»: `WhatsNew.latest` в `VideoLib/Core/WhatsNew.swift`. Оно само открывается один раз после обновления.
2. `scripts/prepare-release.sh ВЕРСИЯ` ставит версию и следующий номер сборки, коммитит «КиноЗал ВЕРСИЯ» и ставит метку `vВЕРСИЯ`.
3. `git push origin main vВЕРСИЯ`: метка запускает сборку на GitHub. Получаются universal-приложение, DMG, подписанный архив обновления, лента Sparkle и исходники aria2, всё это публикуется релизом.

Обновления подписываются ключом из секрета репозитория `SPARKLE_ED_KEY`. Собрать релиз на своём Mac без публикации можно командой `scripts/release.sh ВЕРСИЯ` (подписывает ключом из связки ключей). Подробности — в начале скриптов. Встроенный загрузчик `aria2c` собирается отдельно скриптом `scripts/aria2/build.sh` из официального архива aria2; чужие готовые сборки в репозиторий не кладём.

Отправляя код, вы соглашаетесь, что он распространяется под лицензией [MIT](LICENSE).

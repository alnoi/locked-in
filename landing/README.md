# TrackIt landing

Лендинг на русском и английском, без сторонних JavaScript-зависимостей. Публичный адрес: https://trackit.day, Mac DMG: https://trackit.day/downloads/TrackIt-macOS.dmg. Лендинг автоматически обновляется при изменениях landing/ в main; Mac DMG — отдельно по Git-тегу vX.Y.Z. Сайт сохраняет действующую загрузку приложения; Mac-релиз сохраняет текущие тексты сайта. Инструкция: ../docs/macos-releases.md. Конфигурация: ../deploy/landing, инструкция: ../docs/landing-deployment.md.

```sh
cd /Users/alan/pets/locked-in/landing
npm run dev
```

Открыть http://127.0.0.1:4321. `?lang=ru` / `?lang=en` задают язык явно. `npm run check` проверяет синтаксис, `npm run build` создаёт dist, `npm start` обслуживает сборку.

## Язык

Приоритет: явный `?lang` → ручной выбор в cookie → страна IP → язык браузера → английский. Клиент также помнит ручной выбор в localStorage. Россия/Беларусь — RU, остальные страны — EN. При VPN используется страна выходного IP. На localhost геолокация использует внешний IP машины; язык браузера — запасной вариант при недоступности сервиса.

Геолокация выполняется сервером через HTTPS API [ipwho.is](https://ipwhois.io/documentation), только country_code; таймаут 1.6 с, кеш в памяти до 6 ч / 512 записей. Без записи IP в журнал/на диск. По умолчанию forwarded-заголовки игнорируются. За доверенным локальным Nginx задавать TRUST_PROXY=loopback и перезаписывать X-Real-IP из TCP-адреса клиента. Не включать доверие к заголовкам от внешних клиентов.

## Скачивание

Mac: локальная универсальная сборка (Intel / Apple Silicon) находится в downloads/TrackIt-macOS.dmg; при наличии файла кнопка скачивания работает напрямую. Это Apple Development-подпись без notarization, macOS может предупредить или блокировать открытие. На iPhone кнопка пока сообщает о подготовке релиза. При необходимости задать внешние HTTPS-ссылки (они приоритетнее локального DMG):

```sh
TRACKIT_MAC_URL=https://example.com/TrackIt.dmg TRACKIT_IOS_URL=https://testflight.apple.com/join/REALCODE npm start
```

Это пример формата, не действующие адреса. Ни сборка, ни сервер не публикуют приложение или лендинг. Каталог downloads игнорируется Git и копируется в dist при npm run build.

Упаковка подписанного Mac-приложения (не меняет установленную копию):

```sh
../apple/scripts/package-macos.sh /path/to/signed/TrackIt.app "$PWD/downloads/TrackIt-macOS.dmg"
```

После первого добавления DMG перезапустить локальный сервер, чтобы он обнаружил загрузку. Содержимое — только пакет приложения и ярлык /Applications, пользовательские настройки/данные не включаются. Текущая версия приложения — /downloads/release.json; commit сайта — /site-release.json. Intel / Apple Silicon, macOS 14+.

## Устройство

- index.html / styles.css — адаптивная страница и иллюстрации интерфейса.
- app.js — переключение языка, демо задач/календаря, вкладки и модальное окно скачивания.
- copy.mjs — все RU/EN-тексты.
- server.mjs — локальный сервер, выбор языка по IP и конфигурация скачивания.
- assets — утверждённая иконка приложения и Manrope (SIL Open Font License).

Демо-задачи вымышленные, введённый текст существует только в DOM и исчезает при перезагрузке. Запросов к API TrackIt нет. Анимации учитывают prefers-reduced-motion. Сервис приложения, его данные и конфигурация лендингом не изменяются.

# TrackIt — Landing

- Только запрошенная работа; публикация, commit/push и изменение сервера приложения — по запросу.
- Отдельный лендинг без зависимостей: HTML/CSS, ES modules, Node 22+. `npm run dev` → http://127.0.0.1:4321; `npm run check`, `npm run build`.
- RU/EN: весь текст в copy.mjs. Ручной выбор сохраняется и приоритетнее IP; при недоступности геолокации — язык браузера. IP не логируются и не сохраняются на диск.
- Встроенный Mac DMG: downloads/TrackIt-macOS.dmg (игнорируется Git, копируется в dist), сервер отдаёт его потоком с attachment. Ссылки TRACKIT_MAC_URL / TRACKIT_IOS_URL приоритетнее; при отсутствии файла/ссылки — честное сообщение о подготовке. Не придумывать App Store/TestFlight URL. Текущая Mac-сборка universal (Intel / Apple Silicon), без notarization; это указано на странице.
- В демонстрациях только вымышленные задачи. Никаких запросов к данным пользователя или API приложения.
- Соблюдать prefers-reduced-motion, клавиатуру, контраст и мобильную вёрстку. Иконка assets/app-icon.png — утверждённая иконка приложения; не перерисовывать.

- Размещение: отдельный track-it-landing на loopback:4321 за общим Nginx, релизы ~/trackit/landing/releases. Порядок деплоя/отката: ../docs/landing-deployment.md. API и его БД лендинг не меняет.

- Mac CD: ../.github/workflows/macos-release.yml, только vX.Y.Z из main. Лендинг + проверенный universal DMG из одного коммита, checksum/manifest, откат при ошибке; версия в site-config/macRelease. Документация: ../docs/macos-releases.md. Не публиковать iPhone-ссылки и не обещать notarization.

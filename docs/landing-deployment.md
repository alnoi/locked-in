# Лендинг trackit.day

- Домен trackit.day — лендинг и Mac DMG; api.trackit.day — отдельный существующий API.
- Исходники: landing/. Контейнер track-it-landing, Compose в ~/trackit/landing. Официальный Node 24 Alpine закреплён digest в .env. Автоперезапуск unless-stopped, read-only, пользователь node, ограничения памяти/CPU/PID.
- Выпуск: npm run check и npm run build в landing/, затем архив server.mjs, copy.mjs и dist/ (включая downloads/TrackIt-macOS.dmg). Никакие данные/настройки установленного приложения в архив не входят.
- Архив распаковывается в ~/trackit/landing/releases/<UTC timestamp>. LANDING_RELEASE_DIR в серверном .env указывает на этот каталог. Предыдущие релизы сохраняются; для отката вернуть прошлый каталог и выполнить docker compose --env-file .env -f compose.yaml up -d --wait.
- Node слушает только 127.0.0.1:4321, Nginx публикует HTTPS. TRUST_PROXY=loopback: прокси полностью заменяет X-Real-IP адресом TCP-клиента. Сохранённый выбор RU/EN важнее определения по IP.
- DNS: A @ → 78.17.64.41, CNAME www → trackit.day. Парковочные записи Porkbun для этих имён заменяются. www перенаправляется на корень после включения сертификата на оба имени.
- Сертификат Let's Encrypt trackit-landing отделён от API; webroot общий ~/trackit/edge/webroot. Уже установленный edge/renew.sh продлевает оба сертификата по cron и перезагружает Nginx. Не менять bind-mounted nginx.conf через rename: записывать содержимое в существующий файл.
- Конфигурация Nginx: deploy/edge/nginx.conf.template. Перед reload — nginx -t. На лендинг распространяются существующие лимиты запросов/соединений и временные баны; недоступность Node не раскрывает внутреннюю ошибку.
- Проверки: HTTPS /?lang=ru и /?lang=en, сохранённый выбор языка, API /readyz, загрузка /downloads/TrackIt-macOS.dmg с совпадающей SHA-256, certbot renew --dry-run. Mac-сборка universal, без notarization; текущая версия — /downloads/release.json.
- Mac-релиз и лендинг обновляются workflow macos-release.yml по Git-тегу vX.Y.Z. Инструкция и настройка secrets: macos-releases.md. Обычный push main не выпускает Mac-релиз.

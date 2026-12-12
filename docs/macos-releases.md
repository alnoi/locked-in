# Релизы Mac по Git-тегу

`.github/workflows/macos-release.yml` публикует Mac-приложение и обновляет загрузку на https://trackit.day. Содержимое страницы независимо деплоится `.github/workflows/landing.yml` при изменениях её файлов в main. Изменения в `main` сами по себе не выпускают Mac-релиз. iPhone/TestFlight и обновление уже установленного приложения в этот процесс не входят.

## Выпуск

Все нужные изменения должны быть в `main`. Версия — строгий `vX.Y.Z`, без суффиксов:

```sh
git switch main
git pull --ff-only origin main
git tag -a v0.1.0 -m 'TrackIt 0.1.0'
git push origin v0.1.0
```

Следующий выпуск — новый тег, например `v0.1.1`. Не передвигать и не переиспользовать опубликованные теги. Workflow проверяет, что коммит тега входит в `main`; обычный push кода не меняет загрузку сайта. Для повтора неудачного запуска: Actions → Mac release → Re-run failed jobs. Также есть Run workflow с существующим тегом.

1. GitHub-hosted `xcode-27`, Xcode 27.2: Release, macOS 14+, arm64 + x86_64. Версия приложения и виджета берётся из тега; build = 10000 + номер workflow.
2. Временный Keychain: сертификат только из GitHub production secrets; удаляется в `always()`. Сохраняются текущие App Group, bundle ID и прежние параметры подписи. Установленная локальная копия и её данные не меняются.
3. Проверка подписи обеих частей, архитектур и версий; существующий стилизованный DMG, `release.json` и SHA-256. Текущая подпись Apple Development **без notarization**: ограничения Gatekeeper остаются. Покупка Developer ID и notarization — отдельный этап.
4. Артефакт с DMG собирается из коммита тега; действующая версия страницы при публикации сохраняется независимо. Артефакт workflow хранится 14 дней; подписывающие ключи в него не входят.
5. Актуальные тексты и код лендинга сохраняются из работающего релиза под общей блокировкой `trackit-landing-production` / `deploy.lock`; обновляется только загрузка. Поэтому более поздний Mac-релиз не возвращает старую страницу. SSH с имеющимися `DEPLOY_*` secrets, строгая проверка host key. На сервере проверяются архив, путь распаковки, версия, commit и SHA-256 DMG. Более старый релиз не может заменить новый; повтор того же коммита допустим.
6. Отдельный каталог релиза, блокировка параллельного деплоя и `docker compose --wait`. Перед успехом проверяются metadata и SHA-256 **реальной публичной HTTPS-загрузки**. При ошибке восстанавливаются прежний `.env` и контейнер. Предыдущие каталоги сохраняются. API и БД не затрагиваются.
7. После успешного деплоя создаётся GitHub Release с DMG, SHA-256 и manifest. Лендинг показывает актуальную версию; URL загрузки не меняется.

Адреса:
- https://trackit.day/downloads/TrackIt-macOS.dmg
- https://trackit.day/downloads/TrackIt-macOS.dmg.sha256
- https://trackit.day/downloads/release.json

## Однократная настройка подписи

Repository → Settings → Environments → `production` → Secrets:
- `MACOS_CERTIFICATE_BASE64`: PKCS#12 **только нужного сертификата с приватным ключом**, в Base64.
- `MACOS_CERTIFICATE_PASSWORD`: пароль шифрования этого PKCS#12.

Repository → Settings → Variables → Actions:
- `MACOS_SIGNING_IDENTITY`: SHA-1 fingerprint сертификата (40 hex-символов, `security find-identity -v -p codesigning`).

Хранить приватный ключ и пароль только в GitHub secrets, не в Git, артефактах или логах. Перед передачей ключа в GitHub получить явное разрешение владельца. Экспорт из Keychain может потребовать локальное подтверждение macOS. При ротации заменить оба secrets и fingerprint. CI использует существующие `DEPLOY_HOST`, `DEPLOY_PORT`, `DEPLOY_USER`, `DEPLOY_SSH_KEY`, `DEPLOY_KNOWN_HOSTS`.

На сервере нужны Python 3.8+, curl, flock, Docker Compose и уже установленный лендинг с `~/trackit/landing/.env` / `compose.yaml`. Существующий pinned `LANDING_IMAGE` сохраняется. Личный SSH-ключ разработчика workflow не использует.

## Проверки и восстановление

```sh
bash -n apple/scripts/release-macos.sh deploy/landing/deploy.sh
python3 deploy/landing/test_release.py
cd landing && npm run check && npm run build
```

Если деплой прошёл, а публикация GitHub Release не удалась, повторить только неудачные jobs. При необходимости ручного отката вернуть `LANDING_RELEASE_DIR` на прежний каталог и выполнить `docker compose --env-file .env -f compose.yaml up -d --wait` из серверной папки лендинга. Автоматический процесс откажет в понижении версии; намеренный откат выполняется вручную. Не удалять старые каталоги до проверки загрузки.

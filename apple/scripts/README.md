# Mac DMG

Нужны Xcode, Python 3 и uv. dmgbuild 1.6.7 запускается из изолированного кеша uv.

```sh
./scripts/package-macos.sh /path/to/TrackIt.app ./build/installers/TrackIt-macOS.dmg
```

- Вход — уже подписанный пакет; скрипт не меняет подпись и установленное приложение.
- dmg-background.swift рисует фон 1×/2×; dmg-settings.py задаёт размер окна и позиции иконок.
- DMG содержит TrackIt.app, ссылку Applications и скрытый маркер версии.
- Первый запуск из /Applications или ~/Applications извлекает только образ с совпадающими хешами исполняемого файла и CodeResources. Окно Finder закрывается вместе с образом; файл загрузки сохраняется.
- Обычное перетаскивание не запускает приложение автоматически: первый запуск вручную.
- Выходной образ проверяется и заменяется атомарно. Публикация на сайте — отдельно.

Автоматический universal Release: `release-macos.sh vX.Y.Z BUILD_NUMBER OUTPUT_DIRECTORY`; нужен сертификат в Keychain и `MACOS_SIGNING_IDENTITY`. Сборка не меняет установленное приложение. GitHub Actions, secrets и публикация на сайте: ../../docs/macos-releases.md.

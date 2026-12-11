enum CustomScriptManualContent {
  enum Section: String, CaseIterable, Identifiable {
    case start = "Старт", contract = "Контракт", examples = "Примеры", diagnostics = "Ошибки и лимиты"
    var id: String { rawValue }
  }

  struct Card {
    let title: String
    let items: [Item]
  }

  enum Item {
    case text(String), secondary(String), caption(String)
    case step(Int, String, String), entry(String, String), code(String)
  }

  static func cards(for section: Section) -> [Card] {
    switch section {
    case .start: start
    case .contract: contract
    case .examples: examples
    case .diagnostics: diagnostics
    }
  }

  static var markdown: String {
    var blocks = ["# TrackIt — Кастомные скрипты", "Мануал · контракт версии 1"]
    for section in Section.allCases {
      blocks.append("## \(section.rawValue)")
      for card in cards(for: section) {
        blocks.append("### \(card.title)")
        blocks.append(card.items.map(markdown(for:)).joined(separator: "\n\n"))
      }
    }
    return blocks.joined(separator: "\n\n") + "\n"
  }

  private static func markdown(for item: Item) -> String {
    switch item {
    case .text(let value), .secondary(let value), .caption(let value): return value
    case .step(let number, let title, let detail): return "\(number). **\(title)**\n   \(detail)"
    case .entry(let title, let detail): return "**\(title)**\n\n\(detail)"
    case .code(let source):
      let language = source.hasPrefix("async function") ? "javascript" : source.hasPrefix("{") ? "json" : ""
      return "```\(language)\n\(source)\n```"
    }
  }

  private static let start: [Card] = [
    Card(title: "Быстрый старт", items: [
      .step(1, "Подготовь код", "Один JavaScript-файл с функцией async function run(ctx). Загрузить его можно кнопкой «Выбрать файл» или перетащить в поле кода. Ручной ввод остаётся доступен."),
      .step(2, "Добавь настройки и секреты", "В ctx.config укажи обычные параметры в формате JSON. JSON-файл можно загрузить в поле настроек. Токены вводи в отдельные поля секретов: они сохраняются в Keychain."),
      .step(3, "Выбери назначение", "Укажи список, необязательный проект и общие теги. Эти теги получит каждая новая импортированная задача. Они не фильтруют данные во внешнем источнике."),
      .step(4, "Проверь и запусти", "«Проверить» выполняет запросы и проверяет результат без добавления задач. «Запустить» импортирует результат. После проверки сохрани настройки скрипта."),
    ]),
    Card(title: "Когда запускается скрипт", items: [
      .text("Запуск ручной: из настроек расширения или через «Обновить всё» / Cmd+R, если включён соответствующий переключатель. Обычная фоновая синхронизация, открытие приложения и активация окна скрипты не запускают."),
      .secondary("Загрузка файла заменяет только текст в черновике поля. Она не сохраняет интеграцию и не запускает код."),
    ]),
    Card(title: "Где выполняется код", items: [
      .text("В первой версии исполнение доступно на Mac. Запросы идут через сеть этого устройства, включая доступ через корпоративный VPN. Код, настройки, секреты, состояние и журнал хранятся локально. Созданные задачи используют обычную синхронизацию TrackIt и могут появляться на iPhone."),
      .secondary("Код работает в отдельном ограниченном процессе. Доступны только функции контекста ctx; Node.js, npm, import/export и доступ к файлам из скрипта не поддерживаются."),
    ]),
  ]

  private static let contract: [Card] = [
    Card(title: "Вход · run(ctx)", items: [
      .entry("ctx.http.request({ method, url, headers?, body? })", "HTTP/HTTPS-запрос. По умолчанию GET; body — строка. Вернёт Promise с объектом { status, headers, body }. Тело ответа — текст UTF-8. Для JSON используй JSON.parse(response.body). Сетевые ошибки и неуспешные HTTP-коды отклоняют Promise."),
      .entry("ctx.config", "JSON-объект обычных настроек из редактора расширения."),
      .entry("ctx.secrets", "Объект именованных секретов из Keychain: например, ctx.secrets.token."),
      .entry("ctx.state", "Объект предыдущего успешного импорта. Первый запуск получает {}."),
      .entry("ctx.log(message, data?)", "Сообщение в локальный журнал. Известные значения секретов маскируются; метаданные HTTP-запросов записываются автоматически."),
    ]),
    Card(title: "Результат · обязательные поля", items: [
      .entry("version: 1", "Версия контракта, именно число 1."),
      .entry("tasks: [...]", "Массив до 500 задач. Пустой массив — корректный результат."),
      .entry("state: { ... }", "Необязательный JSON-объект до 32 КиБ. Заменяет прежнее состояние целиком после успешного импорта. Отсутствие или null сохраняет прежнее состояние. Проверка состояние не меняет."),
    ]),
    Card(title: "Поля задачи", items: [
      .entry("externalId · обязательно", "Стабильная непустая строка до 256 Unicode-символов. Используй ID из источника, например WORK-42. Случайные ID при каждом запуске создадут новые задачи."),
      .entry("title · обязательно", "Непустое название после удаления пробелов по краям, до 300 Unicode-символов."),
      .entry("urls", "До 10 HTTP/HTTPS-ссылок до 2048 символов каждая, без встроенного логина и пароля."),
      .entry("notes", "Текст заметки до 20 000 символов. Пустой текст не создаёт заметку."),
      .entry("deadlineDate / deadlineAt", "Дедлайн: дата YYYY-MM-DD либо момент RFC3339 с часовым поясом. Одновременно оба поля передавать нельзя."),
      .entry("plannedDate / plannedAt", "Планирование: дата без времени либо момент RFC3339. Одновременно оба поля передавать нельзя."),
      .entry("durationMinutes", "Целое число от 1 до 525600. При plannedAt без длительности подставляется 60 минут."),
      .caption("Необязательные поля можно пропустить или передать null. Без дат задача создаётся без дат. Просроченные даты допустимы для импорта существующих задач; дедлайн задачи ограничен выбранным проектом."),
    ]),
    Card(title: "Даты и значения", items: [
      .code("2026-12-15\n2026-12-15T18:00:00+03:00\n2026-12-15T15:00:00Z"),
      .text("Для момента нужны T, секунды и явное смещение или Z. Возвращай строки, а не объекты Date. Числа передавай числами: строка \"60\" не станет длительностью автоматически."),
    ]),
  ]

  private static let examples: [Card] = [
    Card(title: "1. Настройки · ctx.config", items: [
      .code(#"{"url": "https://api.example.com/tasks"}"#),
      .caption("В секретах создай ключ token и укажи свой API-токен. Адрес example.com в примере нужно заменить адресом своего источника."),
    ]),
    Card(title: "2. Загрузка списка задач", items: [
      .code(Self.fetchExample),
      .caption("Этот пример ожидает JSON вида { \"items\": [{ \"id\": \"WORK-42\", \"title\": \"Задача\", \"url\": \"https://…\" }] }. Если ответ источника устроен иначе, измени преобразование data.items.map(...)."),
    ]),
    Card(title: "3. Полный пример результата", items: [
      .code(Self.resultExample),
    ]),
    Card(title: "4. Постраничная загрузка через state", items: [
      .code(Self.cursorExample),
      .caption("Имена after, items и nextCursor — пример контракта источника. Новый cursor сохранится только после успешного импорта всего результата. Следующий ручной запуск продолжит с него."),
    ]),
  ]

  private static let diagnostics: [Card] = [
    Card(title: "Как проверяется результат", items: [
      .text("Сначала проверяется совместимость исходного результата с JSON, затем схема всех задач и назначения. Неизвестные поля, неправильные типы, несуществующие даты или повторяющиеся externalId внутри результата отклоняют весь пакет. Новые задачи, реестр ID и state при этом не записываются."),
      .secondary("undefined, функции, BigInt, NaN, Infinity, Date, циклические ссылки и специальные объекты возвращать нельзя. Опечатка titel вместо title тоже будет ошибкой."),
      .code("tasks[3].title: Обязательная непустая строка.\nИмпорт отклонён. Создано задач: 0."),
    ]),
    Card(title: "Повторные запуски", items: [
      .text("Уже импортированные externalId пропускаются. Существующие задачи не переписываются. Реестр сохраняется после завершения или удаления задачи и после отмены импорта через Cmd+Z, поэтому повторный запуск не вернёт их заново."),
      .secondary("Новые задачи, заметки, IDs и state фиксируются одним локальным пакетом; отправка обычных задач и заметок на сервер продолжается через очередь синхронизации."),
    ]),
    Card(title: "HTTP-код и итог импорта", items: [
      .entry("HTTP 200 · Добавлено 8", "Данные получены, проверены и импортированы."),
      .entry("HTTP 200 · Результат отклонён", "Сам запрос успешен, но результат скрипта не прошёл проверку."),
      .entry("HTTP 401 · Ошибка", "Источник отклонил авторизацию. Проверь API-токен и необходимые заголовки."),
      .entry("Без HTTP-ответа", "Запрос не выполнялся либо ответ получить не удалось: например, из-за VPN, DNS, таймаута или сертификата."),
      .caption("Нажми нижнюю плашку, чтобы открыть подробный журнал. При нескольких запросах на плашке указан код последнего завершённого запроса; в журнале видны все записанные запросы и их длительность."),
    ]),
    Card(title: "Лимиты исполнения", items: [
      .entry("Код и данные", "Код — до 256 КиБ. Config и state — до 32 КиБ каждый. Секреты — до 32 КиБ суммарно. Результат — до 2 МиБ UTF-8 JSON и до 500 задач."),
      .entry("HTTP", "До 20 запросов за запуск, каждый ответ до 5 МиБ. Перенаправления разрешены только внутри того же origin; для другого домена укажи конечный URL явно. TLS проверяется средствами системы."),
      .entry("Процесс", "До 30 секунд общего времени, 5 секунд CPU и 512 МиБ памяти. Превышение лимита останавливает исполнитель отдельно от TrackIt."),
      .entry("Журнал", "Сохраняются последние 20 локальных запусков. Известные секреты маскируются; токены лучше передавать через ctx.secrets, а не хранить в коде или config."),
    ]),
  ]

  private static let fetchExample = #"""
  async function run(ctx) {
    const response = await ctx.http.request({
      method: "GET",
      url: ctx.config.url,
      headers: { Authorization: `Bearer ${ctx.secrets.token}` }
    });
    const data = JSON.parse(response.body);
    ctx.log("Данные получены", { count: data.items.length });
    return {
      version: 1,
      tasks: data.items.map(item => ({
        externalId: String(item.id),
        title: item.title,
        urls: item.url ? [item.url] : []
      }))
    };
  }
  """#
  private static let resultExample = #"""
  {
    "version": 1,
    "tasks": [{
      "externalId": "WORK-42",
      "title": "Подготовить ревью",
      "urls": ["https://example.com/tasks/42"],
      "notes": "Описание из источника",
      "plannedAt": "2026-12-15T10:00:00+03:00",
      "durationMinutes": 60,
      "deadlineDate": "2026-12-16"
    }],
    "state": { "cursor": "next-page" }
  }
  """#
  private static let cursorExample = #"""
  async function run(ctx) {
    const separator = ctx.config.url.includes("?") ? "&" : "?";
    const after = ctx.state.cursor
      ? "&after=" + encodeURIComponent(ctx.state.cursor) : "";
    const response = await ctx.http.request({
      url: ctx.config.url + separator + "limit=100" + after,
      headers: { Authorization: `Bearer ${ctx.secrets.token}` }
    });
    const data = JSON.parse(response.body);
    return {
      version: 1,
      tasks: data.items.map(item => ({
        externalId: String(item.id), title: item.title
      })),
      state: { cursor: data.nextCursor ?? null }
    };
  }
  """#
}

#if os(macOS)
import Foundation
import JavaScriptCore
import Darwin

public enum CustomScriptRunnerProcess {
  /// Called before SwiftUI creates any application state in the isolated child.
  public static func runIfRequested() -> Bool {
    guard CommandLine.arguments.contains("--trackit-script-runner") else { return false }
    var cpu = rlimit(rlim_cur: 5, rlim_max: 5)
    _ = setrlimit(RLIMIT_CPU, &cpu)
    var heap = rlimit(rlim_cur: 768 * 1024 * 1024, rlim_max: 768 * 1024 * 1024)
    _ = setrlimit(RLIMIT_DATA, &heap)
    guard let input = try? FileHandle.standardInput.readToEnd(), input.count <= 1024 * 1024,
      let payload = try? JSONDecoder().decode(ScriptRunnerPayload.self, from: input) else {
      ScriptChildRunner.write(ScriptRunnerEvent(error: "Некорректные данные запуска скрипта.")); return true
    }
    let runner = ScriptChildRunner(payload: payload)
    let heartbeat = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in }
    let memory = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
    memory.schedule(deadline: .now(), repeating: .milliseconds(50))
    memory.setEventHandler {
      var info = mach_task_basic_info()
      var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
      let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
      }
      if status == KERN_SUCCESS && info.resident_size > 512 * 1024 * 1024 { _exit(124) }
    }
    memory.resume()
    runner.start()
    while !runner.finished { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    heartbeat.invalidate(); memory.cancel()
    return true
  }
}

private final class ScriptChildRunner {
  private let payload: ScriptRunnerPayload
  private var context: JSContext?
  private var requests: [ScriptHTTPTransport] = []
  private var requestCount = 0
  private var logCount = 0
  private(set) var finished = false
  init(payload: ScriptRunnerPayload) { self.payload = payload }
  static func write(_ event: ScriptRunnerEvent) {
    guard let data = try? JSONEncoder().encode(event) else { return }
    try? FileHandle.standardOutput.write(contentsOf: data + Data([10]))
  }
  func start() {
    guard let context = JSContext() else { finish(error: "Не удалось создать среду JavaScript."); return }
    self.context = context
    context.exceptionHandler = { [weak self] _, value in
      self?.finish(error: value?.toString() ?? "Ошибка JavaScript.")
    }
    let request: @convention(block) (String, JSValue, JSValue) -> Void = { [weak self] spec, resolve, reject in
      self?.request(spec, resolve: resolve, reject: reject)
    }
    let log: @convention(block) (String) -> Void = { [weak self] message in self?.log(message) }
    let success: @convention(block) (String) -> Void = { [weak self] json in
      guard json.utf8.count <= 2 * 1024 * 1024 else { self?.finish(error: "Результат скрипта превышает 2 МиБ."); return }
      self?.finish(json: json)
    }
    let failure: @convention(block) (String) -> Void = { [weak self] message in self?.finish(error: message) }
    context.setObject(request, forKeyedSubscript: "__trackitRequest" as NSString)
    context.setObject(log, forKeyedSubscript: "__trackitLog" as NSString)
    context.setObject(success, forKeyedSubscript: "__trackitSuccess" as NSString)
    context.setObject(failure, forKeyedSubscript: "__trackitFailure" as NSString)
    let input: [String: Any] = ["code": payload.code,
      "config": (try? JSONSerialization.jsonObject(with: Data(payload.configJSON.utf8))) ?? [:],
      "state": (try? JSONSerialization.jsonObject(with: Data(payload.stateJSON.utf8))) ?? [:],
      "secrets": payload.secrets]
    guard let data = try? JSONSerialization.data(withJSONObject: input), let json = String(data: data, encoding: .utf8) else {
      finish(error: "Не удалось подготовить настройки скрипта."); return
    }
    context.setObject(json, forKeyedSubscript: "__trackitInput" as NSString)
    log("Локальный запуск скрипта")
    context.evaluateScript(ScriptRunnerBootstrap.code, withSourceURL: URL(string: "trackit-script://runner"))
  }
  private func redacted(_ message: String) -> String {
    var result = message
    for secret in payload.secrets.values.filter({ !$0.isEmpty }).sorted(by: { $0.count > $1.count }) {
      result = result.replacingOccurrences(of: secret, with: "••••")
    }
    return String(decoding: result.utf8.prefix(2000), as: UTF8.self)
  }
  private func log(_ message: String, level: String = "info", status: Int? = nil) {
    guard logCount < 200, !finished else { return }; logCount += 1
    Self.write(ScriptRunnerEvent(log: ScriptExecutionLog(level: level, message: redacted(message), httpStatus: status)))
  }
  private func finish(json: String? = nil, error: String? = nil) {
    guard !finished else { return }
    if let error { log(error, level: "error") }
    Self.write(ScriptRunnerEvent(json: json, error: error.map(redacted)))
    finished = true
    for request in requests { request.cancel() }
    requests.removeAll()
  }
  private func networkMessage(_ error: Error) -> String {
    let error = error as NSError
    guard error.domain == NSURLErrorDomain else {
      return "Не удалось получить ответ источника. Проверь подключение и VPN."
    }
    switch error.code {
    case NSURLErrorTimedOut:
      return "Источник не ответил вовремя. Проверь доступность сервиса и подключение к VPN."
    case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
      return "Не удалось найти адрес источника. Проверь URL, DNS и подключение к VPN."
    case NSURLErrorBadURL, NSURLErrorUnsupportedURL:
      return "Некорректный адрес источника. Укажи полный HTTP/HTTPS URL."
    case NSURLErrorCannotConnectToHost:
      return "Не удалось подключиться к источнику. Проверь адрес, порт и подключение к VPN."
    case NSURLErrorNotConnectedToInternet:
      return "Нет подключения к сети. Подключись к интернету или корпоративной сети и повтори запуск."
    case NSURLErrorNetworkConnectionLost:
      return "Соединение с источником прервалось. Проверь сеть и VPN, затем повтори запуск."
    case NSURLErrorAppTransportSecurityRequiresSecureConnection:
      return "Система требует защищённое соединение с источником. Используй HTTPS."
    case NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateNotYetValid:
      return "Сертификат источника недействителен по дате. Проверь время устройства и срок сертификата."
    case NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot:
      return "Не удалось подтвердить доверие к сертификату источника. Проверь корпоративную настройку сертификатов в системе."
    case NSURLErrorSecureConnectionFailed:
      return "Не удалось установить защищённое соединение с источником. Проверь HTTPS и корпоративные настройки доступа."
    case NSURLErrorClientCertificateRequired, NSURLErrorClientCertificateRejected:
      return "Источник требует подходящий клиентский сертификат. Проверь корпоративные настройки доступа."
    case NSURLErrorUserAuthenticationRequired:
      return "Источник требует авторизацию. Проверь токен и параметры доступа скрипта."
    case NSURLErrorCancelled:
      return "HTTP-запрос отменён."
    default:
      return "Не удалось получить ответ источника. Проверь подключение и VPN."
    }
  }
  private func request(_ spec: String, resolve: JSValue, reject: JSValue) {
    guard !finished else { return }
    guard requestCount < 20 else { reject.call(withArguments: ["Допустимо не больше 20 HTTP-запросов за запуск."]); return }
    requestCount += 1
    do {
      guard spec.utf8.count <= 2 * 1024 * 1024,
        let object = try JSONSerialization.jsonObject(with: Data(spec.utf8)) as? [String: Any],
        Set(object.keys).isSubset(of: ["method", "url", "headers", "body"]),
        let rawURL = object["url"] as? String, rawURL.utf8.count <= 8192,
        let url = URL(string: rawURL), let scheme = url.scheme?.lowercased(),
        ["http", "https"].contains(scheme), url.host != nil, url.user == nil, url.password == nil else {
        throw ScriptRequestError(message: "http.request: укажи корректный HTTP/HTTPS URL и поддерживаемые параметры.")
      }
      if let method = object["method"], !(method is String) {
        throw ScriptRequestError(message: "http.request.method: ожидается строка.")
      }
      let method = object["method"] as? String ?? "GET"
      guard ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"].contains(method.uppercased()) else {
        throw ScriptRequestError(message: "http.request.method: неподдерживаемый метод.")
      }
      var request = URLRequest(url: url, timeoutInterval: 15); request.httpMethod = method.uppercased()
      if let headers = object["headers"] {
        guard let headers = headers as? [String: String], headers.count <= 100 else {
          throw ScriptRequestError(message: "http.request.headers: ожидается объект строк.")
        }
        for (key, value) in headers {
          guard key.range(of: #"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$"#, options: .regularExpression) != nil,
            !value.contains("\r"), !value.contains("\n"), key.utf8.count + value.utf8.count <= 8192 else {
            throw ScriptRequestError(message: "http.request.headers: некорректный заголовок.")
          }
          request.setValue(value, forHTTPHeaderField: key)
        }
      }
      if let body = object["body"], !(body is NSNull) {
        guard let body = body as? String else { throw ScriptRequestError(message: "http.request.body: ожидается строка.") }
        request.httpBody = Data(body.utf8)
      }
      var display = URLComponents(url: url, resolvingAgainstBaseURL: false)
      display?.fragment = nil
      let safeQuery = display?.queryItems?.map { URLQueryItem(name: $0.name, value: "…") }
      display?.queryItems = safeQuery
      let label = "\(request.httpMethod ?? "GET") \(display?.string ?? url.host ?? "")"
      log(label)
      let started = ProcessInfo.processInfo.systemUptime
      let transport = ScriptHTTPTransport(request: request) { [weak self] data, response, error in
        DispatchQueue.main.async {
          guard let self, !self.finished else { return }
          let elapsed = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
          let status = response?.statusCode
          self.log("\(label) · \(status.map { "HTTP \($0)" } ?? "нет ответа") · \(elapsed) мс",
            level: error == nil && status.map({ (200...299).contains($0) }) == true ? "info" : "error", status: status)
          if let local = error as? ScriptRequestError { reject.call(withArguments: [local.message]); return }
          if let status, !(200...299).contains(status) { reject.call(withArguments: ["HTTP \(status)"]); return }
          if let error {
            reject.call(withArguments: [self.networkMessage(error)]); return
          }
          guard let status, let body = String(data: data, encoding: .utf8) else {
            reject.call(withArguments: ["HTTP-ответ должен содержать текст UTF-8."]); return
          }
          var headers: [String: String] = [:]
          for (key, value) in response?.allHeaderFields ?? [:] { headers[String(describing: key)] = String(describing: value) }
          let value: [String: Any] = ["status": status, "headers": headers, "body": body]
          guard let encoded = try? JSONSerialization.data(withJSONObject: value), let json = String(data: encoded, encoding: .utf8) else {
            reject.call(withArguments: ["Не удалось прочитать HTTP-ответ."]); return
          }
          resolve.call(withArguments: [json])
        }
      }
      requests.append(transport); transport.start()
    } catch { reject.call(withArguments: [(error as? ScriptRequestError)?.message ?? "Некорректные параметры HTTP-запроса."]) }
  }
}

private struct ScriptRequestError: Error { let message: String }
private final class ScriptHTTPTransport: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private let request: URLRequest
  private let completion: (Data, HTTPURLResponse?, Error?) -> Void
  private var session: URLSession?
  private var task: URLSessionDataTask?
  private var response: HTTPURLResponse?
  private var data = Data()
  private var failure: Error?
  init(request: URLRequest, completion: @escaping (Data, HTTPURLResponse?, Error?) -> Void) {
    self.request = request; self.completion = completion
  }
  func start() {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.urlCache = nil
    config.timeoutIntervalForRequest = 15; config.timeoutIntervalForResource = 30
    let queue = OperationQueue(); queue.maxConcurrentOperationCount = 1
    let session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
    self.session = session
    let task = session.dataTask(with: request); self.task = task; task.resume()
  }
  func cancel() { task?.cancel(); session?.invalidateAndCancel() }
  func urlSession(_ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void) {
    func origin(_ url: URL?) -> String? {
      guard let url, let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return nil }
      let port = url.port ?? (scheme == "https" ? 443 : 80)
      return "\(scheme)://\(host):\(port)"
    }
    guard let source = origin(response.url), source == origin(newRequest.url) else {
      self.response = response
      failure = ScriptRequestError(message: "Источник перенаправляет запрос на другой адрес. Укажи конечный URL в настройках скрипта.")
      completionHandler(nil)
      return
    }
    completionHandler(newRequest)
  }
  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
    self.response = response as? HTTPURLResponse
    if response.expectedContentLength > 5 * 1024 * 1024 {
      failure = ScriptRequestError(message: "HTTP-ответ превышает лимит 5 МиБ."); completionHandler(.cancel)
    } else { completionHandler(.allow) }
  }
  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
    guard data.count + chunk.count <= 5 * 1024 * 1024 else {
      failure = ScriptRequestError(message: "HTTP-ответ превышает лимит 5 МиБ."); dataTask.cancel(); return
    }
    data.append(chunk)
  }
  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    completion(data, response, failure ?? error); session.finishTasksAndInvalidate()
  }
}
#endif

#if os(macOS)
enum ScriptRunnerBootstrap {
  static let code = #"""
  (function () {
    "use strict";
    const request = globalThis.__trackitRequest;
    const log = globalThis.__trackitLog;
    const success = globalThis.__trackitSuccess;
    const failure = globalThis.__trackitFailure;
    const parse = JSON.parse.bind(JSON), stringify = JSON.stringify.bind(JSON);
    const descriptors = Object.getOwnPropertyDescriptors.bind(Object);
    const prototype = Object.getPrototypeOf.bind(Object);
    const keys = Object.keys.bind(Object), symbols = Object.getOwnPropertySymbols.bind(Object);
    const isArray = Array.isArray.bind(Array), finite = Number.isFinite.bind(Number);
    const plainPrototype = Object.prototype, arrayPrototype = Array.prototype;
    const compile = Function, freeze = Object.freeze.bind(Object);
    const input = parse(globalThis.__trackitInput);
    for (const key of ["__trackitRequest", "__trackitLog", "__trackitSuccess", "__trackitFailure", "__trackitInput"]) delete globalThis[key];
    const ctx = freeze({
      config: input.config,
      secrets: freeze(input.secrets),
      state: input.state,
      http: freeze({ request(options) {
        return new Promise((resolve, reject) => {
          let spec;
          try { spec = stringify(options); } catch (_) { reject(new Error("Параметры HTTP-запроса должны быть JSON.")); return; }
          request(spec, json => resolve(parse(json)), message => reject(new Error(message)));
        });
      }}),
      log(message, data) {
        let text = String(message);
        if (arguments.length > 1) {
          try { text += " " + stringify(data); } catch (_) { text += " [не удалось сериализовать данные]"; }
        }
        log(text);
      }
    });
    let nodes = 0;
    const seen = new WeakSet();
    function valid(value, path, depth) {
      if (++nodes > 100000 || depth > 32) throw new Error(path + ": слишком сложная структура результата");
      if (value === null || typeof value === "string" || typeof value === "boolean") return;
      if (typeof value === "number") {
        if (!finite(value)) throw new Error(path + ": число должно быть конечным");
        return;
      }
      if (typeof value !== "object") throw new Error(path + ": ожидается JSON-значение, получено " + typeof value);
      if (seen.has(value)) throw new Error(path + ": циклическая ссылка");
      const array = isArray(value), proto = prototype(value);
      if (array ? proto !== arrayPrototype : proto !== plainPrototype && proto !== null) throw new Error(path + ": ожидается обычный JSON-объект или массив");
      if (symbols(value).length) throw new Error(path + ": символьные ключи не поддерживаются");
      seen.add(value);
      const fields = descriptors(value);
      if (array) {
        for (let i = 0; i < value.length; i++) {
          const item = fields[String(i)];
          if (!item || !("value" in item)) throw new Error(path + "[" + i + "]: пустые элементы и getters запрещены");
          valid(item.value, path + "[" + i + "]", depth + 1);
        }
        for (const key of keys(fields)) if (key !== "length" && (!/^(0|[1-9][0-9]*)$/.test(key) || +key >= value.length)) throw new Error(path + ": дополнительные свойства массива запрещены");
      } else {
        for (const key of keys(fields)) {
          const item = fields[key];
          if (!("value" in item) || !item.enumerable) throw new Error(path + "." + key + ": getters и скрытые свойства запрещены");
          valid(item.value, path + "." + key, depth + 1);
        }
      }
      seen.delete(value);
    }
    (async function () {
      const obtain = compile('"use strict";\n' + input.code + '\n;if (typeof run !== "function") throw new Error("Скрипт должен объявлять async function run(ctx)."); return run;\n//# sourceURL=trackit-script.js');
      const run = obtain();
      const result = await run(ctx);
      valid(result, "result", 0);
      success(stringify(result));
    })().catch(error => {
      let message = error && error.message ? String(error.message) : String(error);
      if (error && error.line) message += " (строка " + error.line + ")";
      failure(message);
    });
  })();
  """#
}
#endif

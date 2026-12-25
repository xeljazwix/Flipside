import Flutter
import WebKit

/// Reads the WebView's cookies for a URL, HttpOnly ones included, which page
/// JavaScript cannot see. The sign-in screens capture sessions with it.
final class WebCookies: FlipsideMethodHandler {
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let store = WKWebsiteDataStore.default()
    switch call.method {
    case "getCookies":
      let address: String = call.argument("url") ?? "https://music.youtube.com"
      guard let url = URL(string: address), let host = url.host?.lowercased() else {
        result("")
        return
      }
      let path = url.path.isEmpty ? "/" : url.path
      store.httpCookieStore.getAllCookies { cookies in
        let now = Date()
        let matching = cookies.filter { cookie in
          if let expires = cookie.expiresDate, expires < now { return false }
          if cookie.isSecure && url.scheme != "https" { return false }
          return WebCookies.domain(cookie.domain, matches: host)
            && WebCookies.path(cookie.path, matches: path)
        }
        // Longer paths first, the order browsers send them in.
        let text = matching
          .sorted { $0.path.count > $1.path.count }
          .map { "\($0.name)=\($0.value)" }
          .joined(separator: "; ")
        result(text)
      }
    case "clearCookies":
      store.removeData(ofTypes: [WKWebsiteDataTypeCookies], modifiedSince: .distantPast) {
        result(true)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func domain(_ raw: String, matches host: String) -> Bool {
    let domain = raw.lowercased()
    if domain.hasPrefix(".") {
      return host == String(domain.dropFirst()) || host.hasSuffix(domain)
    }
    return host == domain
  }

  private static func path(_ cookie: String, matches path: String) -> Bool {
    if cookie.isEmpty || cookie == "/" || cookie == path { return true }
    return path.hasPrefix(cookie.hasSuffix("/") ? cookie : cookie + "/")
  }
}

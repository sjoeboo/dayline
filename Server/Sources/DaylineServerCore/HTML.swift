import Foundation
import Hummingbird

/// A server-rendered page.
struct HTMLPage: ResponseGenerator {
    var html: String
    var status: HTTPResponse.Status = .ok

    func response(from request: Request, context: some RequestContext) throws -> Response {
        var headers = HTTPFields()
        headers[.contentType] = "text/html; charset=utf-8"
        headers[.cacheControl] = "no-store"
        // Pages are plain forms; nothing needs to run or be framed.
        headers[.contentSecurityPolicy] =
            "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'"
        headers[.init("Referrer-Policy")!] = "no-referrer"
        return Response(status: status, headers: headers, body: .init(byteBuffer: ByteBuffer(string: html)))
    }
}

/// Escapes text for HTML content and attribute values.
func esc(_ text: String) -> String {
    var out = ""
    out.reserveCapacity(text.count)
    for character in text {
        switch character {
        case "&": out += "&amp;"
        case "<": out += "&lt;"
        case ">": out += "&gt;"
        case "\"": out += "&quot;"
        case "'": out += "&#39;"
        default: out.append(character)
        }
    }
    return out
}

enum Layout {
    /// The page frame. `nav` is shown when someone is signed in.
    static func page(_ title: String, user: User? = nil, csrf: String? = nil, notice: String? = nil, _ body: String)
        -> String
    {
        var nav = ""
        if let user {
            nav = """
                <nav><a href="/account" title="Signed in as \(esc(user.username))">Account</a>\(user.isAdmin ? #"<a href="/admin">Admin</a>"# : "")
                <form method="post" action="/logout">\(csrfField(csrf))<button class="link">Sign out</button></form></nav>
                """
        }
        let banner = notice.map { #"<p class="notice">\#(esc($0))</p>"# } ?? ""
        return """
            <!doctype html>
            <html lang="en"><head><meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <meta name="color-scheme" content="light dark">
            <title>\(esc(title)) · Dayline Server</title>
            <style>\(css)</style></head>
            <body><header><a class="brand" href="/"><span class="dot"></span>Dayline</a>\(nav)</header>
            <main><h1>\(esc(title))</h1>\(banner)\(body)</main></body></html>
            """
    }

    static func csrfField(_ csrf: String?) -> String {
        csrf.map { #"<input type="hidden" name="csrf" value="\#(esc($0))">"# } ?? ""
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "Never" }
        return date.formatted(.iso8601.year().month().day())
    }

    /// System font, the app's accent and grouped "inset list" cards, light and dark.
    static let css = """
        :root{--bg:#F2F2F7;--card:#FFFFFF;--text:#000;--secondary:#6C6C70;--sep:#C6C6C8;--accent:#007AFF;
        --danger:#D70015;--radius:12px;font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif}
        @media (prefers-color-scheme:dark){:root{--bg:#000;--card:#1C1C1E;--text:#FFF;--secondary:#98989D;
        --sep:#38383A;--accent:#0A84FF;--danger:#FF6961}}
        *{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font-size:17px;line-height:1.4}
        header{display:flex;align-items:center;justify-content:space-between;padding:14px 20px;max-width:760px;margin:auto}
        .brand{font-weight:700;color:var(--text);text-decoration:none;display:flex;align-items:center;gap:8px}
        .dot{width:14px;height:14px;border-radius:50%;background:var(--accent);display:inline-block}
        nav{display:flex;gap:16px;align-items:center}nav form{margin:0}nav a{text-decoration:none}
        main{max-width:760px;margin:auto;padding:0 20px 60px}h1{font-size:34px;margin:8px 0 20px}
        h2{font-size:13px;font-weight:400;text-transform:uppercase;color:var(--secondary);margin:28px 16px 6px}
        a{color:var(--accent)}.card{background:var(--card);border-radius:var(--radius);overflow:hidden}
        .row{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:11px 16px;
        border-bottom:0.5px solid var(--sep)}.row:last-child{border-bottom:0}
        .row form{margin:0}.muted{color:var(--secondary);font-size:15px}.hint{color:var(--secondary);font-size:13px;margin:6px 16px}
        label{display:block;padding:11px 16px;border-bottom:0.5px solid var(--sep)}label:last-of-type{border-bottom:0}
        label span{display:block;font-size:13px;color:var(--secondary)}
        input[type=text],input[type=password],select{width:100%;font:inherit;color:inherit;background:transparent;
        border:0;outline:0;padding:2px 0}
        button{font:inherit;border:0;border-radius:10px;padding:8px 16px;background:var(--accent);color:#fff;cursor:pointer}
        button.secondary{background:transparent;color:var(--accent);padding:4px 0}
        button.danger{background:transparent;color:var(--danger);padding:4px 0}
        button.link{background:transparent;color:var(--accent);padding:0}
        .actions{display:flex;justify-content:flex-end;padding:12px 0}
        .notice{background:var(--card);border-left:4px solid var(--accent);padding:12px 16px;border-radius:8px}
        code{font-family:ui-monospace,Menlo,monospace;font-size:14px;word-break:break-all;user-select:all}
        .secret{display:block;background:var(--bg);padding:10px;border-radius:8px;margin-top:6px}
        .check{display:flex;gap:10px;align-items:center}
        """
}

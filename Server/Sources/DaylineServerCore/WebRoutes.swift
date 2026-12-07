import Crypto
import Foundation
import Hummingbird

/// The browser pages (D47): sign-in, the account page (devices, assistant tokens, password), the admin page (users,
/// invites, server settings) and invite sign-up. Plain forms, no JavaScript.
struct WebRoutes {
    let store: ServerStore
    let passwords: Passwords
    let throttle: LoginThrottle
    let config: ServerConfig

    static let sessionCookie = "dayline_session"

    func add(to router: Router<AppContext>) {
        router.get("/") { request, _ in
            Response.redirect(to: try await signedIn(request) == nil ? "/login" : "/account")
        }
        router.get("login") { request, context in
            if try await signedIn(request) != nil { return Response.redirect(to: "/account") }
            return try HTMLPage(html: loginPage()).response(from: request, context: context)
        }
        router.post("login") { request, context in try await login(request, context) }
        router.post("logout") { request, context in
            let (auth, _) = try await requireSession(request, context)
            try await store.revokeToken(id: auth.token.id, userID: auth.user.id)
            var response = Response.redirect(to: "/login")
            response.setCookie(cookie(value: "", maxAge: 0))
            return response
        }
        router.get("invite/:code") { request, context in
            let code = try context.parameters.require("code")
            guard let invite = try await store.invite(code: code) else {
                return HTMLPage(
                    html: Layout.page("Invite expired", "<p>\(esc(StoreError.inviteInvalid.description))</p>"))
            }
            return HTMLPage(html: signupPage(code: code, makesAdmin: invite.makesAdmin))
        }
        router.post("invite/:code") { request, context in try await signup(request, context) }
        router.get("account") { request, context in
            guard let auth = try await signedIn(request) else { return Response.redirect(to: "/login") }
            return try await accountPage(auth, notice: request.uri.queryParameters.get("notice"), request: request)
                .response(from: request, context: context)
        }
        router.post("account/tokens") { request, context in try await createAssistantToken(request, context) }
        router.post("account/tokens/:id/revoke") { request, context in
            let (auth, _) = try await requireSession(request, context)
            try await store.revokeToken(id: try context.parameters.require("id"), userID: auth.user.id)
            return Response.redirect(to: "/account?notice=Revoked.")
        }
        router.post("account/changes/:id/undo") { request, context in
            let (auth, _) = try await requireSession(request, context)
            let undone = try await store.undoAssistantChange(
                id: try context.parameters.require("id"), userID: auth.user.id)
            return Response.redirect(to: "/account?notice=\(undone ? "Undone." : "That change was already undone.")")
        }
        router.post("account/password") { request, context in try await changePassword(request, context) }
        router.post("account/delete") { request, context in try await deleteAccount(request, context) }
        router.get("admin") { request, context in
            guard let auth = try await signedIn(request) else { return Response.redirect(to: "/login") }
            guard auth.user.isAdmin else { throw HTTPError(.forbidden) }
            return try await adminPage(auth, notice: request.uri.queryParameters.get("notice"), request: request)
                .response(from: request, context: context)
        }
        router.post("admin/invites") { request, context in try await createInvite(request, context) }
        router.post("admin/invites/:id/revoke") { request, context in
            _ = try await requireAdmin(request, context)
            try await store.revokeInvite(id: try context.parameters.require("id"))
            return Response.redirect(to: "/admin?notice=Invite revoked.")
        }
        router.post("admin/users/:id/:action") { request, context in try await userAction(request, context) }
        router.post("admin/settings") { request, context in
            let (_, form) = try await requireAdmin(request, context)
            try await store.setMCPEnabled(form["mcp"] == "on")
            return Response.redirect(to: "/admin?notice=Saved.")
        }
    }

    // MARK: - Sessions

    private func cookie(value: String, maxAge: Int) -> Cookie {
        Cookie(
            name: Self.sessionCookie, value: value, maxAge: maxAge, path: "/", secure: config.secureCookies,
            httpOnly: true, sameSite: .lax)
    }

    private func signedIn(_ request: Request) async throws -> Authenticated? {
        guard let value = request.cookies[Self.sessionCookie]?.value, !value.isEmpty else { return nil }
        return try await store.authenticate(value, kinds: [.session])
    }

    /// The CSRF token for a session: derived from the session secret, so it needs no storage and dies with it.
    private static func csrf(for request: Request) -> String? {
        request.cookies[sessionCookie].map {
            SHA256.hash(data: Data("csrf:\($0.value)".utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        }
    }

    /// Reads a form posted by a signed-in user and checks its CSRF token.
    private func requireSession(_ request: Request, _ context: AppContext) async throws -> (
        Authenticated, [String: String]
    ) {
        guard let auth = try await signedIn(request) else { throw HTTPError(.unauthorized) }
        let form = try await Self.form(request, context)
        guard let expected = Self.csrf(for: request), form["csrf"] == expected else {
            throw HTTPError(.forbidden, message: "The form expired. Go back, reload and try again.")
        }
        return (auth, form)
    }

    private func requireAdmin(_ request: Request, _ context: AppContext) async throws -> (
        Authenticated, [String: String]
    ) {
        let (auth, form) = try await requireSession(request, context)
        guard auth.user.isAdmin else { throw HTTPError(.forbidden) }
        return (auth, form)
    }

    static func form(_ request: Request, _ context: AppContext) async throws -> [String: String] {
        let buffer = try await request.body.collect(upTo: 64 * 1024)
        var result: [String: String] = [:]
        for pair in String(buffer: buffer).split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            func decode(_ part: Substring) -> String {
                part.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? ""
            }
            result[decode(parts[0])] = parts.count > 1 ? decode(parts[1]) : ""
        }
        return result
    }

    private func startSession(for user: User, request: Request) async throws -> Response {
        let agent = request.headers[.userAgent].map { String($0.prefix(60)) } ?? "Browser"
        let token = try await store.createToken(userID: user.id, kind: .session, scope: .write, name: agent)
        var response = Response.redirect(to: user.isAdmin ? "/admin" : "/account")
        response.setCookie(cookie(value: token.secret, maxAge: 30 * 86400))
        return response
    }

    // MARK: - Sign in and sign up

    private func loginPage(error: String? = nil) -> String {
        Layout.page(
            "Sign in", notice: error,
            """
            <form method="post" action="/login"><div class="card">
            <label><span>Username</span><input type="text" name="username" autocomplete="username" autocapitalize="none" required autofocus></label>
            <label><span>Password</span><input type="password" name="password" autocomplete="current-password" required></label>
            </div><div class="actions"><button>Sign in</button></div></form>
            <p class="hint">New here? Ask the server's administrator for an invite link.</p>
            """)
    }

    private func login(_ request: Request, _ context: AppContext) async throws -> Response {
        let form = try await Self.form(request, context)
        let username = form["username"] ?? ""
        let key = LoginThrottle.key(username)
        func fail(_ message: String) throws -> Response {
            try HTMLPage(html: loginPage(error: message), status: .unauthorized).response(
                from: request, context: context)
        }
        guard await !throttle.isLocked(key) else { return try fail("Too many attempts. Try again in a few minutes.") }
        guard let found = try await store.credentials(username: username),
            try await passwords.verify(form["password"] ?? "", hash: found.passwordHash)
        else {
            await throttle.failed(key)
            return try fail("Wrong username or password.")
        }
        await throttle.succeeded(key)
        return try await startSession(for: found.user, request: request)
    }

    private func signupPage(code: String, makesAdmin: Bool, error: String? = nil) -> String {
        Layout.page(
            makesAdmin ? "Create the admin account" : "Join Dayline", notice: error,
            """
            <form method="post" action="/invite/\(esc(code))"><div class="card">
            <label><span>Username</span><input type="text" name="username" autocomplete="username" autocapitalize="none" required autofocus></label>
            <label><span>Password (8 characters or more)</span><input type="password" name="password" autocomplete="new-password" minlength="8" required></label>
            </div><div class="actions"><button>Create account</button></div></form>
            <p class="hint">Then, in Dayline on your devices: Settings → Sync → Dayline Server, and sign in.</p>
            """)
    }

    private func signup(_ request: Request, _ context: AppContext) async throws -> Response {
        let code = try context.parameters.require("code")
        let form = try await Self.form(request, context)
        do {
            // The invite first: hashing is slow on purpose, so an anonymous request shouldn't get one for free.
            guard try await store.invite(code: code) != nil else { throw StoreError.inviteInvalid }
            let hash = try await passwords.hash(form["password"] ?? "")
            let user = try await store.redeemInvite(code: code, username: form["username"] ?? "", passwordHash: hash)
            return try await startSession(for: user, request: request)
        } catch let error as StoreError {
            let invite = try await store.invite(code: code)
            return try HTMLPage(
                html: signupPage(code: code, makesAdmin: invite?.makesAdmin ?? false, error: error.description),
                status: .badRequest
            ).response(from: request, context: context)
        }
    }

    // MARK: - Account

    private func baseURL(_ request: Request) -> String {
        if let publicURL = config.publicURL { return publicURL }
        let host = request.head.authority ?? "localhost:\(config.port)"
        return "\(config.secureCookies ? "https" : "http")://\(host)"
    }

    private func accountPage(_ auth: Authenticated, notice: String? = nil, newToken: String? = nil, request: Request)
        async throws -> HTMLPage
    {
        let csrfValue = Self.csrf(for: request) ?? ""
        let csrf = Layout.csrfField(csrfValue)
        let devices = try await store.tokens(userID: auth.user.id, kinds: [.device, .session])
        let assistants = try await store.tokens(userID: auth.user.id, kinds: [.mcp])
        let mcpEnabled = try await store.mcpEnabled
        let changes = try await store.assistantChanges(userID: auth.user.id)

        func tokenRows(_ tokens: [TokenInfo], empty: String) -> String {
            guard !tokens.isEmpty else { return #"<div class="row muted">\#(esc(empty))</div>"# }
            return tokens.map { token in
                let label =
                    token.kind == .mcp
                    ? (token.scope == .write ? "Read and change" : "Read only")
                    : (token.kind == .session ? "Browser" : "App")
                let current = token.id == auth.token.id ? " · this browser" : ""
                return """
                    <div class="row"><div>\(esc(token.name))<div class="muted">\(label)\(current) · last used \(Layout.date(token.lastUsedAt))</div></div>
                    <form method="post" action="/account/tokens/\(esc(token.id))/revoke">\(csrf)<button class="danger">Revoke</button></form></div>
                    """
            }.joined()
        }

        var assistantSection: String
        if mcpEnabled {
            var created = ""
            if let newToken {
                created = """
                    <p class="notice">Copy this token now; it won't be shown again.<code class="secret">\(esc(newToken))</code>
                    MCP endpoint: <code>\(esc(baseURL(request)))/mcp</code></p>
                    """
            }
            assistantSection = """
                \(created)<div class="card">\(tokenRows(assistants, empty: "No assistant tokens."))</div>
                <form method="post" action="/account/tokens">\(csrf)<h2>New assistant token</h2><div class="card">
                <label><span>Name</span><input type="text" name="name" placeholder="Claude" required></label>
                <label><span>Access</span><select name="scope"><option value="read">Read only</option>
                <option value="write">Read and change tasks</option></select></label></div>
                <div class="actions"><button>Create token</button></div></form>
                """
        } else {
            assistantSection =
                #"<div class="card"><div class="row muted">The administrator hasn't turned on assistant (MCP) access.</div></div>"#
        }

        // Shown even when MCP is off, so changes made before can still be taken back.
        var changeSection = ""
        if !changes.isEmpty {
            let rows = changes.map { change in
                let action =
                    change.undoneAt == nil
                    ? """
                    <form method="post" action="/account/changes/\(esc(change.id))/undo">\(csrf)<button class="secondary">Undo</button></form>
                    """ : #"<span class="muted">Undone</span>"#
                return """
                    <div class="row"><div>\(esc(change.summary))<div class="muted">\(esc(change.tokenName)) · \(Layout.date(change.createdAt))</div></div>\(action)</div>
                    """
            }.joined()
            changeSection = """
                <h2>Recent assistant changes</h2><div class="card">\(rows)</div>
                <p class="hint">Undo keeps any edit made since by you or another device.</p>
                """
        }

        let body = """
            <h2>Signed-in devices and browsers</h2><div class="card">\(tokenRows(devices, empty: "None."))</div>
            <p class="hint">Revoking a device signs it out; its data stays on the server.</p>
            <h2>Assistants (MCP)</h2>\(assistantSection)\(changeSection)
            <form method="post" action="/account/password">\(csrf)<h2>Change password</h2><div class="card">
            <label><span>Current password</span><input type="password" name="current" autocomplete="current-password" required></label>
            <label><span>New password</span><input type="password" name="new" autocomplete="new-password" minlength="8" required></label>
            </div><div class="actions"><button>Change password</button></div></form>
            <form method="post" action="/account/delete">\(csrf)<h2 id="delete">Delete account</h2><div class="card">
            <p>Deletes this account and every task, list and setting stored for it on this server, and signs out its
            devices and assistants. Tasks already on your devices stay there. This can't be undone.</p>
            <label><span>Password</span><input type="password" name="password" autocomplete="current-password" required></label>
            </div><div class="actions"><button style="background:var(--danger)">Delete account</button></div></form>
            """
        return HTMLPage(html: Layout.page("Account", user: auth.user, csrf: csrfValue, notice: notice, body))
    }

    private func createAssistantToken(_ request: Request, _ context: AppContext) async throws -> Response {
        let (auth, form) = try await requireSession(request, context)
        guard try await store.mcpEnabled else { throw HTTPError(.forbidden) }
        let scope = TokenScope(rawValue: form["scope"] ?? "") ?? .read
        let name = (form["name"] ?? "").isEmpty ? "Assistant" : form["name"]!
        let token = try await store.createToken(userID: auth.user.id, kind: .mcp, scope: scope, name: name)
        return try await accountPage(auth, newToken: token.secret, request: request).response(
            from: request, context: context)
    }

    private func changePassword(_ request: Request, _ context: AppContext) async throws -> Response {
        let (auth, form) = try await requireSession(request, context)
        guard let found = try await store.credentials(username: auth.user.username),
            try await passwords.verify(form["current"] ?? "", hash: found.passwordHash)
        else { return Response.redirect(to: "/account?notice=The current password is wrong.") }
        do {
            try await store.setPasswordHash(try await passwords.hash(form["new"] ?? ""), userID: auth.user.id)
        } catch let error as StoreError {
            return Response.redirect(to: "/account?notice=\(Self.query(error.description))")
        }
        // Other browsers sign out; apps and assistants keep their tokens.
        try await store.revokeTokens(userID: auth.user.id, kinds: [.session], except: auth.token.id)
        return Response.redirect(to: "/account?notice=Password changed.")
    }

    private func deleteAccount(_ request: Request, _ context: AppContext) async throws -> Response {
        let (auth, form) = try await requireSession(request, context)
        let key = LoginThrottle.key(auth.user.username)
        guard await !throttle.isLocked(key) else {
            return Response.redirect(to: "/account?notice=Too many attempts. Try again in a few minutes.")
        }
        guard let found = try await store.credentials(username: auth.user.username),
            try await passwords.verify(form["password"] ?? "", hash: found.passwordHash)
        else {
            await throttle.failed(key)
            return Response.redirect(to: "/account?notice=The password is wrong.")
        }
        do {
            try await store.deleteUser(id: auth.user.id)
        } catch let error as StoreError {
            return Response.redirect(to: "/account?notice=\(Self.query(error.description))")
        }
        var response = try HTMLPage(
            html: Layout.page(
                "Account deleted", "<p>Your account and its data are gone from this server.</p>")
        ).response(from: request, context: context)
        response.setCookie(cookie(value: "", maxAge: 0))
        return response
    }

    static func query(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    // MARK: - Admin

    private func adminPage(_ auth: Authenticated, notice: String? = nil, newInvite: String? = nil, request: Request)
        async throws -> HTMLPage
    {
        let csrfValue = Self.csrf(for: request) ?? ""
        let csrf = Layout.csrfField(csrfValue)
        let users = try await store.users()
        let invites = try await store.invites()
        let mcpEnabled = try await store.mcpEnabled

        let userRows = users.map { user in
            let isSelf = user.id == auth.user.id
            let actions =
                isSelf
                ? #"<span class="muted">You</span>"#
                : """
                <form method="post" action="/admin/users/\(esc(user.id))/\(user.isAdmin ? "demote" : "promote")">\(csrf)<button class="secondary">\(user.isAdmin ? "Remove admin" : "Make admin")</button></form>
                <form method="post" action="/admin/users/\(esc(user.id))/delete">\(csrf)<button class="danger">Delete…</button></form>
                """
            return """
                <div class="row"><div>\(esc(user.username))<div class="muted">\(user.isAdmin ? "Administrator · " : "")joined \(Layout.date(user.createdAt))</div></div>
                <div class="check">\(actions)</div></div>
                """
        }.joined()

        var created = ""
        if let newInvite {
            created = """
                <p class="notice">Send this link to the person you're inviting. It works once, for 7 days, and won't be shown again.
                <code class="secret">\(esc(baseURL(request)))/invite/\(esc(newInvite))</code></p>
                """
        }
        let inviteRows =
            invites.isEmpty
            ? #"<div class="row muted">No open invites.</div>"#
            : invites.map { invite in
                """
                <div class="row"><div>Invite \(esc(invite.id))<div class="muted">\(invite.makesAdmin ? "Administrator · " : "")expires \(Layout.date(invite.expiresAt))</div></div>
                <form method="post" action="/admin/invites/\(esc(invite.id))/revoke">\(csrf)<button class="danger">Revoke</button></form></div>
                """
            }.joined()

        let body = """
            <h2>Accounts</h2><div class="card">\(userRows)</div>
            <p class="hint">Each account's tasks are private to it. Deleting an account deletes its data on the server.</p>
            <h2>Invites</h2>\(created)<div class="card">\(inviteRows)</div>
            <form method="post" action="/admin/invites">\(csrf)<div class="actions" style="gap:16px;align-items:center">
            <label class="check" style="border:0;padding:0"><input type="checkbox" name="admin"> Administrator</label>
            <button>Create invite link</button></div></form>
            <form method="post" action="/admin/settings">\(csrf)<h2>Server</h2><div class="card">
            <label class="check"><input type="checkbox" name="mcp" \(mcpEnabled ? "checked" : "")> Allow assistant (MCP) access</label>
            </div><p class="hint">People still choose, per token, whether an assistant may change their tasks.</p>
            <div class="actions"><button>Save</button></div></form>
            <p class="hint">Dayline Server \(ServerInfo.version) · \(users.count) account\(users.count == 1 ? "" : "s")</p>
            """
        return HTMLPage(html: Layout.page("Administration", user: auth.user, csrf: csrfValue, notice: notice, body))
    }

    private func createInvite(_ request: Request, _ context: AppContext) async throws -> Response {
        let (auth, form) = try await requireAdmin(request, context)
        let invite = try await store.createInvite(makesAdmin: form["admin"] == "on")
        return try await adminPage(auth, newInvite: invite.code, request: request).response(
            from: request, context: context)
    }

    private func userAction(_ request: Request, _ context: AppContext) async throws -> Response {
        let (auth, form) = try await requireAdmin(request, context)
        let id = try context.parameters.require("id")
        guard id != auth.user.id else { throw HTTPError(.badRequest, message: "Use another admin account for that.") }
        do {
            switch try context.parameters.require("action") {
            case "promote": try await store.setAdmin(true, userID: id)
            case "demote": try await store.setAdmin(false, userID: id)
            case "delete":
                // Two steps: the first press shows a confirmation page.
                if form["confirm"] != "yes" {
                    let user = try await store.user(id: id)
                    return try HTMLPage(
                        html: Layout.page(
                            "Delete \(user?.username ?? "account")?", user: auth.user, csrf: Self.csrf(for: request),
                            """
                            <p>This deletes the account and all of its tasks on the server. Its devices keep their local copy.</p>
                            <form method="post" action="/admin/users/\(esc(id))/delete">\(Layout.csrfField(Self.csrf(for: request)))
                            <input type="hidden" name="confirm" value="yes"><div class="actions" style="gap:16px">
                            <a href="/admin">Cancel</a><button style="background:var(--danger)">Delete account</button></div></form>
                            """)
                    ).response(from: request, context: context)
                }
                try await store.deleteUser(id: id)
            default: throw HTTPError(.notFound)
            }
        } catch let error as StoreError {
            return Response.redirect(to: "/admin?notice=\(Self.query(error.description))")
        }
        return Response.redirect(to: "/admin?notice=Done.")
    }
}

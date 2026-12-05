# Self-hosting Dayline Server

Dayline syncs through iCloud by default. If you'd rather keep your tasks on a server you run, Dayline Server is a
single container that holds each account's data and syncs the apps (PROJECT.md D46, §9). It can also give AI
assistants access to your tasks over MCP, if you turn that on.

- **Accounts are private.** Several people can have accounts on one server, but nobody can see anyone else's tasks.
- **Calendars stay on your devices.** The server never sees your calendars.
- **One file.** Everything lives in a SQLite file, `dayline.sqlite`, in the data volume.

## Run it

```bash
docker compose up -d        # from the repository root
docker compose logs dayline # shows a one-time link that creates the administrator
```

Open that link within 24 hours and choose the administrator's username and password. If you'd rather set them up
front, set `DAYLINE_ADMIN_USERNAME` and `DAYLINE_ADMIN_PASSWORD` before the first start (they're only used while
there are no accounts).

Without Compose:

```bash
docker build -f Server/Dockerfile -t dayline-server .
docker run -d --name dayline -p 8080:8080 -v dayline-data:/data \
  -e DAYLINE_PUBLIC_URL=https://dayline.example.com dayline-server
```

### Put it behind HTTPS

The apps only sign in over HTTPS (plain HTTP works only for addresses on your own network, such as `localhost`,
`.local` names and private IP addresses), so put the server behind a reverse proxy that handles TLS. With
[Caddy](https://caddyserver.com):

```
dayline.example.com {
    reverse_proxy localhost:8080
}
```

Set `DAYLINE_PUBLIC_URL` to that address so invite links point at it.

## Settings

| Variable | Default | |
|---|---|---|
| `DAYLINE_PUBLIC_URL` | (from the request) | The address people use, for invite links and the MCP address |
| `DAYLINE_DATA_DIR` | `/data` | Where `dayline.sqlite` lives |
| `DAYLINE_PORT` / `DAYLINE_HOST` | `8080` / `0.0.0.0` | Where it listens |
| `DAYLINE_SECURE_COOKIES` | `true` | Set `false` only to try the web pages over plain HTTP on localhost |
| `DAYLINE_ADMIN_USERNAME` / `DAYLINE_ADMIN_PASSWORD` | | The first administrator (first start only) |
| `LOG_LEVEL` | `info` | `debug` logs every request |

## Use it

- **Add people:** Administration → Create invite link, and send them the link. Each link works once, for 7 days.
- **Connect the apps:** in Dayline, Settings → Sync & Privacy → Sync With → Dayline Server, then reopen Dayline and
  sign in with the server's address, or paste an invite link there to create the account. Each device syncs when it
  opens or comes to the front, a few seconds after a change, and every few minutes while it's open.
- **Devices:** the Account page lists signed-in devices and browsers; revoke one to sign it out.
- **Assistants (MCP):** an administrator turns on assistant access (Administration → Server). Then each person can
  create a token on their Account page, read-only or allowed to change tasks, and give it with the MCP address
  (`<public URL>/mcp`) to their assistant.

## Back up

Back up the data volume. For a consistent copy while the server runs, use SQLite's backup command:

```bash
docker compose exec dayline sh -c 'sqlite3 /data/dayline.sqlite ".backup /data/backup.sqlite"'
```

(The image doesn't include the `sqlite3` tool; copying the volume while the container is stopped works too.) Each
person can also export their own tasks from the app (Settings → Data → Export).

## What's stored

Per account: every change the account's devices have synced (the operation log), plus the account's username, its
bcrypt-hashed password and hashes of its tokens. Changes are kept, not compacted, so the file grows slowly over
time. Deleting an account deletes all of it.

## Develop

```bash
swift test --package-path Server
docker build -f Server/Dockerfile --target test .   # the same tests on Linux
DAYLINE_DATA_DIR=/tmp/dayline DAYLINE_SECURE_COOKIES=false swift run --package-path Server dayline-server
```

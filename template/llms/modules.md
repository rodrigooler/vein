# Ready parts

What most products need, written once. One line in any of your files switches parts on; a part brings those it uses. Without the line your app has none of their code.

```blood
namespace app
//@use kit
```

- Their code lands in `gen/use_<part>.blood`: read it for the signatures, never edit it.
- What a part marks `//@default` is yours to replace: define the same name in your own file, and vein leaves its own out. Any other name of a part is taken.
- Their tables are migrations that run before yours, and `Fresh` empties them. `//@use kit (tables: mine)` leaves the migrations out, for a database that already has the tables.

## kit

JSON answers, checked bodies, rate limits, calls to other servers.

```blood
//@public POST /v1/hello
fn hello(req: http.Request) -> http.Response needs { Limits, std.sys.Clock, std.sys.Env } fails { Stop } {
    at_most("hello:${client_ip(req)}", 20, 60000)?                       // the 21st in a minute: 429 and Retry-After
    let body = json_object(req, "invalid_request")?                      // 400 when it is no JSON object
    let name = bounded_text(body, "name", 80) ?? fail wrong("name_required")
    reply(200, obj([("hello", text(name))]))
}
```

| | |
|---|---|
| Refuse | `fail Stop { status: 409, code: "taken" }`, or `bad_request()` 400, `wrong(code)` 400, `forbidden()` 403, `conflict(code)` 409, `broken_db()` 500. The body is `{"error": code}`; replace `failure(status, code)` for another form |
| Database | `stored(try sql"...".exec())?`: a failed statement is a 500 that says nothing about it |
| Write JSON | `obj([("id", text(id)), ("n", int(1)), ("on", yes_no(true)), ("note", maybe(note))])`, `json_list(values)`, `text_list(strs)`, then `reply(200, value)` |
| Read a body | `need_json_type(req)?`, `json_object(req, code)?`, then `read_str`, `bounded_text(body, key, max)`, `int_up_to(body, key, max)`, `list_of`, `value_of`, `keys_of`; `is_email(s)` |
| Read a query | `query_value(req, "cursor")`, `page_limit(req, 50, 100)` |
| Limit | `at_most(key, times, window_ms)?`, or `Limits.hit` and `Limits.undo` to give an attempt back. Per process |
| Other servers | needs `Web`: `Web.get(url, headers)` and `Web.post(url, headers, body)`, None when there was no answer. 15 s, https and public addresses only, unless `APP_ENV` is `development` or `test` |
| Client | `client_ip(req)`: the `CLIENT_IP_HEADER` of a proxy listed in `TRUSTED_PROXY_CIDRS`, else the peer, which is 127.0.0.1 while the server listens on loopback. `ip_allowed("10.0.0.0/8 192.168.1.7", ip)` |
| Ids, time, log | `short_id("ord_")`, `new_token("tok_")`, `sha_hex`, `same_secret(a, b)`, `wall_ms()`, `iso_at(ms)`, `iso_of(raw)`, `trimmed_env(name)`, `log_line("info", "paid", request_id, [("id", text(id))])` |

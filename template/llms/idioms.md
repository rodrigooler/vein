# The short way to write it

Read this before you write Blood by hand, and before you port code from another language. A port written line by line came out 14% to 30% longer than the same code written again from its behaviour.

## Porting an app

1. Start with `vein new`, so `AGENTS.md` and `llms/` come with it. Tables that already exist: `@Table(existing: ...)`.
2. Write the tests of what the old app answers, then write each part from those tests and from what it must do. Do not translate function by function.
3. Before a helper of your own, look in [modules.md](modules.md) (ready parts) and `blood/std.md`.

## Instead of this, write this

| Instead of | Write |
|---|---|
| walking a JSON tree node by node | a struct with `@derive(std.Json)`, then `std.json.decode_bytes<T>(body)?` |
| building JSON out of strings | the same struct, then `std.json.encode(value)`; `std.json.object()` when the keys are not known |
| a loop over bytes or characters | a regex (below) |
| an empty `Vec` filled in a loop | a comprehension, `find`, `any`, `retain`, `sort_by_key` |
| get, change, insert on a map of lists | `map.push_entry(key, value)` |
| find an index, then slice twice | `text.split_once("=")?`, then `.before` and `.after` |
| your own percent encoding | `std.url.encode_component(mut out, text)`: it appends to `out` |
| copying a struct to change two fields | `Point { x, ..old.clone() }` |
| a struct only to return two values | a tuple |
| `if a == "x" \|\| a == "y"` | `match a { "x" \| "y" => .., _ => .. }` |
| `scope`, `fork`, `join` for CPU work over a list | `std.tasks.par_map_dynamic(items, chunk_len, f)`: `f` cannot fail, the caller needs `std.tasks.Tasks`, not for rules |

A regex needs its package (`blood pkg add regex`) and is compiled once, in a `const`:

```
const TAG: Result<regex.PcreMatcher, regex.Refused> = try regex.compile_pcre("<[^>]+>")
// in the function: let .Ok(tag) = TAG else { ... }; tag.is_match(text)
```

A derived `Vec<T>` fails whole on one bad item: decode dirty input of others item by item.
A `std.Json` written by hand (`impl`) needs `to_json`, `from_json`, `from_json_at` and `absent`, even on a type you only read: derive it.

```blood offers/rules.blood
namespace app

@derive(std.Json) @std.Json(rename_all: "camelCase")
pub struct Offer {
    seller_id: str = "",
    price_cents: i64 = 0,
    @std.Json(omit_empty) sizes: Vec<str> = [],
}

/// The sellers within the budget, from what another service sent.
pub fn cheap_sellers(body: [u8], max_cents: i64) -> Vec<str> fails { std.json.Bad } {
    let offers = std.json.decode_bytes<Vec<Offer>>(body)?
    [o.seller_id.clone() for o in offers if o.price_cents <= max_cents]
}
```

```blood offers/offers_tests.blood
namespace app

test "only the offers within the budget" {
    let body = "[{\"sellerId\":\"a\",\"priceCents\":100},{\"sellerId\":\"b\",\"priceCents\":101}]"
    assert cheap_sellers(body, 100)? == ["a"]
}
```

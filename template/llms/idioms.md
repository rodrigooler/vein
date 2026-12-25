# The short way to write it

Read this before you write Blood by hand, and before you port code from another language. A port written line by line came out about a fifth longer than the same code written from its behaviour.

## Porting an app

1. Start with `vein new`, so `AGENTS.md` and `llms/` come with it. Tables that already exist: `@Table(existing: ...)`.
2. Write the tests of what the old app answers, then write each part from those tests and from what it must do. Do not translate function by function.
3. Before a helper of your own, look in [modules.md](modules.md) (ready parts) and `blood/std.md`.

## Instead of this, write this

| Instead of | Write |
|---|---|
| walking a JSON tree node by node | a struct with `@derive(std.Json)`, then `std.json.decode_bytes<T>(body)` |
| building JSON out of strings | the same struct, then `std.json.encode(value)`; `std.json.object()` when the keys are not known |
| a loop over bytes or characters | a `const` regex |
| an empty `Vec` filled in a loop | a comprehension, `find`, `any`, `retain`, `sort_by_key` |
| `scope`, `fork`, `join` over a list | `std.tasks.par_map_dynamic(items, size, f)` |
| get, change, insert on a map of lists | `map.push_entry(key, value)` |
| find an index, then slice twice | `text.split_once("=")`, then `.before` and `.after` |
| your own percent encoding | `std.url.encode_component` |
| copying a struct to change two fields | `Point { x, ..old }` |
| a struct only to return two values | a tuple |
| `if a == "x" \|\| a == "y"` | `match a { "x" \| "y" => .., _ => .. }` |

A derived `Vec<T>` fails whole on one bad item: decode dirty input of others item by item.
`std.Json` needs its four functions even on a type you only read.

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
    let body = "[{\"sellerId\":\"a\",\"priceCents\":90},{\"sellerId\":\"b\",\"priceCents\":200}]"
    assert cheap_sellers(std.bytes.of_str(body).view_of(), 100)?.len() == 1
}
```

// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
pub(all) enum Action {
  Insert(String, Json)
  Update(String, Json)
  Upsert(String, Json)
  Delete(String)
}

///|
pub(all) enum Transform {
  // Compatibility constructor. Prefer Redaction for new callers.
  Redact(Array[String], body~ : Bool)
  Redaction(
    keys~ : Array[String],
    allowlist~ : Array[String]?,
    remove~ : Bool,
    body~ : Bool,
  )
  Attributes(Array[Action])
  Resource(Array[Action])
  // Compatibility constructor. This drops records, not attribute fields.
  DropAttribute(String, Json)
  DropRecordIfAttributeEquals(String, Json)
  DropMatching(Filter)
}

///|
fn actions(attrs : Json, rules : Array[Action]) -> Json {
  let fields : Map[String, Json] = Map([])
  if attrs is Array(a) {
    for item in a {
      if item is Object(m) &&
        m.get("key") is Some(String(k)) &&
        m.get("value") is Some(v) {
        fields[k] = v
      }
    }
  }
  for action in rules {
    match action {
      Insert(k, v) => if !fields.contains(k) { fields[k] = v }
      Update(k, v) => if fields.contains(k) { fields[k] = v }
      Upsert(k, v) => fields[k] = v
      Delete(k) => fields.remove(k)
    }
  }
  Json::array(
    fields
    .iter()
    .map(kv => ({ "key": Json::string(kv.0), "value": kv.1 } : Json))
    .collect(),
  )
}

///|
fn matches(attrs : Json, key : String, expected : Json) -> Bool {
  match attrs {
    Array(a) =>
      a.any(v => {
        match v {
          Object(m) =>
            m.get("key") == Some(Json::string(key)) &&
            m.get("value") == Some(expected)
          _ => false
        }
      })
    _ => false
  }
}

///|
fn walk(
  j : Json,
  transform : Transform,
  record : Bool,
  resource : Bool,
) -> Json {
  match j {
    Object(m) => {
      let out : Map[String, Json] = Map([])
      for k, v in m {
        out[k] = match v {
          Array(a) => {
            let records = k == "logRecords" || k == "spans" || k == "dataPoints"
            let a = a.filter(v => {
              !(records &&
              transform is DropRecordIfAttributeEquals(key, expected) &&
              v is Object(fields) &&
              matches(
                fields.get("attributes").unwrap_or(Json::array([])),
                key,
                expected,
              ))
            })
            Json::array(a.map(v => walk(v, transform, records, false)))
          }
          _ => walk(v, transform, false, k == "resource")
        }
      }
      match transform {
        Attributes(a) =>
          if record {
            out["attributes"] = actions(
              m.get("attributes").unwrap_or(Json::array([])),
              a,
            )
          }
        Resource(a) => {
          if resource {
            out["attributes"] = actions(
              m.get("attributes").unwrap_or(Json::array([])),
              a,
            )
          }
          if m.contains("scopeLogs") ||
            m.contains("scopeSpans") ||
            m.contains("scopeMetrics") {
            if !m.contains("resource") {
              out["resource"] = { "attributes": actions(Json::array([]), a) }
            }
          }
        }
        _ => ()
      }
      Json::object(out)
    }
    _ => j
  }
}

///|
pub fn Transform::process(
  self : Transform,
  input : @data.Envelope,
) -> @data.Envelope raise {
  let self = match self {
    Redact(keys, body~) => Redaction(keys~, allowlist=None, remove=false, body~)
    DropAttribute(key, expected) => DropRecordIfAttributeEquals(key, expected)
    transform => transform
  }
  if self is DropMatching(filter) {
    return filter.process(input)
  }
  if self is Redaction(keys~, allowlist~, remove~, body~) {
    return @data.from_json(
      input.signal(),
      redact(input.to_json(), keys, body, allowlist~, remove~),
    )
  }
  @data.from_json(input.signal(), walk(input.to_json(), self, false, false))
}

///|
fn redact(
  j : Json,
  keys : Array[String],
  body : Bool,
  allowlist~ : Array[String]? = None,
  remove~ : Bool = false,
) -> Json {
  match j {
    Object(m) => {
      let out : Map[String, Json] = Map([])
      let sensitive = m.get("key") is Some(String(k)) &&
        keys.any(key => key.to_lower() == k.to_lower())
      for k, v in m {
        out[k] = if (k == "value" && sensitive) || (k == "body" && body) {
          { "stringValue": "[REDACTED]" }
        } else {
          redact(v, keys, body, allowlist~, remove~)
        }
      }
      Json::object(out)
    }
    Array(a) =>
      Json::array(
        a
        .filter(v => {
          if v is Object(m) && m.get("key") is Some(String(k)) {
            if allowlist is Some(allowed) &&
              !allowed.any(name => name.to_lower() == k.to_lower()) {
              return false
            }
            if remove && keys.any(name => name.to_lower() == k.to_lower()) {
              return false
            }
          }
          true
        })
        .map(v => redact(v, keys, body, allowlist~, remove~)),
      )
    _ => j
  }
}

///|
pub impl @component.Processor for Transform with fn process(self, input) {
  self.process(input)
}

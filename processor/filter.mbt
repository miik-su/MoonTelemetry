// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
priv enum Rule {
  All(Array[Rule])
  Any(Array[Rule])
  Not(Rule)
  Exists(String, Bool)
  Equal(String, Json, Bool)
  Prefix(String, String, Bool)
  Severity(String, Int32)
}

///|
/// Bounded exclusion predicate; matching records/data points are removed.
pub struct Filter {
  priv rule : Rule
}

///|
fn filter_value(value : Json) -> Json raise {
  guard value is Object(fields) &&
    fields.length() == 1 &&
    fields
    .keys()
    .all(k => {
      [
        "stringValue", "boolValue", "intValue", "doubleValue", "bytesValue", "arrayValue",
        "kvlistValue",
      ].contains(k)
    }) else {
    raise @component.Configuration("filter equals requires one typed AnyValue")
  }
  let envelope = @data.from_json(Logs, {
    "resourceLogs": [
      { "resource": { "attributes": [{ "key": "operand", "value": value }] } },
    ],
  })
  guard envelope.to_json() is Object(root) &&
    root.get("resourceLogs") is Some(Array(groups)) &&
    groups[0] is Object(group) &&
    group.get("resource") is Some(Object(resource)) &&
    resource.get("attributes") is Some(Array(attrs)) &&
    attrs[0] is Object(attr) &&
    attr.get("value") is Some(normalized) else {
    raise @component.Configuration("invalid filter AnyValue")
  }
  normalized
}

///|
pub fn checked_legacy_filter(key : String, value : Json) -> Transform raise {
  DropRecordIfAttributeEquals(key, filter_value(value))
}

///|
fn Rule::requires_logs(self : Rule) -> Bool {
  match self {
    Severity(_, _) => true
    All(rules) | Any(rules) => rules.any(rule => rule.requires_logs())
    Not(rule) => rule.requires_logs()
    _ => false
  }
}

///|
pub fn Filter::supports(self : Filter, signal : @data.Signal) -> Bool {
  signal == Logs || !self.rule.requires_logs()
}

///|
fn parse_rule(value : Json, depth : Int32, nodes : Array[Int32]) -> Rule raise {
  guard depth <= 8 && nodes[0] < 64 else {
    raise @component.Configuration("filter exceeds depth 8 or 64 nodes")
  }
  nodes[0] += 1
  guard value is Object(fields) else {
    raise @component.Configuration("filter condition must be an object")
  }
  for group in ["all", "any", "not"] {
    if fields.get(group) is Some(child) {
      guard fields.length() == 1 else {
        raise @component.Configuration(
          "filter group must not mix condition fields",
        )
      }
      if group == "not" {
        return Not(parse_rule(child, depth + 1, nodes))
      }
      guard child is Array(children) &&
        !children.is_empty() &&
        children.length() <= 16 else {
        raise @component.Configuration("filter group requires 1..16 conditions")
      }
      let rules = children.map(v => parse_rule(v, depth + 1, nodes))
      return if group == "all" { All(rules) } else { Any(rules) }
    }
  }
  guard fields
    .keys()
    .all(k => {
      ["attribute", "resource_attribute", "field", "operator", "value"].contains(
        k,
      )
    }) else {
    raise @component.Configuration("unknown filter condition field")
  }
  let selectors = ["attribute", "resource_attribute", "field"].filter(k => {
    fields.contains(k)
  })
  guard selectors.length() == 1 &&
    fields.get(selectors[0]) is Some(String(key)) &&
    !key.is_empty() &&
    key.length() <= 256 &&
    fields.get("operator") is Some(String(op)) else {
    raise @component.Configuration(
      "filter requires one bounded selector and operator",
    )
  }
  if selectors[0] == "field" {
    guard key == "severityNumber" &&
      ["gte", "lte", "equals"].contains(op) &&
      fields.get("value") is Some(Number(n, ..)) &&
      n >= 0 &&
      n <= 24 &&
      n.to_int().to_double() == n else {
      raise @component.Configuration(
        "severity filter requires equals/gte/lte and integer 0..24",
      )
    }
    return Severity(op, n.to_int())
  }
  let resource = selectors[0] == "resource_attribute"
  match op {
    "exists" => {
      guard !fields.contains("value") else {
        raise @component.Configuration("exists filter does not take a value")
      }
      Exists(key, resource)
    }
    "equals" => {
      guard fields.get("value") is Some(v) else {
        raise @component.Configuration("filter value required")
      }
      Equal(key, filter_value(v), resource)
    }
    "prefix" => {
      guard fields.get("value") is Some(String(prefix)) &&
        !prefix.is_empty() &&
        prefix.length() <= 1024 else {
        raise @component.Configuration(
          "filter prefix requires 1..1024 characters",
        )
      }
      Prefix(key, prefix, resource)
    }
    _ => raise @component.Configuration("unsupported filter operator")
  }
}

///|
pub fn Filter::parse(value : Json) -> Filter raise {
  { rule: parse_rule(value, 1, [0]), }
}

///|
fn record_attrs(record : Json) -> Json {
  match record {
    Object(fields) => fields.get("attributes").unwrap_or(Json::array([]))
    _ => Json::array([])
  }
}

///|
fn attr_match(attrs : Json, key : String, accepts : (Json) -> Bool) -> Bool {
  match attrs {
    Array(values) =>
      values.any(v => {
        v is Object(fields) &&
        fields.get("key") == Some(Json::string(key)) &&
        fields.get("value") is Some(value) &&
        accepts(value)
      })
    _ => false
  }
}

///|
fn Rule::matches(
  self : Rule,
  record : Json,
  resource : Json,
  signal : @data.Signal,
) -> Bool {
  match self {
    All(rules) => rules.all(r => r.matches(record, resource, signal))
    Any(rules) => rules.any(r => r.matches(record, resource, signal))
    Not(rule) => !rule.matches(record, resource, signal)
    Exists(key, from_resource) =>
      attr_match(
        if from_resource {
          resource
        } else {
          record_attrs(record)
        },
        key,
        _ => true,
      )
    Equal(key, expected, from_resource) =>
      attr_match(
        if from_resource {
          resource
        } else {
          record_attrs(record)
        },
        key,
        v => v == expected,
      )
    Prefix(key, prefix, from_resource) =>
      attr_match(
        if from_resource {
          resource
        } else {
          record_attrs(record)
        },
        key,
        v => {
          v is Object(fields) &&
          fields.get("stringValue") is Some(String(text)) &&
          text.has_prefix(prefix)
        },
      )
    Severity(op, expected) => {
      guard signal == Logs && record is Object(fields) else { return false }
      let severity = match fields.get("severityNumber") {
        Some(Number(n, ..)) => n.to_int()
        _ => 0
      }
      match op {
        "gte" => severity >= expected
        "lte" => severity <= expected
        _ => severity == expected
      }
    }
  }
}

///|
fn filter_walk(
  value : Json,
  keep : (Json, Json, @data.Signal) -> Bool,
  inherited : Json,
  signal : @data.Signal,
  prune_empty : Bool,
) -> Json {
  match value {
    Object(fields) => {
      let resource = match fields.get("resource") {
        Some(Object(r)) => r.get("attributes").unwrap_or(Json::array([]))
        _ => inherited
      }
      let out : Map[String, Json] = Map([])
      for key, value in fields {
        out[key] = if ["logRecords", "spans", "dataPoints"].contains(key) &&
          value is Array(records) {
          Json::array(records.filter(v => keep(v, resource, signal)))
        } else {
          let selected = filter_walk(value, keep, resource, signal, prune_empty)
          if prune_empty && selected is Array(groups) {
            let children = match key {
              "resourceLogs" => "scopeLogs"
              "resourceSpans" => "scopeSpans"
              "resourceMetrics" => "scopeMetrics"
              "scopeLogs" => "logRecords"
              "scopeSpans" => "spans"
              "scopeMetrics" => "metrics"
              _ => ""
            }
            if !children.is_empty() {
              Json::array(groups.filter(group => has_children(group, children)))
            } else if key == "metrics" {
              Json::array(
                groups.filter(metric => {
                  metric is Object(metric) &&
                  [
                    "gauge", "sum", "histogram", "exponentialHistogram", "summary",
                  ].any(kind => {
                    metric.get(kind) is Some(data) &&
                    has_children(data, "dataPoints")
                  })
                }),
              )
            } else {
              selected
            }
          } else {
            selected
          }
        }
      }
      Json::object(out)
    }
    Array(values) =>
      Json::array(
        values.map(v => filter_walk(v, keep, inherited, signal, prune_empty)),
      )
    _ => value
  }
}

///|
fn has_children(value : Json, key : String) -> Bool {
  value is Object(fields) &&
  fields.get(key) is Some(Array(children)) &&
  !children.is_empty()
}

///|
pub fn Filter::process(
  self : Filter,
  input : @data.Envelope,
) -> @data.Envelope raise {
  @data.from_json(
    input.signal(),
    filter_walk(
      input.to_json(),
      (record, resource, signal) => !self.rule.matches(record, resource, signal),
      Json::array([]),
      input.signal(),
      false,
    ),
  )
}

///|
/// Select records matching any rule. If fallback_unless is supplied, also keep
/// records that match none of those rules. Keeps metadata only for selected groups.
pub fn select_records(
  signal : @data.Signal,
  payload : Json,
  matches : Array[Filter],
  fallback_unless? : Array[Filter],
) -> @data.Envelope raise {
  @data.from_json(
    signal,
    filter_walk(
      payload,
      (record, resource, signal) => {
        matches.any(f => f.rule.matches(record, resource, signal)) ||
        (
          fallback_unless is Some(rules) &&
          !rules.any(f => f.rule.matches(record, resource, signal))
        )
      },
      Json::array([]),
      signal,
      true,
    ),
  )
}

///|
pub struct RoutingCounts {
  matched : Int64
  selected_copies : Int64
  fallback : Int64
  duplicates : Int64
  failed_outputs : Int64
  failed_copies : Int64
}

///|
/// Each target contains its rules and a fallback flag. Evaluate each rule
/// once per record. Send one selected envelope per nonempty target, isolating
/// callback errors and counting the affected copies.
///
/// ```mbt check
/// test {
///   let input = @data.from_json(Logs, {})
///   let counts = @processor.route_records(input, [([], true)], (_, _) => ())
///   assert_eq(counts.matched, 0L)
/// }
/// ```
pub fn route_records(
  input : @data.Envelope,
  targets : Array[(Array[Filter], Bool)],
  send : (Int32, @data.Envelope) -> Unit raise,
) -> RoutingCounts raise {
  guard targets.length() <= 16 && targets.any(t => t.1) else {
    raise @component.Configuration(
      "routing requires 1-16 targets and a fallback",
    )
  }
  let payload = input.to_json()
  let masks : Array[Int32] = []
  let sizes = Array::make(targets.length(), 0L)
  let mut matched = 0L
  let mut selected_copies = 0L
  let mut fallback = 0L
  let mut duplicates = 0L
  let mut failed_outputs = 0L
  let mut failed_copies = 0L
  let mut defaults = 0
  for i, t in targets {
    if t.1 {
      defaults = defaults | (1 << i)
    }
  }
  // Traverse the same immutable payload in the same order for every target.
  // Keep only a bit mask per record, never all output envelopes at once.
  for i in 0..<targets.length() {
    if i > 0 && sizes[i] == 0L {
      continue
    }
    let mut cursor = 0
    let selected = filter_walk(
      payload,
      (record, resource, signal) => {
        if i == 0 {
          let mut mask = 0
          for j, target in targets {
            let bit = 1 << j
            for f in target.0 {
              if f.rule.matches(record, resource, signal) {
                if (mask & bit) != 0 {
                  duplicates += 1L
                }
                mask = mask | bit
              }
            }
          }
          if mask == 0 {
            fallback += 1L
            mask = defaults
          } else {
            matched += 1L
          }
          masks.push(mask)
          for j in 0..<sizes.length() {
            if (mask & (1 << j)) != 0 {
              sizes[j] += 1L
              selected_copies += 1L
            }
          }
        }
        let keep = (masks[cursor] & (1 << i)) != 0
        cursor += 1
        keep
      },
      Json::array([]),
      input.signal(),
      true,
    )
    if sizes[i] > 0L {
      send(i, @data.from_json(input.signal(), selected)) catch {
        _ => {
          failed_outputs += 1L
          failed_copies += sizes[i]
        }
      }
    }
  }
  {
    matched,
    fallback,
    selected_copies,
    duplicates,
    failed_outputs,
    failed_copies,
  }
}

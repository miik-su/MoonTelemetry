// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
let months : ReadOnlyArray[String] = [
  "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
]

///|
let weekdays : ReadOnlyArray[String] = [
  "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat",
]

///|
let weekdays_long : ReadOnlyArray[String] = [
  "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
]

///|
let month_lengths : ReadOnlyArray[Int32] = [
  31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31,
]

///|
fn days_in_month(year : Int32, month : Int32) -> Int32 {
  if month == 1 && year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) {
    29
  } else {
    month_lengths[month]
  }
}

///|
fn first_day(year : Int32) -> Int32 {
  let previous = year - 1
  let since_epoch_leap_days = previous / 4 -
    previous / 100 +
    previous / 400 -
    (1969 / 4 - 1969 / 100 + 1969 / 400)
  (year - 1970) * 365 + since_epoch_leap_days
}

///|
fn calendar(days : Int32) -> (Int32, Int32, Int32) {
  let mut year = 1970 + days / 366
  while days >= first_day(year + 1) {
    year += 1
  }
  let mut day = days - first_day(year)
  let mut month = 0
  while day >= days_in_month(year, month) {
    day -= days_in_month(year, month)
    month += 1
  }
  (year, month, day + 1)
}

///|
fn decimal(value : StringView, digits : Int32) -> Int32? {
  guard value.length() == digits else { return None }
  let mut result = 0
  for c in value {
    guard c >= '0' && c <= '9' else { return None }
    result = result * 10 + c.to_int() - 48
  }
  Some(result)
}

///|
fn date_ms(
  year : Int32,
  month : Int32,
  day : Int32,
  clock : StringView,
) -> Int64? {
  guard day >= 1 &&
    day <= days_in_month(year, month) &&
    clock.split(":").collect() is [hh, mm, ss] &&
    decimal(hh, 2) is Some(hour) &&
    hour <= 23 &&
    decimal(mm, 2) is Some(minute) &&
    minute <= 59 &&
    decimal(ss, 2) is Some(second) &&
    second <= 60 else {
    return None
  }
  let mut days = first_day(year) + day - 1
  for i in 0..<month {
    days += days_in_month(year, i)
  }
  Some(
    days.to_int64() * 86400000L +
    (hour * 3600 + minute * 60 + second).to_int64() * 1000L,
  )
}

///|
/// Parse the three HTTP-date representations to Unix milliseconds.
pub fn parse(value : String, now_ms~ : Int64) -> Int64? {
  let parts = value.trim().split(" ").filter(part => !part.is_empty()).collect()
  let (year, month, day, clock, obsolete) = match parts {
    [weekday, day, month, year, clock, "GMT"] if weekday.has_suffix(",") &&
      weekdays.contains(weekday[:weekday.length() - 1].to_owned()) =>
      (decimal(year, 4), month, decimal(day, 2), clock, false)
    [weekday, date, clock, "GMT"] if weekday.has_suffix(",") &&
      weekdays_long.contains(weekday[:weekday.length() - 1].to_owned()) =>
      match date.split("-").collect() {
        [day, month, year] =>
          (decimal(year, 2), month, decimal(day, 2), clock, true)
        _ => return None
      }
    [weekday, month, day, clock, year] if weekdays.contains(weekday.to_owned()) =>
      (decimal(year, 4), month, decimal(day, day.length().min(2)), clock, false)
    _ => return None
  }
  guard year is Some(year) &&
    day is Some(day) &&
    months.search(month.to_owned()) is Some(month) else {
    return None
  }
  if !obsolete {
    return date_ms(year, month, day, clock)
  }
  let (this_year, this_month, this_day) = calendar(
    (now_ms.max(0L) / 86400000L).to_int(),
  )
  let limit_year = this_year + 50
  let candidate = limit_year / 100 * 100 + year
  let limit_day = this_day.min(days_in_month(limit_year, this_month))
  let mut limit = first_day(limit_year) + limit_day - 1
  for i in 0..<this_month {
    limit += days_in_month(limit_year, i)
  }
  let limit_ms = limit.to_int64() * 86400000L + now_ms.max(0L) % 86400000L
  let candidate_year = if candidate > limit_year ||
    (
      candidate == limit_year &&
      date_ms(candidate, month, day, clock).unwrap_or(0L) > limit_ms
    ) {
    candidate - 100
  } else {
    candidate
  }
  date_ms(candidate_year, month, day, clock)
}

///|
fn two_digits(number : Int32) -> String {
  if number < 10 {
    "0" + number.to_string()
  } else {
    number.to_string()
  }
}

///|
/// Format a Unix millisecond timestamp as IMF-fixdate.
pub fn format(timestamp : Int64) -> String {
  let seconds = timestamp.max(0L) / 1000L
  let days = (seconds / 86400L).to_int()
  let (year, month, day) = calendar(days)
  let weekday = weekdays[(days + 4) % 7]
  let hour = two_digits((seconds / 3600L % 24L).to_int())
  let minute = two_digits((seconds / 60L % 60L).to_int())
  let second = two_digits((seconds % 60L).to_int())
  "\{weekday}, \{two_digits(day)} \{months[month]} \{year} \{hour}:\{minute}:\{second} GMT"
}

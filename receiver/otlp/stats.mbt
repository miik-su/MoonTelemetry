// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
pub struct ReceiverStats {
  mut requests : Int64
  mut successes : Int64
  mut rejected : Int64
  mut timeouts : Int64
  mut connections : Int32
  mut last_status : Int32
  mut health_requests : Int64
  mut health_successes : Int64
  mut last_denial_log : Int64?
}

///|
priv struct RequestAttempt {
  stats : ReceiverStats
  mut counted : Bool
  mut finished : Bool
}

///|
fn RequestAttempt::count(self : RequestAttempt) -> Unit {
  if !self.counted {
    self.counted = true
    self.stats.requests += 1L
  }
}

///|
fn RequestAttempt::finish(self : RequestAttempt, status : Int32) -> Unit {
  if self.finished {
    return
  }
  self.count()
  self.finished = true
  if status == 200 {
    self.stats.successes += 1L
  } else {
    self.stats.rejected += 1L
    self.stats.last_status = status
    if status == 408 {
      self.stats.timeouts += 1L
    }
  }
}

///|
pub fn ReceiverStats::new() -> ReceiverStats {
  {
    requests: 0L,
    successes: 0L,
    rejected: 0L,
    timeouts: 0L,
    connections: 0,
    last_status: 0,
    health_requests: 0L,
    health_successes: 0L,
    last_denial_log: None,
  }
}

///|
pub fn ReceiverStats::to_json(self : ReceiverStats) -> Json {
  {
    "requests": Json::string(self.requests.to_string()),
    "successfulRequests": Json::string(self.successes.to_string()),
    "rejectedRequests": Json::string(self.rejected.to_string()),
    "timeouts": Json::string(self.timeouts.to_string()),
    "activeConnections": Json::number(self.connections.to_double()),
    "lastRejectedStatus": Json::number(self.last_status.to_double()),
    "healthRequests": Json::string(self.health_requests.to_string()),
    "healthSuccessfulRequests": Json::string(self.health_successes.to_string()),
  }
}

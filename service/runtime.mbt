// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
struct Route {
  spec : @config.PipelineSpec
  input : @pipeline.Queue
  outputs : Array[(@pipeline.Queue, @exporter.Destination)]
  shutdown_inflight : Array[Int64]
  batch : @processor.Batch?
  selectors : Array[(Array[@processor.Filter], Bool)]?
  mut matched : Int64
  mut selected : Int64
  mut deselected : Int64
  mut fallback : Int64
  mut duplicates : Int64
  mut routing_failed_copies : Int64
  strict : Bool
  mut held_slots : Int32
  mut held_bytes : Int32
  // Batch reservations are a subset of held slots and bytes.
  mut batch_slots : Int32
  mut batch_bytes : Int32
  mut complete : Bool
  mut filtered : Int64
  mut routing_failures : Int64
  mut dropped : Int64
  mut processed : Int64
  mut shutdown_lost : Int64
  mut last_failure_component : String
  mut last_failure_class : String
  mut last_failure_ms : Int64
}

///|
pub struct Runtime {
  receiver_stats : Map[String, @otlp.ReceiverStats]
  budget : @component.MemoryBudget
  requests : @component.MemoryBudget
  workspace : Int64
  config : @config.Config
  routes : Array[Route]
  lifecycle : @component.Lifecycle
  mut draining : Bool
  destinations : Array[@exporter.Destination]
  priv self_metrics : SelfMetrics?
}

///|
pub fn Runtime::new(config : @config.Config) -> Runtime raise {
  let budget = @component.MemoryBudget::new(
    config.memory_budget_bytes.to_int64(),
  )
  let requests = @component.MemoryBudget::new(
    config.request_memory_budget_bytes.to_int64(),
  )
  let mut workspace = 0L
  let destinations = Map([])
  for id, spec in config.exporters {
    let policy = config.export_policies.get(id)
    let ca_file = match policy {
      Some(p) => p.ca_file
      None => None
    }
    destinations[id] = @exporter.Destination::new(
      spec,
      ca_file?,
      max_response_bytes=config.response_limits.get(id).unwrap_or(4194304),
      budget~,
      id~,
      total_timeout_ms=policy.map(p => p.total_timeout_ms).unwrap_or(30000),
      max_retry_delay_ms=policy.map(p => p.max_retry_delay_ms).unwrap_or(10000),
    )
  }
  let routes = []
  let receiver_stats = config.receivers.map((_, _) => @otlp.ReceiverStats::new())
  for spec in config.pipelines {
    workspace += config.queue_bytes.to_int64() * 3L
    let selectors = spec.routing.map(routing => {
      spec.exporters.map(id => {
        (
          routing.rules.filter_map(rule => {
            if rule.0 == id {
              Some(rule.1)
            } else {
              None
            }
          }),
          routing.default_exporters.contains(id),
        )
      })
    })
    if selectors is Some(_) {
      workspace += config.queue_bytes.to_int64() * 3L
    }
    let mut batch = None
    for p in spec.processors {
      if p is Batch(size~, timeout_ms~, max_bytes~) {
        workspace += max_bytes.to_int64() * 3L
        guard max_bytes <= config.queue_bytes else {
          raise @component.Configuration(
            "batch max_bytes must not exceed service.queue_bytes",
          )
        }
        batch = Some(
          @processor.Batch::new(spec.signal, size~, timeout_ms~, max_bytes~),
        )
      }
    }
    let outputs = spec.exporters.map(id => {
      (
        @pipeline.Queue::new(
          capacity=config.queue_capacity,
          max_bytes=config.queue_bytes,
          budget~,
        ),
        destinations[id],
      )
    })
    routes.push(Route::{
      spec,
      shutdown_inflight: Array::make(outputs.length(), 0L),
      input: @pipeline.Queue::new(
        capacity=config.queue_capacity,
        max_bytes=config.queue_bytes,
        budget~,
      ),
      outputs,
      batch,
      selectors,
      matched: 0L,
      selected: 0L,
      deselected: 0L,
      fallback: 0L,
      duplicates: 0L,
      routing_failed_copies: 0L,
      strict: config.delivery_policy == "reject_on_overload",
      held_slots: 0,
      held_bytes: 0,
      batch_slots: 0,
      batch_bytes: 0,
      complete: false,
      filtered: 0L,
      routing_failures: 0L,
      dropped: 0L,
      processed: 0L,
      shutdown_lost: 0L,
      last_failure_component: "",
      last_failure_class: "",
      last_failure_ms: 0L,
    })
  }
  if workspace + config.request_memory_budget_bytes.to_int64() >=
    config.memory_budget_bytes.to_int64() {
    raise @component.Configuration(
      "global budget must cover workspaces, request budget and queue headroom",
    )
  }
  {
    budget,
    requests,
    workspace,
    config,
    receiver_stats,
    routes,
    lifecycle: @component.Lifecycle::new(),
    draining: false,
    destinations: destinations.values().collect(),
    self_metrics: config.self_metrics.map(spec => {
      spec,
      destination: destinations[spec.exporter],
      snapshot_failures: 0L,
      last_sampled: 0L,
      final_status: if spec.final_timeout_ms > 0 {
        "pending"
      } else {
        "disabled"
      },
    }),
  }
}

///|
pub fn Runtime::submit(
  self : Runtime,
  receiver : String,
  input : @data.Envelope,
) -> Int32 raise {
  if self.lifecycle.state() != Running {
    raise @component.Stopped
  }
  let routes = self.routes.filter(r => {
    r.spec.signal == input.signal() && r.spec.receivers.contains(receiver)
  })
  if routes.is_empty() {
    raise @component.NotConfigured
  }
  let packet = @pipeline.Packet::new(input)
  // No suspension between preflight, budget charge and input fanout.
  let bytes = packet.body.length()
  if self.config.delivery_policy == "reject_on_overload" {
    let mut charge = 0L
    for r in routes {
      if r.outputs.any(pair => !r.fits(pair.0, bytes)) {
        raise @component.Backpressure(
          "attached output capacity reserved or full",
        )
      }
      charge += bytes.to_int64() * r.outputs.length().to_int64()
    }
    guard self.budget.reserve(charge) else {
      raise @component.Backpressure("output reservation exceeds memory budget")
    }
    errdefer self.budget.release(charge)
    @pipeline.Fanout::new(routes.map(r => r.input)).submit(packet)
    for r in routes {
      r.held_slots += 1
      r.held_bytes += bytes
    }
    return 0
  }
  @pipeline.Fanout::new(routes.map(r => r.input)).submit(packet)
  0
}

///|
pub fn Runtime::health(self : Runtime) -> Json {
  {
    "status": Json::string(
      match self.lifecycle.state() {
        Created => "created"
        Running => "ready"
        Draining => "draining"
        Closed => "closed"
      },
    ),
    "logicalMemoryUsed": Json::string(self.budget.used().to_string()),
    "logicalMemoryLimit": Json::string(
      self.config.memory_budget_bytes.to_string(),
    ),
    "logicalMemoryAvailable": Json::string(self.budget.available().to_string()),
    "requestMemoryLimit": Json::string(
      self.config.request_memory_budget_bytes.to_string(),
    ),
    "requestMemoryAvailable": Json::string(
      self.requests.available().to_string(),
    ),
    "deliveryPolicy": Json::string(self.config.delivery_policy),
    "selfMetrics": match self.self_metrics {
      Some(metrics) =>
        {
          "destination": metrics.destination.stats(),
          "finalStatus": Json::string(metrics.final_status),
          "snapshotFailures": Json::string(
            metrics.snapshot_failures.to_string(),
          ),
        }
      None => Json::null()
    },
    "requestMemoryUsed": Json::string(self.requests.used().to_string()),
    "rssBytes": match @memory.rss_bytes() {
      Some(bytes) => Json::string(bytes.to_string())
      None => Json::null()
    },
    "receivers": Json::object(
      self.receiver_stats.map((_, stats) => stats.to_json()),
    ),
    "pipelines": Json::array(
      self.routes.map(r => {
        (
          {
            "id": Json::string(r.spec.id),
            "input": r.input.stats(),
            "filtered": Json::string(r.filtered.to_string()),
            "routingFailedOutputs": Json::string(r.routing_failures.to_string()),
            "routingMatchedRecords": Json::string(r.matched.to_string()),
            "routingSelectedCopies": Json::string(r.selected.to_string()),
            "routingDeselectedCopies": Json::string(r.deselected.to_string()),
            "routingFallbackRecords": Json::string(r.fallback.to_string()),
            "routingDeduplicatedCopies": Json::string(r.duplicates.to_string()),
            "routingFailedCopies": Json::string(
              r.routing_failed_copies.to_string(),
            ),
            "reservedSlotsPerOutput": Json::number(r.held_slots.to_double()),
            "reservedBytesPerOutput": Json::number(r.held_bytes.to_double()),
            "processorDropped": Json::string(r.dropped.to_string()),
            "processedRecords": Json::string(r.processed.to_string()),
            "processorFailedRecords": Json::string(r.dropped.to_string()),
            "lastFailureComponentId": Json::string(r.last_failure_component),
            "lastErrorClass": Json::string(r.last_failure_class),
            "lastFailureUnixMs": Json::string(r.last_failure_ms.to_string()),
            "shutdownLostRecords": Json::string(r.shutdown_lost.to_string()),
            "outputs": Json::array(
              r.outputs.mapi((i, pair) => {
                let j = pair.0.stats()
                if j is Object(m) {
                  m["shutdownInFlight"] = Json::string(
                    r.shutdown_inflight[i].to_string(),
                  )
                  m["destination"] = pair.1.stats()
                }
                j
              }),
            ),
          } : Json)
      }),
    ),
  }
}

///|
fn Route::fits(self : Route, q : @pipeline.Queue, bytes : Int32) -> Bool {
  q.accepting &&
  self.held_slots + q.length + (if q.inflight is Some(_) { 1 } else { 0 }) <
  q.slots.length() &&
  bytes <= q.max_bytes - q.bytes - self.held_bytes
}

///|
fn Route::release(self : Route, slots : Int32, bytes : Int32) -> Unit {
  if self.strict {
    self.held_slots -= slots
    self.held_bytes -= bytes
    self.input.budget.release(
      bytes.to_int64() * self.outputs.length().to_int64(),
    )
  }
}

///|
fn Route::release_batch(self : Route) -> Unit {
  self.release(self.batch_slots, self.batch_bytes)
  self.batch_slots = 0
  self.batch_bytes = 0
}

///|
fn Route::discard_pending(self : Route) -> Unit {
  self.input.discard_all()
  if self.batch is Some(batch) {
    self.shutdown_lost += batch.discard().to_int64()
  }
  // Subtract batched holds first, then release only the remaining inputs.
  self.release_batch()
  self.release(self.held_slots, self.held_bytes)
}

///|
fn emit(route : Route, packet : @pipeline.Packet) -> Unit {
  for pair in route.outputs {
    route.enqueue_output(pair.0, packet)
  }
}

///|
fn Route::enqueue_output(
  self : Route,
  queue : @pipeline.Queue,
  packet : @pipeline.Packet,
) -> Unit {
  if !self.fits(queue, packet.body.length()) || !queue.push(packet) {
    queue.record_overflow(packet)
  }
}

///|
fn stage(route : Route, input : @data.Envelope) -> Unit raise {
  if input.count() > 0 {
    if route.selectors is Some(selectors) {
      let counts = @processor.route_records(input, selectors, (i, selected) => {
        route.enqueue_output(
          route.outputs[i].0,
          @pipeline.Packet::new(selected),
        )
      })
      route.matched += counts.matched
      route.selected += counts.selected_copies
      route.deselected += (counts.matched + counts.fallback) *
        selectors.length().to_int64() -
        counts.selected_copies
      route.fallback += counts.fallback
      route.duplicates += counts.duplicates
      route.routing_failed_copies += counts.failed_copies
      route.routing_failures += counts.failed_outputs
    } else {
      emit(route, @pipeline.Packet::new(input))
    }
  }
}

///|
async fn process_loop(runtime : Runtime, route : Route) -> Unit {
  for ;; {
    if route.batch is Some(batch) && batch.tick(now=@async.now()) is Some(out) {
      route.release_batch()
      stage(route, out)
      continue
    }
    match route.input.take() {
      Some(packet) => {
        let bytes = packet.body.length()
        if route.spec.processors.is_empty() && route.selectors is None {
          route.release(1, bytes)
          if packet.count() > 0 {
            emit(route, packet)
          }
          route.input.finish()
          route.processed += packet.count().to_int64()
          continue
        }
        let mut held = true
        let mut failed_component = route.spec.id
        let mut error_class = "decode_error"
        try {
          let mut input = packet.decode()
          for i, p in route.spec.processors {
            failed_component = route.spec.processor_ids[i]
            error_class = "processor_error"
            match p {
              Transform(t) => input = t.process(input)
              Plugin(p) => input = p.process(input)
              Memory(limit) => @processor.admit(input, limit)
              Batch(..) => ()
            }
          }
          let remaining = input.count()
          route.filtered += (packet.count() - remaining).max(0).to_int64()
          failed_component = route.spec.id
          error_class = "batch_or_encoding_error"
          if remaining == 0 {
            route.release(1, bytes)
            held = false
          } else if route.batch is Some(batch) {
            let flushed = batch.push(input, now=@async.now())
            // A byte-limit flush can emit the previous batch while keeping
            // this request pending. A size flush can also emit both.
            if !flushed.is_empty() {
              route.release_batch()
            }
            if batch.pending.is_empty() {
              route.release(1, bytes)
            } else if route.strict {
              route.batch_slots += 1
              route.batch_bytes += bytes
            }
            held = false
            for out in flushed {
              stage(route, out)
            }
          } else {
            route.release(1, bytes)
            held = false
            stage(route, input)
          }
          route.input.finish()
          route.processed += remaining.to_int64()
        } catch {
          _ => {
            if held {
              route.release(1, bytes)
            }
            route.last_failure_component = failed_component
            route.last_failure_class = error_class
            route.last_failure_ms = @env.now().reinterpret_as_int64()
            route.dropped += packet.count().to_int64()
            route.input.finish(rejected=packet.count())
          }
        }
      }
      None => {
        if runtime.draining {
          if route.batch is Some(batch) && batch.flush() is Some(out) {
            route.release_batch()
            stage(route, out)
            continue
          }
          route.complete = true
          return
        }
        @async.sleep(10)
      }
    }
  }
}

///|
async fn export_loop(
  runtime : Runtime,
  route : Route,
  queue : @pipeline.Queue,
  destination : @exporter.Destination,
) -> Unit {
  for ;; {
    match queue.take() {
      Some(p) => {
        let rejected = destination.send(p.decode()) catch {
          e => {
            if @async.is_being_cancelled() {
              raise e
            }
            p.count()
          }
        }
        queue.finish(rejected~)
      }
      None => {
        if runtime.draining && route.complete {
          return
        }
        @async.sleep(10)
      }
    }
  }
}

///|
async fn workers(runtime : Runtime) -> Unit {
  @async.with_task_group(group => {
    for route in runtime.routes {
      group.spawn_bg(async fn() { process_loop(runtime, route) })
      for pair in route.outputs {
        group.spawn_bg(async fn() {
          export_loop(runtime, route, pair.0, pair.1)
        })
      }
    }
  })
}

///|
pub async fn Runtime::run(self : Runtime, stop_after_ms? : Int32) -> Unit {
  errdefer @async.protect_from_cancel(async fn() {
    self.lifecycle.close()
    close_destinations(self)
  })
  self.run_inner(stop_after_ms?)
}

///|
async fn close_destinations(runtime : Runtime) -> Unit {
  @async.with_task_group(group => {
    for destination in runtime.destinations {
      group.spawn_bg(async fn() {
        @async.with_timeout(runtime.config.shutdown_timeout_ms, async fn() {
          destination.close()
        }) catch {
          _ => ()
        }
      })
    }
  })
}

///|
async fn Runtime::run_inner(self : Runtime, stop_after_ms? : Int32) -> Unit {
  self.preflight()
  self.lifecycle.start()
  errdefer self.lifecycle.close()
  if !self.budget.reserve(self.workspace) {
    raise @component.Configuration(
      "global budget cannot cover pipeline workspaces",
    )
  }
  defer self.budget.release(self.workspace)
  let servers : Array[@http.Server] = []
  defer (for server in servers {
    server.close()
  })
  let active = self.config.receivers
    .iter()
    .filter(kv => self.routes.any(r => r.spec.receivers.contains(kv.0)))
    .collect()
  let addresses : Array[@socket.Addr] = []
  for pair in active {
    let address = @socket.Addr::resolve(pair.1.host, port=pair.1.port)
    if addresses.any(a => a == address) {
      raise @component.Configuration(
        "receiver names resolve to the same listener endpoint",
      )
    }
    addresses.push(address)
  }
  for address in addresses {
    servers.push(
      @http.Server(address) catch {
        _ =>
          raise @component.Configuration(
            "receiver endpoint unavailable: " + address.to_string(),
          )
      },
    )
  }
  let started = @env.now().reinterpret_as_int64()
  let failure : Error? = try {
    let _ = @async.handle_cancellation(async fn() {
      let drain = @cond_var.Cond()
      @async.with_task_group(lifetime => {
        // Keep the same worker stack (including locks, attempts and deadlines)
        // alive across cancellation of the listeners. Only the drain timer
        // may interrupt these workers during an orderly shutdown.
        lifetime.spawn_bg(async fn() {
          @async.protect_from_cancel(async fn() {
            @async.with_task_group(pool => {
              let running = pool.spawn(async fn() { workers(self) })
              while !self.draining {
                drain.wait()
              }
              if @async.with_timeout_opt(self.config.shutdown_timeout_ms, async fn() {
                  running.wait()
                })
                is None {
                running.cancel()
              }
            })
          })
        })
        defer {
          self.lifecycle.drain()
          self.draining = true
          for route in self.routes {
            route.input.stop()
          }
          drain.signal()
        }
        let serve_all = async fn() {
          @async.with_task_group(group => {
            if self.self_metrics is Some(metrics) {
              group.spawn_bg(async fn() {
                export_self_metrics(self, metrics, started)
              })
            }
            for i, pair in active {
              group.spawn_bg(async fn() {
                @otlp.serve(
                  servers[i],
                  pair.1,
                  input => self.submit(pair.0, input),
                  health=() => self.health(),
                  budget=self.budget,
                  requests=self.requests,
                  limits=self.config.limits,
                  stats=self.receiver_stats[pair.0],
                )
              })
            }
          })
        }
        match stop_after_ms {
          Some(ms) =>
            @async.with_timeout(ms, serve_all) catch {
              @async.TimeoutError => ()
              e => raise e
            }
          None => serve_all()
        }
      })
    })
    None
  } catch {
    e => Some(e)
  }
  @async.protect_from_cancel(async fn() {
    for server in servers {
      server.close()
    }
    // All workers have joined. Only interrupted work remains to account for.
    for route in self.routes {
      route.discard_pending()
      for i, pair in route.outputs {
        if pair.0.inflight is Some(packet) {
          route.shutdown_inflight[i] = packet.count().to_int64()
        }
        pair.0.discard_all()
        pair.0.stop()
      }
    }
    if self.self_metrics is Some(metrics) && metrics.spec.final_timeout_ms > 0 {
      metrics.final_status = @async.with_timeout_opt(
        metrics.spec.final_timeout_ms,
        async fn() {
          if sample_metrics(self, metrics, started) {
            "sent"
          } else {
            "failed"
          }
        },
      ).unwrap_or("timeout") catch {
        _ => "failed"
      }
    }
    self.lifecycle.close()
    close_destinations(self)
  })
  if failure is Some(e) {
    raise e
  }
}

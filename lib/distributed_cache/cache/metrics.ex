defmodule DistributedCache.Cache.Metrics do
  @moduledoc """
  Telemetry event definitions and handlers for the cache.

  Events emitted:

      [:cache, :get]        — %{result: :hit | :miss}
      [:cache, :put]        — %{ttl_ms: integer}
      [:cache, :delete]     — %{}
      [:cache, :flush]      — %{}
      [:cache, :eviction]   — %{count: integer}
      [:cache, :ttl_sweep]  — %{expired: integer}

  This module uses `telemetry_metrics` definitions so that the Phoenix
  LiveDashboard (if added) or a custom LiveView can consume them.

  It also attaches a simple ETS-backed counter handler so that stats/0
  can return accurate cumulative hit/miss counts without going through
  the GenServer state (which resets on crash).
  """

  use GenServer
  require Logger

  @name __MODULE__

  # ETS table for persistent counters across potential Manager restarts
  @counter_table :cache_metric_counters

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: @name)
  end

  # ── Public API ─────────────────────────────────────────────────────────────

  def metrics do
    [
      # Summary metrics for telemetry_metrics / LiveDashboard
      Telemetry.Metrics.counter("cache.get.hit",
        event_name: [:cache, :get],
        measurement: fn _m, meta -> if meta[:result] == :hit, do: 1, else: 0 end,
        description: "Cache hits"
      ),
      Telemetry.Metrics.counter("cache.get.miss",
        event_name: [:cache, :get],
        measurement: fn _m, meta -> if meta[:result] == :miss, do: 1, else: 0 end,
        description: "Cache misses"
      ),
      Telemetry.Metrics.counter("cache.eviction.count",
        event_name: [:cache, :eviction],
        description: "LRU evictions"
      ),
      Telemetry.Metrics.counter("cache.ttl_sweep.expired",
        event_name: [:cache, :ttl_sweep],
        description: "TTL-expired entries swept"
      )
    ]
  end

  @doc "Read cumulative counters from ETS."
  def get_counters do
    hits   = counter_value(:hits)
    misses = counter_value(:misses)
    total  = hits + misses
    hit_rate = if total > 0, do: Float.round(hits / total * 100, 1), else: 0.0

    %{
      hits: hits,
      misses: misses,
      hit_rate: hit_rate,
      evictions: counter_value(:evictions),
      ttl_expired: counter_value(:ttl_expired)
    }
  end

  # ── GenServer callbacks ────────────────────────────────────────────────────

  @impl true
  def init([]) do
    # Create counter ETS table (public so anyone can read)
    :ets.new(@counter_table, [:named_table, :public, :set, write_concurrency: true])
    init_counters()
    attach_handlers()
    Logger.info("[Cache.Metrics] Telemetry handlers attached")
    {:ok, %{}}
  end

  # ── Telemetry handlers ─────────────────────────────────────────────────────

  defp attach_handlers do
    :telemetry.attach_many(
      "cache-metrics-handler",
      [
        [:cache, :get],
        [:cache, :eviction],
        [:cache, :ttl_sweep]
      ],
      &handle_event/4,
      nil
    )
  end

  def handle_event([:cache, :get], _measurements, %{result: :hit}, _config) do
    increment(:hits)
  end

  def handle_event([:cache, :get], _measurements, %{result: :miss}, _config) do
    increment(:misses)
  end

  def handle_event([:cache, :eviction], %{count: count}, _meta, _config) do
    :ets.update_counter(@counter_table, :evictions, {2, count})
  end

  def handle_event([:cache, :ttl_sweep], %{expired: count}, _meta, _config) do
    :ets.update_counter(@counter_table, :ttl_expired, {2, count})
  end

  # ── Helpers ────────────────────────────────────────────────────────────────

  defp init_counters do
    Enum.each([:hits, :misses, :evictions, :ttl_expired], fn key ->
      :ets.insert_new(@counter_table, {key, 0})
    end)
  end

  defp increment(key) do
    :ets.update_counter(@counter_table, key, {2, 1})
  end

  defp counter_value(key) do
    case :ets.lookup(@counter_table, key) do
      [{^key, val}] -> val
      [] -> 0
    end
  end
end

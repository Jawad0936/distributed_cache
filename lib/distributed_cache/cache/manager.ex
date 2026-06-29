defmodule DistributedCache.Cache.Manager do
  @moduledoc """
  GenServer that owns the ETS table and serialises all writes.

  Reads bypass this process entirely — callers call Store.get/1 directly.
  Only put/delete/flush go through Manager to serialise mutations and
  enforce LRU eviction when the table is full.

  ## State

      %{
        hits:      integer,
        misses:    integer,
        evictions: integer
      }

  Counters are kept in GenServer state (not ETS) so they reset on crash,
  which is fine for metrics — we don't need perfectly durable counters here.
  """

  use GenServer
  require Logger

  alias DistributedCache.Cache.Store
  alias DistributedCache.Cache.Invalidator

  @name __MODULE__

  defstruct hits: 0, misses: 0, evictions: 0

  # ── Public API (called from DistributedCache module) ──────────────────────

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: @name)
  end

  @doc "Read from ETS directly — no GenServer round-trip."
  def get(key) do
    case Store.get(key) do
      {:ok, value} = hit ->
        :telemetry.execute([:cache, :get], %{result: :hit}, %{key: key})
        hit

      :miss = miss ->
        :telemetry.execute([:cache, :get], %{result: :miss}, %{key: key})
        miss
    end
  end

  @doc "Write through GenServer to enforce LRU + emit telemetry."
  def put(key, value, ttl \\ nil) do
    ttl_seconds = ttl || Application.get_env(:distributed_cache, :default_ttl, 300)
    GenServer.call(@name, {:put, key, value, ttl_seconds})
  end

  @doc "Delete key locally and broadcast invalidation."
  def delete(key) do
    GenServer.call(@name, {:delete, key})
  end

  @doc "Flush all entries on this node (Invalidator broadcasts to others)."
  def flush do
    GenServer.call(@name, :flush)
  end

  @doc "Return stats for this node."
  def stats do
    GenServer.call(@name, :stats)
  end

  # Called by TTLJanitor after a sweep to update eviction counts
  def record_expired(count) when count > 0 do
    GenServer.cast(@name, {:expired, count})
  end
  def record_expired(0), do: :ok

  # ── GenServer callbacks ────────────────────────────────────────────────────

  @impl true
  def init([]) do
    # Create the ETS table — owned by this process
    Store.create_table()
    # Subscribe to cross-node invalidation broadcasts
    DistributedCache.Cache.Invalidator.subscribe()
    Logger.info("[Cache.Manager] Started on #{inspect(node())}, ETS table ready")
    {:ok, %__MODULE__{}}
  end

  @impl true
  def handle_call({:put, key, value, ttl_seconds}, _from, state) do
    ttl_ms = ttl_seconds * 1_000
    max_size = Application.get_env(:distributed_cache, :cache_max_size, 1_000)

    # Evict if at capacity (before inserting new key)
    evictions =
      if Store.size() >= max_size do
        evicted = Store.evict_lru(1)
        count = length(evicted)
        :telemetry.execute([:cache, :eviction], %{count: count}, %{})
        count
      else
        0
      end

    Store.put(key, value, ttl_ms)
    :telemetry.execute([:cache, :put], %{ttl_ms: ttl_ms}, %{key: key})

    {:reply, :ok, %{state | evictions: state.evictions + evictions}}
  end

  @impl true
  def handle_call({:delete, key}, _from, state) do
    Store.delete(key)
    Invalidator.broadcast_delete(key)
    :telemetry.execute([:cache, :delete], %{}, %{key: key})
    {:reply, :ok, state}
  end

  @impl true
  def handle_call(:flush, _from, state) do
    Store.flush()
    Invalidator.broadcast_flush()
    :telemetry.execute([:cache, :flush], %{}, %{})
    {:reply, :ok, state}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    stats = %{
      hits: state.hits,
      misses: state.misses,
      evictions: state.evictions,
      size: Store.size(),
      node: node()
    }
    {:reply, stats, state}
  end

  @impl true
  def handle_cast({:expired, count}, state) do
    {:noreply, %{state | evictions: state.evictions + count}}
  end

  # Handle invalidation messages from other nodes (via PubSub → Invalidator)
  @impl true
  def handle_info({:cache_invalidate, event}, state) do
    Invalidator.handle_event(event)
    {:noreply, state}
  end
end

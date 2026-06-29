defmodule DistributedCache.Cache.Store do
  @moduledoc """
  Raw ETS operations for the cache.

  Table schema (one row per cached entry):

      {key, value, expires_at_mono, last_accessed_mono}

  - `expires_at_mono`   — :erlang.monotonic_time(:millisecond) when the entry dies.
                          nil means no TTL (lives until evicted or deleted).
  - `last_accessed_mono`— updated on every get; used by LRU eviction to find
                          the least recently used entry.

  The ETS table is named `DistributedCache.ETS` and is created (or adopted)
  by Cache.Manager so that the table survives a Manager crash/restart without
  losing data (the heir mechanism is set up in Manager).

  All functions here are pure ETS calls — no GenServer round-trip.
  That is what gives us microsecond read latency.
  """

  @table __MODULE__

  # ── Table lifecycle ────────────────────────────────────────────────────────

  @doc "Create the ETS table. Called once by Cache.Manager on init."
  def create_table do
    :ets.new(@table, [
      :named_table,
      :public,           # any process can read
      :set,              # unique keys
      read_concurrency: true,
      write_concurrency: true
    ])
  end

  @doc "Table name atom — used by Manager to hand the table to a new owner."
  def table_name, do: @table

  # ── Core operations ────────────────────────────────────────────────────────

  @doc """
  Insert or update an entry.

  `ttl_ms` is already converted to milliseconds by the caller.
  Pass `nil` for no expiry.
  """
  def put(key, value, ttl_ms) do
    now = mono_now()
    expires_at = if ttl_ms, do: now + ttl_ms, else: nil
    :ets.insert(@table, {key, value, expires_at, now})
    :ok
  end

  @doc """
  Fetch an entry. Returns `{:ok, value}` if the key exists *and* has not
  expired, updating the last-accessed timestamp in the same operation.
  Returns `:miss` otherwise.
  """
  def get(key) do
    now = mono_now()

    case :ets.lookup(@table, key) do
      [] ->
        :miss

      [{^key, value, expires_at, _last_accessed}] ->
        if expired?(expires_at, now) do
          :ets.delete(@table, key)
          :miss
        else
          # Update last_accessed for LRU tracking
          :ets.update_element(@table, key, {4, now})
          {:ok, value}
        end
    end
  end

  @doc "Delete a single key. Returns `:ok` whether or not the key existed."
  def delete(key) do
    :ets.delete(@table, key)
    :ok
  end

  @doc "Delete all entries from the table."
  def flush do
    :ets.delete_all_objects(@table)
    :ok
  end

  @doc "Number of entries currently in the table."
  def size, do: :ets.info(@table, :size)

  # ── TTL sweep ──────────────────────────────────────────────────────────────

  @doc """
  Delete every entry whose TTL has passed.
  Called by TTLJanitor on a 30-second interval.
  Returns the number of entries deleted.
  """
  def sweep_expired do
    now = mono_now()

    # Select all keys whose expires_at is not nil AND <= now
    match_spec = [
      {
        {:"$1", :_, :"$2", :_},
        [{:andalso, {:"/=", :"$2", nil}, {:"=<", :"$2", now}}],
        [:"$1"]
      }
    ]

    expired_keys = :ets.select(@table, match_spec)
    Enum.each(expired_keys, &:ets.delete(@table, &1))
    length(expired_keys)
  end

  # ── LRU eviction ──────────────────────────────────────────────────────────

  @doc """
  Evict the `n` least recently used entries.
  Called by Cache.Manager when the table exceeds `cache_max_size`.
  Returns the list of evicted keys.
  """
  def evict_lru(n) do
    # Collect {last_accessed, key} pairs, sort ascending, take first n
    all = :ets.tab2list(@table)

    evict_keys =
      all
      |> Enum.map(fn {key, _value, _expires, last_accessed} -> {last_accessed, key} end)
      |> Enum.sort()  # oldest (smallest monotonic time) first
      |> Enum.take(n)
      |> Enum.map(fn {_ts, key} -> key end)

    Enum.each(evict_keys, &:ets.delete(@table, &1))
    evict_keys
  end

  # ── All keys (for Explorer LiveView) ──────────────────────────────────────

  @doc "Return a list of `{key, value, expires_at, last_accessed}` tuples."
  def all_entries do
    :ets.tab2list(@table)
  end

  # ── Private helpers ────────────────────────────────────────────────────────

  defp mono_now, do: :erlang.monotonic_time(:millisecond)

  defp expired?(nil, _now), do: false
  defp expired?(expires_at, now), do: now >= expires_at
end

defmodule DistributedCache do
  @moduledoc """
  Public API for the distributed key-value cache.

  All calls are delegated to Cache.Manager which owns the ETS table
  and serialises writes. Reads go directly to ETS for microsecond latency.

  ## Examples

      iex> DistributedCache.put("user:123", %{name: "Jojo"}, 60)
      :ok

      iex> DistributedCache.get("user:123")
      {:ok, %{name: "Jojo"}}

      iex> DistributedCache.get("missing")
      :miss

      iex> DistributedCache.delete("user:123")
      :ok

      iex> DistributedCache.stats()
      %{hits: 1, misses: 1, size: 0, evictions: 0, node: :"node1@127.0.0.1"}
  """

  alias DistributedCache.Cache.Manager

  @doc "Fetch a value by key. Returns `{:ok, value}` or `:miss`."
  defdelegate get(key), to: Manager

  @doc "Store a key-value pair with optional TTL in seconds."
  defdelegate put(key, value, ttl \\ nil), to: Manager

  @doc "Delete a key and broadcast invalidation to all nodes."
  defdelegate delete(key), to: Manager

  @doc "Flush all entries on every node."
  defdelegate flush(), to: Manager

  @doc "Return cache statistics for the local node."
  defdelegate stats(), to: Manager
end

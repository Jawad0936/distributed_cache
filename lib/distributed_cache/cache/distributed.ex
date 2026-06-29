defmodule DistributedCache.Cache.Distributed do
  @moduledoc """
  Horde-based helpers for distributed cache operations.

  Horde.Registry gives us a distributed process registry — a process
  registered on node A is visible from node B. Horde.DynamicSupervisor
  lets us start supervised processes on any node in the cluster.

  For the cache we primarily use these for:
  1. Cluster membership inspection (which nodes are up)
  2. Scatter-gather — collect stats from every node in the cluster
  3. Future: consistent hashing to pin a key to a specific node

  Note: the local ETS cache is intentionally NOT distributed at the data
  level — each node has its own full copy of the data it has cached.
  This is the "write-through + broadcast invalidation" pattern:
    - Every node caches independently (reads are always local = fast)
    - On delete/flush, PubSub broadcasts the invalidation cluster-wide
  """

  require Logger

  @registry DistributedCache.HordeRegistry
  @supervisor DistributedCache.HordeSupervisor

  # ── Cluster introspection ──────────────────────────────────────────────────

  @doc "List all BEAM nodes currently in the cluster (including self)."
  def cluster_nodes do
    [node() | Node.list()]
  end

  @doc "Number of nodes in the cluster."
  def cluster_size, do: length(cluster_nodes())

  # ── Scatter-gather stats ───────────────────────────────────────────────────

  @doc """
  Collect `DistributedCache.stats()` from every node in the cluster.
  Returns a list of stat maps, one per responding node.
  Nodes that don't respond within 2s are skipped.
  """
  def cluster_stats do
    timeout = 2_000

    cluster_nodes()
    |> Enum.map(fn node ->
      Task.async(fn ->
        try do
          :rpc.call(node, DistributedCache, :stats, [], timeout)
        catch
          _, _ -> {:error, node}
        end
      end)
    end)
    |> Task.await_many(timeout + 500)
    |> Enum.reject(&match?({:error, _}, &1))
    |> Enum.reject(&match?({:badrpc, _}, &1))
  end

  # ── Horde Registry helpers ─────────────────────────────────────────────────

  @doc "Register the calling process under `name` in Horde.Registry."
  def register(name) do
    Horde.Registry.register(@registry, name, nil)
  end

  @doc "Look up a registered name across the cluster."
  def lookup(name) do
    Horde.Registry.lookup(@registry, name)
  end

  # ── Horde DynamicSupervisor helpers ───────────────────────────────────────

  @doc """
  Start a child spec under the Horde.DynamicSupervisor.
  Horde decides which node in the cluster runs the process.
  """
  def start_child(child_spec) do
    Horde.DynamicSupervisor.start_child(@supervisor, child_spec)
  end

  @doc "List all children currently supervised by Horde."
  def list_children do
    Horde.DynamicSupervisor.which_children(@supervisor)
  end
end

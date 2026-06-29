defmodule DistributedCache.Cache.Invalidator do
  @moduledoc """
  Broadcasts cache invalidation events across all nodes via Phoenix.PubSub.

  Phoenix.PubSub with the default PG adapter works across clustered BEAM
  nodes automatically — when you broadcast on node A, all subscribers on
  node B, C, … receive the message too.

  ## Topics

  - `"cache:invalidate"` — carries `{:delete, key}` or `:flush`

  Cache.Manager on each node subscribes to this topic on startup so it can
  apply remote invalidations to its local ETS table.
  """

  alias DistributedCache.Cache.Store

  @pubsub DistributedCache.PubSub
  @topic "cache:invalidate"

  # ── Subscribe (called by Cache.Manager.init/1) ────────────────────────────

  @doc "Subscribe the calling process to invalidation broadcasts."
  def subscribe do
    Phoenix.PubSub.subscribe(@pubsub, @topic)
  end

  # ── Broadcast helpers ─────────────────────────────────────────────────────

  @doc "Broadcast a key deletion to all nodes (including this one)."
  def broadcast_delete(key) do
    Phoenix.PubSub.broadcast(@pubsub, @topic, {:cache_invalidate, {:delete, key}})
  end

  @doc "Broadcast a full cache flush to all nodes."
  def broadcast_flush do
    Phoenix.PubSub.broadcast(@pubsub, @topic, {:cache_invalidate, :flush})
  end

  # ── Handle incoming broadcasts (called from Cache.Manager.handle_info) ────

  @doc """
  Apply a remote invalidation event to the local ETS table.
  Called inside Cache.Manager when it receives a PubSub message.
  """
  def handle_event({:delete, key}) do
    Store.delete(key)
  end

  def handle_event(:flush) do
    Store.flush()
  end
end

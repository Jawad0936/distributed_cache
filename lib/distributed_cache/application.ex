defmodule DistributedCache.Application do
  @moduledoc """
  Supervision tree for the distributed cache.

  Start order matters:
    1. PubSub          — other processes subscribe to it; must be first
    2. Cache.Store     — creates the ETS table (no GenServer, just init)
    3. Cache.Manager   — GenServer that owns the ETS table
    4. Cache.TTLJanitor — sweeps expired entries on a timer
    5. Cache.Metrics   — attaches Telemetry handlers
    6. Horde.Registry  — distributed process registry across nodes
    7. Horde.DynamicSupervisor — distributed supervisor
    8. Cluster.Supervisor — libcluster node discovery
    9. Web.Endpoint    — Phoenix HTTP + LiveView
  """
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      # 1. PubSub — used by Invalidator and LiveView dashboard
      {Phoenix.PubSub, name: DistributedCache.PubSub},

      # 2 + 3. Cache core
      DistributedCache.Cache.Manager,

      # 4. TTL janitor
      DistributedCache.Cache.TTLJanitor,

      # 5. Telemetry metrics (attach handlers)
      DistributedCache.Cache.Metrics,

      # 6. Horde distributed registry
      {Horde.Registry,
       [
         name: DistributedCache.HordeRegistry,
         keys: :unique,
         members: :auto
       ]},

      # 7. Horde distributed supervisor
      {Horde.DynamicSupervisor,
       [
         name: DistributedCache.HordeSupervisor,
         strategy: :one_for_one,
         members: :auto
       ]},

      # 8. libcluster — auto node discovery via UDP gossip
      {Cluster.Supervisor,
       [Application.get_env(:libcluster, :topologies, []), [name: DistributedCache.ClusterSupervisor]]},

      # 9. Phoenix web endpoint
      DistributedCacheWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: DistributedCache.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    DistributedCacheWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end

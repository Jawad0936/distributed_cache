import Config

# libcluster topology — Gossip strategy finds nodes on the same LAN/machine
# automatically. In dev we use two named nodes on 127.0.0.1.
config :libcluster,
  topologies: [
    local_gossip: [
      strategy: Cluster.Strategy.Gossip,
      config: [
        port: 45892,
        if_addr: "0.0.0.0",
        multicast_addr: "230.1.1.251",
        multicast_ttl: 1
      ]
    ]
  ]

# Cache limits — tune these freely
config :distributed_cache,
  cache_max_size: 1_000,       # max entries before LRU eviction kicks in
  default_ttl: 300,            # seconds — 5 minutes
  janitor_interval: 30_000     # ms — sweep for expired keys every 30 s

# Phoenix endpoint
config :distributed_cache, DistributedCacheWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: DistributedCacheWeb.ErrorHTML],
    layout: false
  ],
  pubsub_server: DistributedCache.PubSub,
  live_view: [signing_salt: "dc_lv_salt_change_me"]

import_config "#{config_env()}.exs"

import Config

config :distributed_cache, DistributedCacheWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "test_secret_key_base_at_least_64_chars_long_change_in_production_ok",
  server: false

config :distributed_cache,
  cache_max_size: 10,   # small limit so LRU tests are fast
  default_ttl: 5,
  janitor_interval: 1_000

config :logger, level: :warning

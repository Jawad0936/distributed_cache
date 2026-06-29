import Config

config :distributed_cache, DistributedCacheWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4000],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "dev_secret_key_base_at_least_64_chars_long_change_in_production_please",
  watchers: []

config :logger, :console,
  format: "[$level] $message\n",
  metadata: [:request_id, :node]

config :phoenix, :stacktrace_depth, 20

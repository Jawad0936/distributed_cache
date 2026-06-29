defmodule DistributedCacheWeb.Router do
  use DistributedCacheWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {DistributedCacheWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", DistributedCacheWeb do
    pipe_through :browser

    live "/", Live.DashboardLive, :index
    live "/explorer", Live.ExplorerLive, :index
  end

  # Simple JSON API for programmatic cache access
  scope "/api", DistributedCacheWeb do
    pipe_through :api

    get  "/cache/:key",       CacheController, :get
    post "/cache/:key",       CacheController, :put
    delete "/cache/:key",     CacheController, :delete
    delete "/cache",          CacheController, :flush
    get  "/stats",            CacheController, :stats
    get  "/cluster/stats",    CacheController, :cluster_stats
  end
end

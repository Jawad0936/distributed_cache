defmodule DistributedCacheWeb.CacheController do
  use DistributedCacheWeb, :controller

  alias DistributedCache
  alias DistributedCache.Cache.Distributed

  def get(conn, %{"key" => key}) do
    case DistributedCache.get(key) do
      {:ok, value} ->
        json(conn, %{status: "hit", key: key, value: value})

      :miss ->
        conn
        |> put_status(:not_found)
        |> json(%{status: "miss", key: key})
    end
  end

  def put(conn, %{"key" => key} = params) do
    value = params["value"]
    ttl   = params["ttl"] && String.to_integer(to_string(params["ttl"]))
    DistributedCache.put(key, value, ttl)
    json(conn, %{status: "ok", key: key})
  end

  def delete(conn, %{"key" => key}) do
    DistributedCache.delete(key)
    json(conn, %{status: "ok", key: key})
  end

  def flush(conn, _params) do
    DistributedCache.flush()
    json(conn, %{status: "ok", message: "cache flushed"})
  end

  def stats(conn, _params) do
    json(conn, DistributedCache.stats())
  end

  def cluster_stats(conn, _params) do
    json(conn, %{nodes: Distributed.cluster_stats()})
  end
end

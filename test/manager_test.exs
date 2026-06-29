defmodule DistributedCache.Cache.ManagerTest do
  use ExUnit.Case, async: false

  alias DistributedCache.Cache.Store

  setup do
    DistributedCache.flush()
    :ok
  end

  describe "DistributedCache public API" do
    test "put then get returns the value" do
      :ok = DistributedCache.put("mgr_key", "mgr_val", 60)
      assert {:ok, "mgr_val"} = DistributedCache.get("mgr_key")
    end

    test "get on a missing key returns :miss" do
      assert :miss = DistributedCache.get("missing_xyz_abc")
    end

    test "delete removes a key" do
      DistributedCache.put("del_key", "v", 60)
      DistributedCache.delete("del_key")
      assert :miss = DistributedCache.get("del_key")
    end

    test "flush clears everything" do
      DistributedCache.put("f1", "v", 60)
      DistributedCache.put("f2", "v", 60)
      DistributedCache.flush()
      assert Store.size() == 0
    end

    test "stats returns a map with required keys" do
      stats = DistributedCache.stats()
      assert is_map(stats)
      assert Map.has_key?(stats, :hits)
      assert Map.has_key?(stats, :misses)
      assert Map.has_key?(stats, :evictions)
      assert Map.has_key?(stats, :size)
      assert Map.has_key?(stats, :node)
    end

    test "cache respects max_size and evicts LRU" do
      # test config sets max_size: 10
      max = Application.get_env(:distributed_cache, :cache_max_size, 10)
      for i <- 1..(max + 2), do: DistributedCache.put("overflow_#{i}", i, 60)
      # Size should not exceed max_size + 1 (we evict before inserting)
      assert Store.size() <= max
    end

    test "put with explicit TTL expires" do
      DistributedCache.put("expire_me", "v", 0)  # 0 seconds = immediate
      Process.sleep(10)
      assert :miss = DistributedCache.get("expire_me")
    end
  end
end

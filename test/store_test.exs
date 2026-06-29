defmodule DistributedCache.Cache.StoreTest do
  use ExUnit.Case, async: false

  alias DistributedCache.Cache.Store

  # Each test gets a fresh ETS table by deleting all objects between tests.
  # We can't create/delete the table because it's owned by Manager in the
  # real app, so in tests we use the running application's table.

  setup do
    Store.flush()
    :ok
  end

  describe "basic put/get/delete" do
    test "put then get returns value" do
      Store.put("hello", "world", 60_000)
      assert {:ok, "world"} = Store.get("hello")
    end

    test "get on missing key returns :miss" do
      assert :miss = Store.get("nonexistent_key_xyz")
    end

    test "delete removes the key" do
      Store.put("to_delete", "val", 60_000)
      Store.delete("to_delete")
      assert :miss = Store.get("to_delete")
    end

    test "put with nil TTL never expires (within test)" do
      Store.put("forever", "val", nil)
      assert {:ok, "val"} = Store.get("forever")
    end

    test "put overwrites an existing key" do
      Store.put("key", "v1", 60_000)
      Store.put("key", "v2", 60_000)
      assert {:ok, "v2"} = Store.get("key")
    end
  end

  describe "TTL expiry" do
    test "key is gone after TTL passes" do
      Store.put("short", "v", 1)  # 1 millisecond TTL
      Process.sleep(10)
      assert :miss = Store.get("short")
    end

    test "key is still present before TTL passes" do
      Store.put("long", "v", 60_000)
      assert {:ok, "v"} = Store.get("long")
    end
  end

  describe "TTL sweep" do
    test "sweep_expired removes only expired entries" do
      Store.put("fresh", "v", 60_000)
      Store.put("stale", "v", 1)
      Process.sleep(10)

      count = Store.sweep_expired()
      assert count >= 1
      assert {:ok, "v"} = Store.get("fresh")
      assert :miss = Store.get("stale")
    end
  end

  describe "LRU eviction" do
    test "evict_lru removes the least recently accessed entry" do
      # Insert 3 entries with slight delays so access times differ
      Store.put("a", "va", 60_000)
      Process.sleep(2)
      Store.put("b", "vb", 60_000)
      Process.sleep(2)
      Store.put("c", "vc", 60_000)

      # Access "a" to make it more recent than "b"
      Process.sleep(2)
      Store.get("a")

      # Evict 1 — should be "b" (oldest last_accessed)
      evicted = Store.evict_lru(1)
      assert "b" in evicted
      assert :miss = Store.get("b")
      assert {:ok, "va"} = Store.get("a")
      assert {:ok, "vc"} = Store.get("c")
    end

    test "evict_lru(n) removes n entries" do
      for i <- 1..5, do: Store.put("lru_#{i}", "v", 60_000)
      evicted = Store.evict_lru(3)
      assert length(evicted) == 3
      assert Store.size() == 2
    end
  end

  describe "size and flush" do
    test "size returns entry count" do
      for i <- 1..5, do: Store.put("sz_#{i}", "v", 60_000)
      assert Store.size() >= 5
    end

    test "flush empties the table" do
      for i <- 1..5, do: Store.put("fl_#{i}", "v", 60_000)
      Store.flush()
      assert Store.size() == 0
    end
  end

  describe "all_entries" do
    test "returns all current entries as tuples" do
      Store.put("e1", "v1", 60_000)
      Store.put("e2", "v2", 60_000)

      entries = Store.all_entries()
      keys = Enum.map(entries, fn {k, _, _, _} -> k end)
      assert "e1" in keys
      assert "e2" in keys
    end
  end
end

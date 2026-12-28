extends GdUnitTestSuite

## Run explicitly with GdUnit --add res://scripts/testing/runtime_benchmark.gd.
## Synchronous simulation CPU samples, not rendered FPS or network throughput.
func test_runtime_benchmark() -> void:
	for dimensions in [Vector2i(64, 20), Vector2i(96, 40), Vector2i(128, 60)]:
		for fog_enabled in [false, true]:
			NetworkManager.shutdown()
			GameState.reset_all()
			NetworkManager.host(15876)
			GameState.set_world_settings(dimensions.x, dimensions.y, 424242, fog_enabled)
			var game := preload("res://scenes/game.tscn").instantiate()
			get_tree().root.add_child(game)
			get_tree().current_scene = game
			var territory: TerritoryManager = game.territory_manager
			var heights: Array[int] = []
			heights.resize(dimensions.x)
			heights.fill(8)
			territory.apply_test_terrain_layout(heights, [], [])
			var targets: Array[Vector2i] = []
			for x in range(20, 32):
				targets.append(Vector2i(x, 8))
			var miners: Array[Node] = []
			for index in range(6):
				var payload: Dictionary = game.get_troop_spawn_payload("troop_miner")
				payload["tile_damage"] = 0
				game.spawn_unit(territory.stand_tile_to_world_position(Vector2i(5 + index, 7)), 0, "troop_miner", index + 1, payload)
				var miner: Node = game.get_unit_by_id(index + 1)
				miner.set_miner_job(game.miner_jobs.make_dig(index + 1, targets, false))
				miners.append(miner)
			var samples: Array[int] = []
			var started := Time.get_ticks_usec()
			for tick in range(120):
				var tick_started := Time.get_ticks_usec()
				for miner in miners:
					miner._physics_process(1.0 / 60.0)
				game._physics_process(1.0 / 60.0)
				territory._process(1.0 / 60.0)
				samples.append(Time.get_ticks_usec() - tick_started)
			samples.sort()
			print("BENCHMARK ", JSON.stringify({"width": dimensions.x, "height": dimensions.y, "fog": fog_enabled, "ticks": samples.size(), "p50_us": samples[60], "p95_us": samples[114], "total_us": Time.get_ticks_usec() - started, "path_searches": territory.miner_path_search_count}))
			game.free()
			get_tree().current_scene = null
			NetworkManager.shutdown()
			GameState.reset_all()

func test_combat_lookup_benchmark() -> void:
	for count in [20, 100, 200]:
		NetworkManager.shutdown()
		GameState.reset_all()
		NetworkManager.host(15876)
		GameState.set_world_settings(128, 20, 424242, false)
		var game := preload("res://scenes/game.tscn").instantiate()
		get_tree().root.add_child(game)
		get_tree().current_scene = game
		var units: Array[Node] = []
		for index in range(count):
			game.spawn_unit(Vector2(80 + index * 4, 80), 0, "troop_grunt", index + 1, game.get_troop_spawn_payload("troop_grunt"))
			units.append(game.get_unit_by_id(index + 1))
		var samples: Array[int] = []
		for tick in range(24):
			var started := Time.get_ticks_usec()
			for unit in units:
				unit._get_enemy_target()
			samples.append(Time.get_ticks_usec() - started)
		samples.sort()
		print("COMBAT_BENCHMARK ", JSON.stringify({"units": count, "p50_us": samples[12], "p95_us": samples[22]}))
		game.free()
		get_tree().current_scene = null
		NetworkManager.shutdown()
		GameState.reset_all()

## Feature: release-build
## Version comparison, the update notice, license notices and the harness stub.
extends GdUnitTestSuite

const HARNESS_CALL: String = "TestHarness\\.(\\w+)\\("

func _start_menu() -> BootMenu:
	NetworkManager.shutdown()
	GameState.reset_all()
	var menu: BootMenu = preload("res://scenes/boot_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	return menu

func _close(menu: BootMenu) -> void:
	menu.free()
	get_tree().current_scene = null
	GameState.reset_all()

func test_versions_compare_by_number() -> void:
	for pair: Array in [["0.1.1", "0.1.0"], ["v0.2.0", "0.1.9"], ["1.0.0", "0.99.99"], ["0.10.0", "0.9.0"],
			["0.1.0", "0.1.0-alpha"], ["0.1.0-beta", "0.1.0-alpha.3"], ["0.1.0-alpha.2", "0.1.0-alpha"],
			["v0.1.1-alpha", "0.1.0"]]:
		assert_bool(BuildInfo.is_newer(pair[0], pair[1])).is_true()
		assert_bool(BuildInfo.is_newer(pair[1], pair[0])).is_false()
	for other in ["0.1.0", "v0.1.0", "", "latest", "0.2", "0.2.0-rc1", "0.2.0-alpha-x", "0.2.0.1", "0.-2.0", "9999999.0.0"]:
		assert_bool(BuildInfo.is_newer(other, "0.1.0")).is_false()
	# A checkout never claims to be older than a release.
	assert_bool(BuildInfo.is_newer("9.0.0", "0.0.0-dev")).is_false()

func test_only_a_newer_release_is_reported() -> void:
	assert_str(UpdateChecker.read_newer_version('{"tag_name": "v0.2.0"}', "0.1.0")).is_equal("0.2.0")
	for response in ['{"tag_name": "v0.1.0"}', '{"message": "Not Found"}', '{"tag_name": 7}', "[]", "", "<html>"]:
		assert_str(UpdateChecker.read_newer_version(response, "0.1.0")).is_empty()

func test_menu_shows_the_version_and_offers_a_download_only_when_there_is_one() -> void:
	var menu := _start_menu()
	assert_str(menu.version_label.text).is_equal("Version %s" % BuildInfo.get_version())
	assert_bool(menu.update_button.visible).is_false()
	# Test and editor runs never contact GitHub.
	var checker: UpdateChecker = menu.get_node("UpdateChecker")
	assert_int(checker.get_http_client_status()).is_equal(HTTPClient.STATUS_DISCONNECTED)
	for failure: Array in [[HTTPRequest.RESULT_CANT_RESOLVE, 0], [HTTPRequest.RESULT_SUCCESS, 404]]:
		checker._on_request_completed(failure[0], failure[1], [], '{"tag_name": "v9.0.0"}'.to_utf8_buffer())
	assert_bool(menu.update_button.visible).is_false()
	checker.update_found.emit("9.0.0")
	assert_bool(menu.update_button.visible).is_true()
	assert_str(menu.update_button.text).is_equal("Download version 9.0.0")
	_close(menu)

func test_credits_include_every_license_the_game_must_show() -> void:
	var menu := _start_menu()
	var credits := menu.get_node("CreditsPanel/CreditsVBox/CreditsText") as CreditsText
	assert_str(credits.text).is_empty()
	menu._on_main_credits_pressed()
	assert_bool(menu.credits_panel.visible).is_true()
	assert_bool(menu.main_panel.visible).is_false()
	for needed in ["SIL OPEN FONT LICENSE", "Godot Engine contributors", "FreeType", "ENet", "LICENSE: Apache-2.0"]:
		assert_str(credits.text).contains(needed)
	menu._on_back_pressed()
	assert_bool(menu.main_panel.visible).is_true()
	_close(menu)

func test_the_harness_stub_answers_every_call_the_game_makes() -> void:
	var stub: Node = auto_free(preload("res://scripts/testing/test_harness_stub.gd").new())
	assert_bool(stub.is_active()).is_false()
	var pattern := RegEx.create_from_string(HARNESS_CALL)
	var calls: Dictionary = {}
	var folders: Array[String] = ["res://scripts"]
	while not folders.is_empty():
		var folder: String = folders.pop_back()
		for child in DirAccess.get_directories_at(folder):
			if child != "testing":
				folders.append(folder.path_join(child))
		for file in DirAccess.get_files_at(folder):
			if file.ends_with(".gd"):
				for found in pattern.search_all(FileAccess.get_file_as_string(folder.path_join(file))):
					calls[found.get_string(1)] = true
	assert_int(calls.size()).is_greater(3)
	for method: String in calls:
		assert_bool(stub.has_method(method)).override_failure_message("The stub lacks %s()" % method).is_true()

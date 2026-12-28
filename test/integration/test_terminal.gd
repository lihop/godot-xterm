extends "res://addons/gut/test.gd"

var terminal: Terminal


func before_each():
	terminal = Terminal.new()
	terminal.size = Vector2(400, 200)
	add_child_autofree(terminal)


func test_bell() -> void:
	watch_signals(terminal)
	terminal.bell_cooldown = 0
	terminal.write(char(7))
	terminal.write(char(0x07))
	terminal.write("\a")
	terminal.write("\u0007")
	terminal.write("'Ask not for whom the \a tolls; it tolls for thee' - John Donne")
	await wait_for_signal(terminal.bell, 1)
	assert_signal_emit_count(terminal, "bell", 5)


func test_bell_cooldown() -> void:
	watch_signals(terminal)
	terminal.bell_cooldown = 0.1
	terminal.write("\a")
	terminal.write("\a")
	await wait_seconds(0.15)
	terminal.write("\a")
	await wait_for_signal(terminal.bell, 1)
	assert_signal_emit_count(terminal, "bell", 2)


func test_writing_random_data_to_terminal_does_not_crash_application():
	add_child_autofree(preload("res://test/scenes/write_random.tscn").instantiate())
	await wait_idle_frames(5, "Writing random data to terminal")
	# Random bytes produce invalid Unicode codepoint warnings — expected here.
	if "error_tracker" in gut:
		for err in gut.error_tracker.get_current_test_errors():
			if err.is_engine_error():
				err.handled = true
	assert_true(true, "Expected no crash when writing random data to terminal.")


class TestResize:
	extends TerminalTest

	func test_resize():
		# Issue 114: https://github.com/lihop/godot-xterm/issues/114
		var scene = preload("res://test/scenes/resize_crash_test.tscn").instantiate()
		var new_window = add_child_autofree(Window.new())
		new_window.add_child(scene)
		for i in range(15):
			await get_tree().process_frame
			new_window.size = Vector2i(100 + i * 5, 100 + i * 3)
			await get_tree().process_frame
			new_window.size = Vector2i(800 - i * 2, 600 - i)
		assert_true(true, "Should not crash during resize")

	func test_writes_not_dropped_during_resize():
		var scene = preload("res://test/scenes/resize_write.tscn").instantiate()
		add_child_autofree(scene)
		get_window().size = Vector2i(100, 100)
		get_window().size = Vector2i(1000, 350)
		assert_eq(scene.response, "\u001b[0n", "Should return response and not crash during resize")

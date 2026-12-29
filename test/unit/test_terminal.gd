# SPDX-FileCopyrightText: 2021-2024 Leroy Hopson <godot-xterm@leroy.nix.nz>
# SPDX-License-Identifier: MIT

class_name TerminalTest extends GodotXtermTest


func get_described_class():
	return Terminal


func before_each():
	super.before_each()
	subject.size = Vector2(400, 200)


# Helper function to fill the screen with the given character.
func fill_screen(char: String = "A") -> String:
	var result = char.repeat(subject.get_cols() * subject.get_rows())
	subject.write(result)
	return result


class TestInterface:
	extends TerminalTest

	## API V2.

	# Properties.

	func test_has_property_bell_muted():
		assert_has_property_with_default_value("bell_muted", false)

	func test_has_property_bell_cooldown():
		assert_has_property_with_default_value("bell_cooldown", 0.1)

	func test_has_property_blink_on_time():
		assert_has_property_with_default_value("blink_on_time", 0.6)

	func test_has_property_blink_off_time():
		assert_has_property_with_default_value("blink_off_time", 0.3)

	func test_has_property_copy_on_selection():
		assert_has_property_with_default_value("copy_on_selection", false)

	# Methods.

	func test_has_method_clear():
		assert_has_method_with_return_type("clear", TYPE_NIL)

	func test_has_method_copy_all():
		assert_has_method_with_return_type("copy_all", TYPE_STRING)

	func test_has_method_copy_selection():
		assert_has_method_with_return_type("copy_selection", TYPE_STRING)

	func test_has_method_get_cols():
		assert_has_method_with_return_type("get_cols", TYPE_INT)

	func test_has_method_get_rows():
		assert_has_method_with_return_type("get_rows", TYPE_INT)

	func test_has_method_write():
		assert_has_method(subject, "write")

	# Signals.

	func test_has_signal_data_sent():
		assert_has_signal(subject, "data_sent")

	func test_has_signal_key_pressed():
		assert_has_signal(subject, "key_pressed")

	func test_has_signal_size_changed():
		assert_has_signal(subject, "size_changed")

	func test_has_signal_bell():
		assert_has_signal(subject, "bell")

	## API Next.

	# Methods.

	func test_has_method_get_cursor_pos():
		assert_has_method_with_return_type("get_cursor_pos", TYPE_VECTOR2I)

	func test_has_method_get_cell_size():
		assert_has_method_with_return_type("get_cell_size", TYPE_VECTOR2)

	func test_has_method_write_with_response():
		assert_has_method_with_return_type("write", TYPE_STRING)

	# Enums.

	func test_has_enum_inverse_mode():
		assert_eq(described_class.INVERSE_MODE_INVERT, 0)
		assert_eq(described_class.INVERSE_MODE_SWAP, 1)

	## Other tests.

	func test_has_no_visible_children():
		# We add children like the bell timer for private use that should not
		# be visible outside of the node itself.
		assert_eq(subject.get_child_count(), 0)


class TestBell:
	extends TerminalTest

	func test_bell() -> void:
		watch_signals(subject)
		subject.bell_cooldown = 0
		subject.write(char(7))
		subject.write(char(0x07))
		subject.write("\a")
		subject.write("\u0007")
		subject.write("'Ask not for whom the \a tolls; it tolls for thee' - John Donne")
		assert_signal_emit_count(subject, "bell", 5)

	func test_bell_mute() -> void:
		watch_signals(subject)
		subject.bell_muted = true
		subject.write("\a")
		assert_signal_emit_count(subject, "bell", 0)

	func test_bell_cooldown() -> void:
		watch_signals(subject)
		subject.bell_cooldown = 10000
		subject.write("\a")
		subject.write("\a")
		assert_signal_emit_count(subject, "bell", 1)

	func test_change_cooldown_while_active() -> void:
		watch_signals(subject)
		subject.bell_cooldown = 10000
		subject.write("\a")
		subject.bell_cooldown = 0
		subject.write("\a")
		assert_signal_emit_count(subject, "bell", 2)

	func test_bell_unmute() -> void:
		watch_signals(subject)
		subject.bell_cooldown = 0
		subject.bell_muted = true
		subject.write("\a")
		assert_signal_emit_count(subject, "bell", 0)
		subject.bell_muted = false
		subject.write("\a")
		assert_signal_emit_count(subject, "bell", 1)


class TestCursorPos:
	extends TerminalTest

	func test_get_cursor_pos_initial():
		assert_eq(subject.get_cursor_pos(), Vector2i.ZERO)

	func test_get_cursor_pos_x():
		subject.write("_")
		assert_eq(subject.get_cursor_pos().x, 1)

	func test_get_cursor_pos_y():
		subject.write("_".repeat(subject.cols + 1))
		assert_eq(subject.get_cursor_pos().y, 1)


class TestWrite:
	extends TerminalTest

	func test_returns_response_when_input_contains_query():
		var response = subject.write("\u001b[6n")  # Query cursor position.
		assert_eq(response, "\u001b[1;1R")

	func test_returns_response_to_multiple_queries():
		var response = subject.write("\u001b[6n\u001b[5n")  # Query cursor position and status.
		assert_eq(response, "\u001b[1;1R\u001b[0n")

	func test_returns_response_to_multiple_queries_among_other_data():
		var response = subject.write("hello\r\nworld\u001b[6nother\r\ndata\u001b[5ntest")
		assert_eq(response, "\u001b[2;6R\u001b[0n")

	func test_data_sent_emitted_on_query():
		subject.write("\u001b[6n")
		assert_signal_emitted(subject, "data_sent")

	func test_data_sent_emitted_with_response():
		subject.write("\u001b[6n")
		assert_signal_emitted_with_parameters(
			subject, "data_sent", ["\u001b[1;1R".to_utf8_buffer()]
		)

	func test_data_sent_not_emitted_when_empty_string_written():
		subject.write("")
		assert_signal_emit_count(subject, "data_sent", 0)

	func test_returns_empty_string_when_no_response():
		var result = subject.write("hello")
		assert_eq(result, "")

	func test_write_accepts_packed_byte_array():
		var result = subject.write(PackedByteArray([0x68, 0x69]))  # "hi"
		assert_eq(result, "")
		assert_string_contains(subject.copy_all(), "hi")


class TestCopy:
	extends TerminalTest

	func test_copy_all_copies_the_entire_screen():
		var text = fill_screen()
		# The text will be wrapped over multiple lines and copy_all() preserves
		# these line wraps, therefore we need to strip them.
		assert_eq(subject.copy_all().replace("\n", ""), text)

	func test_copy_all_empty_screen():
		assert_eq(subject.copy_all(), "\n".repeat(subject.get_rows()))

	func test_copy_all_copies_the_scrollback_buffer():
		var text = fill_screen()
		text += fill_screen("B")
		text += fill_screen("C")
		assert_eq(subject.copy_all().replace("\n", ""), text)

	func test_copy_all_copies_unicode_text():
		var text = "ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿ"
		subject.write(text)
		assert_string_contains(subject.copy_all(), text)

	func test_copy_selection_when_nothing_selected():
		assert_eq(subject.copy_selection(), "")


class TestClear:
	extends TerminalTest

	func test_clear_an_empty_screen_changes_nothing():
		var empty_screen = subject.copy_all()
		subject.clear()
		var screen_after = subject.copy_all()
		assert_eq(screen_after, empty_screen)

	func test_copy_after_clear():
		subject.clear()
		subject.write("test")
		assert_string_contains(subject.copy_all(), "test")

	func test_clear_when_screen_is_full_clears_all_but_the_bottommost_row():
		fill_screen()
		var final_line = "THIS SHOULDN'T BE CLEARED"
		subject.write(final_line)
		subject.clear()
		var screen_after = subject.copy_all()
		var expected = final_line + "\n".repeat(subject.get_rows())
		assert_eq(screen_after, expected)


class TestSelect:
	extends TerminalTest

	# Use the behavior of TextEdit's select() method as a reference.
	var text_edit: TextEdit

	func assert_select_eq(argv, expected):
		text_edit.callv("select", argv)
		subject.callv("select", argv)
		assert_eq(
			expected,
			text_edit.get_selected_text(),
			"expected does not match reference implementation"
		)
		assert_eq(subject.copy_selection(), expected)

	func before_each():
		super.before_each()
		text_edit = TextEdit.new()
		text_edit.text = "0123456789\nABCDEFGHIJ\n)!@#$%^&*(\n\n\n\n\n\n"
		add_child_autofree(text_edit)
		subject.write("0123456789\r\nABCDEFGHIJ\r\n)!@#$%^&*(")

	func test_select_nothing():
		assert_select_eq([0, 0, 0, 0], "")

	func test_select_first_character():
		assert_select_eq([0, 0, 0, 1], "0")

	func test_select_last_character():
		assert_select_eq([2, 9, 2, 10], "(")

	func test_select_reverse_column():
		assert_select_eq([0, 6, 0, 1], "12345")

	func test_select_preceeds_column_bounds():
		assert_select_eq([0, -2, 0, -1], "")
		assert_select_eq([0, -2, 0, 0], "")
		assert_select_eq([0, -2, 0, 1], "0")

	func test_select_exceeds_column_bounds():
		assert_select_eq([0, 5, 0, 999], "56789")

	func test_select_first_row():
		assert_select_eq([0, 0, 0, 10], "0123456789")

	func test_select_second_row():
		assert_select_eq([1, 0, 1, 10], "ABCDEFGHIJ")

	func test_select_multiple_rows():
		assert_select_eq([0, 0, 1, 10], "0123456789\nABCDEFGHIJ")

	func test_select_rows_reverse():
		assert_select_eq([1, 5, 0, 0], "0123456789\nABCDE")

	func test_select_preceeds_row_bounds():
		assert_select_eq([-2, 0, -1, 10], "0123456789")
		assert_select_eq([-2, 0, 0, 10], "0123456789")
		assert_select_eq([-2, 0, 1, 10], "0123456789\nABCDEFGHIJ")

	func test_select_exceeds_row_bounds():
		assert_select_eq([1, 5, 999, 999], "FGHIJ\n)!@#$%^&*(\n\n\n\n\n\n")

	func test_wide_bounds():
		assert_select_eq([-999, -999, 999, 999], "0123456789\nABCDEFGHIJ\n)!@#$%^&*(\n\n\n\n\n\n")


class TestDECRQSS:
	extends TerminalTest

	func test_decrqss_returns_response_for_sgr_query():
		subject.write("\u001b[1;31mTEST")  # Set some attributes: bold + red foreground.
		var response = subject.write("\u001bP$qm\u001b\\")  # Send DECRQSS query for SGR state.
		assert_true(response.begins_with("\u001bP1$r"), "Response should start with DCS success")
		assert_true(response.ends_with("m\u001b\\"), "Response should end with SGR terminator")

	func test_decrqss_reports_basic_colors():
		subject.write("\u001b[31;44mTEST")  # Set red foreground (31) and blue background (44).
		var response = subject.write("\u001bP$qm\u001b\\")
		assert_true(response.contains(";31"), "Should report foreground color 31")
		assert_true(response.contains(";44"), "Should report background color 44")

	func test_decrqss_reports_extended_colors():
		subject.write("\u001b[107mTEST")  # Direct SGR 107 (bright white bg).
		var response = subject.write("\u001bP$qm\u001b\\")
		assert_true(
			response.contains(";107"), "SGR 107 should be reported as the original SGR code 107"
		)

	func test_decrqss_reports_attributes():
		subject.write("\u001b[1;3;4mTEST")  # Set bold, italic, underline.
		var response = subject.write("\u001bP$qm\u001b\\")
		assert_true(response.contains(";1"), "Should report bold attribute")
		assert_true(response.contains(";3"), "Should report italic attribute")
		assert_true(response.contains(";4"), "Should report underline attribute")


class TestMultipleInputs:
	# Tests for when Terminal is around other input nodes and arrow keys or TAB
	# key is pressed. Focus should not change to other inputs when pressing these
	# keys (same behaviour as TextEdit node).
	# See: https://github.com/lihop/godot-xterm/issues/51
	extends "res://addons/gut/test.gd"

	const KEYS := {
		KEY_LEFT = KEY_LEFT,
		KEY_UP = KEY_UP,
		KEY_RIGHT = KEY_RIGHT,
		KEY_DOWN = KEY_DOWN,
		KEY_TAB = KEY_TAB,
	}

	var terminal: Control

	func press_key(keycode: int, unicode := 0) -> void:
		var key_down = InputEventKey.new()
		key_down.keycode = keycode
		key_down.pressed = true
		Input.parse_input_event(key_down)
		await get_tree().create_timer(0.1).timeout
		var key_up = InputEventKey.new()
		key_up.keycode = keycode
		key_up.pressed = false
		Input.parse_input_event(key_up)

	func before_each():
		var scene := preload("../scenes/multiple_inputs.tscn").instantiate()
		add_child_autofree(scene)
		terminal = scene.find_child("Terminal")
		terminal.grab_focus()

	func test_terminal_keeps_focus_when_certain_keys_pressed():
		for key in KEYS.keys():
			press_key(KEYS[key])
			assert_true(
				terminal.has_focus(), "Terminal should still have focus after %s is pressed." % key
			)


class TestModifierKeys:
	# Tests for modifier key handling, particularly Ctrl+C and keyboard layout issues.
	# See: https://github.com/lihop/godot-xterm/issues/125
	extends TerminalTest

	func before_all():
		# Wait a frame, otherwise the first signal emitted for some reason is \e[D (left arrow) instead of expected control char.
		await wait_idle_frames(1)

	func press_key_with_modifiers(keycode: int, unicode := 0, modifiers := []) -> void:
		watch_signals(subject)
		subject.grab_focus()
		var key_event = InputEventKey.new()
		key_event.keycode = keycode
		key_event.unicode = unicode
		key_event.ctrl_pressed = KEY_CTRL in modifiers
		key_event.alt_pressed = KEY_ALT in modifiers
		key_event.shift_pressed = KEY_SHIFT in modifiers
		key_event.pressed = true
		Input.call_deferred("parse_input_event", key_event)

	func test_ctrl_keys_send_control_characters():
		const test_cases = [
			[KEY_AT, "@", 0x00, "NUL"],
			[KEY_A, "a", 0x01, "SOH"],
			[KEY_B, "b", 0x02, "STX"],
			[KEY_C, "c", 0x03, "ETX"],
			[KEY_D, "d", 0x04, "EOT"],
			[KEY_E, "e", 0x05, "ENQ"],
			[KEY_F, "f", 0x06, "ACK"],
			[KEY_G, "g", 0x07, "BEL"],
			[KEY_H, "h", 0x08, "BS"],
			[KEY_I, "i", 0x09, "HT"],
			[KEY_J, "j", 0x0A, "LF"],
			[KEY_K, "k", 0x0B, "VT"],
			[KEY_L, "l", 0x0C, "FF"],
			[KEY_M, "m", 0x0D, "CR"],
			[KEY_N, "n", 0x0E, "SO"],
			[KEY_O, "o", 0x0F, "SI"],
			[KEY_P, "p", 0x10, "DLE"],
			[KEY_Q, "q", 0x11, "DC1"],
			[KEY_R, "r", 0x12, "DC2"],
			[KEY_S, "s", 0x13, "DC3"],
			[KEY_T, "t", 0x14, "DC4"],
			[KEY_U, "u", 0x15, "NAK"],
			[KEY_V, "v", 0x16, "SYN"],
			[KEY_W, "w", 0x17, "ETB"],
			[KEY_X, "x", 0x18, "CAN"],
			[KEY_Y, "y", 0x19, "EM"],
			[KEY_Z, "z", 0x1A, "SUB"],
			[KEY_BRACKETLEFT, "[", 0x1B, "ESC"],
			[KEY_BACKSLASH, "\\", 0x1C, "FS"],
			[KEY_BRACKETRIGHT, "]", 0x1D, "GS"],
			[KEY_ASCIICIRCUM, "^", 0x1E, "RS"],
			[KEY_UNDERSCORE, "_", 0x1F, "US"],
			[KEY_QUESTION, "?", 0x7F, "DEL"],
		]
		for i in test_cases.size():
			var case = test_cases[i]
			var keycode = case[0]
			var char = case[1]
			var expected_control_char = case[2]
			var description = case[3]
			# On Windows, unicode is always 0 when Ctrl is pressed.
			var unicode = 0 if OS.get_name() == "Windows" else char.unicode_at(0)
			press_key_with_modifiers(keycode, unicode, [KEY_CTRL])
			await wait_for_signal(subject.data_sent, 1)
			var signal_params = get_signal_parameters(subject, "data_sent", i)
			assert_eq(
				signal_params[0],
				PackedByteArray([expected_control_char]),
				(
					"Ctrl+%s should send ASCII %s (%d)"
					% [char.to_upper(), description, expected_control_char]
				)
			)

	func test_ascii_prioritized_over_keysym():
		press_key_with_modifiers(KEY_YEN, "c".unicode_at(0), [KEY_CTRL])
		await wait_for_signal(subject.data_sent, 1)
		assert_eq(
			get_signal_parameters(subject, "data_sent", 0)[0],
			PackedByteArray([3]),
			"Ctrl+C should send ETX if ascii is 'c' (even if keysym is not KEY_C)"
		)

	func test_alt_arrow_keys_send_modified_escape_sequences():
		watch_signals(subject)
		press_key_with_modifiers(KEY_LEFT, 0, [KEY_ALT])
		await wait_for_signal(subject.data_sent, 1)
		assert_signal_emit_count(subject, "data_sent", 1)
		assert_eq(
			get_signal_parameters(subject, "data_sent", 0)[0],
			PackedByteArray([27, 91, 49, 59, 51, 68]),
			"Alt+LeftArrow should send ESC[1;3D"
		)

	func test_ctrl_arrow_keys_send_escape_sequences():
		press_key_with_modifiers(KEY_LEFT, 0, [KEY_CTRL])
		await wait_for_signal(subject.data_sent, 1)
		assert_eq(
			get_signal_parameters(subject, "data_sent", 0)[0],
			PackedByteArray([27, 91, 49, 59, 53, 68]),
			"Ctrl+LeftArrow should send ESC[1;5D"
		)

	func test_shift_arrow_keys_send_escape_sequences():
		press_key_with_modifiers(KEY_UP, 0, [KEY_SHIFT])
		await wait_for_signal(subject.data_sent, 1)
		assert_eq(
			get_signal_parameters(subject, "data_sent", 0)[0],
			PackedByteArray([27, 91, 49, 59, 50, 65]),
			"Shift+UpArrow should send ESC[1;2A"
		)

	func test_alt_function_keys_prepend_escape():
		watch_signals(subject)
		press_key_with_modifiers(KEY_F1, 0, [KEY_ALT])
		await wait_for_signal(subject.data_sent, 1)
		assert_signal_emit_count(subject, "data_sent", 2)
		var escape_signal = get_signal_parameters(subject, "data_sent", 0)[0]
		var f1_signal = get_signal_parameters(subject, "data_sent", 1)[0]
		assert_eq(escape_signal, PackedByteArray([27]), "Should send ESC first")
		assert_eq(f1_signal, PackedByteArray([27, 79, 80]), "Should send F1 sequence second")

	func test_shift_function_keys_send_alternate_sequences():
		press_key_with_modifiers(KEY_F1, 0, [KEY_SHIFT])
		await wait_for_signal(subject.data_sent, 1)
		assert_eq(
			get_signal_parameters(subject, "data_sent", 0)[0],
			PackedByteArray([27, 91, 50, 51, 126]),
			"Shift+F1 should send ESC[23~"
		)

	func test_ctrl_home_key():
		press_key_with_modifiers(KEY_HOME, 0, [KEY_CTRL])
		await wait_for_signal(subject.data_sent, 1)
		assert_eq(
			get_signal_parameters(subject, "data_sent", 0)[0],
			PackedByteArray([27, 91, 49, 59, 53, 72]),
			"Ctrl+Home should send ESC[1;5H"
		)

	func test_ctrl_end_key():
		press_key_with_modifiers(KEY_END, 0, [KEY_CTRL])
		await wait_for_signal(subject.data_sent, 1)
		assert_eq(
			get_signal_parameters(subject, "data_sent", 0)[0],
			PackedByteArray([27, 91, 49, 59, 53, 70]),
			"Ctrl+End should send ESC[1;5F"
		)

	func test_ctrl_alt_ignores_consumed_modifiers():
		# Issue 125: https://github.com/lihop/godot-xterm/issues/125
		press_key_with_modifiers(KEY_9, "]".unicode_at(0), [KEY_CTRL, KEY_ALT])
		await wait_for_signal(subject.data_sent, 1)
		assert_eq(
			get_signal_parameters(subject, "data_sent", 0)[0],
			PackedByteArray([93]),
			"Ctrl+Alt+9 should send ']' character"
		)

	func test_altgr_alone_produces_character():
		# Linux AltGr case: AltGr+9 sends ']' with no modifiers
		press_key_with_modifiers(KEY_9, "]".unicode_at(0), [])
		await wait_for_signal(subject.data_sent, 1)
		assert_eq(
			get_signal_parameters(subject, "data_sent", 0)[0],
			PackedByteArray([93]),
			"AltGr+9 should send ']' character"
		)

	func test_ctrl_altgr_adds_ctrl_escape():
		# Linux Ctrl+AltGr case: Ctrl+AltGr+9 sends '^]'
		press_key_with_modifiers(KEY_9, "]".unicode_at(0), [KEY_CTRL])
		await wait_for_signal(subject.data_sent, 1)
		assert_eq(
			get_signal_parameters(subject, "data_sent", 0)[0],
			PackedByteArray([0x1D]),
			"Ctrl+AltGr+9 should send Ctrl+] (GS) control character"
		)


class TestMouseTracking:
	extends TerminalTest

	var sent := PackedByteArray()

	func before_each():
		super.before_each()
		sent = PackedByteArray()
		subject.data_sent.connect(func(data): sent.append_array(data))

	func _click(button: int, pressed: bool, pos: Vector2, shift := false) -> void:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.shift_pressed = shift
		ev.position = pos
		subject._on_gui_input(ev)

	func _sent_string() -> String:
		var result := sent.get_string_from_ascii()
		sent = PackedByteArray()
		return result

	func test_no_report_when_tracking_disabled() -> void:
		_click(MOUSE_BUTTON_LEFT, true, subject.get_cell_size() / 2.0)
		await wait_process_frames(1)
		assert_eq(_sent_string(), "")

	func test_sgr_press_release_and_wheel() -> void:
		subject.write("\u001b[?1003h\u001b[?1006h")
		await wait_process_frames(1)
		var cell: Vector2 = subject.get_cell_size()
		_click(MOUSE_BUTTON_LEFT, true, cell / 2.0)
		await wait_process_frames(1)
		assert_string_contains(_sent_string(), "\u001b[<0;1;1M")
		_click(MOUSE_BUTTON_LEFT, false, cell / 2.0)
		await wait_process_frames(1)
		assert_string_contains(_sent_string(), "\u001b[<0;1;1m")
		_click(MOUSE_BUTTON_WHEEL_UP, true, cell * Vector2(2.5, 1.5))
		await wait_process_frames(1)
		assert_string_contains(_sent_string(), "\u001b[<64;3;2M")

	func test_shift_bypasses_tracking() -> void:
		subject.write("\u001b[?1003h\u001b[?1006h")
		await wait_process_frames(1)
		_click(MOUSE_BUTTON_LEFT, true, subject.get_cell_size() / 2.0, true)
		await wait_process_frames(1)
		assert_eq(_sent_string(), "")

	func test_no_report_after_tracking_disabled() -> void:
		subject.write("\u001b[?1003h\u001b[?1006h")
		subject.write("\u001b[?1003l\u001b[?1006l")
		await wait_process_frames(1)
		_click(MOUSE_BUTTON_LEFT, true, subject.get_cell_size() / 2.0)
		await wait_process_frames(1)
		assert_eq(_sent_string(), "")

	func test_shift_tab_sends_backtab_and_keeps_focus() -> void:
		var ev := InputEventKey.new()
		ev.keycode = KEY_BACKTAB
		ev.pressed = true
		ev.shift_pressed = true
		subject.grab_focus()
		subject.get_viewport().push_input(ev)
		await wait_process_frames(1)
		assert_string_contains(_sent_string(), "\u001b[Z")
		assert_true(subject.has_focus())

	func test_wheel_scrolls_via_arrow_keys_on_alternate_screen() -> void:
		subject.write("\u001b[?1049h")
		await wait_process_frames(1)
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_UP
		ev.pressed = true
		ev.position = Vector2(10, 10)
		subject._on_gui_input(ev)
		await wait_process_frames(1)
		assert_string_contains(_sent_string(), "\u001b[A")

	func test_wheel_does_not_send_arrow_keys_when_alternate_scroll_is_disabled() -> void:
		subject.write("\u001b[?1049h\u001b[?1007l")
		await wait_process_frames(1)
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_UP
		ev.pressed = true
		ev.position = Vector2(10, 10)
		subject._on_gui_input(ev)
		await wait_process_frames(1)
		assert_eq(_sent_string(), "")


class TestMouseSelection:
	extends TerminalTest

	func _motion(cell: Vector2i) -> void:
		var ev := InputEventMouseMotion.new()
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT
		ev.position = Vector2(cell) * subject.get_cell_size() + subject.get_cell_size() / 2.0
		subject._on_gui_input(ev)

	func _drag(from: Vector2i, to: Vector2i) -> void:
		_motion(from)
		_motion(to)

	func test_drag_selects_cells_left_to_right() -> void:
		subject.write("row 0\r\n0123456789")
		_drag(Vector2i(1, 1), Vector2i(4, 1))
		assert_eq(subject.copy_selection(), "1234")

	func test_drag_selects_cells_right_to_left() -> void:
		subject.write("row 0\r\n0123456789")
		_drag(Vector2i(4, 1), Vector2i(1, 1))
		assert_eq(subject.copy_selection(), "1234")


class TestSelectionUnderOutput:
	extends TerminalTest

	func _release() -> void:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = false
		subject._on_gui_input(ev)

	func _motion(cell: Vector2i) -> void:
		var ev := InputEventMouseMotion.new()
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT
		ev.position = Vector2(cell) * subject.get_cell_size() + subject.get_cell_size() / 2.0
		subject._on_gui_input(ev)

	func _fill_rows(prefix: String) -> void:
		for i in range(subject.get_rows()):
			subject.write("\u001b[%d;1H%s%02d" % [i + 1, prefix, i])

	func test_overwriting_the_selection_clears_it() -> void:
		subject.write("\u001b[?1049h")
		_fill_rows("ROW")
		subject.select(2, 0, 2, 5)
		subject.write("\u001b[3;1HNEW02")
		assert_eq(subject.copy_selection(), "")

	func test_rewriting_identical_text_clears_the_selection() -> void:
		subject.write("\u001b[?1049h")
		_fill_rows("ROW")
		subject.select(2, 0, 2, 5)
		subject.write("\u001b[3;1HROW02")
		assert_eq(subject.copy_selection(), "")

	func test_writing_elsewhere_keeps_the_selection() -> void:
		subject.write("\u001b[?1049h")
		_fill_rows("ROW")
		subject.select(2, 0, 2, 5)
		subject.write("\u001b[5;1HNEW04")
		assert_eq(subject.copy_selection(), "ROW02")

	func test_selection_scrolled_off_the_alternate_screen_is_cleared() -> void:
		subject.write("\u001b[?1049h")
		_fill_rows("ROW")
		subject.select(0, 0, 0, 5)
		subject.write("\u001b[1S\u001b[%d;1HBOTTOM" % subject.get_rows())
		assert_eq(subject.copy_selection(), "")

	func test_selection_scrolled_into_scrollback_is_kept() -> void:
		_fill_rows("ROW")
		subject.select(0, 0, 0, 5)
		subject.write("\r\n".repeat(subject.get_rows()))
		assert_eq(subject.copy_selection(), "ROW00")

	func test_output_during_a_drag_keeps_the_selected_text() -> void:
		_fill_rows("ROW")
		_motion(Vector2i(0, 2))
		_motion(Vector2i(4, 3))
		subject.write("\r\nMORE".repeat(3))
		_release()
		assert_eq(subject.copy_selection(), "ROW02\nROW03")


class TestKeyboardScrolling:
	# Tests for scrolling the scrollback buffer with the keyboard.
	# See: https://github.com/lihop/godot-xterm/issues/140
	extends TerminalTest

	func before_each():
		super.before_each()
		subject.grab_focus()
		await wait_idle_frames(1)

	func write_numbered_lines(count: int) -> void:
		for i in range(count):
			subject.write("line %d\r\n" % i)

	func press_key(keycode: int, modifiers := []) -> void:
		var key_event = InputEventKey.new()
		key_event.keycode = keycode
		key_event.ctrl_pressed = KEY_CTRL in modifiers
		key_event.shift_pressed = KEY_SHIFT in modifiers
		key_event.pressed = true
		subject.get_viewport().push_input(key_event)

	# Returns the number of the "line %d" line at the top of the visible screen.
	func first_visible_line_number() -> int:
		subject.select(0, 0, 0, subject.get_cols())
		var row = subject.copy_selection().strip_edges()
		return row.trim_prefix("line ").to_int()

	func test_ctrl_shift_up_scrolls_back_one_line():
		write_numbered_lines(subject.get_rows() + 10)
		var before = first_visible_line_number()
		press_key(KEY_UP, [KEY_CTRL, KEY_SHIFT])
		assert_eq(first_visible_line_number(), before - 1)

	func test_ctrl_shift_down_scrolls_forward_one_line():
		write_numbered_lines(subject.get_rows() + 10)
		var before = first_visible_line_number()
		press_key(KEY_UP, [KEY_CTRL, KEY_SHIFT])
		press_key(KEY_UP, [KEY_CTRL, KEY_SHIFT])
		press_key(KEY_DOWN, [KEY_CTRL, KEY_SHIFT])
		assert_eq(first_visible_line_number(), before - 1)

	func test_ctrl_shift_pageup_scrolls_back_one_page():
		var rows = subject.get_rows()
		write_numbered_lines(rows * 3)
		var before = first_visible_line_number()
		press_key(KEY_PAGEUP, [KEY_CTRL, KEY_SHIFT])
		assert_eq(first_visible_line_number(), before - rows)

	func test_ctrl_shift_pagedown_scrolls_forward_one_page():
		var rows = subject.get_rows()
		write_numbered_lines(rows * 3)
		var before = first_visible_line_number()
		press_key(KEY_PAGEUP, [KEY_CTRL, KEY_SHIFT])
		press_key(KEY_PAGEUP, [KEY_CTRL, KEY_SHIFT])
		press_key(KEY_PAGEDOWN, [KEY_CTRL, KEY_SHIFT])
		assert_eq(first_visible_line_number(), before - rows)

	func test_scroll_keys_are_not_sent_to_the_program():
		write_numbered_lines(subject.get_rows() + 10)
		press_key(KEY_UP, [KEY_CTRL, KEY_SHIFT])
		press_key(KEY_DOWN, [KEY_CTRL, KEY_SHIFT])
		press_key(KEY_PAGEUP, [KEY_CTRL, KEY_SHIFT])
		press_key(KEY_PAGEDOWN, [KEY_CTRL, KEY_SHIFT])
		await wait_idle_frames(2)
		assert_signal_emit_count(subject, "data_sent", 0)

	func test_other_keys_reset_scroll_position():
		write_numbered_lines(subject.get_rows() + 10)
		var bottom = first_visible_line_number()
		press_key(KEY_UP, [KEY_CTRL, KEY_SHIFT])
		assert_eq(first_visible_line_number(), bottom - 1)
		press_key(KEY_A)
		assert_eq(first_visible_line_number(), bottom)


class TestSize:
	extends TerminalTest

	func test_get_cols_positive():
		assert_gt(subject.get_cols(), 0)

	func test_get_rows_positive():
		assert_gt(subject.get_rows(), 0)

	func test_get_cell_size_positive():
		var cell = subject.get_cell_size()
		assert_gt(cell.x, 0.0)
		assert_gt(cell.y, 0.0)

	func test_size_changed_on_resize():
		watch_signals(subject)
		subject.size = Vector2(200, 100)
		assert_signal_emitted(subject, "size_changed")

	func test_size_changed_carries_vector2i():
		watch_signals(subject)
		subject.size = Vector2(200, 100)
		var params = get_signal_parameters(subject, "size_changed", 0)
		assert_not_null(params, "size_changed should have been emitted")
		assert_eq(typeof(params[0]), TYPE_VECTOR2I)

	func test_size_changed_dimensions_match_get_cols_rows():
		watch_signals(subject)
		subject.size = Vector2(400, 200)
		if OS.get_name() == "Windows":
			# The ConPTY resize notification is debounced over several frames.
			await wait_process_frames(70)
		var count = get_signal_emit_count(subject, "size_changed")
		assert_gt(count, 0, "size_changed should have been emitted")
		var params = get_signal_parameters(subject, "size_changed", count - 1)
		var reported: Vector2i = params[0]
		assert_eq(reported.x, subject.get_cols())
		assert_eq(reported.y, subject.get_rows())

	func test_cols_decrease_when_narrowed():
		subject.size = Vector2(800, 400)
		var wide_cols = subject.get_cols()
		subject.size = Vector2(200, 400)
		assert_lt(subject.get_cols(), wide_cols)

	func test_rows_decrease_when_shortened():
		subject.size = Vector2(400, 400)
		var tall_rows = subject.get_rows()
		subject.size = Vector2(400, 100)
		assert_lt(subject.get_rows(), tall_rows)


class TestWriteInput:
	extends TerminalTest

	func test_write_packed_byte_array():
		subject.write(PackedByteArray([0x41]))  # ASCII 'A'
		assert_string_contains(subject.copy_all(), "A")

	func test_write_packed_byte_array_escape_sequence():
		var response = subject.write(PackedByteArray([0x1B, 0x5B, 0x36, 0x6E]))  # ESC[6n
		assert_eq(response, "[1;1R")

	func test_write_utf8_multibyte():
		subject.write("こんにちは")
		assert_string_contains(subject.copy_all(), "こんにちは")


class TestCursorMovement:
	extends TerminalTest

	func test_cup_moves_cursor():
		subject.write("[3;5H")  # CSI 3;5 H = move to row 3, col 5
		assert_eq(subject.get_cursor_pos(), Vector2i(4, 2))

	func test_cuu_moves_cursor_up():
		subject.write("\r\n\r\n")  # Move down 2 rows
		subject.write("[2A")  # CSI 2 A = cursor up 2
		assert_eq(subject.get_cursor_pos().y, 0)

	func test_cuf_moves_cursor_right():
		subject.write("[5C")  # CSI 5 C = cursor right 5
		assert_eq(subject.get_cursor_pos().x, 5)

	func test_cub_moves_cursor_left():
		subject.write("[10C")  # Move right 10
		subject.write("[3D")  # CSI 3 D = cursor left 3
		assert_eq(subject.get_cursor_pos().x, 7)


class TestEraseSequences:
	extends TerminalTest

	func test_erase_in_line_from_cursor():
		subject.write("Hello World")
		subject.write("[6D")  # Move left 6 (cursor now at 'W')
		subject.write("[0K")  # CSI 0 K = erase from cursor to end of line
		assert_false(subject.copy_all().contains("World"))

	func test_erase_in_display_clears_screen():
		subject.write("Hello\r\nWorld")
		subject.write("[2J")  # CSI 2 J = erase entire display
		subject.write("[H")  # Move cursor home
		var content = subject.copy_all().strip_edges()
		assert_false(content.contains("Hello") or content.contains("World"))


class TestMaxScrollback:
	extends TerminalTest

	func test_has_property_max_scrollback():
		assert_has_property("max_scrollback", TYPE_INT)

	func test_max_scrollback_default_is_positive():
		assert_gt(subject.max_scrollback, 0)

	func test_max_scrollback_limits_copy_all():
		subject.max_scrollback = 5
		for i in range(50):
			subject.write("line %d\r\n" % i)
		var content = subject.copy_all()
		var line_count = content.split("\n").size()
		assert_lt(line_count, 40)


class TestInverseMode:
	extends TerminalTest

	func test_has_property_inverse_mode():
		assert_has_property("inverse_mode", TYPE_INT)

	func test_inverse_mode_default_is_invert():
		assert_eq(subject.inverse_mode, Terminal.INVERSE_MODE_INVERT)

	func test_inverse_mode_can_be_set_to_swap():
		subject.inverse_mode = Terminal.INVERSE_MODE_SWAP
		assert_eq(subject.inverse_mode, Terminal.INVERSE_MODE_SWAP)

	func test_inverse_mode_can_be_restored():
		subject.inverse_mode = Terminal.INVERSE_MODE_SWAP
		subject.inverse_mode = Terminal.INVERSE_MODE_INVERT
		assert_eq(subject.inverse_mode, Terminal.INVERSE_MODE_INVERT)


class TestAlternateScreen:
	extends TerminalTest

	func test_entering_alternate_screen_does_not_crash():
		subject.write("[?1049h")
		assert_true(true)

	func test_exiting_alternate_screen_does_not_crash():
		subject.write("[?1049h")
		subject.write("[?1049l")
		assert_true(true)

	func test_content_on_primary_screen_preserved():
		subject.write("primary content")
		subject.write("[?1049h")  # Switch to alt screen
		subject.write("alt content")
		subject.write("[?1049l")  # Switch back to primary
		assert_string_contains(subject.copy_all(), "primary content")

	func test_alt_screen_does_not_bleed_into_primary():
		subject.write("[?1049h")
		subject.write("alt content")
		subject.write("[?1049l")
		assert_false(subject.copy_all().contains("alt content"))


class TestKeyPressed:
	extends TerminalTest

	func press_key(keycode: int, unicode := 0, modifiers := []) -> void:
		watch_signals(subject)
		subject.grab_focus()
		var key_event = InputEventKey.new()
		key_event.keycode = keycode
		key_event.unicode = unicode
		key_event.ctrl_pressed = KEY_CTRL in modifiers
		key_event.shift_pressed = KEY_SHIFT in modifiers
		key_event.pressed = true
		Input.call_deferred("parse_input_event", key_event)

	func test_key_pressed_emitted_on_printable():
		press_key(KEY_A, "a".unicode_at(0))
		await wait_for_signal(subject.key_pressed, 1)
		assert_signal_emitted(subject, "key_pressed")

	func test_key_pressed_carries_string():
		press_key(KEY_A, "a".unicode_at(0))
		await wait_for_signal(subject.key_pressed, 1)
		var params = get_signal_parameters(subject, "key_pressed", 0)
		assert_eq(params[0], "a")

	func test_key_pressed_carries_event_object():
		press_key(KEY_A, "a".unicode_at(0))
		await wait_for_signal(subject.key_pressed, 1)
		var params = get_signal_parameters(subject, "key_pressed", 0)
		assert_is(params[1], InputEventKey)

	func test_key_pressed_and_data_sent_emit_together():
		press_key(KEY_B, "b".unicode_at(0))
		await wait_for_signal(subject.key_pressed, 1)
		assert_signal_emitted(subject, "data_sent")

	func test_modifier_key_alone_does_not_emit():
		press_key(KEY_CTRL)
		await wait_idle_frames(2)
		assert_signal_emit_count(subject, "key_pressed", 0)


class TestLinks:
	extends TerminalTest

	func before_all():
		await wait_idle_frames(1)

	func ctrl_click_at(position: Vector2) -> void:
		watch_signals(subject)
		subject.open_links_on_click = false
		var mb = InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = true
		mb.ctrl_pressed = true
		mb.position = position
		subject._on_gui_input(mb)
		subject.open_links_on_click = true

	func hover_at(position: Vector2) -> void:
		var mm = InputEventMouseMotion.new()
		mm.position = position
		subject._on_gui_input(mm)

	func url_position() -> Vector2:
		# "Visit https://example.com for info" - URL starts at column 6.
		var cell = subject.get_cell_size()
		return Vector2(cell.x * 6 + 1, cell.y * 0 + 1)

	func test_has_signal_link_activated():
		assert_has_signal(subject, "link_activated")

	func test_has_property_open_links_on_click():
		assert_has_property_with_default_value("open_links_on_click", true)

	func test_link_activated_emitted_on_ctrl_click():
		subject.write("Visit https://example.com for info")
		ctrl_click_at(url_position())
		assert_signal_emitted(subject, "link_activated")

	func test_link_activated_carries_url():
		subject.write("Visit https://example.com for info")
		ctrl_click_at(url_position())
		var params = get_signal_parameters(subject, "link_activated", 0)
		assert_not_null(params)
		assert_eq(params[0], "https://example.com")

	func test_no_link_signal_when_ctrl_click_on_plain_text():
		subject.write("Hello World")
		ctrl_click_at(Vector2(2, 2))
		assert_signal_emit_count(subject, "link_activated", 0)

	func test_cursor_changes_to_pointing_hand_on_url_hover():
		subject.write("Visit https://example.com for info")
		hover_at(url_position())
		assert_eq(subject.get_default_cursor_shape(), Control.CURSOR_POINTING_HAND)

	func test_cursor_resets_when_leaving_url():
		subject.write("Visit https://example.com for info")
		hover_at(url_position())
		hover_at(Vector2(1, 1))
		assert_eq(subject.get_default_cursor_shape(), Control.CURSOR_ARROW)

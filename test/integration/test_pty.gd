class_name PtyTest extends GodotXtermTest


func get_described_class():
	return PTY


static func shell() -> String:
	return "cmd.exe" if OS.get_name() == "Windows" else "sh"


static func shell_args(script: String) -> Array:
	return ["/c", script] if OS.get_name() == "Windows" else ["-c", script]


# A command that keeps running and producing output until it is killed.
static func busy_script() -> String:
	if OS.get_name() == "Windows":
		return "for /l %i in (0,0,1) do @echo x"
	return "yes"


# A command that stays alive without producing output until it is killed.
static func idle_script() -> String:
	if OS.get_name() == "Windows":
		return "ping -n 100 127.0.0.1 > nul"
	return "sleep 100"


func fork_script(script: String) -> void:
	subject.call_deferred("fork", shell(), shell_args(script))


func test_fork_succeeds():
	var err = subject.fork(shell())
	assert_eq(err, OK)


func test_fork_emits_data_received():
	fork_script("echo hello")
	await wait_for_signal(subject.data_received, 5)
	assert_signal_emitted(subject, "data_received")


func test_pty_terminal_connection_across_node_hierarchies():
	var scene = add_child_autofree(preload("res://test/scenes/pty_and_terminal.tscn").instantiate())
	await wait_idle_frames(1)

	for layout_name in ["PTYChild", "PTYSiblingAbove", "PTYSiblingBelow"]:
		var pty = scene.get_node(layout_name).find_child("PTY")
		var terminal = scene.get_node(layout_name).find_child("Terminal")
		assert_not_null(pty, "PTY should exist in layout " + layout_name)
		assert_not_null(terminal, "Terminal should exist in layout " + layout_name)
		var resolved_terminal = pty.get_node_or_null(pty.terminal_path)
		assert_eq(
			resolved_terminal,
			terminal,
			"PTY should resolve terminal_path to correct Terminal in layout " + layout_name
		)


func test_pty_terminal_size_sync_on_fork():
	var scene = add_child_autofree(preload("res://test/scenes/pty_and_terminal.tscn").instantiate())
	await wait_idle_frames(2)

	var pty = scene.get_node("PTYChild").find_child("PTY")
	var terminal = scene.get_node("PTYChild").find_child("Terminal")

	pty.set_terminal_path(pty.terminal_path)
	await wait_idle_frames(1)

	assert_eq(
		pty.cols, terminal.cols, "PTY cols should match Terminal cols after setting terminal_path"
	)
	assert_eq(
		pty.rows, terminal.rows, "PTY rows should match Terminal rows after setting terminal_path"
	)


func test_emits_exited_signal_when_child_process_exits():
	fork_script("exit 0")
	await wait_for_signal(subject.exited, 5)
	assert_signal_emitted(subject, "exited")


func test_emits_exit_code_on_success():
	fork_script("exit 0")
	await wait_for_signal(subject.exited, 5)
	assert_signal_emitted_with_parameters(subject, "exited", [0, 0])


func test_emits_exit_code_on_failure():
	fork_script("exit 1")
	await wait_for_signal(subject.exited, 5)
	assert_signal_emitted_with_parameters(subject, "exited", [1, 0])


func test_emits_exited_on_kill():
	subject.call("fork", shell(), shell_args(idle_script()))
	await wait_idle_frames(1)
	subject.call_deferred("kill", PTY.IPCSIGNAL_SIGKILL)
	await wait_for_signal(subject.exited, 5)
	assert_signal_emitted(subject, "exited")


func test_fork_after_exit_succeeds():
	fork_script("exit 0")
	await wait_for_signal(subject.exited, 5)
	var err = subject.fork(shell(), shell_args("echo refork-ok"))
	assert_eq(err, OK)
	await wait_for_signal(subject.data_received, 5)
	assert_signal_emitted(subject, "data_received")


# Regression test for #170: concurrent uv_loop access from the PTY thread and
# the main thread aborted the process.
func test_writes_from_main_thread_while_pty_thread_runs():
	fork_script(busy_script())
	await wait_idle_frames(2)
	for i in 500:
		subject.write("x")
		if i % 100 == 0:
			await wait_idle_frames(1)
	subject.call_deferred("kill", PTY.IPCSIGNAL_SIGKILL)
	await wait_for_signal(subject.exited, 5)
	assert_true(true, "No crash after 500 concurrent main-thread writes")


func process_handle_count() -> int:
	var output := []
	var err := OS.execute(
		"powershell",
		["-NoProfile", "-Command", "(Get-Process -Id %d).HandleCount" % OS.get_process_id()],
		output
	)
	assert_eq(err, OK, "could not read the process handle count")
	return int(output[0].strip_edges())


# Polls instead of using wait_for_signal, which stalls the GUT run when the
# emitting PTY is freed afterwards.
func fork_and_wait_for_exit(pty: PTY, file: String, args: Array) -> void:
	var exited := [false]
	pty.exited.connect(func(_code, _signal): exited[0] = true)
	assert_eq(pty.fork(file, args), OK)
	var frames := 0
	while not exited[0] and frames < 300:
		await wait_idle_frames(1)
		frames += 1
	assert_true(exited[0], "child did not exit")


# Each fork leaked the child's process and thread handles, its exit watcher
# thread and the PTY's libuv loop.
func test_fork_does_not_leak_handles():
	if OS.get_name() != "Windows":
		pending("Windows only")
		return
	var runs := 30
	var before := process_handle_count()
	for i in runs:
		var pty := PTY.new()
		add_child(pty)
		await fork_and_wait_for_exit(pty, shell(), shell_args("exit 0"))
		pty.free()
		await wait_idle_frames(1)
	await wait_seconds(1)
	var growth := process_handle_count() - before
	assert_lt(growth, runs / 2, "handles grew by %d over %d forks" % [growth, runs])


# Repeated resizing used to crash the terminal on Windows (TODO(ast)).
func test_repeated_resize_does_not_crash():
	subject.call("fork", shell(), shell_args(busy_script()))
	await wait_idle_frames(2)
	for i in 300:
		subject.resize(20 + i % 120, 5 + i % 40)
		if i % 50 == 0:
			await wait_idle_frames(1)
	assert_eq(subject.cols, 20 + 299 % 120)
	subject.call_deferred("kill", PTY.IPCSIGNAL_SIGKILL)
	await wait_for_signal(subject.exited, 5)


# The reader thread stops reading once 1 MiB of output is waiting to be
# emitted, and freeing the PTY then has to wake it before joining it.
func test_free_with_full_read_buffer_does_not_hang():
	if OS.get_name() == "Windows":
		pending("needs a command that outputs 1 MiB within a frame")
		return
	var pty := PTY.new()
	add_child(pty)
	assert_eq(pty.fork(shell(), shell_args(busy_script())), OK)
	OS.delay_msec(2000)
	pty.free()
	assert_false(is_instance_valid(pty), "PTY was not freed")


func test_resize_with_degenerate_sizes_does_not_crash():
	subject.call("fork", shell(), shell_args(idle_script()))
	await wait_idle_frames(2)
	for size in [Vector2i(1, 1), Vector2i(0, 0), Vector2i(1000, 1000), Vector2i(80, 24)]:
		subject.resize(size.x, size.y)
	subject.call_deferred("kill", PTY.IPCSIGNAL_SIGKILL)
	await wait_for_signal(subject.exited, 5)
	assert_signal_emitted(subject, "exited")


func test_resize_after_exit_does_not_crash():
	fork_script("exit 0")
	await wait_for_signal(subject.exited, 5)
	for i in 50:
		subject.resize(30 + i, 10 + i)
	assert_true(true, "No crash resizing after the child exited")


# Forks and returns everything the child printed, with escape sequences removed.
func run_and_capture(file: String, args: Array, cwd := ".", exit_timeout := 10) -> String:
	var output := [""]
	subject.data_received.connect(func(data): output[0] += data.get_string_from_utf8())
	assert_eq(subject.fork(file, args, cwd), OK)
	await wait_for_signal(subject.exited, exit_timeout)
	assert_signal_emitted(subject, "exited", "%s did not exit within %d s" % [file, exit_timeout])
	await wait_idle_frames(2)
	var plain := RegEx.create_from_string("\u001b\\[[0-9;?]*[A-Za-z]")
	return plain.sub(output[0], "", true)


func test_arguments_containing_spaces_are_passed_intact():
	if OS.get_name() != "Windows":
		pending("Windows only")
		return
	var script := ProjectSettings.globalize_path("user://xterm_args.ps1")
	var file := FileAccess.open(script, FileAccess.WRITE)
	file.store_string('Write-Output "count=$($args.Count)"\n')
	file.close()
	# Windows PowerShell can take over 20 s to start on some CI runners.
	var output := await run_and_capture(
		"powershell",
		["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script, "a b", "c"],
		".",
		60
	)
	DirAccess.remove_absolute(script)
	assert_string_contains(output, "count=2")


func test_cmd_command_string_with_quotes_is_passed_verbatim():
	if OS.get_name() != "Windows":
		pending("Windows only")
		return
	var output := await run_and_capture("cmd.exe", ["/c", 'echo "hi there" & echo done'])
	assert_string_contains(output, '"hi there"')
	assert_string_contains(output, "done")


func test_non_ascii_cwd():
	if OS.get_name() != "Windows":
		pending("Windows only")
		return
	var dir := ProjectSettings.globalize_path("user://xterm_\u00e9\u65e5\u672c")
	DirAccess.make_dir_recursive_absolute(dir)
	var output := await run_and_capture("cmd.exe", ["/c", "cd"], dir)
	DirAccess.remove_absolute(dir)
	assert_string_contains(output, "xterm_\u00e9\u65e5\u672c")


func test_non_ascii_environment_value():
	if OS.get_name() != "Windows":
		pending("Windows only")
		return
	subject.env["XTERM_TEST"] = "h\u00e9llo\u65e5\u672c"
	var output := await run_and_capture("cmd.exe", ["/c", "echo", "%XTERM_TEST%"])
	assert_string_contains(output, "h\u00e9llo\u65e5\u672c")


func proc_entry_count(kind: String) -> int:
	var output := []
	OS.execute("sh", ["-c", "ls /proc/%d/%s | wc -l" % [OS.get_process_id(), kind]], output)
	return int(output[0].strip_edges())


# Each PTY used to leave a libuv loop (an epoll and an eventfd descriptor) behind.
func test_fork_does_not_leak_descriptors():
	if OS.get_name() == "Windows" or not DirAccess.dir_exists_absolute("/proc/self/fd"):
		pending("Needs /proc")
		return
	var runs := 30
	var fds_before := proc_entry_count("fd")
	var threads_before := proc_entry_count("task")
	for i in runs:
		var pty := PTY.new()
		add_child(pty)
		await fork_and_wait_for_exit(pty, "sh", ["-c", "exit 0"])
		pty.free()
		await wait_idle_frames(1)
	await wait_seconds(1)
	var fd_growth := proc_entry_count("fd") - fds_before
	var thread_growth := proc_entry_count("task") - threads_before
	assert_lt(fd_growth, runs / 2, "descriptors grew by %d over %d forks" % [fd_growth, runs])
	assert_lt(thread_growth, runs / 2, "threads grew by %d over %d forks" % [thread_growth, runs])


class TestNoThreads:
	extends PtyTest

	func before_each():
		super.before_each()
		subject.use_threads = false

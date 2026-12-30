extends Logger
## Captures every engine / script error raised while a bot plays, so each one can
## be filed as a bug with the goal and place where it happened.
## Loggers can be called from worker threads, hence the mutex.

var _mutex := Mutex.new()
var _queue: Array = []
var _dropped := 0

const MAX_QUEUED := 400


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	var trace: Array = []
	for bt: ScriptBacktrace in script_backtraces:
		for i in mini(bt.get_frame_count(), 6):
			trace.append("%s:%d in %s" % [bt.get_frame_file(i), bt.get_frame_line(i), bt.get_frame_function(i)])
	_mutex.lock()
	if _queue.size() < MAX_QUEUED:
		_queue.append({"function": function, "file": file, "line": line, "code": code,
			"rationale": rationale, "type": error_type, "trace": trace})
	else:
		_dropped += 1
	_mutex.unlock()


func _log_message(_message: String, _error: bool) -> void:
	pass


func drain() -> Array:
	_mutex.lock()
	var out := _queue
	_queue = []
	_mutex.unlock()
	return out


func dropped() -> int:
	return _dropped

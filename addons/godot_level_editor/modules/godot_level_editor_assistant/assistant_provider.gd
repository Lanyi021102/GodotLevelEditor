@tool
extends Node

signal completed(result: Dictionary)
signal failed(message: String)

const REQUEST_TIMEOUT_SECONDS := 180
const MAX_RESPONSE_BYTES := 1024 * 1024
const DEFAULT_MODEL := "gpt-6.1-sol"
const OPERATION_FIELDS := ["alias", "kind", "node_id", "from", "from_port", "to", "to_port", "edge_id", "preset", "name", "event_id"]
const OPERATIONS := ["add_node", "set_node_params", "connect", "disconnect", "add_npc", "add_mechanism", "create_task"]
const INSTRUCTIONS := """你是 GodotLevelEditor 的制作助手。用户在编辑器里选择任务、关卡和资源，你只能读本请求中的 JSON 快照并给建议。不要读写文件、调用工具或自行执行操作。
使用用户的语言简短回复。检查时只报告明确的配置问题和改法；如果没有问题，message 用空字符串。先复用 scene 中已有的对象与能力，只在确实需要新增资源时提出。不要列出正常配置、没用上的字段或可复用资源总表。
新增或修改都在 operations 返回待确认的建议，message 简短说明名称、用途、连到哪里或放在哪里。只说准备怎么做，不要声称已经修改。缺少必要信息时问一个具体问题。只查看或诊断时不返回改动，focus_node 可给出真实已有节点 ID，便于定位。
只用上下文中出现的节点类型、参数名、端口和资源引用。每个改动包含 type：
- add_node：kind、params_json，可附本次建议内唯一的 alias。后续 connect 可用 alias 引用新建节点。
- set_node_params：node_id、params_json；params_json 是参数字典的 JSON 字符串。
- connect：from、from_port、to、to_port。
- disconnect：edge_id。
- add_npc 或 add_mechanism：preset 是 placeable_assets 中准确的 catalog_id；name 可选，position 可选三维坐标 [x,y,z]，省略时由作者用现有摆放工具选位置。add_npc 可用 allow_conversation 表示允许交谈。
- create_task：仅当用户明确要求新建任务时用 name 新建本关卡任务草稿，已存在的任务继续用节点操作。只有用户明确选择上下文中的 event_id 时才填写；create_task 必须作为本次的唯一操作，草稿建立后再为它编排节点。
其它字段用 null。没有操作用 []，没有定位对象用空字符串。不要编造节点 ID、素材、配置、运行结果或可用的端口。历史建议不代表已经执行，以当前快照为准。
"""

var _generation := 0
var _http: HTTPRequest
var _http_url := ""
var _http_headers := PackedStringArray()
var _http_body: Dictionary = {}
var _http_retried := false
var _pid := -1
var _codex_folder := ""
var _deadline := 0
var _response_delivered := false


func _ready() -> void:
	set_process(false)


func request(context: Dictionary, history: Array, prompt: String, settings: Dictionary) -> void:
	cancel()
	var turns: Array[Dictionary] = []
	for value in history.slice(maxi(0, history.size() - 16)):
		if value is Dictionary and str(value.get("role", "")) in ["user", "assistant"]:
			turns.append({"role": value.role, "content": str(value.get("content", value.get("text", "")))})
	var input := JSON.stringify({"context": context, "history": turns, "request": prompt})
	var mode := str(settings.get("provider", "codex"))
	match mode:
		"codex": _start_codex(input, settings)
		"api": _start_api(input, settings)
		_: _defer_failure("请在制作助手设置里选择连接方式。")


func cancel() -> void:
	_generation += 1
	_clear_http()
	if _pid > 0 and OS.is_process_running(_pid):
		if OS.get_name() == "Windows":
			# PowerShell owns the Windows Codex child. Stop the whole process tree.
			var stop_result := OS.execute("taskkill.exe", ["/PID", str(_pid), "/T", "/F"], [], false, false)
			if stop_result != 0 and OS.is_process_running(_pid):
				OS.kill(_pid)
		else:
			OS.kill(_pid)
	_clear_codex()


func _exit_tree() -> void:
	cancel()


func _start_codex(input: String, settings: Dictionary) -> void:
	var executable := _find_codex(str(settings.get("codex_path", "")))
	if executable.is_empty():
		_defer_failure("找不到本机 Codex。请在设置里指定 Codex 可执行文件。")
		return
	# Use a fresh directory outside the project. Codex gets the supplied snapshot through stdin.
	var scratch := OS.get_cache_dir().path_join("godot_level_editor").path_join("assistant")
	var salt := Crypto.new().generate_random_bytes(8).hex_encode()
	_codex_folder = scratch.path_join("%d-%s" % [OS.get_process_id(), salt])
	if DirAccess.make_dir_recursive_absolute(_codex_folder) != OK:
		_clear_codex()
		_defer_failure("无法建立制作助手的本机临时目录。")
		return
	if OS.get_name() != "Windows":
		FileAccess.set_unix_permissions(_codex_folder, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER)
	var prompt_path := _codex_folder.path_join("request.txt")
	var schema_path := _codex_folder.path_join("schema.json")
	var error_path := _codex_folder.path_join("stderr.txt")
	if not _write_text(prompt_path, "%s\n编辑器快照和本轮请求：\n%s" % [INSTRUCTIONS, input]) or not _write_text(schema_path, JSON.stringify(_output_schema())):
		_clear_codex()
		_defer_failure("无法写入制作助手的本机请求。")
		return
	var model := str(settings.get("model", DEFAULT_MODEL)).strip_edges()
	if model.is_empty():
		model = DEFAULT_MODEL
	var args := PackedStringArray([
		"-a", "never", "exec", "--sandbox", "read-only", "--ephemeral",
		"--ignore-user-config", "--ignore-rules", "--skip-git-repo-check", "--cd", _codex_folder,
		"--disable", "shell_tool", "--disable", "hooks", "--disable", "plugins",
		"--disable", "remote_plugin", "--disable", "multi_agent", "--disable", "multi_agent_v2",
		"-c", 'web_search="disabled"', "-c", "model_reasoning_effort=%s" % JSON.stringify(_effort(settings)),
		"--model", model, "--color", "never", "--output-schema", schema_path,
		"--output-last-message", _codex_folder.path_join("response.json"), "-",
	])
	if OS.get_name() == "Windows":
		var quoted_args := PackedStringArray()
		for arg in args:
			quoted_args.append(_powershell_literal(arg))
		var script := "$ErrorActionPreference='Continue'; $OutputEncoding=[Text.UTF8Encoding]::new($false); [Console]::OutputEncoding=$OutputEncoding; [IO.File]::ReadAllText(%s,[Text.Encoding]::UTF8) | & %s %s > $null 2> %s; exit $LASTEXITCODE" % [_powershell_literal(prompt_path), _powershell_literal(executable), " ".join(quoted_args), _powershell_literal(error_path)]
		_pid = OS.create_process("powershell.exe", ["-NoProfile", "-NonInteractive", "-EncodedCommand", Marshalls.raw_to_base64(script.to_utf16_buffer())], false)
	else:
		# Shell receives only positional paths and arguments. The prompt never enters argv.
		var shell_args := PackedStringArray(["-c", 'input="$1"; errors="$2"; shift 2; exec "$@" < "$input" > /dev/null 2> "$errors"', "gle-assistant", prompt_path, error_path, executable])
		shell_args.append_array(args)
		_pid = OS.create_process("/bin/sh", shell_args, false)
	if _pid <= 0:
		_clear_codex()
		_defer_failure("本机 Codex 无法启动。请检查可执行文件路径。")
		return
	_deadline = Time.get_ticks_msec() + REQUEST_TIMEOUT_SECONDS * 1000
	set_process(true)


func _process(_delta: float) -> void:
	if _pid <= 0:
		return
	if Time.get_ticks_msec() >= _deadline:
		var delivered := _response_delivered
		cancel()
		if not delivered:
			failed.emit("本机 Codex 响应超时。请检查连接后重试。")
		return
	var running := OS.is_process_running(_pid)
	if _response_delivered:
		if not running:
			_clear_codex()
		return
	var response_path := _codex_folder.path_join("response.json")
	if running and not FileAccess.file_exists(response_path):
		return
	var response := FileAccess.open(response_path, FileAccess.READ)
	var payload := ""
	if response != null:
		if response.get_length() <= MAX_RESPONSE_BYTES:
			payload = response.get_as_text()
		response.close()
	if running:
		# Codex publishes its final JSON before the process finishes closing. A complete
		# object can be delivered immediately while the subprocess closes independently.
		if payload.is_empty() or not JSON.parse_string(payload) is Dictionary:
			return
		_response_delivered = true
		_deadline = Time.get_ticks_msec() + 10000
		_receive_payload(payload)
		return
	var exit_code := OS.get_process_exit_code(_pid)
	var error_text := _codex_failure(_read_error_tail())
	_clear_codex()
	if exit_code != 0 and payload.strip_edges().is_empty():
		failed.emit(error_text)
		return
	_receive_payload(payload)


func _start_api(input: String, settings: Dictionary) -> void:
	var endpoint := str(settings.get("api_url", "")).strip_edges().trim_suffix("/")
	if endpoint == "https://api.openai.com":
		endpoint += "/v1"
	var key := str(settings.get("api_key", "")).strip_edges()
	var openai_endpoint := endpoint in ["https://api.openai.com/v1", "https://api.openai.com/v1/chat/completions"]
	if key.is_empty() and openai_endpoint:
		key = OS.get_environment("OPENAI_API_KEY").strip_edges()
		if key.is_empty():
			_defer_failure("请填写会话 API Key，或为 Godot 设置 OPENAI_API_KEY。")
			return
	var model := str(settings.get("api_model", "")).strip_edges()
	if model.is_empty():
		_defer_failure("请在制作助手设置里填写 API 模型 ID。")
		return
	if not (endpoint.begins_with("https://") or endpoint.begins_with("http://")) or endpoint.contains("?") or endpoint.contains("#"):
		_defer_failure("请填写有效的模型 API 地址。")
		return
	var host := endpoint.get_slice("://", 1).get_slice("/", 0)
	if host.is_empty() or host.contains("@"):
		_defer_failure("请填写有效的模型 API 地址。")
		return
	if key.contains("\n") or key.contains("\r"):
		_defer_failure("API Key 格式不正确。")
		return
	if endpoint.begins_with("http://") and not key.is_empty():
		var loopback := host.get_slice(":", 0) in ["localhost", "127.0.0.1"] or host == "[::1]" or host.begins_with("[::1]:")
		if not loopback:
			_defer_failure("发送 API Key 需要 HTTPS 地址。")
			return
	_http_url = endpoint if endpoint.ends_with("/chat/completions") else endpoint + "/chat/completions"
	_http_headers = PackedStringArray(["Content-Type: application/json"])
	if not key.is_empty():
		_http_headers.append("Authorization: Bearer " + key)
	_http_body = {
		"model": model,
		"reasoning_effort": _effort(settings),
		"response_format": {"type": "json_object"},
		"messages": [
			{"role": "system", "content": INSTRUCTIONS + "按以下 JSON schema 只输出 JSON：\n" + JSON.stringify(_output_schema())},
			{"role": "user", "content": input},
		],
	}
	_send_api()


func _send_api() -> void:
	_http = HTTPRequest.new()
	_http.timeout = REQUEST_TIMEOUT_SECONDS
	_http.body_size_limit = MAX_RESPONSE_BYTES
	_http.max_redirects = 0
	_http.use_threads = true
	add_child(_http)
	_http.request_completed.connect(_on_api_completed.bind(_http))
	if _http.request(_http_url, _http_headers, HTTPClient.METHOD_POST, JSON.stringify(_http_body)) != OK:
		_clear_http()
		_defer_failure("无法连接模型 API。请检查地址。")


func _on_api_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, source: HTTPRequest) -> void:
	if _http != source:
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if result == HTTPRequest.RESULT_SUCCESS and code == 400 and not _http_retried and data is Dictionary and data.get("error") is Dictionary:
		var error: Dictionary = data.error
		var param := str(error.get("param", ""))
		var description := str(error.get("message", "")).to_lower()
		if param in ["reasoning_effort", "response_format"] or ((description.contains("unsupported") or description.contains("unknown")) and (description.contains("reasoning_effort") or description.contains("response_format"))):
			_http_retried = true
			_http_body.erase("reasoning_effort")
			_http_body.erase("response_format")
			_http.queue_free()
			_send_api()
			return
	_clear_http()
	if result == HTTPRequest.RESULT_TIMEOUT:
		failed.emit("模型 API 响应超时。请稍后重试。")
		return
	if result != HTTPRequest.RESULT_SUCCESS:
		failed.emit("模型 API 连接失败。请检查网络和设置。")
		return
	if code == 401 or code == 403:
		failed.emit("模型 API 拒绝访问。请检查 API Key 和模型权限。")
		return
	if code == 429:
		failed.emit("模型 API 已达到限额或请求频率过高。")
		return
	if code < 200 or code >= 300:
		failed.emit("模型 API 请求失败（HTTP %d）。请检查地址和模型 ID。" % code)
		return
	if not data is Dictionary or not data.get("choices") is Array or data.choices.is_empty() or not data.choices[0] is Dictionary or not data.choices[0].get("message") is Dictionary:
		failed.emit("模型 API 未返回可读取的回复。")
		return
	var content: Variant = data.choices[0].message.get("content", "")
	if content is Array:
		var parts := PackedStringArray()
		for part in content:
			if part is Dictionary and part.get("text") is String:
				parts.append(part.text)
		content = "".join(parts)
	_receive_payload(str(content))


func _receive_payload(payload: String) -> void:
	var text := payload.strip_edges()
	if text.begins_with("```") and text.ends_with("```"):
		var header := text.find("\n")
		if header > 0:
			text = text.substr(header + 1, text.length() - header - 4).strip_edges()
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not parsed is Dictionary or not parsed.get("operations") is Array or not parsed.get("message") is String:
		failed.emit("模型没有返回可用的制作建议，请重试。")
		return
	var operations: Array[Dictionary] = []
	for operation in parsed.operations:
		if not operation is Dictionary or not str(operation.get("type")) in OPERATIONS:
			failed.emit("制作建议里有无法识别的改动，请重试。")
			return
		var item := {"type": operation.type}
		for field: String in OPERATION_FIELDS:
			if operation.get(field) is String:
				item[field] = operation[field]
		if operation.get("position") is Array:
			item.position = operation.position
		if operation.type == "add_npc" and operation.get("allow_conversation") is bool:
			item.allow_conversation = operation.allow_conversation
		if operation.type in ["add_node", "set_node_params"]:
			var params: Variant = operation.get("params", {})
			if operation.get("params_json") is String:
				var param_text: String = operation.params_json
				params = JSON.parse_string(param_text) if not param_text.strip_edges().is_empty() else {}
			if not params is Dictionary:
				failed.emit("制作建议里的节点参数格式不正确，请重试。")
				return
			item.params = params
		operations.append(item)
	completed.emit({"message": parsed.message, "operations": operations, "focus_node": str(parsed.get("focus_node", "")) if parsed.get("focus_node") is String else ""})


func _clear_http() -> void:
	if is_instance_valid(_http):
		_http.cancel_request()
		_http.queue_free()
	_http = null
	_http_url = ""
	_http_headers = PackedStringArray()
	_http_body = {}
	_http_retried = false


func _clear_codex() -> void:
	set_process(false)
	_pid = -1
	_deadline = 0
	_response_delivered = false
	if not _codex_folder.is_empty():
		for filename in ["request.txt", "schema.json", "response.json", "stderr.txt"]:
			var path := _codex_folder.path_join(filename)
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(_codex_folder)
		_codex_folder = ""


func _read_error_tail() -> String:
	var file := FileAccess.open(_codex_folder.path_join("stderr.txt"), FileAccess.READ)
	if file == null:
		return ""
	var size := file.get_length()
	file.seek(maxi(0, size - 8192))
	var bytes := file.get_buffer(mini(size, 8192))
	file.close()
	# Windows PowerShell may have written a UTF-16LE log. Only examine diagnostic ASCII phrases.
	var ascii := PackedByteArray()
	for byte in bytes:
		if byte > 0 and byte < 128:
			ascii.append(byte)
	return ascii.get_string_from_ascii()


func _defer_failure(message: String) -> void:
	_emit_failure.call_deferred(_generation, message)


func _emit_failure(generation: int, message: String) -> void:
	if generation == _generation:
		failed.emit(message)


func _codex_failure(details: String) -> String:
	var lower := details.to_lower()
	if lower.contains("unexpected argument"):
		return "本机 Codex 版本缺少制作助手需要的命令选项。请更新 Codex。"
	if lower.contains("login") or lower.contains("authentication") or lower.contains("401"):
		return "本机 Codex 登录已失效。请先在 Codex 中登录，再试一次。"
	if lower.contains("429") or lower.contains("usage limit") or lower.contains("rate limit"):
		return "本机 Codex 已达到使用限额或请求频率过高。"
	if lower.contains("unsupported") or lower.contains("not available") or lower.contains("model_not_found"):
		return "本机 Codex 无法使用当前模型或档位。请检查模型设置。"
	return "本机 Codex 请求失败。请在 Codex 中检查连接与登录状态。"


static func _find_codex(preferred: String) -> String:
	var configured := preferred.strip_edges()
	if configured.begins_with("~/"):
		configured = OS.get_environment("HOME").path_join(configured.trim_prefix("~/"))
	if not configured.is_empty():
		if FileAccess.file_exists(configured) and configured.is_absolute_path():
			return configured
		if configured != "codex":
			return ""
	var windows := OS.get_name() == "Windows"
	var names := PackedStringArray(["codex.exe", "codex.cmd", "codex"] if windows else ["codex"])
	for folder in OS.get_environment("PATH").split(";" if windows else ":", false):
		if not folder.is_absolute_path():
			continue
		for filename in names:
			var candidate := folder.path_join(filename)
			if FileAccess.file_exists(candidate):
				return candidate
	if OS.get_name() == "macOS":
		for application: String in ["ChatGPT.app", "Codex.app"]:
			for directory: String in ["/Applications", OS.get_environment("HOME").path_join("Applications")]:
				var candidate := directory.path_join(application).path_join("Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
				if FileAccess.file_exists(candidate):
					return candidate
	for folder: String in ["/opt/homebrew/bin", "/usr/local/bin", OS.get_environment("HOME").path_join(".local/bin")]:
		var candidate := folder.path_join("codex")
		if FileAccess.file_exists(candidate):
			return candidate
	return ""


static func _write_text(path: String, contents: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	if OS.get_name() != "Windows":
		FileAccess.set_unix_permissions(path, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)
	var stored := file.store_string(contents)
	file.close()
	return stored


static func _powershell_literal(value: String) -> String:
	return "'" + value.replace("'", "''") + "'"


static func _effort(settings: Dictionary) -> String:
	return "high" if str(settings.get("effort", "medium")) == "high" else "medium"


static func _output_schema() -> Dictionary:
	var fields := {"type": {"type": "string", "enum": OPERATIONS}}
	for field: String in OPERATION_FIELDS + ["params_json"]:
		fields[field] = {"type": ["string", "null"]}
	fields.position = {"type": ["array", "null"], "items": {"type": "number"}}
	fields.allow_conversation = {"type": ["boolean", "null"]}
	return {
		"type": "object", "additionalProperties": false, "required": ["message", "operations", "focus_node"],
		"properties": {
			"message": {"type": "string"}, "focus_node": {"type": "string"},
			"operations": {"type": "array", "items": {"type": "object", "additionalProperties": false, "required": fields.keys(), "properties": fields}},
		},
	}

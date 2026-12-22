-- adiff's Rex glue: find the coding agents running in Rex panes, and paste a review into one.
-- Shared by `adiff agents` and `adiff send` (through `rex do`, see agents.lua and send.lua) and
-- by the Rex action in adiff_actions.lua, so the shell and the palette pick alike.
local M = {}

local TERMINAL = "com.superlogical.terminal"

-- Programs that count as coding agents: the program's name (argv0) or the app it reports to Rex.
M.agent_names = {
  "claude", "claude-code", "codex", "gemini", "copilot", "opencode", "crush", "pi", "vibe",
  "aider", "goose", "amp", "cursor-agent", "qwen", "droid", "kiro-cli",
}

local function set_of(list)
  local s = {}
  for _, v in ipairs(list) do s[v] = true end
  return s
end

-- "/a/b/claude" and "-zsh" (a login shell) to "claude" and "zsh"
local function program(path)
  if type(path) ~= "string" or path == "" then return nil end
  return (path:gsub("^%-", ""):match("([^/]+)$"))
end

-- how close an agent's folder is to the reviewed worktree, lower is closer: the worktree itself,
-- then a folder inside it, then a parent folder (the nearer the better), then anything else
local function distance(cwd, worktree)
  if not worktree or worktree == "" or not cwd then return 3 end
  if cwd == worktree then return 0 end
  if cwd:sub(1, #worktree + 1) == worktree .. "/" then return 1 end
  if worktree:sub(1, #cwd + 1) == cwd .. "/" then return 2 - #cwd / (#worktree + 1) end
  return 3
end

M.distance = distance

-- The worktree a review names on its "Worktree: <path>" line (adiff puts it on top), if any.
function M.worktree_of(text)
  return type(text) == "string" and text:match("Worktree: ([^\r\n]+)") or nil
end

-- Every agent pane in every session, the closest to `opts.worktree` first, `opts.self` (the pane
-- asking) left out. `opts.attach(session_id)` is needed in a `rex do` script, which only reaches
-- the session it is attached to. Each entry: id, session_id, session, block_id, window, name,
-- agent, state, cwd.
function M.agents(opts)
  opts = opts or {}
  local known = set_of(opts.names or M.agent_names)
  local list, err = rex.call("session.list")
  if not list then return nil, err end
  local out, failed = {}, {}
  for order, s in ipairs(list.sessions or {}) do
    if opts.attach then opts.attach(s.session_id) end
    local view, verr = rex.session.view{ session_id = s.session_id }
    if not view then
      failed[#failed + 1] = (s.label or s.session_id) .. ": " .. tostring(verr)
      view = {}
    end
    for _, w in ipairs(view.windows or {}) do
      for _, layer in ipairs(w.layers or {}) do
        for _, b in ipairs(layer.blocks or {}) do
          if b.creator_name == TERMINAL and b.block_id ~= opts.self then
            local where = { block_id = b.block_id, session_id = s.session_id }
            local proc = rex.block.call(TERMINAL, "process", where) or {}
            local fg = proc.foreground or proc.child or {}
            local status = rex.block.call(TERMINAL, "program_status", where) or {}
            local rec = (status.records or {})[1] or {}
            local app = rec.effective_app or rec.app
            local argv0 = program(fg.argv0) or program(fg.invoked_path)
            local agent = (app and known[app] and app) or (argv0 and known[argv0] and argv0)
            if agent then
              local name = b.label
              if not name or name == "" or name == "shell" then
                local t = rex.block.call(TERMINAL, "title", where) or {}
                name = (t.title and t.title ~= "") and t.title or w.label or agent
              end
              out[#out + 1] = {
                id = b.block_id,
                session_id = s.session_id,
                session = s.label or "",
                block_id = b.block_id,
                window = w.label or "",
                name = name,
                agent = agent,
                state = rec.state or "",
                cwd = fg.cwd or "",
                _order = order,
                _distance = distance(fg.cwd, opts.worktree),
              }
            end
          end
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a._distance ~= b._distance then return a._distance < b._distance end
    return a._order < b._order
  end)
  for _, a in ipairs(out) do a._order, a._distance = nil, nil end
  return out, failed
end

-- The pane's agent state as Rex has it now (working, blocked, idle, done), or "".
function M.state(session_id, block_id)
  local status = rex.block.call(TERMINAL, "program_status", { block_id = block_id, session_id = session_id })
  local rec = (status and status.records or {})[1] or {}
  return rec.state or ""
end

-- Whether the program in the pane has turned on bracketed paste, so a pasted line break stays in
-- its input instead of acting as Enter.
function M.takes_pastes(session_id, block_id)
  local m = rex.block.call(TERMINAL, "modes", { block_id = block_id, session_id = session_id })
  for _, mode in ipairs(m and m.modes or {}) do
    if mode.name == "bracketed_paste" then return mode.set == true end
  end
  return false
end

-- Paste `opts.text` into the pane's input as one paste, without pressing Enter. Unless
-- `opts.force`, refuses an agent waiting at a prompt (state "blocked"), where the paste could
-- answer the prompt, and multi-line text to a program without bracketed paste, where each line
-- break would submit a line. Returns true, or nil and a message.
function M.paste(opts)
  if not opts.force then
    if M.state(opts.session_id, opts.block_id) == "blocked" then
      return nil, "the agent is waiting at a prompt: answer it first"
    end
    if opts.text:find("\n") and not M.takes_pastes(opts.session_id, opts.block_id) then
      return nil, "the program in that pane has bracketed paste off, so each line would be submitted on its own"
    end
  end
  -- a paste event, which Rex wraps in bracketed paste markers when the program turned them on (the
  -- terminal's newer `input` method does the same, but servers before it lack it)
  local ok, err = rex.call("block.event", {
    session_id = opts.session_id,
    block_id = opts.block_id,
    event = { type = "paste", payload = { text = opts.text } },
  })
  if not ok then return nil, err or "Rex did not take the paste" end
  return true
end

-- The folder this module was loaded from (adiff's lib/rex), found on package.path.
function M.dir()
  for template in package.path:gmatch("[^;]+") do
    local file = template:gsub("%?", "adiff")
    local f = io.open(file, "r")
    if f then
      f:close()
      return (file:match("^(.*)/[^/]+$"))
    end
  end
  return nil
end

-- Where the rex command may be, best first: ADIFF_REX, REX_BIN_DIR (set in Rex terminals), the
-- running server's own executable (the same program; the Rex app's server has neither variable,
-- nor rex on its PATH), then rex on PATH.
function M.rex_candidates()
  local list = {}
  local function add(path)
    if path and path ~= "" then list[#list + 1] = path end
  end
  add(os.getenv("ADIFF_REX"))
  local bin = os.getenv("REX_BIN_DIR")
  if bin and bin ~= "" then add(bin .. "/rex") end
  local status = rex.call("server.status")
  local pid = status and status.pid and tostring(status.pid)
  if pid then
    local r = rex.exec({ "readlink", "/proc/" .. pid .. "/exe" }, { timeout = 5 })
    if not (r and r.ok and r.stdout ~= "") then
      r = rex.exec({ "/bin/ps", "-o", "comm=", "-p", pid }, { timeout = 5 })
    end
    if r and r.ok then add((r.stdout:gsub("%s+$", ""))) end
  end
  add("rex")
  return list
end

-- run_script(name, args): run lib/rex/<name>.lua with `rex do`, returning its stdout, or nil and a
-- message. A configuration-file action only reaches its own session, while a `rex do` script can
-- attach to every session, so the actions do their cross-session work this way.
function M.run_script(name, args)
  local dir = M.dir()
  if not dir then return nil, "cannot find adiff's lib/rex on package.path" end
  args.lib = dir:gsub("/rex$", "")
  for _, cli in ipairs(M.rex_candidates()) do
    local r = rex.exec({ cli, "do", dir .. "/" .. name .. ".lua", "--args", "-" },
      { stdin = rex.json.encode(args), timeout = 20 })
    if r then
      if r.ok then return r.stdout end
      local why = (r.stderr or ""):gsub("%s+$", "")
      return nil, why ~= "" and why or ("rex do " .. name .. ".lua exited with " .. tostring(r.code))
    end
  end
  return nil, "the rex command was not found (in REX_BIN_DIR or on PATH)"
end

-- agents_via_script(opts): M.agents from a `rex do` script, so every session is seen.
function M.agents_via_script(opts)
  local out, err = M.run_script("agents", { self = opts.self or "", worktree = opts.worktree or "" })
  if not out then return nil, err end
  local list = {}
  for line in out:gmatch("[^\n]+") do list[#list + 1] = rex.json.decode(line) end
  return list
end

-- send_via_script(a, text, force): M.paste and focus from a `rex do` script, for any session.
function M.send_via_script(a, text, force)
  local out, err = M.run_script("send", {
    session_id = a.session_id, block_id = a.block_id, text = text, force = force == true,
  })
  if not out then return nil, (err:gsub("^adiff: ", "")) end
  return true
end

-- The clipboard's text on the machine the Lua runs on, or nil and a message.
function M.clipboard()
  local tools = {
    { "/usr/bin/pbpaste" },
    { "wl-paste", "--no-newline" },
    { "xclip", "-selection", "clipboard", "-o" },
    { "xsel", "--clipboard", "--output" },
  }
  for _, argv in ipairs(tools) do
    local r = rex.exec(argv, { timeout = 5 })
    if r and r.ok then return r.stdout end
  end
  return nil, "no clipboard tool found (pbpaste, wl-paste, xclip or xsel)"
end

return M

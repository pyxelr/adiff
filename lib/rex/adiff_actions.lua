-- The Rex actions of adiff. "adiff_send" pastes the clipboard (a review, or any text)
-- into an agent pane picked in the command palette, unsubmitted, then shows that pane, and
-- "adiff_agents" returns the agent panes it would offer. Add to ~/.config/rex/init.lua:
--
--   package.path = "/path/to/adiff/lib/rex/?.lua;" .. package.path
--   require("adiff_actions")
--   rex.bind("alt+cmd+s", "adiff_send")
--
-- An action in the configuration file only reaches its own session, so both list and paste through
-- the same `rex do` scripts `adiff agents` and `adiff send` use, which can reach every session.
local adiff = require("adiff")

local function tilde(path)
  local home = os.getenv("HOME")
  if home and path:sub(1, #home) == home then return "~" .. path:sub(#home + 1) end
  return path
end

local function lines(text)
  local n = select(2, text:gsub("\n", "\n"))
  if text:sub(-1) ~= "\n" then n = n + 1 end
  return n
end

rex.action{
  name = "adiff_agents",
  title = "List Agent Panes",
  category = "adiff",
  description = "The agent panes Send Review to Agent offers, as its result (rex do adiff_agents --json).",
  keywords = "adiff agents panes",
  run = function(ctx)
    local list, err = adiff.agents_via_script{ self = ctx.block_id }
    if not list then error("could not list the agent panes: " .. tostring(err), 0) end
    return { agents = list }
  end,
}

rex.action{
  name = "adiff_send",
  title = "Send Review to Agent…",
  category = "adiff",
  description = "Paste the clipboard into an agent pane's input, unsubmitted, and show that pane. "
    .. "With `to` (a block ID), it skips the picker and sends there; with `text`, it sends that "
    .. "instead of the clipboard.",
  keywords = "adiff review tuicr diff comments agent claude codex paste",
  args = { to = "string?", text = "string?" },
  run = function(ctx, args)
    args = args or {}
    local text = args.text
    if not text then
      local err
      text, err = adiff.clipboard()
      if not text then error(err, 0) end
    end
    if not text:find("%S") then
      error("the clipboard has no text (an image or nothing): copy a review first", 0)
    end

    local list, lerr = adiff.agents_via_script{ self = ctx.block_id, worktree = adiff.worktree_of(text) }
    if not list then error("could not list the agent panes: " .. tostring(lerr), 0) end
    if #list == 0 then error("no agent panes found", 0) end

    local items, by_id = {}, {}
    for _, a in ipairs(list) do
      by_id[a.id] = a
      items[#items + 1] = {
        id = a.id,
        title = a.name,
        subtitle = a.session .. "  ·  " .. a.agent .. "  ·  " .. tilde(a.cwd),
        detail = a.state,
      }
    end
    local id = args.to
    if id then
      if not by_id[id] then error("no agent pane " .. id, 0) end
    else
      local n = lines(text)
      id = rex.ui.pick{
        title = "Send " .. n .. (n == 1 and " line" or " lines") .. " to…",
        confirm = "Paste",
        items = items,
      }
      if not id then return end
    end

    local a = by_id[id]
    local ok, perr = adiff.send_via_script(a, text)
    if not ok then error(perr, 0) end
    -- show the agent's session, when a person started this in the app (the app refuses actions from
    -- other origins, such as `rex do`, unless Remote Control is on)
    if ctx.origin == "key" or ctx.origin == "palette" then
      rex.client.queue("session.select", { session_id = a.session_id })
    end
    return { sent_to = a.name, session = a.session }
  end,
}

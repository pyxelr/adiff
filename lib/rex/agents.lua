-- rex do agents.lua --args '{"lib": "<adiff>/lib", "self": "<block id>", "worktree": "<path>"}'
-- Prints one JSON object per agent pane, the closest to the worktree first (see adiff.lua).
package.path = rex.args.lib .. "/rex/?.lua;" .. package.path
local adiff = require("adiff")

local self = rex.args.self
if self == "" then self = nil end

local list, err = adiff.agents{
  self = self,
  worktree = rex.args.worktree,
  attach = function(session_id) rex.session.attach{ session_id = session_id } end,
}
if not list then
  io.stderr:write("adiff: could not list Rex sessions: " .. tostring(err) .. "\n")
  rex.stop(1)
end
for _, a in ipairs(list) do print(rex.json.encode(a)) end

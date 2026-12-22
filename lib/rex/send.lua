-- rex do send.lua --args - <<< '{"lib": ..., "session_id": ..., "block_id": ..., "text": ..., "force": false}'
-- Pastes the text into the agent pane, unsubmitted, then focuses that pane (see adiff.lua).
package.path = rex.args.lib .. "/rex/?.lua;" .. package.path
local adiff = require("adiff")

local a = rex.args
rex.session.attach{ session_id = a.session_id }
local ok, err = adiff.paste{ session_id = a.session_id, block_id = a.block_id, text = a.text, force = a.force }
if not ok then
  io.stderr:write("adiff: " .. tostring(err) .. "\n")
  rex.stop(1)
end
rex.session.focus_block{ session_id = a.session_id, block_id = a.block_id }

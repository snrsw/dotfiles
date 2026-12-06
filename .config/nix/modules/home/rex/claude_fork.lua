-- claude_fork: ask about a quote in a fork of the pane's Claude session.
--
-- Used as a rex-annotate on_note handler: picking the fork verdict opens a
-- split beside the pane, running `claude --resume <id> --fork-session` with
-- the quote and a question as the first prompt. The fork carries the whole
-- conversation, and the original session is left untouched.
--
-- The session ID comes from ~/.claude/hooks/rex-session-map.sh, a Claude Code
-- SessionStart hook that records it per Rex pane.

local M = {}

M.label = "↪ fork して別ペインで聞く"
M.questions = { "詳しく説明して", "なぜこうなる？", "他の選択肢は？", "具体例を見せて" }

local function state_file(block_id)
  local dir = (os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")) .. "/rex-claude"
  return dir .. "/" .. block_id:gsub("[^%w%-]", "_") .. ".json"
end

local function session_for(block_id)
  local f = io.open(state_file(block_id))
  if not f then return nil end
  local s = rex.json.decode(f:read("*a"))
  f:close()
  return s
end

-- target: { session_id, block_id } of the pane the quote came from.
function M.open(target, quote)
  if not target.block_id then error("claude_fork: no source pane") end
  local s = session_for(target.block_id)
  if not (s and s.session_id) then
    error("claude_fork: no Claude session recorded for this pane (start or /clear Claude there first)")
  end

  local picked = rex.ui.pick{
    title = "Ask (fork)",
    placeholder = "この部分について質問",
    items = M.questions,
    allow_other = true,
  }
  if picked == nil then return end
  local question = type(picked) == "table" and picked.text or picked

  local prompt = "上の会話のこの部分について質問です:\n\n> "
    .. quote:gsub("\n", "\n> ") .. "\n\n" .. question

  local split, err = rex.session.new_split{
    session_id = target.session_id,
    anchor_id = target.block_id,
    direction = "horizontal",
    side = "after",
    ratio = 0.5,
    focus = true,
    layout = { block = {
      flavor = "com.superlogical.terminal.shell",
      label = "fork",
      options = {
        cwd = s.cwd,
        command = { "claude", "--resume", s.session_id, "--fork-session", prompt },
      },
    } },
  }
  if err then error(err) end
  return { block_id = split.block_ids[1] }
end

return M

-- agent_ask: ask about a quote in a new session of the pane's agent.
--
-- Used as a rex-annotate on_note handler: picking the verdict asks for a
-- question, then opens a split beside the pane running the same program
-- (claude, codex, gemini, ...) with one prompt: the quote, the question, and
-- the pane's recent output as context. It is a new session, not a fork, so it
-- works with any agent and leaves the original session untouched.

local M = {}

M.label = "↪ ask in a new pane"
M.questions = { "explain this in more detail", "why is this so?", "what are the alternatives?", "show me an example" }
M.context_lines = 200
-- A pane at a shell prompt has no agent to ask.
M.shells = { sh = true, bash = true, zsh = true, fish = true, nu = true, login = true }
-- Launchers that host an agent but don't take a prompt argument themselves
-- (agnt's TUI shows Claude/Codex sessions; `agnt <prompt>` is a CLI error).
-- Ask the agent they host instead.
M.launchers = { agnt = "claude" }

local T = "com.superlogical.terminal"

local function call(target, method, args)
  args = args or {}
  args.session_id, args.block_id = target.session_id, target.block_id
  local r, err = rex.block.call(T, method, args)
  if err then error("agent_ask: " .. method .. ": " .. tostring(err)) end
  return r
end

-- The program the pane runs in the foreground, as typed: argv0 is "claude"
-- even when a Nix wrapper runs as ".claude-wrapped".
local function program(target)
  local p = call(target, "process")
  local fg = p and p.foreground
  if not fg then return nil end
  local name = (fg.argv0 or fg.name or ""):match("[^/]+$") or ""
  return name:gsub("^%-", ""), fg.cwd
end

local function recent_output(target)
  local r = call(target, "format", { trim = true, unwrap = true })
  local lines = {}
  for line in (((r and r.content) or "") .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
  local from = math.max(1, #lines - M.context_lines + 1)
  return table.concat(lines, "\n", from)
end

-- target: { session_id, block_id } of the pane the quote came from.
function M.open(target, quote)
  if not target.block_id then error("agent_ask: no source pane") end
  -- Block calls need the session attached. Annotate mode runs this through
  -- `rex do`, which isn't attached yet.
  rex.session.attach{ session_id = target.session_id }
  local prog, cwd = program(target)
  if not prog or prog == "" or M.shells[prog] then
    error("agent_ask: no agent is running in this pane")
  end
  prog = M.launchers[prog] or prog

  local picked = rex.ui.pick{
    title = "Ask (" .. prog .. ")",
    placeholder = "ask about this part",
    items = M.questions,
    allow_other = true,
  }
  if picked == nil then return end
  local question = type(picked) == "table" and picked.text or picked

  local prompt = "Recent output of another session, for context:\n\n```\n"
    .. recent_output(target) .. "\n```\n\nA question about this part of it:\n\n> "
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
      label = "ask",
      options = { cwd = cwd, command = { prog, prompt } },
    } },
  }
  if err then error(err) end
  return { block_id = split.block_ids[1] }
end

return M

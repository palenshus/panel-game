local PuzzleSet = require("client.src.PuzzleSet")
local Puzzle = require("common.engine.Puzzle")
local Match = require("common.engine.Match")
local LevelPresets = require("common.data.LevelPresets")
local InputCompression = require("common.data.InputCompression")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local consts = require("common.engine.consts")

local FILE_PATH = consts.PUZZLES_LOAD_DIRECTORY .. "/LargeChainOpeners.json"
local EXPECTED_GROUPS = {
  { name = "puzzle_set_name_large_chain_openers_x5", minChain = 5, maxChain = 5, count = 125 },
  { name = "puzzle_set_name_large_chain_openers_x6", minChain = 6, maxChain = 6, count = 125 },
  { name = "puzzle_set_name_large_chain_openers_x7", minChain = 7, maxChain = 7, count = 125 },
  { name = "puzzle_set_name_large_chain_openers_x8_plus", minChain = 8, maxChain = 20, count = 125 },
}

---@param puzzle Puzzle
---@param inputs string
---@return boolean won
local function runPuzzle(puzzle, inputs)
  local match = Match(puzzle:toPanelSource(), puzzle:toGameMode().matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(Puzzle.SOLUTION_LEVEL), false, "controller")
  match:start()
  stack:setMaxRunsPerFrame(1)
  stack:receiveConfirmedInput(inputs)
  while not match:hasEnded() and stack.clock < #stack.confirmedInput do
    match:run()
  end
  local won = stack.game_over_clock <= 0 and stack:checkGameWin()
  stack:deinit()
  return won
end

local function loadRootSet()
  local sets = PuzzleSet.loadFromFile(FILE_PATH)
  assert(#sets == 1, "expected 1 root set in LargeChainOpeners.json, got " .. #sets)
  return sets[1]
end

local function everyOpenerLoadsWithValidGoalsAndUniqueUUID()
  local root = loadRootSet()
  assert(root.setName == "puzzle_set_name_large_chain_openers")
  assert(#root.puzzleSets == #EXPECTED_GROUPS)

  local seenUUIDs = {}
  local total = 0
  for i, spec in ipairs(EXPECTED_GROUPS) do
    local sub = root.puzzleSets[i]
    assert(sub.setName == spec.name, "unexpected subset name: " .. tostring(sub.setName))
    assert(#sub.puzzles == spec.count, "expected " .. spec.count .. " puzzles in " .. spec.name .. ", got " .. #sub.puzzles)
    for j, puzzle in ipairs(sub.puzzles) do
      local valid, problems = puzzle:validate()
      assert(valid, "invalid puzzle " .. spec.name .. "#" .. j .. ": " .. tostring(problems))
      assert(#puzzle.goals == 1 and puzzle.goals[1].kind == Puzzle.GOAL_KINDS.chainAtLeast)
      local size = puzzle.goals[1].size
      assert(size >= spec.minChain and size <= spec.maxChain,
        "unexpected chain size x" .. tostring(size) .. " in " .. spec.name .. "#" .. j)
      assert(puzzle.solution and puzzle.solution ~= "", "missing solution in " .. spec.name .. "#" .. j)
      assert(puzzle.helpDescription and puzzle.helpDescription ~= "", "missing help in " .. spec.name .. "#" .. j)
      assert(not seenUUIDs[puzzle.UUID], "duplicate UUID in " .. spec.name .. "#" .. j)
      seenUUIDs[puzzle.UUID] = true
      total = total + 1
    end
  end
  assert(total == 500)
end

local function everyOpenerIsWonByItsSolutionAndNotByIdling()
  local root = loadRootSet()
  local idleInputs = string.rep(KeyDataEncoding.idle, 120)
  local tail = string.rep(KeyDataEncoding.idle, 60)

  for _, sub in ipairs(root.puzzleSets) do
    for j, puzzle in ipairs(sub.puzzles) do
      assert(not runPuzzle(puzzle, idleInputs), "puzzle won while idle: " .. sub.setName .. "#" .. j)
      local solution = InputCompression.decompressInputString2(puzzle.solution)
      assert(runPuzzle(puzzle, solution .. tail), "solution did not win: " .. sub.setName .. "#" .. j)
    end
  end
end

everyOpenerLoadsWithValidGoalsAndUniqueUUID()
everyOpenerIsWonByItsSolutionAndNotByIdling()

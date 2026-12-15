local PuzzleSet = require("client.src.PuzzleSet")
local Puzzle = require("common.engine.Puzzle")
local PuzzleGoalDisplay = require("client.src.graphics.PuzzleGoalDisplay")
local FrameTricks = require("common.engine.FrameTricks")
local Match = require("common.engine.Match")
local LevelPresets = require("common.data.LevelPresets")
local InputCompression = require("common.data.InputCompression")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local class = require("common.lib.class")

local FrameTrickMissionTests = class(function() end)

local PATH = "client/assets/default_data/puzzles/FrameTricks.json"
local MAX_FRAMES = 60 * 60

---@param puzzleSet PuzzleSet
---@param puzzles Puzzle[]
---@return Puzzle[]
local function collectPuzzles(puzzleSet, puzzles)
  for _, puzzle in ipairs(puzzleSet.puzzles) do
    puzzles[#puzzles + 1] = puzzle
  end
  for _, child in ipairs(puzzleSet.puzzleSets) do
    collectPuzzles(child, puzzles)
  end
  return puzzles
end

---@return Puzzle[]
local function loadMissions()
  local puzzles = {}
  for _, puzzleSet in ipairs(PuzzleSet.loadFromFile(PATH)) do
    collectPuzzles(puzzleSet, puzzles)
  end
  return puzzles
end

-- plays the inputs on the puzzle the way PuzzleGame does at the puzzle's level
---@param puzzle Puzzle
---@param inputs string uncompressed inputs
---@return boolean won
---@return table<FrameTrickKind, integer> counts
local function play(puzzle, inputs)
  local match = Match(puzzle:toPanelSource(), puzzle:toGameMode().matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(puzzle.level), false, "controller")
  match:start()
  stack:setMaxRunsPerFrame(1)
  stack:receiveConfirmedInput(inputs)
  local frames = 0
  while not match:hasEnded() and stack.clock < #stack.confirmedInput and frames < MAX_FRAMES do
    match:run()
    frames = frames + 1
  end
  local won = stack.game_over_clock <= 0 and stack:checkGameWin()
  local counts = stack.frameTricks.counts
  stack:deinit()
  return won, counts
end

function FrameTrickMissionTests.everyMissionLoadsWithItsCredit()
  local missions = loadMissions()
  assert(#missions == 350, "expected 350 frame trick missions, loaded " .. #missions)
  local perKind = {}
  for _, puzzle in ipairs(missions) do
    assert(puzzle.puzzleType == Puzzle.PUZZLE_TYPES.trick, puzzle.UUID .. " is not a trick puzzle")
    assert(FrameTricks.isKind(puzzle.trick), puzzle.UUID .. " has unknown trick " .. tostring(puzzle.trick))
    assert(puzzle.chain and puzzle.chain >= 2, puzzle.UUID .. " has no chain to reach")
    assert(puzzle.level == 10, puzzle.UUID .. " should be played at level 10")
    assert(puzzle.credit and puzzle.credit.player ~= "" and puzzle.credit.date, puzzle.UUID .. " has no credit")
    assert(puzzle.solution, puzzle.UUID .. " has no solution")
    perKind[puzzle.trick] = (perKind[puzzle.trick] or 0) + 1
  end
  for _, kind in ipairs(FrameTricks.KINDS) do
    assert(perKind[kind] == 50, "expected 50 " .. kind .. " missions, found " .. tostring(perKind[kind]))
  end
end

-- the solutions are the inputs of the player the mission was taken from, so each is proof the mission can be won
function FrameTrickMissionTests.everyMissionIsWonByItsSolution()
  for _, puzzle in ipairs(loadMissions()) do
    local inputs = InputCompression.decompressInputString2(puzzle.solution) .. string.rep(KeyDataEncoding.idle, 30)
    local won, counts = play(puzzle, inputs)
    assert(won, puzzle.trick .. " mission " .. puzzle.UUID .. " by " .. puzzle.credit.player .. " is not won by its solution")
    assert(counts[puzzle.trick] > 0, puzzle.UUID .. " was won without a " .. puzzle.trick)
  end
end

-- starting the clock and leaving the board alone lets a mid-chain board finish its chain, but without the trick
function FrameTrickMissionTests.noMissionIsWonWithoutInput()
  for _, puzzle in ipairs(loadMissions()) do
    local inputs = KeyDataEncoding.raise .. string.rep(KeyDataEncoding.idle, 600)
    local won = play(puzzle, inputs)
    assert(not won, puzzle.trick .. " mission " .. puzzle.UUID .. " is won without doing anything")
  end
end

function FrameTrickMissionTests.trickFieldsSurviveSaving()
  local original = loadMissions()[1]
  for _, version in ipairs({3, 4}) do
    local saved = original:getSaveData(version < 4)
    local reread = PuzzleSet.readPuzzle(saved, "Test Set", 1, version)
    assert(reread, "the saved mission should load again as version " .. version)
    assert(reread.UUID == original.UUID, "the saved mission should keep its UUID as version " .. version)
    assert(reread.trick == original.trick)
    assert(reread.chain == original.chain)
    assert(reread.level == original.level)
    assert(reread.credit.player == original.credit.player)
    assert(reread.credit.date == original.credit.date)
    assert(Puzzle.startStateString(reread.startState) == Puzzle.startStateString(original.startState))
    assert(reread.solution == original.solution)
  end
end

-- the trick fields are only hashed in when present, so the UUIDs of every older puzzle, and the records saved under them, stay
function FrameTrickMissionTests.otherPuzzlesKeepTheirUUIDs()
  local puzzle = Puzzle({puzzleType = "chain", startTiming = "firstSwap", moves = 0, stack = "1254216999999952"})
  assert(puzzle.UUID == "27b48685a8a52d4d46d02f094c157d178c956e828d1f97446f44bc2b75bcd8ab", "a chain puzzle's UUID changed to " .. puzzle.UUID)
end

-- a double move that does not put its panel into the link does nothing for the chain and is no stealth;
-- here the panel is double moved along the bottom row while the link is made above it
function FrameTrickMissionTests.aStealthOutsideTheLinkDoesNotCount()
  local puzzle = Puzzle({
    puzzleType = "trick",
    startTiming = "resume",
    trick = "stealth",
    chain = 2,
    level = 10,
    stack = "032002013504215305315461615432315331563426653215435414",
    cursorStartLeft = {row = 6, column = 3},
    startState = {
      stack = {cursorDirection = "right", cur_timer = 1},
      panels = {{row = 6, column = 2, stateChanged = true}, {row = 6, column = 3, stateChanged = true}},
    },
    solution = "B3F4E3A5B6F4E2A18E7A3E8A6C7A1E5A5C3S1A1B1R1B4A2C5K2I4A1C1",
  })
  local inputs = InputCompression.decompressInputString2(puzzle.solution) .. string.rep(KeyDataEncoding.idle, 30)
  local won, counts = play(puzzle, inputs)
  assert(not won, "a stealth along the bottom row should not win a mission for the link above it")
  assert((counts.stealth or 0) == 0, "a stealth along the bottom row should not count")
end

function FrameTrickMissionTests.goalDisplayShowsTrickAndCredit()
  local mission = loadMissions()[1]
  local match = Match(mission:toPanelSource(), mission:toGameMode().matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(mission.level), false, "controller")
  match:start()

  local display = PuzzleGoalDisplay({puzzle = mission, stack = stack, x = 0, y = 0, width = 0, height = 0})
  display:update(0.016)
  assert(display:getHeadingKey() == "puzzle_goal_trick_heading")
  assert(#display.cards == 0)
  assert(#display.rows == 1 and display.rows[1].goalKind == Puzzle.GOAL_KINDS.trick)
  assert(display.rows[1].key == "puzzle_goal_trick_objective")
  assert(display.creditLabel ~= nil, "a credited mission should show its credit")
  assert(display.creditLabel.y > display.rows[1].label.y, "the credit should sit below the objective row")
  assert(display.height > display.creditLabel.y, "the box should grow to fit the credit")
  stack:deinit()
end

-- the glossary bloop example: stealthing a panel beneath a falling chaining panel, then catching it onto the panel
function FrameTrickMissionTests.glossaryBloopCountsAsBloop()
  local puzzle = Puzzle({
    puzzleType = "trick",
    startTiming = "immediately",
    trick = "bloop",
    chain = 2,
    level = 10,
    stack = "000000000000000000000000000000000000000000000000001000003100003900019300",
    solution = "A6E4U1E27A2Q1A6C6A51Q1A2R1B3J1Z1J1I4Y1A58",
  })
  local inputs = InputCompression.decompressInputString2(puzzle.solution) .. string.rep(KeyDataEncoding.idle, 60)
  local won, counts = play(puzzle, inputs)
  assert(won, "the glossary bloop example should win a bloop mission")
  assert((counts.bloop or 0) > 0, "the glossary bloop example should count as a bloop")
end

FrameTrickMissionTests.everyMissionLoadsWithItsCredit()
FrameTrickMissionTests.everyMissionIsWonByItsSolution()
FrameTrickMissionTests.noMissionIsWonWithoutInput()
FrameTrickMissionTests.trickFieldsSurviveSaving()
FrameTrickMissionTests.otherPuzzlesKeepTheirUUIDs()
FrameTrickMissionTests.aStealthOutsideTheLinkDoesNotCount()
FrameTrickMissionTests.goalDisplayShowsTrickAndCredit()
FrameTrickMissionTests.glossaryBloopCountsAsBloop()

return FrameTrickMissionTests

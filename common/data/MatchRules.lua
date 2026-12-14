---@class StackSetupModifications
---@field behaviours StackBehaviours?
---@field stopTime integer?
---@field shakeTime integer?
---@field startingRow integer?
---@field startingCol integer?
---@field startState StackStartState? a board caught mid-play (e.g. mid-chain) that the stack starts from

---@class StackStartState
---@field stack table<string, any>? values for the stack fields in MatchRules.START_STATE_STACK_FIELDS
---@field panels table<string, any>[]? per cell (row, column) values for the panel fields in MatchRules.START_STATE_PANEL_FIELDS

---@class MatchRules
---@field doCountdown boolean
---@field matchEndConditions table<MatchEndCondition, any>
---@field matchWinRuleset table<MatchWinCriteria, PlacementOrder>[]
---@field stackOverConditions table<StackOverCondition, any>
---@field stackWinConditions table<StackWinCondition, integer | string | table<integer, integer>> CHAINS and COMBOS take size -> how many; FRAME_TRICK takes a FrameTrickKind
---@field stackSetupModifications StackSetupModifications

local MatchRules = {}

-- the stack fields a start state may set
MatchRules.START_STATE_STACK_FIELDS = {
  "chain_counter", "cur_row", "cur_col", "cur_timer", "cursorDirection", "queuedSwapRow", "queuedSwapColumn",
  "pre_stop_time", "stop_time", "panels_cleared",
}
-- the panel fields a start state may set besides its position; colors come from the puzzle's stack
MatchRules.START_STATE_PANEL_FIELDS = {
  "state", "timer", "chaining", "combo_index", "combo_size", "isSwappingFromLeft", "dont_swap", "queuedHover",
  "fell_from_garbage", "stateChanged", "propagatesChaining", "propagatesFalling", "matchAnyway",
}

---@enum  MatchEndCondition
MatchRules.MatchEndConditions = { STACKS_ACTIVE = "STACKS_ACTIVE", TIME_LIMIT = "TIME_LIMIT" }

---@enum MatchWinCriteria
MatchRules.MatchWinCriterias = { GAME_OVER_CLOCK = "GAME_OVER_CLOCK", SCORE = "SCORE", TIME = "TIME" }

---@enum PlacementOrder
MatchRules.orders = { LOWEST = "LOWEST", HIGHEST = "HIGHEST" }

---@enum StackOverCondition
-- GOALS_UNREACHABLE: the board no longer holds the panels a goal the stack still has to meet would need
MatchRules.StackOverConditions = { HEALTH = "HEALTH", SWAPS = "SWAPS", CHAIN = "CHAIN", GOALS_UNREACHABLE = "GOALS_UNREACHABLE" }

---@enum StackWinCondition
-- a stack wins once every condition it has holds: MATCHABLE_GARBAGE_PANELS once every block on the board is hit,
-- GARBAGE_BUFFER_EXCEEDED once a hit needs more garbage panels than the panel source's buffer holds,
-- CHAINS and COMBOS (size -> how many) once that many chains ended at, or matches were made of, exactly each size,
-- CHAIN_LENGTH once its chain reaches the value, FRAME_TRICK once the frame trick named by the value (see FrameTricks)
-- fed a chain link;
-- clear puzzles no longer use MATCHABLE_GARBAGE_PANELS, it stays for the replays recorded with it
MatchRules.StackWinConditions = {
  MATCHABLE_PANELS = "MATCHABLE_PANELS",
  MATCHABLE_GARBAGE_PANELS = "MATCHABLE_GARBAGE_PANELS",
  GARBAGE_BUFFER_EXCEEDED = "GARBAGE_BUFFER_EXCEEDED",
  CHAINS = "CHAINS",
  COMBOS = "COMBOS",
  SCORE = "SCORE",
  CHAIN_LENGTH = "CHAIN_LENGTH",
  FRAME_TRICK = "FRAME_TRICK",
}

return MatchRules
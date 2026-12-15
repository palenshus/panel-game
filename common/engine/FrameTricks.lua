local class = require("common.lib.class")
local tableClear = require("table.clear")

-- Recognizes the frame tricks of https://panelattack.com/test/guide.html#glossary-frame-tricks while a stack plays.
-- Every swap is remembered together with the states around it at the moment it began. When a chain link matches,
-- the recent swaps of panels that are part of the link, or hold one of its panels up, are judged:
--   catch          a chaining panel moved while still falling, into the next link
--   groundedCatch  a chaining panel moved during the frames it is landing, into the next link
--   slide          a resting panel moved right under falling chaining panels so they land on it
--   insert         a panel moved into a gap under panels that are still hovering or popping, so it joins the next link
--   tornado        two or more panels inserted into the same column in quick succession
--   stealth        a panel swapped again while its previous swap is still running (a double move)
--   bloop          stealthing a panel beneath a falling chaining panel, then catching that falling panel onto it

---@alias FrameTrickKind "catch" | "groundedCatch" | "slide" | "insert" | "tornado" | "stealth" | "bloop"

-- how many frames before a link a swap may have happened to count for it
local LOOKBACK = 180
-- a swap lasts 4 frames and a frame executes the queued swap before it checks matches, so a panel swapped on within
-- 4 frames of its last swap never sat where that swap put it as far as matching goes
local STEALTH_FRAMES = 4
local TORNADO_FRAMES = 20
-- how soon after the stealth's second swap the falling panel has to be caught for a bloop
local BLOOP_FRAMES = 12
local PROFILE_HEIGHT = 4

local STATE_CODES = {
  normal = "n", swapping = "s", matched = "m", popping = "p", popped = "o", hovering = "h", falling = "f",
  landing = "l", dimmed = "d", dead = "x",
}

---@class FrameTrickSwap
---@field clock integer
---@field row integer
---@field column integer the column of the panel that moved right
---@field leftId integer id of the panel that moved right
---@field rightId integer id of the panel that moved left
---@field leftColor integer
---@field rightColor integer
---@field leftState string state code of the panel that moved right when the swap began
---@field rightState string
---@field leftDestinationUp string[] state codes of the cells above the column the left panel moved into, nearest first
---@field rightDestinationUp string[]

---@class FrameTricks
---@field stack Stack
---@field swaps FrameTrickSwap[] the swaps of the last LOOKBACK frames, oldest first
---@field counts table<FrameTrickKind, integer> how often each trick was done
---@overload fun(stack: Stack): FrameTricks
local FrameTricks = class(
  ---@param self FrameTricks
  ---@param stack Stack
  function(self, stack)
    self.stack = stack
    self.swaps = {}
    self.counts = {}
  end
)

FrameTricks.KINDS = { "catch", "groundedCatch", "slide", "insert", "tornado", "stealth", "bloop" }

---@param kind string
---@return boolean
function FrameTricks.isKind(kind)
  for _, known in ipairs(FrameTricks.KINDS) do
    if known == kind then
      return true
    end
  end
  return false
end

-- the state of a cell as a short code: its state letter, followed by * if it is chaining
---@param panel Panel?
---@return string
local function cellCode(panel)
  if not panel then
    return "#"
  elseif panel.isGarbage then
    return "g"
  elseif panel.color == 0 then
    return panel.state == "swapping" and "_" or "."
  end
  return (STATE_CODES[panel.state] or "?") .. (panel.chaining and "*" or "")
end

---@param panels Panel[][]
---@param row integer
---@param column integer
---@return string[]
local function profileAbove(panels, row, column)
  local codes = {}
  for i = 1, PROFILE_HEIGHT do
    local cells = panels[row + i]
    if not cells then
      break
    end
    codes[i] = cellCode(cells[column])
  end
  return codes
end

-- the first occupied cell above, if no more than maxGap empty cells lie in between
---@param profile string[]
---@param maxGap integer
---@return string?
local function firstOccupied(profile, maxGap)
  for i, code in ipairs(profile) do
    if code ~= "." and code ~= "_" then
      return code
    elseif i > maxGap then
      return nil
    end
  end
  return nil
end

-- Remembers a swap before the stack executes it
---@param row integer
---@param column integer the column of the left panel
function FrameTricks:recordSwap(row, column)
  local panels = self.stack.panels
  local left = panels[row][column]
  local right = panels[row][column + 1]
  local swaps = self.swaps
  swaps[#swaps + 1] = {
    clock = self.stack.clock,
    row = row,
    column = column,
    leftId = left.id,
    rightId = right.id,
    leftColor = left.color,
    rightColor = right.color,
    leftState = cellCode(left),
    rightState = cellCode(right),
    leftDestinationUp = profileAbove(panels, row, column + 1),
    rightDestinationUp = profileAbove(panels, row, column),
  }

  local oldest = self.stack.clock - LOOKBACK
  while swaps[1] and swaps[1].clock < oldest do
    table.remove(swaps, 1)
  end
end

-- true if the panel at row/column holds up a matched panel through an unbroken column of panels
---@param panels Panel[][]
---@param row integer
---@param column integer
---@param matchedIds table<integer, boolean>
---@return boolean
local function supportsMatch(panels, row, column, matchedIds)
  for r = row + 1, #panels do
    local panel = panels[r][column]
    if panel.color == 0 then
      return false
    elseif matchedIds[panel.id] then
      return true
    end
  end
  return false
end

---@param swap FrameTrickSwap
---@param side "left"|"right"
---@param relation "match"|"support"
---@return FrameTrickKind|"insertSupport"|nil
local function classifySwap(swap, side, relation)
  local state, otherColor, destinationUp
  if side == "left" then
    state, otherColor, destinationUp = swap.leftState, swap.rightColor, swap.leftDestinationUp
  else
    state, otherColor, destinationUp = swap.rightState, swap.leftColor, swap.rightDestinationUp
  end

  if state == "f*" and relation == "match" then
    return "catch"
  elseif state == "l*" and relation == "match" then
    return "groundedCatch"
  elseif state == "n" or state == "l" then
    if firstOccupied(destinationUp, 1) == "f*" then
      return "slide"
    end
    local above = firstOccupied(destinationUp, 3)
    if otherColor == 0 and (above == "h*" or above == "o" or above == "p" or above == "o*" or above == "p*") then
      -- an insert that only props the link up is common filler, it only counts towards a tornado
      return relation == "match" and "insert" or "insertSupport"
    end
  end
  return nil
end

-- whether a cell has a falling, hovering, or popping chain column right above it
---@param profile string[]
---@return boolean
local function isUnderFallingChain(profile)
  local above = firstOccupied(profile, 3)
  return above == "f*" or above == "h*" or above == "o*" or above == "p*" or above == "o" or above == "p"
end

---@param kind FrameTrickKind
function FrameTricks:count(kind)
  self.counts[kind] = (self.counts[kind] or 0) + 1
end

-- Judges the remembered swaps once a chain link matched
---@param matchingPanels Panel[]
function FrameTricks:onChainLink(matchingPanels)
  local matchedIds = {}
  for _, panel in ipairs(matchingPanels) do
    matchedIds[panel.id] = true
  end

  local panels = self.stack.panels
  local positions = {}
  for row = 1, #panels do
    for column = 1, self.stack.width do
      local panel = panels[row][column]
      if panel.color ~= 0 then
        positions[panel.id] = panel
      end
    end
  end

  local found = {}
  local insertsByColumn = {}
  local stealths = {}
  local catches = {}
  for index, swap in ipairs(self.swaps) do
    for _, side in ipairs({ "left", "right" }) do
      local id = side == "left" and swap.leftId or swap.rightId
      local color = side == "left" and swap.leftColor or swap.rightColor
      local panel = color ~= 0 and positions[id]
      local relation
      if panel then
        if matchedIds[id] then
          relation = "match"
        elseif supportsMatch(panels, panel.row, panel.column, matchedIds) then
          relation = "support"
        end
      end

      if relation then
        local kind = classifySwap(swap, side, relation)
        if kind == "insert" or kind == "insertSupport" then
          local destination = side == "left" and swap.column + 1 or swap.column
          insertsByColumn[destination] = insertsByColumn[destination] or {}
          local list = insertsByColumn[destination]
          list[#list + 1] = swap.clock
        end
        if kind and kind ~= "insertSupport" then
          found[kind] = true
        end
        if kind == "catch" or kind == "groundedCatch" then
          local srcCol = side == "left" and swap.column or swap.column + 1
          local dstCol = side == "left" and swap.column + 1 or swap.column
          catches[#catches + 1] = { id = id, row = swap.row, srcCol = srcCol, dstCol = dstCol, clock = swap.clock }
        end

        if relation == "match" then
          -- the same panel swapped the same way in the same row within STEALTH_FRAMES of its previous swap;
          -- only a panel that ends up in the link counts, a double move elsewhere does nothing for the chain
          for earlier = index - 1, 1, -1 do
            local previous = self.swaps[earlier]
            if swap.clock - previous.clock > STEALTH_FRAMES then
              break
            end
            local previousId = side == "left" and previous.leftId or previous.rightId
            if previousId == id and previous.row == swap.row then
              found.stealth = true
              local expectedPrevCol = side == "left" and swap.column - 1 or swap.column + 1
              if previous.column == expectedPrevCol then
                local midCol = side == "left" and previous.column + 1 or previous.column
                local endCol = side == "left" and swap.column + 1 or swap.column
                local otherColor = side == "left" and swap.rightColor or swap.leftColor
                local prevDestUp = side == "left" and previous.leftDestinationUp or previous.rightDestinationUp
                if otherColor ~= 0 and isUnderFallingChain(prevDestUp) then
                  stealths[#stealths + 1] = {
                    id = id, row = swap.row, midCol = midCol, endCol = endCol, clock = swap.clock,
                  }
                end
              end
              break
            end
          end
        end
      end
    end
  end

  for _, stealth in ipairs(stealths) do
    for _, catch in ipairs(catches) do
      if catch.id ~= stealth.id and catch.row == stealth.row + 1
          and catch.srcCol == stealth.midCol and catch.dstCol == stealth.endCol
          and catch.clock > stealth.clock and catch.clock - stealth.clock <= BLOOP_FRAMES then
        found.bloop = true
        break
      end
    end
    if found.bloop then
      break
    end
  end

  for _, clocks in pairs(insertsByColumn) do
    if #clocks >= 2 and clocks[#clocks] - clocks[1] <= TORNADO_FRAMES then
      found.tornado = true
    end
  end

  for _, kind in ipairs(FrameTricks.KINDS) do
    if found[kind] then
      self:count(kind)
    end
  end
end

---@param kind FrameTrickKind
---@return integer
function FrameTricks:countOf(kind)
  return self.counts[kind] or 0
end

-- writes the remembered swaps and trick counts into copy; swap records never change so they are shared
---@param copy table
function FrameTricks:saveIntoRollbackCopy(copy)
  copy.swaps = copy.swaps or {}
  copy.counts = copy.counts or {}
  tableClear(copy.swaps)
  tableClear(copy.counts)
  for i, swap in ipairs(self.swaps) do
    copy.swaps[i] = swap
  end
  for kind, count in pairs(self.counts) do
    copy.counts[kind] = count
  end
end

---@param copy table
function FrameTricks:restoreFromRollbackCopy(copy)
  tableClear(self.swaps)
  tableClear(self.counts)
  for i, swap in ipairs(copy.swaps) do
    self.swaps[i] = swap
  end
  for kind, count in pairs(copy.counts) do
    self.counts[kind] = count
  end
end

return FrameTricks

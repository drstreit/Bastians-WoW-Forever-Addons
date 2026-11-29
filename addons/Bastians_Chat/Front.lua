-- Bastian's Chat, the layout the other parts talk to: the board (ADR 0094, the default since CR1),
-- the two decks (plan-chat-two-decks.md V38) or the Inbox of version 3 (both until CR7). The
-- request bar, People, the menus and the feed call `ns.Front.ShowPerson(...)` and reach whichever
-- window shows.
local _, ns = ...

ns.Front = setmetatable({}, {
  __index = function(_, key)
    local board = ns.Board
    if board and ns.View and ns.View.LayoutKind() == "board" and board[key] ~= nil then
      return board[key]
    end
    local decks = ns.Decks
    if decks and ns.View and ns.View.LayoutKind() == "decks" and decks[key] ~= nil then
      return decks[key]
    end
    return ns.Inbox[key]
  end,
})

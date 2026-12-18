-- The screen line the party keeps left of: its x and the lowest y it holds to (viewport pixels), or nil while there
-- is no panel.
export type ClearLine = () -> (number?, number?)

-- The party's slots and the screen line they keep left of.
export type Clear = { homes: { Vector3 }, line: ClearLine }

return nil

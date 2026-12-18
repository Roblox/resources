-- What the timing bar is shown with.

-- One hit time of an action on the battle's clock, with its inner and outer half windows in seconds and, for a
-- feint, its bait time.
export type Hit = { at: number, inner: number, outer: number, bait: number? }

-- The clock that the hit times are on, in seconds.
export type Clock = () -> number

return nil

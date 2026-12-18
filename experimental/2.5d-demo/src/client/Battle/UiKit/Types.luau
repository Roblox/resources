-- What the UI kit's builders take and give.

-- The properties a builder sets on the instance it makes, by name. The values are `any`: every property has a type
-- of its own, and a table keyed by names chosen at run time cannot say which.
export type Properties = { [string]: any }

-- Called with the scale each time it changes (UiKit.onScale).
export type ScaleListener = (scale: number) -> ()

-- Stops a scale listener.
export type StopListening = () -> ()

-- Called with a key cap's width in units when its measure changes it (UiKit.keyCap).
export type WidthListener = (width: number) -> ()

-- One entry of a row of key hints (UiKit.keyRow): a key and its verb, or a verb alone, which reads as a plain line.
export type KeyHint = { key: string?, verb: string }

return nil

-- A comfort setting's value, as its player attribute holds it.
export type ChoiceValue = number | boolean

-- One comfort setting: its row's label, the player attribute that holds it, and the values a click steps through,
-- each with its name on the row. The first value is the default.
export type Choice = { label: string, attribute: string, values: { ChoiceValue }, names: { string } }

return nil

--!strict
-- Types that more than one Studio2D module uses. A type lives here, not in the module that
-- makes the value, so that two modules never need to require each other for a type.

-- A collision shape in art pixels: a circle, or a rectangle that can be turned.
export type Shape = {
	-- "circle" or "rect".
	shape: string,
	-- The centre.
	x: number,
	y: number,
	-- A rectangle's width and height.
	w: number?,
	h: number?,
	-- A circle's radius.
	r: number?,
	-- A rectangle's turn about its centre, in degrees.
	rotation: number?,
	id: string?,
}

-- Collision shapes sorted into the map cells that their bounds cover, so that a search near a
-- point looks only at the shapes in the cells around it. Shapes.index makes one.
export type ShapeIndex = {
	-- The shapes in each cell. The key is the cell's column and row, as "3:7".
	buckets: { [string]: { Shape } },
	-- The size of a cell in art pixels.
	cellW: number,
	cellH: number,
	-- Every shape, in the order given.
	shapes: { Shape },
}

return {}

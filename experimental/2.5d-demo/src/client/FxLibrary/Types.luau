-- What FxLibrary's calls take and give.

-- Stops a book that plays and removes it; a handle's own method.
export type Stop = (self: Handle) -> ()

export type Handle = {
	Stop: Stop,
}

export type Options = {
	mirror: boolean?,
	scale: number?,
	tint: Color3?,
	speed: number?,
	front: boolean?,
	back: number?,
	alongSight: boolean?,
	light: boolean?,
	start: number?,
}

-- One effect light of the moment, as FxLibrary.shining() lists it.
export type Shine = {
	position: Vector3,
	colour: Color3,
	brightness: number,
	range: number,
}

return nil

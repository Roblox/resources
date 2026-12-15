--!strict

export type CustomAudioClip = { names: { string }, assetID: string, volume: number?, playbackRange: NumberRange? }
export type ReverbTemplate = { [string]: number }
export type RayMode = "Down" | "Forward" | "None"
export type AnimEvent = {
	trackTime: number,
	eventName: string?,
	eventParam: string?,
	once: boolean?,
	raycast: RayMode?
}
export type AnimDefinition = {
	defaultID: string?,
	events: { AnimEvent },
}
export type TrackState = {
	lastTime: number, -- Playback position seen on the previous step, in seconds
	pastFirstPass: boolean -- True once the track has looped past either end
}
export type Tracked = {
	animator: Animator,
	animationFormats: { [string]: { string } }, -- ID formats to try, per animation name
	state: { [string]: TrackState }, -- Present only while that animation's track is playing
	cached: { [string]: string }, -- ID format that worked for the character, per animation name
	stateConnection: RBXScriptConnection, -- For state change detection like landing from jump/fall
	raycastParams: RaycastParams
}
return {}
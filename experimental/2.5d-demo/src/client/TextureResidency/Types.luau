-- What TextureResidency's calls take and give.

-- What a scope holds: sprite characters and images (content ids). `animated`: the sprites' lit quads even where the
-- cast's AnimatedImage draws them now.
export type Set = { sprites: { string }?, images: { string }?, animated: boolean? }

-- One sprite keeper of TextureResidency.report: its character, the scopes that hold it, seconds drawn, whether it is
-- ready, what made it ready (Constants.SIGNALS) after how many seconds, and after how many the memory rule held.
export type KeeperReport = {
	name: string,
	scopes: { string },
	seconds: number?,
	ready: boolean,
	signal: string?,
	toReady: number?,
	quietAfter: number?,
}

-- The images of TextureResidency.report: how many are held and how many of them ready, the slowest's seconds to
-- ready, and some of those still loading.
export type ImagesReport = {
	held: number,
	ready: number,
	slowest: number?,
	loading: { string },
}

export type Report = {
	keepers: { KeeperReport },
	images: ImagesReport,
	textureMb: number?,
	timedOut: number,
}

return nil

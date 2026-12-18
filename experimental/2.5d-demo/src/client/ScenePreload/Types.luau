-- What a scene's preload reports to whoever waits on it (ScenePreload.start).

-- An asset that did not load: its id and its fetch status's name, or Constants.REQUEST_ERROR_STATUS.
export type FailedAsset = { id: string, status: string }

-- `finished` counts the assets asked for so far, of `ids`; `started` is os.clock() at the start. `problem` is the
-- last error of the collection or of a request.
export type Job = {
	done: boolean,
	failed: number,
	failedAssets: { FailedAsset },
	finished: number,
	started: number,
	ids: { string },
	problem: string?,
}

return nil

# Studio2D agent protocol

**Protocol:** `studio2d.authoring.v3`. Implemented by `Endpoint.luau`, `RequestQueue.luau`, `Plugin/Controller.luau` and `Commands.luau`. See the [data model](studio2d-data-model.md) for records, units, transactions and reimport behavior, and the [supported features](studio2d-tech-spec.md#supported-features) for supported features.

Agents author through the loaded plugin. Read the current scene and prepare changes before committing; never overwrite stored JSON or maintain an alternate representation of artwork, collision or hierarchy. Game logic uses the [public gameplay API](studio2d-tilemap-api.md).

## Discover the endpoint

Select the intended Studio instance and DataModel first.

| Context | Transient endpoint | Available work |
| --- | --- | --- |
| Edit DataModel | `ServerStorage.Studio2DAuthoring` | Project/Library/import and map authoring, native history, recovery/setup |
| Test Client DataModel | `Players.LocalPlayer.PlayerGui.Studio2DAuthoring` | The plugin's current live map/selection, map edits, map switching and scoped Set Dress Undo/Redo |

Both folders are non-Archivable and contain `Request` and `Response` StringValues. Root attributes identify `Protocol` and `EditorSession`. No endpoint in the selected DataModel means the plugin is not active there; it is not permission to write the project directly.

Send a unique `describe` request first. It returns version, package runtime version, formats, feature versions, context, command lists, current editor session, next request sequence and bounds. It does not prove that native setup or qualification has passed. In Play, `dressConnected` must be true and the client must own the server's journal before it can edit.

```luau
local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")

-- Edit DataModel. In a test client, use LocalPlayer.PlayerGui instead.
local endpoint = ServerStorage:FindFirstChild("Studio2DAuthoring")
assert(endpoint, "Activate the Studio2D plugin first")
endpoint.Request.Value = HttpService:JSONEncode({
    requestId = "describe-001",
    command = "describe",
})
return "queued"
```

Read `Response.Value` in a later tool call and match `requestId`. Do not wait for a mutation inside the same Studio MCP call that wrote it: that call may still own native history. The endpoint retries history contention with the same prepared plan.

## Request identity and results

Every non-describe request has:

```json
{
  "requestId": "move-001",
  "editorSession": "value-from-describe",
  "sequence": 1,
  "command": "apply",
  "label": "Move selected instance",
  "operations": [
    {"kind": "setObjectTransform", "mapId": "map-id", "id": "object-id", "x": 120.5, "y": 80.25}
  ]
}
```

Use the returned `nextSequence`; do not assume it is 1. The endpoint consumes admitted request identities before execution and retains 128 responses. Retry the **same request ID and identical encoded bytes** after delivery uncertainty. Reusing an ID with changed contents fails. An expired old sequence stays consumed, including after Undo. A new editor session requires a new describe/read/prepare cycle.

If assigning identical bytes would leave `Request.Value` unchanged, set it to the empty string first, then set the saved request bytes. Empty input is ignored. That is delivery retry, not a new authored operation.

Responses have `requestId`, `editorSession`, `nextSequence`, `ok`, and either `result` or `error`. A review response means no edit committed. A successful authored receipt includes the transaction ID/digest, revisions, affected maps, report and resulting manifest. Failed response publication cannot rerun an already consumed operation.

### Large results

Results above 32,000 bytes return `{artifact, bytes, pages, sha256}`. Read `Artifacts/<artifact>/Page0001`, etc., in order, concatenate their exact strings, check byte length and SHA-256, then decode the complete response envelope. Each page contains at most 8,000 bytes. Four artifacts are retained; release them with `result_release`. An expired artifact requires a fresh **query**, never blind reapplication of a mutation.

Requests are at most 32 KiB. The queue holds at most 32 admitted requests, eight prepared Edit plans and 128 responses. Plans/source inputs expire after five minutes; individual result size is at most 16 MiB. Narrow large queries where possible. The [model](studio2d-data-model.md#project-transactions) specifies all delivery limits.

## Endpoint commands

| Command | Input beyond identity | Result / effect |
| --- | --- | --- |
| `describe` | None; session/sequence not required | Current supported context and next sequence |
| `project` | None | Refresh and return available project context; Play includes its current map projection |
| `scene` | Optional `mapId` | Map document; defaults to the open map |
| `selection` | None | Current `mapId` and canonical selection |
| `select` | `selection` | Changes editor selection only |
| `switch` | `mapId` | Opens a map in Edit; travels the author in Play |
| `diagnostics` | None | Project/setup problems, pending recovery, required/supported features and bounded resource counts. When the project cannot be read and no transaction is pending, `recovery` holds the backup review. `outside` holds an unacknowledged store change that Studio2D did not make; editing stays stopped until it is undone or a person acknowledges it in the editor. `images` lists each bound page image or part that Roblox did not deliver this plugin session, with its page, part, asset ID, status and the message that the editor shows |
| `prepare` | `operations`, optional `label`, `expected` | Edit only: detached plan ID/digest, report, change count, before/after manifests and requirements |
| `commit` | `planId`, `digest`, optional `reviewDigest` | Edit only: commits that exact plan or returns its retained receipt |
| `apply` | `operations`, optional `label`, `expected`, `reviewDigest` | Edit: prepare and commit ordinary work, or return a review plan. Play: call the same live controller as the UI, with server review when required |
| `cancel` | `planId` | Edit only: releases a prepared storage plan |
| `undo`, `redo` | None | Native history in Edit; scoped authoring history in Play |
| `setup` | None | Edit only: preflight project, verify package/runtime ownership, install |
| `recover` | `transactionId` | Edit only: recover exact interrupted-transaction preimages |
| `restore` | `backupId`, `expected` | Edit only, when the project cannot be read: restore one reviewed backup preimage. `expected` is `recovery.manifest` from `diagnostics`; a changed store refuses |
| `input_begin`, `input_chunk`, `input_cancel` | See intake below | Edit-only bounded source transfer |
| `import_pick`, `import_start`, `import_status`, `import_resume` | See intake below | Plugin-owned import jobs, version 1 |
| `import_prepare`, `import_review`, `import_upload`, `import_apply`, `import_cancel` | See intake below | Reviewed intake and low-level compatibility |
| `cuts_open` | `pageId` | Edit only: open a detached review of current page cuts, without source acquisition; returns `draftId`, `digest`, `cuts`, `report` |
| `cuts_edit` | `draftId`, selected cut-index dictionary `selected`, `action`, optional `value` | Same gestures as the visual workspace: draw/resize rectangle; split-x/split-y at an absolute pixel coordinate; merge/delete/name/pivot/collision/none; clip; undo/redo. Returns updated cuts/digest/effects. Tiles retain grid identity |
| `cuts_inspect`, `cuts_refresh` | `draftId` | Inspect, or rebase onto nonconflicting current project data while preserving pending edits; conflicts retain the draft |
| `cuts_apply`, `cuts_cancel` | `draftId`; apply also takes reviewed `digest` | Commit once through native history, or discard. No upload, source fingerprint change or source-base advancement |
| `result_release` | `artifact` | Frees a result artifact |

`expected` in Edit is `{revision?, libraryRevision?, maps?}`, where `maps` maps IDs to revisions. A plan still captures exact bytes even when expectations are omitted. Stale plans must be prepared again. Do not call commit with a newly invented digest.

`diagnostics.lastHistory`, when a native history event has occurred, reports its
guard, read/reconcile/UI and editor-panel/draw durations, whether the validated
read cache hit, and the next observed Heartbeat interval. These are transient
diagnostic timings, not saved facts or a guarantee that displayed pixels have
settled. Endpoint Undo reply latency alone is not end-to-end keyboard/viewport latency.

For Edit bulk review, use `prepare`, inspect its complete `report`, then `commit` with `reviewDigest=report.digest`. For Play bulk work, `apply` without a review digest returns `result.review`; inspect its report and send a new request with the same operations and `reviewDigest=report.digest`. The server refuses if the reviewed semantic preconditions changed. Storage plan IDs and Dress journal sequences are separate; the Play controller manages the latter.

## Canonical selection

```luau
{
    nodes = { "object/obj-id", "folder/fld-id" },
    cells = { ["layer-id"] = { ["2:3"] = true, ["3:3"] = true } },
    library = { kind = "slice", id = "slc-id" },
    collision = { objectId = "obj-id", index = 1 },
}
```

Optional fields describe different selection types; send only the intended type and `nodes={}` when selecting cells/Library/inherited collision. Standalone colliders use `nodes={"collider/id"}`. Multi-layer cell selection preserves layer identity and shared transform bounds, as specified in [cell commands](studio2d-data-model.md#command-surface). An active cell selection bounds the canvas cell tools; commands never read it, so to fill inside it, pass that layer's selected keys as `fill.keys`. Selection and clipboard values are never saved.

## Typed operations

The operations below are the complete source vocabulary. Each uses `kind` as its discriminator. Records and accepted fact fields come from the [data model](studio2d-data-model.md#records); unknown fields/operations fail. IDs can be supplied or allocated once during preparation where creation allows it. Use the returned created IDs.

| Operation | Main inputs |
| --- | --- |
| `createMap` | Optional `id`; `name`, `view`, `width`, `length`, `cellSize`, optional `start` |
| `removeMap` | `mapId`, replacement `startMapId` when needed; resolve external references first |
| `setProject` | `patch`, optional `clear`; start map/camera |
| `setMap` | `mapId`, `patch`, optional `clear`; validated map settings |
| `createTile`, `createSlice`, `createSource`, `createTerrainSet`, `createCharacterSprite` | `record`, optional stable `id`. A page enters the Library only through import, which reviews its pixels or binds an existing image ID |
| `setPlayer` | Complete `record`, or `clear=true` |
| `setLibraryFacts` | `ownerKind`, `id`, `edits` with fact paths, Presence and Studio/file ownership. An imported page's `image` and `parts` are refused, except back to the import's reviewed value; rebind it with `import_prepare` and `import_review` bindings |
| `removeLibrary` | `ownerKind`, `id`; references must be resolved in the same transaction |
| `activateImport` | Internal reviewed `planId`, `digest`; normally use `import_apply` |
| `applyCutReview` | Internal reviewed `planId`, `digest`; normally use `cuts_apply`. Accepts only plugin-generated, baseline-checked cut reviews, never caller-supplied geometry evidence |
| `createLayer` | `mapId`, optional `id`, `name`, `parent` |
| `setLayer` | `mapId`, `id`, `patch`, optional `clear` |
| `paint` | `mapId`, `layerId`, `cells={{u,v,ref?},...}` |
| `fill` | `mapId`, `layerId`, `u`, `v`, `ref`; optional unique cell `keys` bound the flood, which must start on one of them |
| `transformCells` | `mapId`, `layerId`, unique `keys`; optional common `bounds`, `dx`, `dy`, `turns`, flips, `copy`, `toLayerId` or new-layer ID/name |
| `pasteCells` | `mapId`, `layerId`, destination `u,v`, detached `pattern` |
| `setCellCollision` | Side view: `mapId`, `layerId`, occupied `keys`, `collision` or `clear=true` |
| `createInstance` | `mapId`, optional `id`, complete `record` or `art`/`name` shorthand, optional world `x,y`, `parent` |
| `setInstance` | `mapId`, `id`, `patch`, optional `clear` |
| `setState` | `mapId`, `id`, existing `state` |
| `setObjectTransform` | `mapId`, `id`, any world `x,y`, `rotation`, `scale`, flips, `zOffset` |
| `setCollider`, `setReferenceImage` | `mapId`, optional `id`, complete `record`, optional `parent` when creating |
| `addFolder` | `mapId`, optional `id`, `name`, `parent` |
| `setNode` | `mapId`, qualified `key`, `patch`, optional `clear` |
| `moveNodes` | `mapId`, `keys`, optional new `parent` and sibling `before` |
| `groupNodes` | `mapId`, `keys`, optional folder `id`, `name` |
| `ungroupFolder` | `mapId`, qualified folder `key` |
| `removeNodes` | `mapId`, `keys`, explicit `children` policy when required, optional `removeReferences` |
| `duplicateNodes` | `mapId`, `keys`, optional pixel `dx,dy` |
| `setSpawn`, `setExit`, `bindBehavior` | `mapId`, `id`, complete `record` or `remove=true` |
| `replaceArtwork` | Equal-kind `from/to={kind,id}`, `scope`, scoped `mapId/keys/cells` |
| `mergeTileLayers` | `mapId`, adjacent sibling layer `ids` in bottom-to-top order |

Library/source/camera ownership, lock rules, view restrictions and removal/reference closure apply to all paths. `describe.commands` filters this list to the current context. Play permits existing map operations; project-wide Replace and all Library/import/map-lifecycle commands remain Edit-only. Snap, selection, code highlighting and brushes are session preferences, not operations. So is the editor's active placement folder ([placement rules](studio2d-data-model.md#tree-and-depth-contract)), which the editor sends as `createInstance.parent`. Without `parent`, `createInstance` adds the instance at the top of World. The editor's Apply to all copies ([collision editing](studio2d-data-model.md#collision-resolution)) is one Edit `apply` with two existing operations: `setLibraryFacts` on the copy's definition and `setInstance` with `clear={"collision"}` on the copy.

## Import source transfer and review

Prefer the plugin-owned workflow when `describe.importJobs.version=1`:

1. `import_pick`: `{importId?, settings?, resumeId?}` opens the native multi-file picker and returns a bounded draft summary. `resumeId` reselects the exact source batch for a persisted job. Alternatively transfer source bytes with the deterministic client below and supply initial `settings`, `requireIntent=true`, `summary=true` to `import_prepare`.
2. `import_review`: `{draftId, patch?, summary=true, page?}` reviews the current recipe. Summary pages contain at most 12 source entries and eight issues; omit `summary` to drill into the full report using the existing artifact protocol. Set Tiles/Objects/Animation before component slicing. A grid's `roles` dictionary maps source ordinals to `tiles`, `objects`, `animation` or `skip` on the same page.
3. `import_start`: `{draftId, digest, creator?}` freezes reviewed source/recipe/creator consent and returns immediately. The plugin publishes one part at a time, at most 30/minute, validates returned bindings and automatically commits one import transaction. No per-part tool loop or second Apply is needed. It automatically selects the resulting Library collection.
4. `import_status`: `{jobId?}` returns one job or the bounded shared job/draft list. `import_resume`: `{jobId, retry?}` resumes interrupted work; a definite failure requires explicit `retry=true`. An uncertain result requires existing-receipt reconciliation through `import_upload` first. A `review` state requires fresh review and `import_start`, not Resume. Dismissed progress continues; `import_cancel` explicitly stops future upload/activation. Neither cancellation nor Undo deletes assets.

Jobs freeze publishing consent separately from activation baselines. Routine map edits and five-minute expiry do not restart uploads; current dependent data is revalidated immediately before committing. Changed effects require review, with old choices cleared. A local journal retains only fingerprints, prospective choices/identities and progress; restart requires exact source reselection. Successful receipts are reused and uncertain outcomes are never blindly retried. `describe.upload.configured` names the adapter; `nativeVerified` means a native publishing call succeeded in this plugin session, not moderation approval. Local plugin installation and the **CreateAssetAsync Luau API** Studio beta (then restart) are prerequisites.

For optional automated byte transfer, run `python3 studio2d/tools/import_transfer.py <files...> --output local/<new-directory> [--settings <json>] [--import-id <id>]`. Execute the generated numbered batch scripts in the chosen Edit DataModel, in order. Each script is under 20,000 bytes and queues a deterministic background client; read its matching numbered status script before the next batch. Status requires the exact batch request ID, never an intermediate describe response; the unnumbered status script checks the final batch. The manifest states exact source hashes, source bytes, batch count and endpoint-request count up front. Stop on error or session change; never blindly regenerate/replay a consumed transfer. The final batch prepares a bounded review only; it never publishes or activates. This optional client neither runs a server nor accesses credentials; source reading is its only role. Human importing uses the file picker directly.

Low-level compatibility operations remain available:

`input_transfer` is the plugin-owned batching boundary used by the optional client:
`{transferId, batch, rows}` with at most 32 source operations per 32 KiB request.
Rows may only begin an input, append a chunk or finish with `import_prepare`;
input IDs are resolved inside the plugin. Two concurrent transfers are retained,
within existing input byte/count/expiry limits. Replaying an identical last batch
returns its receipt; changed/out-of-order batches refuse. `{transferId, cancel=true}`
releases unfinished transfer buffers, not an already prepared import draft.
No source batch can upload assets or activate authored data.

1. `input_begin`: `{name, bytes, hash}` with lowercase SHA-256. Receives an input `id`, `chunkBytes=4096`, encoding `hex`.
2. `input_chunk`: `{inputId, index, hex}`; indices are one-based and chunks are exact 4,096-byte pieces, except the final one. Identical chunk retries are accepted.
3. `import_prepare`: `{inputs={inputId,...}, importId?, settings?, requireIntent?, summary?, page?}`. Omit importId for a new import; name an existing one for reimport. Complete source hashes are checked before reading. Successful transfer releases the input buffers into the draft. Older calls retain their full-report behavior.
4. Inspect `{draftId, planId, digest, ready, report, error}`. `import_review` takes `{draftId, patch={settings?, bindings?, choices?, refresh?}}`. Each supplied dictionary replaces that part of the draft. After an intervening project edit, `refresh=true` captures the new baseline and clears old merge choices; inspect the resulting review before publishing or applying. Use the report and [import contract](studio2d-data-model.md#the-bridge-import-and-reimport); do not invent source bases or alpha evidence.
5. Optional `import_upload`: `{draftId, digest, uploadDigest=report.upload.digest, creator={type="User" or "Group", id}, members?, retry?}`. Inspect `describe.upload` and show its default creator before publishing. Each call uploads one pending part and returns `status`, `completed`, `total`, `receipts` and complete-page `bindings`. Repeat only while status is `pending`, using the same reviewed digests. `complete` means publishing finished, not that the assets are available. Returned bindings are retained in the draft; call `import_review` again to check them before Apply. Explicit `members` uploads selected reviewed pages again; the default uploads unbound pages. A failed part requires an explicit `retry=true`; `reconcile` and `storage-error` stop the loop. For an uncertain result, inspect Creator Hub and call `import_upload` with `reconcile={key=receipt.key, image="rbxassetid://..."}`; source pixels and dimensions must match. There is no blind retry of an uncertain asset creation. Cancellation/Undo never delete assets.
6. `import_apply`: `{draftId, digest}` from the final ready review. It validates bindings, exact baseline, complete references and encoded limits before one commit. A failed/cancelled/stale plan advances no source bases.
7. `import_cancel`: `{draftId}`; `input_cancel`: `{inputId}` for unfinished transfers.

An agent holds at most two drafts and the editor one, so neither consumes the other's admission slot. Unstarted editor reviews discard on close; started jobs continue. The editor's status line reports when a job finishes or stops. Before it picks files, **Import** opens one unfinished job: the editor's own, one with no draft, or, while the journal is full, the oldest. A person can cancel that job without its files. Picking an agent job's exact source files again also reopens it. Unload releases source pixels; the bounded local journal supports reselection rather than automatic replay ([draft lifetime](studio2d-data-model.md#picking-the-file)).

There are at most 16 inputs totaling 128 MiB, with 64 MiB per transfer. Individual decoded members obey stricter PNG/JSON/ZIP acquisition bounds. Reader settings, image-part bindings and merge choices are described in the [art contract](studio2d-art-prompts.md); image dimensions alone are not proof of pixel identity.

For bare PNGs, `settings.pages[member].content` chooses `tiles`, `objects` or `animation`. This recipe creates the existing tiles, slices and slice-owned clips. `mode` chooses `grid`, `objects` (transparent components), `rectangles` (manual cuts) or `page` (no cuts). Tiles require a grid; the other content choices accept a grid or manual cuts. A grid has `w`, `h`, optional `marginX`, `marginY`, `spacingX` and `spacingY`, in whole source pixels. Review never scales an upload to fit.

For example, the following `settings` imports a reviewed 64 × 80 frame grid with one animation per row. The dimensions here are a caller's choice, not a format-specific guess:

```luau
{
    rawCollision = "none",
    pages = {
        ["art/trees.png"] = {
            content = "animation", mode = "grid", grid = { w = 64, h = 80 },
            animation = { group = "rows", ms = 100, loop = "loop" },
        },
    },
}
```

`animation.group` is `all`, `rows` or `columns`; pixel suggestions never select grouping. Optional `animation.clips["1"]` (and subsequent group numbers) gives `{name, order={3,2,1}, durations={100,120,100}, loop="pingpong"}`. Frame numbers refer to the page's ordered cuts and may repeat; each clip has at most 128 frames. The report returns editable `frameProposals`, actual `animations`, `pageKinds`, `bindingChecks`, skipped members, named issues and the upload manifest. Accepted frames/timing and manual cuts are reconstructed from source bases on reimport and are not copied into saved settings.

New bare art starts with explicit `rawCollision="none"`; a page's `collision="suggested"` opts into pixel geometry. Supplied metadata and manual cut facts retain their higher priority. `settings.exclude[member]=true` excludes a source, preserving its name/reason in the skipped report; a required metadata or collision dependency refuses exclusion. Old imports without the new recipe retain their prior collision behavior. Successful publishing receipts can recover bindings after reselection. A failed asset fetch keeps Apply unavailable even when its pixels can be inspected; no fetch status is a moderation verdict.

## Required working discipline

Read/preflight planned bulk changes and Play loads against the current native project before writing or asking for a user test. Source fixtures supplement that preflight. Preserve unrelated content and developer scripts. Record actual loaded editor/runtime identities and do not call a source count a native pass.

A behavior brief is copied context, not an instruction to execute blindly. Refresh selection/revisions before using it. Do not send it to other people or external services without the user's instruction. Keep game rules in developer scripts or demos; a generic API gap belongs in the plugin and its governing docs.

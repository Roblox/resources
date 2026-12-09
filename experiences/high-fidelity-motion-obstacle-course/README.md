# High Fidelity Motion Obstacle Course

An obstacle course for trying out the High Fidelity motion system from the Character Controller Library: climbing,
crouching, sprinting, and moving platforms, plus a two-stage tutorial built around where the avatar is facing.

https://www.roblox.com/games/99968606128588/High-Fidelity-Motion-Obstacle-Course

`HighFidelityMotionObstacleCourse.rbxl` is the complete place, including the course, the avatar settings, and the
scripts. The scripts are also under `src/` so you can edit them with Rojo: run `rojo serve`, open the place file in
Studio, and connect the Rojo plugin.

## Obstacles

| Obstacle | Script | How it works |
|---|---|---|
| Gaze tutorial, stage 1 (optical scanner) | `Stage1_ScannerClient`, `Stage1_ScannerServer` | Step on three floor nodes in order while facing the scanner eye. Turning away resets your progress; finishing opens the bulkhead. |
| Gaze tutorial, stage 2 (statue courtyard) | `Stage2_StatueClient`, `Stage2_GazeEffectClient`, `Stage2_StatueServer`, `Stage2_ExitServer`, `Stage2_ExitFeedbackClient` | Cross the courtyard while keeping the Guardian statue on screen and in front of you. If you lose it, the statue lunges and you're sent back. Reaching the exit opens the doors; walking out resets the tutorial. |
| Climbing wall | `FreeWallClimb` | Parts tagged `FreeClimb` can be climbed in any direction, around corners, and over the top edge. Jump to push off. |
| Low clearance bridge | `CrouchClient` | Press Ctrl to crouch. You can't stand up again until there's headroom. Defers to the High Fidelity `Crouching` ability when the character has it. |
| Swing Time | `SwingTimeClient` | Platforms swing from a truss. Avatars standing on a platform are carried with it. |
| Sweeper Showdown | `SweeperShowdownClient` | Arms spin around a tower. Ride the lower blade, and jump or duck the bars that knock you off. |
| Pendulum hammers | `PendulumSwing` | Hammers swing in a cascading wave, then fall into sync. A hit knocks you down and launches you. |
| Knockout Crossing | `KnockoutCrossingClient` | Gloves punch out of the walls at random. A flashing ring warns you before each punch. |

Every moving obstacle is driven by `workspace:GetServerTimeNow()`, so all players see the same motion without the
server replicating it. Each client moves the obstacles and checks hits only against its own character.

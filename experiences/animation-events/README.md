# AnimationEvents

The **AnimationEvents** module is for any creator who wants to hook up points along a character animation timeline to events, dynamically through scripting without owning or even touching animation files.

- Easily update your game to make all characters (yours and other players') emit accurate footstep, landing, swimming, and climbing sounds. Less than a minute to get most games up-and-running!
- Get **real** character animation audio and dump the looping `RbxCharacterSounds` tracks that never change in speed, volume, or by material.
- Footsteps and ladder touches match the actual material they touch, or any part can have an override attribute associated with an audio asset (43 materials are supported, each with a publicly-accessible audio clip). Or hook up your own audio clips by ID!
- Don't own the animations or don't want to edit animation tracks? No need to! The module picks up tracks by name, and you just define via scripting where along those tracks you want to fire events.
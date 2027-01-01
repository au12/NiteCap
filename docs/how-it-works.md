# How it works

## Levels macOS has

NiteCap asks CoreBrightness, the macOS framework behind the Control Center slider, for the level. macOS holds it from there.

## Levels macOS doesn't have

macOS won't rest anywhere between off and about 2%. It does pass through on the way, though: a fade from the minimum to off goes through every step in between. Make that fade slow enough and the light sits on one step for a while.

The backlight's driver reports the step it's on, so NiteCap watches it and turns the fade around before the light leaves the step you chose. There are three ways to do that, and [Tune](features.md#tune-for-this-mac) picks one:

| Method | What it does |
|---|---|
| Steady | Works out where the light is inside its step from the speed of the fade, turns around before the edge, and corrects itself after every slip |
| Hands off | Lets the light drift in the slower direction and steps in when it slips |
| Timed | Turns around on a fixed beat. Here to compare with |

The longest fade macOS will do is 65.5 seconds: it keeps the length in 16 bits, so 500 seconds turns into 41. It also ignores a new fade to where the light is already headed, whatever its length, so NiteCap turns the other way for a moment first. Both were measured on a 2024 MacBook Pro with macOS 27.

Whether you can see any of this depends on your MacBook and how dark the room is. At the lowest levels one step is a large part of the light, so a single slip shows.

## F5 and F6

Apple's `hidutil` turns the two media keys into F18 and F19, which no Mac keyboard has, and NiteCap registers those as shortcuts. It needs no Accessibility or Input Monitoring permission and can't see what you type. Key changes you made yourself are kept.

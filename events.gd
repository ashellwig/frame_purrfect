extends Node
## Game-wide signal bus.


@warning_ignore_start("unused_signal")

## Every collectible in the level has been picked up.
signal level_completed

## A pickup was just collected; the level's counter should refresh.
signal collectible_collected

## The player touched a hazard and is being sent back to the level's start.
signal player_died

@warning_ignore_restore("unused_signal")

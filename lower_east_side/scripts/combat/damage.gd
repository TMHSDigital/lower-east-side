extends RefCounted
## Damage kinds. The kind of the blow that drops someone decides what happens to them:
## fists and melee knock out, guns kill.

const MELEE := 0
const GUN := 1

## What a blow of this kind does to someone it drops: &"knocked_out" for melee, &"killed" for a gun.
static func outcome(kind: int) -> StringName:
	return &"killed" if kind == GUN else &"knocked_out"

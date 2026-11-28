@tool
extends Resource

@export_range(30,36) var tile_count: int = 36
@export var energy_cost: int = 1
## Etapa 4.4: roll multipliers the player may choose. A roll at xN costs N x energy_cost and
## multiplies the eligible tile reward; it never changes the dice or the distance walked.
@export var multipliers: PackedInt32Array = PackedInt32Array([1,2,3,5,10])
@export var energy_max: int = 100
## Seconds per regeneration step (initial design value: 600 = +1 energy every 10 minutes).
@export var regeneration_seconds: int = 600
@export var regen_amount: int = 1
## Technical ceiling for prize energy (wheel, events). Regeneration never fills above energy_max.
@export var energy_hard_cap: int = 9999
## Offline clock guard: remember the latest time seen and never regenerate from an earlier one.
@export var clock_mark_enabled: bool = true
@export_range(1.5,2.5) var shortest_move: float = 1.5
@export_range(1.5,2.5) var longest_move: float = 2.5


func duration(steps: int) -> float:
	return lerpf(shortest_move, longest_move, (steps - 2) / 10.0)


func roll_cost(multiplier: int) -> int:
	return energy_cost*multiplier


func valid_multiplier(multiplier: int) -> bool:
	return multipliers.has(multiplier)

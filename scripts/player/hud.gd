extends CanvasLayer
## Minimal HUD: HP + stamina bars, currency, Health Shard charges, Stamina
## Draughts (the stamina bar turns green while a draught's boost runs).
@export var player: Player
@onready var hp_bar: ProgressBar = %HpBar
@onready var stamina_bar: ProgressBar = %StaminaBar
@onready var currency_label: Label = %Currency
@onready var shards_label: Label = %Shards
var draughts_label: Label

func _ready() -> void:
	player.health.changed.connect(func(hp, m): hp_bar.max_value = m; hp_bar.value = hp)
	player.stamina_changed.connect(func(v, m): stamina_bar.max_value = m; stamina_bar.value = v)
	GameState.currency_changed.connect(func(c): currency_label.text = "Currency: %d" % c)
	GameState.shards_changed.connect(_show_shards)
	hp_bar.max_value = player.health.max_hp; hp_bar.value = player.health.max_hp
	stamina_bar.max_value = player.max_stamina; stamina_bar.value = player.max_stamina
	currency_label.text = "Currency: %d" % GameState.currency
	_show_shards(GameState.shard_charges, GameState.shards)
	draughts_label = shards_label.duplicate()
	draughts_label.unique_name_in_owner = false
	shards_label.get_parent().add_child(draughts_label)
	GameState.draughts_changed.connect(_show_draughts)
	_show_draughts(GameState.stamina_draughts)
	player.draught_changed.connect(func(on: bool):
		stamina_bar.modulate = Color(0.6, 1.6, 0.8) if on else Color.WHITE)

## Hidden until the first draught is found.
func _show_draughts(count: int) -> void:
	draughts_label.visible = count > 0
	draughts_label.text = "Stamina Draughts: %d (G)" % count

## Hidden until the first shard is found.
func _show_shards(charges: int, owned: int) -> void:
	shards_label.visible = owned > 0
	shards_label.text = "Health Shards: %d/%d (F)" % [charges, owned]

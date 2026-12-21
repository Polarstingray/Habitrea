extends CanvasLayer
## Minimal HUD: HP + stamina bars, currency, Health Shard charges.
@export var player: Player
@onready var hp_bar: ProgressBar = %HpBar
@onready var stamina_bar: ProgressBar = %StaminaBar
@onready var currency_label: Label = %Currency
@onready var shards_label: Label = %Shards

func _ready() -> void:
	player.health.changed.connect(func(hp, m): hp_bar.max_value = m; hp_bar.value = hp)
	player.stamina_changed.connect(func(v, m): stamina_bar.max_value = m; stamina_bar.value = v)
	GameState.currency_changed.connect(func(c): currency_label.text = "Currency: %d" % c)
	GameState.shards_changed.connect(_show_shards)
	hp_bar.max_value = player.health.max_hp; hp_bar.value = player.health.max_hp
	stamina_bar.max_value = player.max_stamina; stamina_bar.value = player.max_stamina
	currency_label.text = "Currency: %d" % GameState.currency
	_show_shards(GameState.shard_charges, GameState.shards)

## Hidden until the first shard is found.
func _show_shards(charges: int, owned: int) -> void:
	shards_label.visible = owned > 0
	shards_label.text = "Health Shards: %d/%d (F)" % [charges, owned]

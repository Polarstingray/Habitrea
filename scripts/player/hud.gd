extends CanvasLayer
## Minimal HUD: HP + stamina bars, currency.
@export var player: Player
@onready var hp_bar: ProgressBar = %HpBar
@onready var stamina_bar: ProgressBar = %StaminaBar
@onready var currency_label: Label = %Currency

func _ready() -> void:
	player.health.changed.connect(func(hp, m): hp_bar.max_value = m; hp_bar.value = hp)
	player.stamina_changed.connect(func(v, m): stamina_bar.max_value = m; stamina_bar.value = v)
	GameState.currency_changed.connect(func(c): currency_label.text = "Currency: %d" % c)
	hp_bar.max_value = player.health.max_hp; hp_bar.value = player.health.max_hp
	stamina_bar.max_value = player.max_stamina; stamina_bar.value = player.max_stamina
	currency_label.text = "Currency: %d" % GameState.currency

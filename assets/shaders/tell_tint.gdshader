shader_type canvas_item;
// Placeholder art (playtest 4, E3): mixes an attack-tell colour into the
// sprite instead of multiplying it, so white (stagger) and grey (recover)
// still show on textured art. Alpha is untouched, so modulate.a (i-frames)
// and transparent pixels keep working. Driven by scripts/combat/actor_art.gd.

uniform vec4 tell_color : source_color = vec4(1.0);
uniform float tell_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	COLOR.rgb = mix(COLOR.rgb, tell_color.rgb, tell_amount);
}

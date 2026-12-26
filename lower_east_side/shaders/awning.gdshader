shader_type spatial;
render_mode cull_disabled;
// The only thing here that dissolves: a `discard` slows down all that is drawn with it.
#define AWNING
#include "res://shaders/dressing.gdshaderinc"

shader_type spatial;
render_mode cull_disabled;
// Apart from the rest, for a `discard` slows down all that is drawn with it.
#define CUT
#include "res://shaders/shop_sign.gdshaderinc"

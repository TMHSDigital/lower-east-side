extends RefCounted
## --glare=folder: the balls of light. One pixel that is infinite or not a number is spread by the
## night bloom into a white ball, on whatever is far down a street. This looks both ways down
## long streets with shops, where the most things stand, at night, with the game's own camera, writes each picture to the folder and
## fails if there is a big spot of pure white in one: no lamp or sign is as large as that.
## Needs the GPU, so it isn't one of the headless tests: tools/test.ps1 -Glare <folder>.

const STREETS := 7
const APART := 90.0  # metres from one to the next
const FAR := 500.0
const WHITE := 252  # of 255, in all three colors
const LARGEST := 10  # pixels, the side of a white square there may be in 1600x900

## The side of the largest all-white square in a picture, in pixels.
static func largest_white(im: Image) -> int:
	var pic := im.duplicate() as Image
	pic.convert(Image.FORMAT_RGB8)
	var b := pic.get_data()
	var w := pic.get_width()
	var above := PackedInt32Array()
	above.resize(w + 1)
	var best := 0
	var i := 0
	for y in pic.get_height():
		var diagonal := 0
		for x in range(1, w + 1):
			var up := above[x]
			if b[i] >= WHITE and b[i + 1] >= WHITE and b[i + 2] >= WHITE:
				above[x] = mini(mini(up, above[x - 1]), diagonal) + 1
				best = maxi(best, above[x])
			else:
				above[x] = 0
			diagonal = up
			i += 3
	return best

## Where to stand and which way to look: [[length, spot, direction]], the longest first.
static func long_views(samples: Array, dressing: Node, space: PhysicsDirectSpaceState3D) -> Array:
	var all := []
	for s in samples:
		if dressing.share(s.p) < 1.0:
			continue
		for way in [1.0, -1.0]:
			var dir := Vector3(s.dir.x, 0, s.dir.y) * float(way)
			var at := Vector3(s.p.x, 4.0, s.p.y)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at, at + dir * FAR, 1))
			all.append([at.distance_to(hit.position) if hit else FAR, at, dir])
	all.sort_custom(func(a, b): return a[0] > b[0])
	var out := []
	for v in all:
		if out.all(func(o): return o[1].distance_to(v[1]) > APART):
			out.append(v)
			if out.size() == STREETS:
				break
	return out

func run(dt: Node, samples: Array) -> void:
	var tree := dt.get_tree()
	var folder := str(dt.switches["--glare"])
	await tree.create_timer(1.0).timeout
	dt.hud.visible = false
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = dt.get_viewport().get_camera_3d().far
	dt.get_parent().add_child(cam)
	cam.make_current()
	var views := long_views(samples, tree.get_first_node_in_group("dressing"), dt.player.get_world_3d().direct_space_state)
	var bad := 0
	for i in views.size():
		var at: Vector3 = views[i][1]
		dt.player.global_position = Vector3(at.x, 0.2, at.z)
		dt.player.visible = false
		cam.global_position = Vector3(at.x, 1.8, at.z)
		await tree.create_timer(2.0).timeout  # what stands along the street is put up bit by bit
		for way in 2:
			cam.look_at(cam.global_position + views[i][2] * (50.0 if way == 0 else -50.0) + Vector3(0, 1, 0))
			await tree.create_timer(0.5).timeout
			for car in tree.get_nodes_in_group("traffic") + tree.get_nodes_in_group("patrol"):
				car.visible = false  # headlights close by are as white
			for frame in 6:  # the bloom has none of them left
				await tree.process_frame
			await RenderingServer.frame_post_draw
			var im := dt.get_viewport().get_texture().get_image()
			im.save_png(folder.path_join("glare_%d%s.png" % [i, "ab"[way]]))
			var side := largest_white(im)
			bad += int(side > LARGEST)
			print("GLARE %s %d%s at (%.0f,%.0f): the largest white spot is %d pixels" % ["FAIL" if side > LARGEST else "PASS", i, "ab"[way], at.x, at.z, side])
	print("GLARE %s" % ("PASSED" if bad == 0 and views.size() == STREETS else "FAILED"))
	dt.quit_fn.call(0 if bad == 0 and views.size() == STREETS else 1)

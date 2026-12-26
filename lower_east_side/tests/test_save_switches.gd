extends RefCounted
## Which debug switches let a run read and write the player's save (#63): a benchmark
## or a screenshot must never continue or overwrite the real run.

const GROUP := "save_switches"

static func run(t: SceneTree) -> void:
	var M = load("res://scripts/main.gd")
	t._check(M.saves_run({}), "a normal launch reads and writes the save")
	t._check(M.saves_run({"--continue-check": true}), "--continue-check saves (to its scratch file)")
	for s in ["--bench", "--time", "--rain", "--autotest", "--screenshot", "--pose", "SIGNPROBE", "--unbaked", "--world-seed", "--bake-world", "--glare"]:
		t._check(not M.saves_run({s: true}), "%s never touches the player's save" % s)
	t._check(not M.saves_run({"--bench": true, "--time": "night"}), "-Bench -Time night never touches the save")
	# --seed=N replays a run's weather, alarms and fence item (#96, #77); anything but a whole number is ignored.
	t._check(M.seed_switch({"--seed": "12345"}) == 12345, "--seed=12345 picks that seed")
	t._check(M.seed_switch({}) == -1 and M.seed_switch({"--seed": "abc"}) == -1 and M.seed_switch({"--seed": true}) == -1
		and M.seed_switch({"--seed": "-4"}) == -1, "no seed, or a bad one, means a random run")
	t._check(M.seed_switch({"--world-seed": "2", "--seed": "7"}, "--world-seed") == 2, "--world-seed=2 is read the same way")
	t._check(M.draws_live({"--unbaked": true}) and M.draws_live({"--world-seed": "2"}) and not M.draws_live({"--seed": "2"}),
		"--unbaked and --world-seed draw the layout live, --seed doesn't")
	t._finished.append(GROUP)

extends RefCounted
## Seed module: people you can hire.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).


static func run(s) -> void:
	s._staff_def("dish_hand", "Dish Hand", "dishwasher", 60.0, 35.0, 0.6, Color("6a8fa0"), 1, "Washes dishes at the sink, runs the dishwasher and puts clean plates away.")
	s._staff_def("busser", "Busser", "busser", 60.0, 30.0, 0.7, Color("8f7a5a"), 2, "Clears dirty tables and wipes up crumbs. Drops the dishes at a Dish Drop when there is one.")
	s._staff_def("stocker", "Stocker", "stocker", 70.0, 30.0, 0.7, Color("7a8f5a"), 2, "Carries deliveries from the dock onto shelves (cold stuff first) and keeps every hopper topped up with what it is set to hold. Leaves one crate of each food on the shelves for people cooking by hand.")
	s._staff_def("waiter", "Waiter", "server", 80.0, 40.0, 0.8, Color("8c5a7a"), 3, "Takes orders as soon as tables are ready, carries finished dishes from the pass to the tables that ordered them (longest-waiting first), and buses tables in between. Steps aside when you are already on it.")

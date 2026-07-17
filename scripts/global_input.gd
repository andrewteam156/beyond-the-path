extends Node

func _ready() -> void:
	# Looks for the text file you made in your main folder
	if FileAccess.file_exists("res://gamecontrollerdb.txt"):
		var database_string = FileAccess.get_file_as_string("res://gamecontrollerdb.txt")
		
		# Forces Godot to load your N-SL controller mappings natively
		Input.add_joy_mapping(database_string, true)
		print("SUCCESS: N-SL Controller database loaded natively!")
	else:
		print("ERROR: gamecontrollerdb.txt was not found in the main project folder.")

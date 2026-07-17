extends CharacterBody3D

const WALK_SPEED = 5.0
const SPRINT_SPEED = 8.5  # Minecraft style fast running speed
const JUMP_VELOCITY = 4.5
const MOUSE_SENSITIVITY = 0.003

# CURRENT SPEED TRACKERS
var speed = WALK_SPEED
var is_sprinting = false

# MINECRAFT DOUBLE-TAP CONTROLLER TRACKERS
const DOUBLE_TAP_TIME_WINDOW = 0.25  # Max time allowed between taps (in seconds)
var last_forward_tap_time = 0.0
var stick_was_centered = true

# N-SL WIRELESS CONTROLLER CONFIGURATION
const JOYSTICK_SENSITIVITY = 4.5  
const JOYSTICK_DEADZONE = 0.28     

# FALL DAMAGE CONFIGURATION
const MIN_DAMAGE_FALL_SPEED = -12.0

# NODE REFERENCES
@onready var twist_pivot: Node3D = $TwistPivot
@onready var pitch_pivot: Node3D = $TwistPivot/PitchPivot
@onready var interaction_ray: RayCast3D = $TwistPivot/PitchPivot/Camera3D/InteractionRay
@onready var held_sword: Node3D = $TwistPivot/PitchPivot/Camera3D/HeldSword

# HEALTH, ECONOMY & INVENTORY VARIABLES
var max_health: int = 40  
var current_health: int = 40
@onready var hearts_container: HBoxContainer = $HUD/HeartsContainer
@onready var animation_player: AnimationPlayer = $HUD/AnimationPlayer

var coins: int = 0
var inventory_slots: Array = [null, null, null, null, null, null, null, null, null]

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	add_to_group("Player")
	Input.use_accumulated_input = false
	if hearts_container:
		hearts_container.update_health_display(current_health, max_health)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		twist_pivot.rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		pitch_pivot.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
		pitch_pivot.rotation.x = clamp(pitch_pivot.rotation.x, deg_to_rad(-89), deg_to_rad(89))

	if event.is_action_pressed("ui_cancel"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# HELPER FUNCTION: Safely checks your Input Map for spaces or no spaces automatically
func get_safe_vector(name_left: String, name_right: String, name_up: String, name_down: String) -> Vector2:
	var left = name_left if InputMap.has_action(name_left) else name_left.strip_edges()
	var right = name_right if InputMap.has_action(name_right) else name_right.strip_edges()
	var up = name_up if InputMap.has_action(name_up) else name_up.strip_edges()
	var down = name_down if InputMap.has_action(name_down) else name_down.strip_edges()
	return Input.get_vector(left, right, up, down)

# HELPER FUNCTION: Safely checks single button presses for spaces or no spaces
func is_safe_pressed(action_name: String) -> bool:
	var final_name = action_name if InputMap.has_action(action_name) else action_name.strip_edges()
	return Input.is_action_just_pressed(final_name)

func _physics_process(delta: float) -> void:
	# --- 1. CONTROLLER LOOK LOGIC (RIGHT STICK) ---
	var look_dir := get_safe_vector("look_left ", "look_right ", "look_up ", "look_down ")
	if look_dir.length() > JOYSTICK_DEADZONE:
		twist_pivot.rotate_y(-look_dir.x * JOYSTICK_SENSITIVITY * delta)
		pitch_pivot.rotate_x(-look_dir.y * JOYSTICK_SENSITIVITY * delta)
		pitch_pivot.rotation.x = clamp(pitch_pivot.rotation.x, deg_to_rad(-89), deg_to_rad(89))

	# --- 2. MOVEMENT & GRAVITY ---
	var previous_y_velocity = velocity.y

	if not is_on_floor():
		velocity += get_gravity() * delta

	# Jump Handler
	if is_safe_pressed("jump ") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	# Movement Vector (Left Joystick values range from 0.0 to 1.0)
	var input_dir := get_safe_vector("move_left ", "move_right ", "move_up ", "move_down ")
	
	# MINECRAFT CONSOLE DOUBLE-TAP SPRINT LOGIC
	var current_time = Time.get_ticks_msec() / 1000.0
	var is_pushing_forward = input_dir.y < -0.5 # Stick tilted forward past halfway
	
	if is_pushing_forward:
		if stick_was_centered:
			# If the stick was just centered and pushed forward again quickly, run!
			if current_time - last_forward_tap_time < DOUBLE_TAP_TIME_WINDOW:
				is_sprinting = true
			
			# Record the timestamp of this forward tilt event
			last_forward_tap_time = current_time
			stick_was_centered = false
	else:
		# Check if the stick has returned close to the deadzone center
		if input_dir.length() < 0.2:
			stick_was_centered = true
			
	# If you completely stop pushing forward, cancel the sprint instantly
	if input_dir.y >= -0.2:
		is_sprinting = false
		
	# Update speed limits based on state
	if is_sprinting:
		speed = move_toward(speed, SPRINT_SPEED, delta * 20.0)
	else:
		speed = move_toward(speed, WALK_SPEED, delta * 25.0)
	
	# Keep movement calculations flat on the floor (y = 0)
	var forward := -twist_pivot.global_transform.basis.z
	var right := twist_pivot.global_transform.basis.x
	forward.y = 0
	right.y = 0
	forward = forward.normalized()
	right = right.normalized()
	
	var direction := (forward * -input_dir.y + right * input_dir.x).normalized()
	
	if direction:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0, speed)
		velocity.z = move_toward(velocity.z, 0, speed)

	var was_in_air = not is_on_floor()
	move_and_slide()
	
	if was_in_air and is_on_floor():
		if previous_y_velocity < MIN_DAMAGE_FALL_SPEED:
			var fall_overshoot = MIN_DAMAGE_FALL_SPEED - previous_y_velocity
			var damage_to_deal = int(fall_overshoot * 1.5)
			take_damage(damage_to_deal)

	# --- 3. SWORD ATTACK LOGIC ---
	var attack_just_pressed = is_safe_pressed("attack ")

	if attack_just_pressed:
		if animation_player:
			if not animation_player.is_playing():
				var found_attack_animation: String = ""
				var all_animations = animation_player.get_animation_list()
				
				for anim_name in all_animations:
					var lower_name = anim_name.to_lower()
					if "attack" in lower_name or "swing" in lower_name or "slash" in lower_name:
						found_attack_animation = anim_name
						break
				
				if found_attack_animation != "":
					animation_player.play(found_attack_animation)
					print("Playing found sword animation: ", found_attack_animation)
				elif all_animations.size() > 0:
					animation_player.play(all_animations)
					print("Fallback: Played first available track: ", all_animations)
				else:
					print("ERROR: Your AnimationPlayer node is completely empty!")
		else:
			print("ERROR: AnimationPlayer node is missing or linked to the wrong path!")

	_handle_3d_interactions(attack_just_pressed)

func _handle_3d_interactions(attack_just_pressed: bool) -> void:
	var interact_just_pressed = is_safe_pressed("interact ")

	if interaction_ray.is_colliding():
		var hit_object = interaction_ray.get_collider()
		
		if attack_just_pressed and hit_object.has_method("break_block"):
			hit_object.break_block()
				
		if interact_just_pressed and hit_object.has_method("interact"):
			hit_object.interact()

# HEALTH FUNCTIONS
func take_damage(amount: int) -> void:
	current_health = clamp(current_health - amount, 0, max_health)
	if hearts_container:
		hearts_container.update_health_display(current_health, max_health)
	if current_health <= 0:
		print("Player has died!")

func heal(amount: int) -> void:
	current_health = clamp(current_health + amount, 0, max_health)
	if hearts_container:
		hearts_container.update_health_display(current_health, max_health)

# ECONOMY & LOOT SYSTEM FUNCTIONS
func add_money(amount: int) -> void:
	coins += amount

# COLLECT SYSTEM
func collect_item(item: ItemData) -> bool:
	for i in range(inventory_slots.size()):
		if inventory_slots[i] == null:
			inventory_slots[i] = item
			if held_sword:
				held_sword.visible = true
			return true
	return false
